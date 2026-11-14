"""Core co-op cases written by the orchestrator (revive + reconnect)."""
from run_tests import CASES, bot

CASES["coop_revive_reconnect"] = {
    "server": ["--listener-off", "--test-hooks"],
    "bots": [
        bot("coop_revive", "Victim", part="victim", role=0, expect=2, timeout=80),
        bot("coop_revive", "Helper", part="helper", role=0, expect=2, timeout=80),
    ],
}
CASES["coop_revive_medic"] = {
    "server": ["--listener-off", "--test-hooks"],
    "bots": [
        bot("coop_revive", "Victim", part="victim", role=0, expect=2, timeout=80),
        bot("coop_revive", "Medic", part="helper", role=3, expect=2, timeout=80),
    ],
}

CASES["jump"] = {
    "server": ["--listener-off", "--test-hooks"],
    "bots": [
        bot("jump", "Jumper", part="jumper", expect=2, timeout=80),
        bot("jump", "Watcher", part="watch", expect=2, timeout=80),
    ],
}
