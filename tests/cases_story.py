"""Story / level / puzzle cases: complete playthroughs to both endings and puzzle checks.
# story_listener_* verify navmesh patrol routes, so staged scare lures (which make the Listener
# deliberately linger) are switched off with --no-scares; scares have their own scare_* cases.

All of them drive real headless clients through the real protocol; The Listener is
switched off (--listener-off) so the runs are deterministic.
"""
from run_tests import CASES, bot

# Solo, new game -> every objective -> Broadcast ending.
CASES["story_broadcast"] = {
    "server": ["--listener-off"],
    "timeout": 520,
    "bots": [bot("story_broadcast", "Solo", role=0, timeout=480)],
}

# Two bots co-operating (split fuse run, 4 s relay sync, joint decision) -> Silence ending.
CASES["story_silence"] = {
    "server": ["--listener-off"],
    "timeout": 560,
    "bots": [
        bot("story_silence", "Lead", part="lead", role=0, expect=2, timeout=520),
        bot("story_silence", "Follow", part="follow", role=1, expect=2, timeout=520),
    ],
}

# Frequency console: wrong code rejected, timed hints (shortened), Analyst clue, right code.
CASES["story_wrong_code"] = {
    "server": ["--listener-off", "--start=frequency", "--hint-delay=3"],
    "timeout": 120,
    "bots": [bot("story_wrong_code", "Analyst", role=1, timeout=100)],
}

# Relay panels: arming only one of them times out after the 4 s team window and resets.
CASES["story_sync_timeout"] = {
    "server": ["--listener-off", "--start=relay"],
    "timeout": 120,
    "bots": [
        bot("story_sync_timeout", "Lead", part="lead", role=0, expect=2, timeout=100),
        bot("story_sync_timeout", "Follow", part="follow", role=1, expect=2, timeout=100),
    ],
}

# The Listener, awake, on the new routes with a silent player (60 s minimum each).
CASES["story_listener_research"] = {
    "server": ["--start=labkey", "--debug-listener", "--no-scares"],
    "timeout": 260,
    "bots": [bot("story_listener_patrol", "Quiet", route="research", secs=200, timeout=240)],
}
CASES["story_listener_signal"] = {
    "server": ["--start=txpower", "--debug-listener", "--no-scares"],
    "timeout": 200,
    "bots": [bot("story_listener_patrol", "Quiet", route="signal", secs=150, timeout=180)],
}
CASES["story_listener_chamber"] = {
    "server": ["--start=arm", "--debug-listener", "--no-scares"],
    "timeout": 200,
    "bots": [bot("story_listener_patrol", "Quiet", route="chamber", secs=150, timeout=180)],
}
