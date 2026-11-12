"""Independent QA cases (matrix in docs/TEST_PLAN.md). Run:  python tests/run_tests.py qa

Scenarios: scripts/test/scenarios/qa_*.gd (shared helpers in qa_lib.gd).
Every case uses a real headless dedicated server and real headless clients on loopback.
Runner extensions used here (kill_after, stages, setup/teardown, expect_server_alive,
sample_server, wait_listen, server_absent) are documented at the top of run_tests.py.
"""
from run_tests import CASES, bot

# --- 21. hostile / malformed input -------------------------------------------------------
# "Good" starts the match alone and keeps toggling a door for 34 s while the others attack.
CASES["qa_hostile"] = {
    "server": ["--listener-off"],
    "timeout": 120,
    "expect_server_alive": True,
    "server_check": ["Authentication timed out.", "Version mismatch", "for flooding"],
    "bots": [
        bot("qa_hostile", "Good", part="good", timeout=80, duration=34),
        bot("qa_hostile", "PreHello", part="prehello", timeout=40, delay=3),
        bot("qa_hostile", "Proto", part="proto", timeout=30),
        bot("qa_hostile", "Types", part="types", timeout=60, delay=1),
        bot("qa_hostile", "Flood", part="flood", timeout=60, delay=10),
    ],
}

# Malformed RPCs are refused by the engine BEFORE the game's rate limiter sees them.
# Expected: the sender is disconnected like any other flooder. (Open defect: BUG-002.)
CASES["qa_hostile_typeflood"] = {
    "server": ["--listener-off"],
    "timeout": 90,
    "expect_server_alive": True,
    "bots": [
        bot("qa_hostile", "Good", part="good", timeout=60, duration=12),
        bot("qa_hostile", "TypeFlood", part="typeflood", timeout=40, delay=3),
    ],
}

# Unauthenticated connections hold ENet peer slots for the whole auth timeout.
# Expected: an honest player can still join. (Open defect: BUG-003.)
CASES["qa_hostile_slots"] = {
    "server": ["--listener-off"],
    "timeout": 90,
    "expect_server_alive": True,
    "bots": [
        bot("qa_hostile", "SlotFill", part="slotfill", timeout=60, n=8, duration=24),
        bot("qa_hostile", "Joiner", part="joiner", timeout=60, delay=5),
    ],
}

# --- 1, 2, 5. lobby creation / join / ready + start rules ----------------------------------
CASES["qa_lobby_rules"] = {
    "server": ["--countdown=3"],
    "timeout": 120,
    "bots": [
        bot("qa_lobby", "Owner", part="owner", timeout=90),
        bot("qa_lobby", "G1", part="g1", timeout=90, delay=1.5),
        bot("qa_lobby", "G2", part="g2", timeout=90, delay=0.3),
        bot("qa_lobby", "G3", part="g3", timeout=90, delay=0.3),
    ],
}

# --- 3. full lobby rejection (no-auth mode) ----------------------------------------------------
CASES["qa_lobby_full"] = {
    "server": [],
    "timeout": 120,
    "server_check": ["Lobby is full."],
    "bots": [bot("qa_lobby", f"M{i}", part="member", timeout=80) for i in (1, 2, 3, 4)]
            + [bot("qa_lobby", "Fifth", part="fifth", timeout=40, delay=4)],
}

# --- 20. owner leaves the lobby -> ownership transfer; graceful leave in a match;
#         last player leaves -> the server shuts itself down after the reconnect window.
CASES["qa_lobby_owner_leave"] = {
    "server": ["--reconnect-window=2"],
    "timeout": 120,
    "expect_server_exit": 25,
    "server_check": ["left the match", "session ending: empty", "shutdown complete"],
    "bots": [
        bot("qa_lobby", "Lead", part="leaver", timeout=60),
        bot("qa_lobby", "Mid", part="mid", timeout=80, delay=1.5),
        bot("qa_lobby", "Last", part="last", timeout=80, delay=0.5),
    ],
}

# --- 20. empty lobby timeout ---------------------------------------------------------------------
CASES["qa_lobby_empty"] = {
    "server": ["--empty-timeout=4"],
    "timeout": 60,
    "expect_server_exit": 15,
    "server_check": ["session ending: empty", "shutdown complete"],
    "bots": [bot("qa_lobby", "Visitor", part="visit", timeout=30)],
}

# --- 11/12/16. replication + same-frame pickup race, 4 clients -------------------------------------
CASES["qa_sync"] = {
    "server": ["--listener-off"],
    "timeout": 150,
    "expect_server_alive": True,
    "bots": [bot("qa_sync", f"S{i}", n=4, timeout=120, delay=0.4) for i in range(4)],
}

# --- 9/10. vertical slice of zones 1-2 (card, gate, lift, fuses, holds, generator, powered door) ---
CASES["qa_slice"] = {
    "server": ["--listener-off"],
    "timeout": 200,
    "expect_server_alive": True,
    "bots": [bot("qa_slice", f"P{i}", timeout=170, delay=0.4) for i in range(2)],
}

# --- 14. Listener chooses the noisy player's position, retargets when roles swap -----------------
CASES["qa_listener_team"] = {
    "server": ["--start=fuses", "--debug-listener", "--test-hooks"],
    "timeout": 160,
    "expect_server_alive": True,
    "bots": [bot("qa_listener_team", f"T{i}", timeout=130, delay=0.4) for i in range(2)],
}

# --- 15. hiding: silent hidden player is ignored by the Listener; movement ignored while hidden -----
CASES["qa_hiding"] = {
    "server": ["--start=fuses", "--debug-listener", "--test-hooks"],
    "timeout": 120,
    "expect_server_alive": True,
    "bots": [bot("qa_hiding", f"H{i}", timeout=100, delay=0.4) for i in range(2)],
}

# --- 16. team wipe / checkpoint rollback, third-down elimination, bleed-out ----------------------------
_WIPE = ["--start=fuses", "--listener-off", "--test-hooks"]
CASES["qa_wipe"] = {
    "server": _WIPE, "timeout": 100, "expect_server_alive": True,
    "bots": [bot("qa_wipe", f"W{i}", mode="wipe", timeout=80, delay=0.4) for i in range(2)],
}
CASES["qa_wipe_downs"] = {
    "server": _WIPE, "timeout": 120, "expect_server_alive": True,
    "bots": [bot("qa_wipe", f"D{i}", mode="downs", timeout=100, delay=0.4) for i in range(2)],
}
CASES["qa_wipe_bleed"] = {
    "server": _WIPE, "timeout": 140, "expect_server_alive": True,
    "bots": [bot("qa_wipe", f"B{i}", mode="bleed", timeout=120, delay=0.4) for i in range(2)],
}

# --- 20. reconnect window expiry frees the slot; a later join with the same identity is a new player ---
CASES["qa_lifecycle_expiry"] = {
    "server": ["--listener-off", "--reconnect-window=4"],
    "timeout": 90, "expect_server_alive": True,
    "bots": [bot("qa_lifecycle", "Stay", part="stay", timeout=70),
             bot("qa_lifecycle", "Drop", part="drop", timeout=40, delay=0.4, id="drop"),
             bot("qa_lifecycle", "Late", part="late", timeout=40, delay=12, id="drop")],
}

# --- 17. network conditions: client->server movement delayed 150 ms and 20 % dropped ---------------------
# NOTE: the bot's built-in simulator (Net.sim_latency / sim_loss) only degrades c_move; reliable RPCs and
# server->client traffic are untouched. Documented limitation of this test.
CASES["qa_netcond"] = {
    "server": ["--listener-off"],
    "timeout": 170, "expect_server_alive": True,
    "bots": [bot("qa_sync", f"N{i}", n=2, latency=0.15, loss=0.2, timeout=140, delay=0.4) for i in range(2)],
}

# --- 18. soak: 4 clients, active Listener, 3 minutes; server CPU / RSS sampled every second -------------
CASES["qa_soak"] = {
    "server": ["--start=fuses", "--test-hooks"],
    "timeout": 260, "expect_server_alive": True, "sample_server": True,
    "bots": [bot("qa_soak", f"K{i}", duration=180, timeout=240, delay=0.4) for i in range(4)],
}
