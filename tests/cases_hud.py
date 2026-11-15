"""Objective panel data: 4 real clients see identical objective + task state at every stage.

Run:  python tests/run_tests.py hud_objectives
Scenario: scripts/test/scenarios/hud_objectives.gd
"""
from run_tests import CASES, bot

CASES["hud_objectives"] = {
    "server": ["--listener-off"],
    "timeout": 260,
    "expect_server_alive": True,
    "bots": [bot("hud_objectives", f"H{i}", timeout=230, delay=0.4) for i in range(4)],
}
