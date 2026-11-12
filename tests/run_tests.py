#!/usr/bin/env python3
"""DEAD AIR: 03:17 - automated multiplayer test runner.

Starts a real headless dedicated server and N real headless clients ("bots")
per test case on loopback, collects each bot's BOT_RESULT line and prints a
summary. Usage:

    python tests/run_tests.py            # run everything
    python tests/run_tests.py noise      # run cases whose name contains "noise"
    python tests/run_tests.py --list

Logs: tests/logs/<case>/server.log and bot_<name>.log
"""
from __future__ import annotations

import glob
import os
import shutil
import subprocess
import sys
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
    env = dict(os.environ)
    env.update(case.get("env", {}))
    base = [GODOT, "--headless", "--path", str(ROOT), "--"]
    server = None
    if not case.get("no_server"):
        srv_args = base + ["--server", f"--port={port}", f"--session={name}", "--countdown=1", "--empty-timeout=30"]
        if not case.get("auth"):
            srv_args.append("--no-auth")
        srv_args += case.get("server", [])
        server = subprocess.Popen(srv_args, stdout=open(log_dir / "server.log", "w"), stderr=subprocess.STDOUT, env=env)
        time.sleep(case.get("server_boot", 2.5))
    procs = []
    for b in case["bots"]:
        args = dict(b["args"])
        delay = args.pop("delay", 0)
        if delay:
            time.sleep(delay)
        cmd = base + [f"--bot={b['scenario']}", f"--port={port}", f"--name={b['name']}"]
        cmd += [f"--{k.replace('_', '-')}={v}" for k, v in args.items()]
        out = open(log_dir / f"bot_{b['name']}.log", "w")
        procs.append((b, subprocess.Popen(cmd, stdout=out, stderr=subprocess.STDOUT, env=env), out))
    ok = True
    lines: list[str] = []
    deadline = time.time() + case.get("timeout", 260)
    for b, p, out in procs:
        try:
            p.wait(timeout=max(1, deadline - time.time()))
        except subprocess.TimeoutExpired:
            p.kill()
        out.close()
        text = (log_dir / f"bot_{b['name']}.log").read_text(errors="replace")
        result = [l for l in text.splitlines() if l.startswith("BOT_RESULT")]
        errors = [l for l in text.splitlines() if "SCRIPT ERROR" in l or "Parse Error" in l]
        if not result:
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
