class_name ScareData
extends RefCounted
## Authored scares. The server's ScareDirector (scripts/server/scares.gd) evaluates the
## triggers against authoritative state and broadcasts a "scare" event; clients only
## render it (scripts/client/scare_fx.gd). Design notes: docs/HORROR_DESIGN.md.
##
## Entry keys:
##   id       unique, stable (saved in checkpoints once fired)
##   zone     facility zone it belongs to (documentation / tension curve)
##   when     trigger, StoryData condition syntax (room / zone / item / flag / found /
##            open / stepdone / any / all ...) plus
##              ["objective", step_id]   that story step is the current objective
##              ["alone", metres]        (player scope) no living teammate that close,
##                                       and at least two living players in the session
##              ["players_ge", n]        at least n living players
##   after    optional: seconds since the current chapter started
##   kind     silhouette glimpse door_creak door_slam lights_out light_follow monitor
##            impact footsteps radio object_move whisper_close false_threat
##            breath_on_neck lure
##   at       [col, row] cell of the world position (door kinds: the door's cell)
##   params   kind-specific (see ScareFx / ScareDirector)
##   scope    "all" (everyone, same world position) or "player" (triggering player only)
##   strong   true = strong jumpscare (sting + sudden visual): max one per zone visit,
##            never two within ScareDirector.STRONG_GAP seconds
##   cls      cooldown class (ScareDirector.COOLDOWN)
##   once     default true
##
## "lure" stages a REAL Listener encounter: it emits a genuine world noise at params.noise
## (category / loudness) that The Listener hears like any other sound; params.linger makes
## it stand and listen at the spot; params.repeat = a second noise there 1.5 s later (it
## commits and runs). When The Listener is asleep / off / could not hear it, the optional
## params.fallback {kind, params} plays instead (a phantom, no noise).

const RADIO: Dictionary = {
	"r_reception": "...northline nine, this is relay... do not open the... the line is still...",
	"r_generator": "...count the doors. If you hear four, you are already...",
	"r_archive": "...it learned our names from the tapes... it only needs one of you to answer...",
	"r_control": "...three seventeen. Three seventeen. Whoever is on this channel - stop breathing so loud.",
	"r_chamber": "...Rowan. Rowan, it is standing where you left it. Don't answer.",
}

const SCARES: Array[Dictionary] = [
	# ================================================================ ZONE 1 - RECEPTION
	# exploration -> disturbance -> close presence -> environmental -> strong glimpse
	{"id": "z1_chair", "zone": "entrance", "when": ["room", "Reception"], "after": 6.0,
		"kind": "object_move", "at": [6, 10], "params": {"what": "chair"}, "scope": "all", "cls": "object"},
	{"id": "z1_whisper", "zone": "entrance", "when": ["room", "Reception Office"],
		"kind": "whisper_close", "at": [2, 12], "params": {"n": 1}, "scope": "player", "cls": "whisper"},
	{"id": "z1_monitor", "zone": "entrance", "when": ["room", "Security Checkpoint"],
		"kind": "monitor", "at": [8, 8], "params": {"text": "03:17", "yaw": 0.0}, "scope": "all", "cls": "visual"},
	{"id": "z1_steps", "zone": "entrance", "when": ["all", ["item", "access_card"], ["room", "Reception"]], "after": 20.0,
		"kind": "footsteps", "at": [12, 9], "params": {"to": [9, 9], "steps": 6}, "scope": "all", "cls": "audio"},
	{"id": "z1_radio", "zone": "entrance", "when": ["all", ["objective", "gate"], ["room", "Security Checkpoint"]],
		"kind": "radio", "at": [8, 10], "params": {"line": "r_reception", "n": 1}, "scope": "all", "cls": "audio"},
	{"id": "z1_glimpse", "zone": "entrance", "when": ["all", ["objective", "descend"], ["room", "Security Checkpoint"]],
		"kind": "glimpse", "at": [5, 8], "params": {"to": [5, 10], "wait": 10.0}, "scope": "all", "strong": true, "cls": "visual"},
	{"id": "z1_lights", "zone": "entrance", "when": ["room", "Maintenance Lift"],
		"kind": "lights_out", "at": [4, 9], "params": {"room": "Reception", "secs": 7.0, "flicker_back": true}, "scope": "all", "cls": "light"},

	# ================================================================ ZONE 2 - ADMINISTRATION
	{"id": "z2_impact", "zone": "admin", "when": ["room", "Administration Corridor"], "after": 20.0,
		"kind": "impact", "at": [24, 6], "params": {"n": 1}, "scope": "all", "cls": "audio"},
	{"id": "z2_silhouette", "zone": "admin", "when": ["all", ["objective", "fuses"], ["room", "Administration Corridor"]], "after": 45.0,
		"kind": "silhouette", "at": [26, 9], "params": {"yaw": -90.0, "hold": 16.0, "fade_near": 10.0}, "scope": "all", "strong": true, "cls": "visual"},
	{"id": "z2_lights", "zone": "admin", "when": ["room", "Storage"],
		"kind": "lights_out", "at": [23, 6], "params": {"room": "Storage", "secs": 6.0, "flicker_back": true}, "scope": "all", "cls": "light"},
	{"id": "z2_creak", "zone": "admin", "when": ["room", "Electrical Room"], "after": 50.0,
		"kind": "door_creak", "at": [24, 14], "params": {"door": "door_9"}, "scope": "all", "cls": "door"},
	{"id": "z2_tile", "zone": "admin", "when": ["flag", "fuses_installed"],
		"kind": "false_threat", "at": [20, 11], "params": {"what": "tile"}, "scope": "all", "cls": "threat"},
	{"id": "z2_radio", "zone": "admin", "when": ["room", "Generator Room"],
		"kind": "radio", "at": [25, 12], "params": {"line": "r_generator", "n": 2}, "scope": "all", "cls": "audio"},
	# Slow patrol through the room next door (real Listener, drawn by a crate falling in Storage).
	{"id": "z2_patrol", "zone": "admin", "when": ["all", ["objective", "generator"], ["any", ["room", "Electrical Room"], ["room", "Administration Corridor"]]],
		"kind": "lure", "at": [23, 6], "params": {"noise": [23, 6], "cat": "drop", "loud": 0.75, "linger": 3.0,
			"fallback": {"kind": "footsteps", "params": {"to": [25, 6], "steps": 5}}}, "scope": "all", "cls": "lure"},
	# Team danger: split between the offices and the electrical room, something falls at the junction between them.
	{"id": "z2_split", "zone": "admin", "when": ["all", ["players_ge", 2], ["room", "Administration Offices"], ["room", "Electrical Room"]],
		"kind": "lure", "at": [20, 10], "params": {"noise": [20, 10], "cat": "machine", "loud": 0.8, "linger": 4.0,
			"fallback": {"kind": "impact", "params": {"n": 2}}}, "scope": "all", "cls": "lure"},
	{"id": "z2_breath", "zone": "admin", "when": ["all", ["zone", "admin"], ["alone", 14.0]],
		"kind": "breath_on_neck", "at": [20, 9], "params": {}, "scope": "player", "cls": "whisper"},

	# ================================================================ ZONE 3 - RESEARCH WING
	{"id": "z3_lights", "zone": "research", "when": ["room", "Research Concourse"], "after": 12.0,
		"kind": "light_follow", "at": [35, 9], "params": {"to": [55, 9], "step": 0.45, "secs": 9.0}, "scope": "all", "cls": "light"},
	# Standing in the doorway behind them (real Listener at the research wing door).
	{"id": "z3_doorway", "zone": "research", "when": ["all", ["objective", "lab"], ["any", ["room", "Research Offices"], ["room", "Acoustic Testing Laboratory"]]],
		"kind": "lure", "at": [34, 9], "params": {"noise": [34, 9], "cat": "drop", "loud": 0.7, "linger": 7.0,
			"fallback": {"kind": "silhouette", "params": {"yaw": 90.0, "hold": 12.0, "fade_near": 9.0}}}, "scope": "all", "cls": "lure"},
	{"id": "z3_monitor", "zone": "research", "when": ["room", "Observation Chamber"],
		"kind": "monitor", "at": [53, 6], "params": {"text": "DON'T ANSWER", "yaw": -90.0}, "scope": "all", "cls": "visual"},
	# Stationary behind the observation glass: a relay clacks in the lab once the archive lock is released.
	{"id": "z3_glass", "zone": "research", "when": ["flag", "archive_release"],
		"kind": "lure", "at": [47, 6], "params": {"noise": [47, 6], "cat": "machine", "loud": 0.7, "linger": 9.0,
			"fallback": {"kind": "silhouette", "at": [49, 5], "params": {"yaw": 90.0, "hold": 14.0, "fade_near": 6.0}}},
		"scope": "all", "strong": true, "cls": "lure"},
	# Close search: something in the offices next to the lab while they read the HUSH report.
	{"id": "z3_close", "zone": "research", "when": ["all", ["objective", "hush"], ["room", "Acoustic Testing Laboratory"]], "after": 20.0,
		"kind": "lure", "at": [39, 6], "params": {"noise": [39, 6], "cat": "drop", "loud": 0.55, "linger": 2.0,
			"fallback": {"kind": "footsteps", "params": {"to": [37, 5], "steps": 5}}}, "scope": "all", "cls": "lure"},
	{"id": "z3_radio", "zone": "research", "when": ["room", "Audio Archive"],
		"kind": "radio", "at": [37, 12], "params": {"line": "r_archive", "n": 3}, "scope": "all", "cls": "audio"},
	{"id": "z3_slam", "zone": "research", "when": ["item", "master_recording"], "after": 0.0,
		"kind": "door_slam", "at": [43, 12], "params": {"door": "door_k"}, "scope": "all", "cls": "door"},
	{"id": "z3_steam", "zone": "research", "when": ["room", "Server Room"],
		"kind": "false_threat", "at": [48, 11], "params": {"what": "steam"}, "scope": "all", "cls": "threat"},
	{"id": "z3_whisper", "zone": "research", "when": ["room", "Baffle Passage"],
		"kind": "whisper_close", "at": [45, 2], "params": {"n": 2}, "scope": "player", "cls": "whisper"},
	# Team danger: one holds the release in the observation chamber, the other waits at the archive.
	{"id": "z3_split", "zone": "research", "when": ["all", ["players_ge", 2], ["room", "Observation Chamber"], ["any", ["room", "Audio Archive"], ["room", "Server Room"]]],
		"kind": "lure", "at": [47, 9], "params": {"noise": [47, 9], "cat": "drop", "loud": 0.8, "linger": 5.0,
			"fallback": {"kind": "impact", "params": {"n": 1}}}, "scope": "all", "cls": "lure"},

	# ================================================================ ZONE 4 - SIGNAL CONTROL
	# Distant figure at the corridor end (real Listener standing at the west end).
	{"id": "z4_far", "zone": "signal", "when": ["room", "Signal Corridor"], "after": 15.0,
		"kind": "lure", "at": [31, 18], "params": {"noise": [31, 18], "cat": "machine", "loud": 0.6, "linger": 7.0,
			"fallback": {"kind": "silhouette", "params": {"yaw": 90.0, "hold": 16.0, "fade_near": 12.0}}},
		"scope": "all", "strong": true, "cls": "lure"},
	{"id": "z4_lights", "zone": "signal", "when": ["all", ["objective", "txpower"], ["room", "Generator Monitoring Station"]], "after": 10.0,
		"kind": "lights_out", "at": [36, 18], "params": {"room": "Signal Corridor", "secs": 8.0, "flicker_back": false}, "scope": "all", "cls": "light"},
	{"id": "z4_steps", "zone": "signal", "when": ["all", ["flag", "transmitter_power"], ["room", "Generator Monitoring Station"]],
		"kind": "footsteps", "at": [33, 18], "params": {"to": [39, 18], "steps": 8}, "scope": "all", "cls": "audio"},
	{"id": "z4_radio", "zone": "signal", "when": ["room", "Transmission Control Room"],
		"kind": "radio", "at": [40, 21], "params": {"line": "r_control", "n": 1}, "scope": "all", "cls": "audio"},
	{"id": "z4_monitor", "zone": "signal", "when": ["found", "term_txlog"],
		"kind": "monitor", "at": [40, 23], "params": {"text": "03:17", "yaw": 180.0}, "scope": "all", "cls": "visual"},
	# Chase: two crashes in the corridor right above the control room - it commits and runs there.
	{"id": "z4_chase", "zone": "signal", "when": ["all", ["objective", "frequency"], ["room", "Transmission Control Room"]], "after": 60.0,
		"kind": "lure", "at": [46, 18], "params": {"noise": [46, 18], "cat": "drop", "loud": 0.9, "repeat": 1, "linger": 2.0,
			"fallback": {"kind": "footsteps", "params": {"to": [40, 18], "steps": 10, "run": true}}}, "scope": "all", "cls": "lure"},
	{"id": "z4_cable", "zone": "signal", "when": ["room", "Signal Processing Room"],
		"kind": "false_threat", "at": [49, 21], "params": {"what": "cable"}, "scope": "all", "cls": "threat"},
	{"id": "z4_creak", "zone": "signal", "when": ["room", "Signal Processing Room"], "after": 25.0,
		"kind": "door_creak", "at": [41, 19], "params": {"door": "door_o"}, "scope": "all", "cls": "door"},
	{"id": "z4_lamp", "zone": "signal", "when": ["room", "Main Relay Chamber"],
		"kind": "object_move", "at": [42, 26], "params": {"what": "lamp"}, "scope": "all", "cls": "object"},
	# Team danger: the relay panels need one player in each wing; the noise lands between them.
	{"id": "z4_relay", "zone": "signal", "when": ["all", ["players_ge", 2], ["objective", "relay"], ["room", "Generator Monitoring Station"], ["room", "Signal Processing Room"]],
		"kind": "lure", "at": [42, 21], "params": {"noise": [42, 21], "cat": "machine", "loud": 0.7, "linger": 6.0,
			"fallback": {"kind": "impact", "params": {"n": 2}}}, "scope": "all", "cls": "lure"},
	{"id": "z4_breath", "zone": "signal", "when": ["all", ["zone", "signal"], ["alone", 16.0]],
		"kind": "breath_on_neck", "at": [42, 18], "params": {}, "scope": "player", "cls": "whisper"},

	# ================================================================ ZONE 5 - BROADCAST CHAMBER
	{"id": "z5_lights", "zone": "chamber", "when": ["room", "Observation Gallery"], "after": 5.0,
		"kind": "light_follow", "at": [36, 29], "params": {"to": [48, 29], "step": 0.6, "secs": 10.0}, "scope": "all", "cls": "light"},
	{"id": "z5_glimpse", "zone": "chamber", "when": ["room", "Observation Gallery"], "after": 35.0,
		"kind": "glimpse", "at": [38, 34], "params": {"to": [46, 34], "wait": 12.0}, "scope": "all", "cls": "visual"},
	{"id": "z5_radio", "zone": "chamber", "when": ["room", "Final Transmission Chamber"],
		"kind": "radio", "at": [42, 32], "params": {"line": "r_chamber", "n": 2}, "scope": "all", "cls": "audio"},
	# The final encounter is the real one (arming the transmitter calls it); the room goes dark as it comes.
	{"id": "z5_final", "zone": "chamber", "when": ["flag", "transmitter_armed"],
		"kind": "lights_out", "at": [42, 33], "params": {"room": "Final Transmission Chamber", "secs": 5.0, "flicker_back": true, "impact": true},
		"scope": "all", "strong": true, "cls": "light"},
]


static func by_id(id: String) -> Dictionary:
	for s: Dictionary in SCARES:
		if String(s.id) == id:
			return s
	return {}
