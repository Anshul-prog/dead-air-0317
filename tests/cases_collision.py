"""Solid props: furniture, machinery and interactables block movement on the server.

One bot per zone (scenario collision_props): for each chosen solid it walks a straight
line into the solid's centre (the server must correct it and never accept a position
inside the footprint), then walks around it along cell centres (no correction).
Together: 16 solid props over all five zones + generator, two lockers, a terminal and
pickup / readable stands.
"""
from run_tests import CASES, bot

_ZONES = {
    # zone: (server flags, objects tested in addition to `props` solid props)
    "entrance": ([], "term_security,dist_sec", 4),
    "admin": (["--start=fuses"], "generator,hide_office,fuse_b", 3),
    "research": (["--start=labkey"], "doc_notes,hide_offices", 3),
    "signal": (["--start=txpower"], "term_txlog", 3),
    "chamber": (["--start=arm"], "transmitter", 3),
}

for _zone, (_flags, _objs, _n) in _ZONES.items():
    CASES[f"collision_{_zone}"] = {
        "server": ["--listener-off"] + _flags,
        "timeout": 300,
        "bots": [bot("collision_props", "Mover", zone=_zone, objects=_objs, props=_n, role=0, timeout=280)],
    }
