#!/usr/bin/env python3
"""DEAD AIR: 03:17 - automated multiplayer test runner.

Starts a real headless dedicated server and N real headless clients ("bots")
per test case on loopback, collects each bot's BOT_RESULT line and prints a
summary. Usage:

    python tests/run_tests.py            # run everything
    python tests/run_tests.py noise      # run cases whose name contains "noise"
    python tests/run_tests.py --list

Logs: tests/logs/<case>/server.log and bot_<name>.log

QA extensions (additive, all optional; added by the QA agent):
  bot kwargs:
    kill_after=<s>      kill that bot process abruptly <s> seconds after its launch
                        (simulates a crash / cable pull). No BOT_RESULT is expected.
    result_optional=1   a missing BOT_RESULT is not a failure (bot expected to be cut off).
    log=<name>          log file suffix (default: the bot name) - lets two processes
                        use the same --name without overwriting each other's log.
  case keys:
    stages              list of sub-cases run one after another on the SAME port and
                        session id (server restart tests). Logs: tests/logs/<case>/stage<N>/.
    setup / teardown    Python callables run before / after the case (teardown always runs).
    expect_server_alive True: the server process must still be running when all bots finished.
    server_absent       strings that must NOT appear in server.log.
    server_errors_ok    substrings; server "SCRIPT ERROR" lines containing one are tolerated.
    sample_server       True: sample server CPU / RSS every second into
                        tests/logs/<case>/server_metrics.csv and print a summary line.
    wait_listen         True: wait for "listening" in server.log instead of a fixed sleep and
                        report the start-up time.
    session             override the session id (default: the case name).
"""
from __future__ import annotations

import glob
import os
import shutil
import subprocess
import sys
import threading
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
LOGS = ROOT / "tests" / "logs"


def find_godot() -> str:
    env = os.environ.get("GODOT_BIN")
    if env:
        return env
    for pat in ("tools/godot/*console.exe", "tools/godot/Godot*linux*", "tools/godot/Godot*"):
        hits = sorted(glob.glob(str(ROOT / pat)))
        if hits:
            return hits[0]
    return shutil.which("godot") or "godot"


GODOT = find_godot()
_port = [24700 + (os.getpid() % 150)]


def next_port() -> int:
    _port[0] += 1
    return _port[0]


def bot(scenario: str, name: str, **kw) -> dict:
    return {"scenario": scenario, "name": name, "args": kw}


# Each case: server flags + bots. Bot kwargs become --key=value flags; the special
# kwarg "delay" (seconds) postpones that bot's launch.
# Case keys: server (extra flags), auth (bool: require tickets), env (dict),
#   timeout, server_check (strings that must appear in server.log),
#   expect_server_exit (seconds within which the server must quit by itself).
CASES: dict[str, dict] = {
    "connect_1": {"server": [], "bots": [bot("connect", "B1", expect=1)]},
    "connect_2": {"server": [], "bots": [bot("connect", f"B{i}", expect=2) for i in (1, 2)]},
    "connect_3": {"server": [], "bots": [bot("connect", f"B{i}", expect=3) for i in (1, 2, 3)]},
    "connect_4": {"server": [], "bots": [bot("connect", f"B{i}", expect=4) for i in (1, 2, 3, 4)]},
    "noise": {"server": ["--listener-off"], "bots": [bot("noise", "N1")]},
    "listener": {"server": ["--start=fuses", "--debug-listener", "--test-hooks"],
                 "bots": [bot("listener", "L1", timeout=220)]},
}

# Extra cases can be registered by tests/cases_*.py modules:
#     from run_tests import CASES, bot


def run_case(name: str, case: dict) -> tuple[bool, list[str]]:
    port = next_port()
    log_dir = LOGS / name
    shutil.rmtree(log_dir, ignore_errors=True)
    log_dir.mkdir(parents=True, exist_ok=True)
    ok, lines = True, []
    try:
        if case.get("setup"):
            case["setup"]()
        if case.get("stages"):
            for i, stage in enumerate(case["stages"], 1):
                sub = log_dir / f"stage{i}"
                sub.mkdir(parents=True, exist_ok=True)
                st = dict(stage)
                st.setdefault("session", case.get("session", name))
                s_ok, s_lines = _run_single(name, st, port, sub)
                lines.append(f"  stage {i}: {'ok' if s_ok else 'FAILED'}")
                lines += s_lines
                if not s_ok:
                    ok = False
                    break
        else:
            ok, lines = _run_single(name, case, port, log_dir)
    finally:
        if case.get("teardown"):
            try:
                case["teardown"]()
            except Exception as e:  # noqa: BLE001
                ok = False
                lines.append(f"    teardown failed: {e}")
    return ok, lines


def _sampler(proc: subprocess.Popen, path: Path, stop: threading.Event, out: dict) -> None:
    import qa_procstat
    rows = []
    last = None
    t0 = time.time()
    while not stop.is_set() and proc.poll() is None:
        st = qa_procstat.tree_stat(proc.pid)
        now = time.time()
        if st:
            if last is not None and now > last[0]:
                cpu_pct = (st[0] - last[1]) / (now - last[0]) * 100.0   # percent of ONE core
                rows.append((now - t0, cpu_pct, st[1] / 1048576.0))
            last = (now, st[0])
        stop.wait(1.0)
    with open(path, "w") as f:
        f.write("t_s,cpu_pct_of_one_core,rss_mb\n")
        for r in rows:
            f.write("%.1f,%.1f,%.1f\n" % r)
    out["rows"] = rows
    out["ncpu"] = os.cpu_count() or 1


def _run_single(name: str, case: dict, port: int, log_dir: Path) -> tuple[bool, list[str]]:
    env = dict(os.environ)
    env.update(case.get("env", {}))
    base = [GODOT, "--headless", "--path", str(ROOT), "--"]
    if os.environ.get("DEADAIR_EXPORTED"):
        # Testing an exported build: GODOT_BIN is the game executable, the .pck sits next to it.
        base = [GODOT, "--headless", "--"]
    server = None
    if not case.get("no_server"):
        srv_args = base + ["--server", f"--port={port}", f"--session={case.get('session', name)}", "--countdown=1", "--empty-timeout=30",
                           f"--save-dir={(LOGS / 'saves').as_posix()}"]
        if not case.get("auth"):
            srv_args.append("--no-auth")
        srv_args += case.get("server", [])
        server = subprocess.Popen(srv_args, stdout=open(log_dir / "server.log", "w"), stderr=subprocess.STDOUT, env=env)
        boot_note = ""
        if case.get("wait_listen"):
            t_boot = time.time()
            while time.time() - t_boot < 20 and "listening" not in (log_dir / "server.log").read_text(errors="replace"):
                time.sleep(0.02)
            boot_note = f"    server start-up to 'listening': {time.time() - t_boot:.2f}s"
            time.sleep(0.3)
        else:
            time.sleep(case.get("server_boot", 2.5))
    sample_stop = threading.Event()
    sample_out: dict = {}
    sample_thread = None
    if server is not None and case.get("sample_server"):
        sample_thread = threading.Thread(target=_sampler, args=(server, log_dir / "server_metrics.csv", sample_stop, sample_out), daemon=True)
        sample_thread.start()
    procs = []
    for b in case["bots"]:
        args = dict(b["args"])
        delay = args.pop("delay", 0)
        if delay:
            time.sleep(delay)
        cmd = base + [f"--bot={b['scenario']}", f"--port={port}", f"--name={b['name']}"]
        kill_after = args.pop("kill_after", None)
        result_optional = bool(args.pop("result_optional", False)) or kill_after is not None
        log_name = args.pop("log", b["name"])
        cmd += [f"--{k.replace('_', '-')}={v}" for k, v in args.items()]
        out = open(log_dir / f"bot_{log_name}.log", "w")
        bp = subprocess.Popen(cmd, stdout=out, stderr=subprocess.STDOUT, env=env)
        if kill_after is not None:
            threading.Timer(float(kill_after), lambda p=bp: p.poll() is None and p.kill()).start()
        b = dict(b, _optional=result_optional, _log=log_name, _killed=kill_after is not None)
        procs.append((b, bp, out))
    ok = True
    lines: list[str] = []
    if server is not None and case.get("wait_listen"):
        lines.append(boot_note)
    deadline = time.time() + case.get("timeout", 260)
    for b, p, out in procs:
        try:
            p.wait(timeout=max(1, deadline - time.time()))
        except subprocess.TimeoutExpired:
            p.kill()
        out.close()
        text = (log_dir / f"bot_{b['_log']}.log").read_text(errors="replace")
        result = [l for l in text.splitlines() if l.startswith("BOT_RESULT")]
        errors = [l for l in text.splitlines() if "SCRIPT ERROR" in l or "Parse Error" in l]
        if not result and b["_optional"]:
            lines.append(f"    {b['name']}: no result ({'killed by the runner as planned' if b['_killed'] else 'optional'})")
        elif not result:
            ok = False
            lines.append(f"    {b['name']}: NO RESULT (crashed or timed out)")
        else:
            lines.append("    " + result[-1])
            if " PASS" not in result[-1]:
                ok = False
        if errors:
            ok = False
            lines.append(f"    {b['name']}: script errors: {errors[0][:200]}")
    if server is not None:
        if case.get("expect_server_alive"):
            if server.poll() is None:
                lines.append("    server still running after the bots finished (as required)")
            else:
                ok = False
                lines.append(f"    server DIED during the case (exit code {server.returncode})")
        sample_stop.set()
        if sample_thread is not None:
            sample_thread.join(timeout=5)
            rows = sample_out.get("rows", [])
            if rows:
                cpu = [r[1] for r in rows]
                rss = [r[2] for r in rows]
                k = max(1, len(rows) // 6)
                lines.append("    server metrics (%d samples, %d logical cores): CPU avg %.1f%% max %.1f%% of one core; RSS start %.1f MB, end %.1f MB, max %.1f MB, growth (last sixth - first sixth) %+.1f MB" % (
                    len(rows), sample_out.get("ncpu", 0), sum(cpu) / len(cpu), max(cpu), rss[0], rss[-1], max(rss),
                    sum(rss[-k:]) / k - sum(rss[:k]) / k))
        time.sleep(case.get("server_linger", 0.5))
        if case.get("expect_server_exit"):
            try:
                server.wait(timeout=case["expect_server_exit"])
                lines.append(f"    server exited by itself (code {server.returncode})")
            except subprocess.TimeoutExpired:
                ok = False
                lines.append("    server did NOT shut down by itself")
        if server.poll() is None:
            server.kill()
            server.wait()
        stext = (log_dir / "server.log").read_text(errors="replace")
        serr = [l for l in stext.splitlines() if "SCRIPT ERROR" in l or "Parse Error" in l]
        serr = [l for l in serr if not any(t in l for t in case.get("server_errors_ok", []))]
        for needle in case.get("server_absent", []):
            if needle in stext:
                ok = False
                lines.append(f"    server log contains forbidden text: {needle!r}")
        if serr:
            ok = False
            lines.append(f"    server script errors: {serr[0][:200]}")
        for needle in case.get("server_check", []):
            if needle not in stext:
                ok = False
                lines.append(f"    server log is missing: {needle!r}")
    return ok, lines


def main() -> int:
    sys.path.insert(0, str(ROOT / "tests"))
    sys.modules.setdefault("run_tests", sys.modules[__name__])
    for mod in sorted(glob.glob(str(ROOT / "tests" / "cases_*.py"))):
        __import__(Path(mod).stem)
    argv = [a for a in sys.argv[1:] if not a.startswith("--")]
    if "--list" in sys.argv:
        print("\n".join(CASES))
        return 0
    selected = {k: v for k, v in CASES.items() if not argv or any(a in k for a in argv)}
    print(f"Godot: {GODOT}\nRunning {len(selected)} case(s)\n")
    failed = []
    for name, case in selected.items():
        t = time.time()
        ok, lines = run_case(name, case)
        print(f"[{'PASS' if ok else 'FAIL'}] {name}  ({time.time() - t:.1f}s)", flush=True)
        print("\n".join(lines), flush=True)
        if not ok:
            failed.append(name)
    print(f"\n{len(selected) - len(failed)}/{len(selected)} passed" + (f"; FAILED: {', '.join(failed)}" if failed else ""))
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
