"""Scare system + Listener difficulty cases (docs/HORROR_DESIGN.md).  python tests/run_tests.py scare

Scenarios: scripts/test/scenarios/scare_*.gd. Real headless server + real headless bots.
"""
import re

from run_tests import CASES, LOGS, ROOT, bot

# Every client->server RPC the protocol has. A scare request must never be one of them.
_KNOWN_C_RPCS = {"c_hello", "c_lobby_set", "c_lobby_start", "c_move", "c_interact", "c_throw", "c_decoy",
                 "c_revive", "c_call_help", "c_ping", "c_quick_msg", "c_chat", "c_request_restart", "c_leave"}


def _check_net_rpcs():
    text = (ROOT / "scripts" / "autoload" / "net.gd").read_text(encoding="utf-8")
    rpcs = re.findall(r'@rpc\("any_peer"[^)]*\)\s*\nfunc (\w+)', text)
    extra = set(rpcs) - _KNOWN_C_RPCS
    if extra or "scare" in " ".join(rpcs).lower():
        raise AssertionError(f"client->server RPC list was extended: {sorted(extra)}")
    print(f"    net.gd client->server RPCs unchanged ({len(rpcs)}), none for scares")


def _compare_scare_sequences():
    seqs = {}
    for p in sorted((LOGS / "scare_sync").glob("bot_*.log")):
        for line in p.read_text(errors="replace").splitlines():
            if line.startswith("SCARE_SEQ "):
                parts = line.split(" ", 2)
                seqs[parts[1]] = parts[2] if len(parts) > 2 else ""
    if len(seqs) != 4:
        raise AssertionError(f"expected 4 SCARE_SEQ lines, got {len(seqs)}")
    first = next(iter(seqs.values()))
    for name, s in seqs.items():
        if s != first:
            raise AssertionError(f"bot {name} saw a different all-scope sequence:\n  {s}\n  vs {first}")
    print(f"    all four bots: identical all-scope scare sequence: {first}")
    server = (LOGS / "scare_sync" / "server.log").read_text(errors="replace")
    fired = re.findall(r"scare (\w+) \(", server)
    if len(fired) != len(set(fired)):
        raise AssertionError(f"server fired a scare twice: {fired}")
    print(f"    server fired: {fired}")


def _compare_tuning():
    vals = {}
    for i in (1, 2):
        text = (LOGS / "scare_tune" / f"stage{i}" / "bot_T.log").read_text(errors="replace")
        m = re.search(r"TUNE_RESULT t=([\d.]+) d0=([\d.]+) t8=([\d.]+) checkpoint=(\w+) speed=([\d.]+)", text)
        if not m:
            raise AssertionError(f"stage {i}: no TUNE_RESULT")
        vals[m.group(4)] = (float(m.group(1)), float(m.group(2)), float(m.group(3)), float(m.group(5)))
    z2, z4 = vals.get("admin"), vals.get("signal")
    print(f"    zone 2 tuning: {z2[0]:.2f} s for {z2[1]:.1f} m ({z2[2]:.2f} s / 8 m); "
          f"zone 4 tuning: {z4[0]:.2f} s for {z4[1]:.1f} m ({z4[2]:.2f} s / 8 m)")
    # Compare the measured investigation speed: total time over different distances is
    # dominated by the fixed listen pause and acceleration, so it is not a fair metric.
    print(f"    investigate speed: zone 2 {z2[3]:.2f} m/s, zone 4 {z4[3]:.2f} m/s")
    if not z4[3] > z2[3] + 0.05:
        raise AssertionError("zone 4 tuning is not faster than zone 2 tuning")


# (1) 4 clients: same scares, same place, same order; player scope; once; gap; no replay after a wipe.
CASES["scare_sync"] = {
    "server": ["--start=card", "--listener-off", "--test-hooks"],
    "timeout": 230,
    "expect_server_alive": True,
    "bots": [bot("scare_sync", f"S{i}", timeout=200, delay=0.4) for i in range(4)],
    "teardown": _compare_scare_sequences,
}

# (2) no client path into the scare system.
CASES["scare_forge"] = {
    "server": ["--listener-off", "--test-hooks"],
    "timeout": 80,
    "expect_server_alive": True,
    "setup": _check_net_rpcs,
    "bots": [bot("scare_forge", "Forger", timeout=60)],
}

# (3) Listener fairness with the new AI.
_L = ["--start=fuses", "--debug-listener", "--test-hooks"]
CASES["scare_listener_quiet"] = {
    "server": _L, "timeout": 170, "expect_server_alive": True,
    "bots": [bot("scare_listener", f"Q{i}", part="quiet", timeout=150, delay=0.4) for i in range(2)],
}
CASES["scare_listener_hidden"] = {
    "server": _L, "timeout": 150, "expect_server_alive": True,
    "bots": [bot("scare_listener", f"H{i}", part="hidden", timeout=130, delay=0.4) for i in range(2)],
}
CASES["scare_listener_escalate"] = {
    "server": _L + ["--no-scares"], "timeout": 200, "expect_server_alive": True,
    "bots": [bot("scare_listener", "E", part="escalate", role=2, timeout=180)],
}

# (4) difficulty rises with the story: zone 4 tuning reaches a noise faster than zone 2 tuning.
CASES["scare_tune"] = {
    "stages": [
        {"server": ["--start=fuses", "--debug-listener", "--test-hooks", "--no-scares"], "timeout": 150,
         "bots": [bot("scare_tune", "T", timeout=130)]},
        {"server": ["--start=txpower", "--debug-listener", "--test-hooks", "--no-scares"], "timeout": 150,
         "bots": [bot("scare_tune", "T", timeout=130)]},
    ],
    "teardown": _compare_tuning,
}
