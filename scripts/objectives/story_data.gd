class_name StoryData
extends RefCounted
## Shared story progression data. The server's StoryDirector walks STEPS in order;
## clients only read the objective text.
##
## Each step: id, text (objective shown to the team), when (completion condition),
## then (actions run once on completion), optional hints: [[seconds_stuck, lore_line_id], ...]
## (sent once each while the step is the current objective; --hint-delay=N on the
## server replaces the delays with N, 2N, 3N ... for tests).
##
## Conditions:  ["zone", zone]            any living player stands in that zone
##              ["room", room_name]       any living player stands in that room
##              ["item", item_id]         team inventory holds the item
##              ["flag", flag_id]         GameState flag is set
##              ["found", collectible_id] somebody read / played it
##              ["open", door_id]         that door is open
##              ["any", cond, cond, ...]  at least one sub-condition holds
##              ["all", cond, cond, ...]  every sub-condition holds
##              ["stepdone", step_id]     that story step has been completed
##              ["state_ge", object_id, key, n]       replicated object state value >= n
##              ["sum_ge", n, src, src, ...]  sum of sources >= n; src = ["item", id] or ["state", object_id, key]
## Objective structure (display only): every step has "chapter" (zone / act title) and
## "objective" (main objective title shared by consecutive steps). The first step of a
## group carries "tasks": [[text, condition], ...]; the server evaluates them each poll
## and replicates the booleans as GameState.data.tasks.
## Actions:     ["checkpoint", id] ["line", lore_line_id] ["notify", text]
##              ["listener_route", patrol_id]   wake The Listener / change its patrol
##              ["listener_lair", marker_id]    where it restarts after a team wipe
##              ["listener_tune", {var: value}] set exported ListenerAI tunables
##              ["listener_hear", object_id]    make a loud machine noise at an object
##              ["noise", object_id, category, loudness]  any world noise at an object
##              ["listener_dormant"] ["flag", id] ["unflag", id]
##              ["world", object_id, key, value]  set one replicated state key of an object
##              ["wait", seconds]               only inside ENDINGS sequences
##              ["finish", ending]

const CH_REC := "NORTHLINE-9 - RECEPTION"
const CH_ADM := "NORTHLINE-9 - ADMINISTRATION"
const CH_RES := "NORTHLINE-9 - RESEARCH WING"
const CH_SIG := "NORTHLINE-9 - SIGNAL CONTROL"
const CH_BRO := "NORTHLINE-9 - BROADCAST CHAMBER"

## Optional discoveries per chapter ([text, ["found", id]]). Shown dimmer under OPTIONAL;
## they never change the team's main objective.
const OPTIONAL: Dictionary = {
	CH_REC: [["Read the decommissioning notice", ["found", "doc_decom"]], ["Check the security terminal", ["found", "term_security"]]],
	CH_ADM: [["Play the system test tape", ["found", "tape_systemtest"]], ["Read the missing persons report", ["found", "doc_missing"]]],
	CH_RES: [["Read the researcher's notes", ["found", "doc_notes"]], ["Play the night shift tape", ["found", "tape_voices"]], ["Play the evacuation order", ["found", "tape_evac"]]],
	CH_SIG: [["Read the relay safety memo", ["found", "doc_relay_memo"]]],
	CH_BRO: [["Check the gallery monitor", ["found", "term_gallery"]]],
}

const STEPS: Array[Dictionary] = [
	# ------------------------------------------------------------------ zones 1-2
	{"id": "enter", "chapter": CH_REC, "objective": "Reach the administration level",
		"tasks": [["Get inside Northline-9", ["stepdone", "enter"]], ["Find a maintenance access card", ["stepdone", "card"]], ["Open the security checkpoint gate", ["stepdone", "gate"]], ["Take the maintenance lift down", ["stepdone", "descend"]]],
		"text": "Get inside Northline-9",
		"when": ["zone", "entrance"],
		"then": [["line", "rowan_inside"], ["checkpoint", "reception"]]},
	{"id": "card", "chapter": CH_REC, "objective": "Reach the administration level", "text": "Find a maintenance access card",
		"when": ["item", "access_card"],
		"then": [["line", "card_found"]]},
	{"id": "gate", "chapter": CH_REC, "objective": "Reach the administration level", "text": "Open the security checkpoint gate",
		"when": ["open", "door_3"],
		"then": [["line", "lift_power"]]},
	{"id": "descend", "chapter": CH_REC, "objective": "Reach the administration level", "text": "Take the maintenance lift into the administration level",
		"when": ["zone", "admin"],
		"then": [["checkpoint", "admin"], ["line", "admin_arrival"], ["listener_route", "admin"]]},
	{"id": "fuses", "chapter": CH_ADM, "objective": "Restore auxiliary power",
		"tasks": [["Find the first fuse", ["sum_ge", 1, ["item", "fuse"], ["state", "fuse_panel", "fuses"]]], ["Find the second fuse", ["sum_ge", 2, ["item", "fuse"], ["state", "fuse_panel", "fuses"]]], ["Install both fuses in the panel", ["flag", "fuses_installed"]], ["Activate the generator", ["flag", "power"]]],
		"text": "Find two fuses and seat them in the electrical room panel",
		"when": ["flag", "fuses_installed"],
		"then": [["line", "fuses_done"]]},
	{"id": "generator", "chapter": CH_ADM, "objective": "Restore auxiliary power", "text": "Restore auxiliary power at the generator",
		"when": ["flag", "power"],
		"then": [["line", "power_on"], ["listener_hear", "generator"], ["listener_route", "admin_powered"], ["checkpoint", "power"]]},
	{"id": "restricted", "chapter": CH_ADM, "objective": "Find a way into the research wing",
		"tasks": [["Enter the restricted maintenance corridor", ["stepdone", "restricted"]], ["Follow the corridor east to the research wing", ["stepdone", "wing"]]],
		"text": "Enter the restricted maintenance corridor",
		"when": ["zone", "research"],
		"then": [["line", "restricted_enter"]]},

	# ------------------------------------------------------------------ zone 3
	{"id": "wing", "chapter": CH_RES, "objective": "Find a way into the research wing", "text": "Follow the corridor east into the research wing",
		"when": ["room", "Research Concourse"],
		"then": [["checkpoint", "research"], ["line", "wing_arrival"],
			["listener_lair", "lair_research"], ["listener_route", "research"],
			["listener_tune", {"hearing_mult": 1.1, "speed_investigate": 2.85, "speed_search": 2.0, "speed_hunt": 5.2, "alert_decay": 0.031, "escalation": 0.5}]]},
	{"id": "labkey", "chapter": CH_RES, "objective": "Recover the master recording",
		"tasks": [["Find the research laboratory key", ["stepdone", "labkey"]], ["Unlock the acoustic testing laboratory", ["stepdone", "lab"]], ["Find out what the laboratory was for", ["stepdone", "hush"]], ["Get into the audio archive", ["stepdone", "archive"]], ["Take reel 0317", ["stepdone", "master"]]],
		"text": "Find the research laboratory key",
		"when": ["item", "research_key"],
		"then": [["line", "labkey_found"]]},
	{"id": "lab", "chapter": CH_RES, "objective": "Recover the master recording", "text": "Unlock the acoustic testing laboratory",
		"when": ["open", "door_h"],
		"then": [["line", "lab_open"]]},
	{"id": "hush", "chapter": CH_RES, "objective": "Recover the master recording", "text": "Find out what the laboratory was built for",
		"when": ["found", "doc_hush"],
		"then": [["line", "hush_read"]]},
	{"id": "archive", "chapter": CH_RES, "objective": "Recover the master recording", "text": "Release the audio archive lock from the observation chamber and get inside",
		"when": ["room", "Audio Archive"],
		"then": [["line", "archive_enter"], ["listener_route", "research_open"]]},
	{"id": "master", "chapter": CH_RES, "objective": "Recover the master recording", "text": "Recover the master recording - reel 0317",
		"when": ["item", "master_recording"],
		"then": [["line", "master_taken"], ["noise", "tape_mara", "distraction", 0.7], ["checkpoint", "recording"]]},
	{"id": "clue", "chapter": CH_RES, "objective": "Find the way to Signal Control",
		"tasks": [["Work out what reel 0317 was cut for", ["stepdone", "clue"]], ["Go down to Signal Control", ["stepdone", "to_signal"]]],
		"text": "Work out what carrier frequency reel 0317 was cut for (archive index, or Mara's last tape)",
		"when": ["any", ["found", "doc_index"], ["found", "tape_mara"]],
		"then": [["flag", "signal_access"], ["line", "clue_found"]]},
	{"id": "to_signal", "chapter": CH_SIG, "objective": "Find the way to Signal Control", "text": "Go down to the Signal Control Centre through the east bulkhead",
		"when": ["zone", "signal"],
		"then": [["checkpoint", "signal"], ["line", "signal_arrival"],
			["listener_lair", "lair_signal"], ["listener_route", "signal"],
			["listener_tune", {"hearing_mult": 1.2, "speed_investigate": 3.0, "speed_search": 2.15, "speed_hunt": 5.4, "alert_decay": 0.028, "escalation": 0.55, "search_points": 4}]]},

	# ------------------------------------------------------------------ zone 4
	{"id": "txpower", "chapter": CH_SIG, "objective": "Restore transmitter power",
		"tasks": [["Restore power at the monitoring station", ["stepdone", "txpower"]], ["Read the transmission logs", ["stepdone", "logs"]], ["Set the carrier and throw the lock lever", ["stepdone", "frequency"]]],
		"text": "Restore transmitter power at the generator monitoring station",
		"when": ["flag", "transmitter_power"],
		"then": [["line", "txpower_on"], ["listener_hear", "tx_power"]]},
	{"id": "logs", "chapter": CH_SIG, "objective": "Restore transmitter power", "text": "Read the original transmission logs in the transmission control room",
		"when": ["found", "term_txlog"],
		"then": [["line", "logs_read"]]},
	{"id": "frequency", "chapter": CH_SIG, "objective": "Restore transmitter power", "text": "Set the carrier frequency on the control panel and throw the lock lever",
		"when": ["flag", "frequency_set"],
		"hints": [[90.0, "hint_freq_1"], [180.0, "hint_freq_2"], [270.0, "hint_freq_3"]],
		"then": [["line", "frequency_done"], ["checkpoint", "frequency"]]},
	{"id": "relay", "chapter": CH_SIG, "objective": "Power the main relay",
		"tasks": [["Throw both relay panels together", ["stepdone", "relay"]], ["Take the activation key", ["stepdone", "txkey"]], ["Unlock the broadcast chamber", ["stepdone", "to_chamber"]]],
		"text": "Power the main relay: throw relay panels A and B at the same time",
		"when": ["flag", "relay_synced"],
		"hints": [[120.0, "hint_relay_1"]],
		"then": [["line", "relay_done"], ["listener_hear", "sync_b"], ["listener_route", "signal_relay"]]},
	{"id": "txkey", "chapter": CH_SIG, "objective": "Power the main relay", "text": "Take the transmitter activation key from the main relay chamber",
		"when": ["item", "transmitter_key"],
		"then": [["line", "txkey_found"]]},
	{"id": "to_chamber", "chapter": CH_SIG, "objective": "Power the main relay", "text": "Unlock the final broadcast chamber",
		"when": ["zone", "chamber"],
		"then": [["checkpoint", "chamber"], ["line", "chamber_arrival"],
			["listener_lair", "lair_chamber"], ["listener_route", "chamber"],
			["listener_tune", {"hearing_mult": 1.3, "speed_hunt": 5.6, "speed_patrol": 1.9, "speed_investigate": 3.1, "alert_decay": 0.025, "escalation": 0.6, "search_points": 4}]]},

	# ------------------------------------------------------------------ zone 5
	{"id": "arm", "chapter": CH_BRO, "objective": "Arm the transmitter and decide",
		"tasks": [["Arm the transmitter", ["stepdone", "arm"]], ["Decide together how this ends", ["flag", "ending_chosen"]]],
		"text": "Arm the transmitter: seat the activation key and load reel 0317",
		"when": ["flag", "transmitter_armed"],
		"then": [["line", "armed"], ["listener_hear", "transmitter"]]},
	{"id": "decide", "chapter": CH_BRO, "objective": "Arm the transmitter and decide", "text": "Decide together: BROADCAST the recording, or SILENCE the array",
		"when": ["flag", "ending_chosen"],
		"then": []},
]

## Environmental storytelling: independent one-shot triggers (not part of the chain).
## Completion is stored as GameState flag "beat_<id>", so checkpoints remember them.
const BEATS: Array[Dictionary] = [
	{"id": "obs_glass", "when": ["room", "Observation Chamber"],
		"then": [["line", "beat_obs_glass"], ["noise", "hide_lab", "drop", 0.6]]},
	{"id": "server_hum", "when": ["room", "Server Room"],
		"then": [["line", "beat_server"]]},
	{"id": "relay_badges", "when": ["room", "Main Relay Chamber"],
		"then": [["line", "beat_badges"]]},
	{"id": "gallery_voice", "when": ["room", "Final Transmission Chamber"],
		"then": [["line", "beat_chamber"]]},
]

## Ending sequences, started by the decision consoles (StoryDirector.run_ending).
const ENDINGS: Dictionary = {
	"broadcast": [
		["listener_tune", {"touch_range": 0.0}],
		["world", "transmitter", "mode", "broadcast"],
		["line", "end_b_1"],
		["listener_hear", "transmitter"],
		["wait", 5.0],
		["line", "end_b_2"],
		["wait", 5.5],
		["line", "end_b_3"],
		["wait", 5.5],
		["line", "end_b_4"],
		["wait", 6.0],
		["line", "end_b_5"],
		["wait", 6.0],
		["finish", "broadcast"],
	],
	"silence": [
		["listener_tune", {"touch_range": 0.0}],
		["world", "transmitter", "mode", "destroyed"],
		["noise", "transmitter", "generator", 1.0],
		["line", "end_s_1"],
		["wait", 4.5],
		["listener_dormant"],
		["unflag", "power"],
		["world", "generator", "on", false],
		["line", "end_s_2"],
		["wait", 5.5],
		["line", "end_s_3"],
		["wait", 6.0],
		["line", "end_s_4"],
		["wait", 6.0],
		["finish", "silence"],
	],
}


static func text_for(id: StringName) -> String:
	for s: Dictionary in STEPS:
		if s.id == String(id):
			return s.text
	return ""


static func index_of(id: Variant) -> int:
	for i in STEPS.size():
		if STEPS[i].id == String(id):
			return i
	return -1


static func chapter_for(id: Variant) -> String:
	var i := index_of(id)
	return String(STEPS[i].get("chapter", "")) if i >= 0 else ""


static func objective_for(id: Variant) -> String:
	var i := index_of(id)
	return String(STEPS[i].get("objective", STEPS[i].text)) if i >= 0 else ""


## Task list ([[text, condition], ...]) of the objective group the step belongs to.
## It is stored on the first step of the group.
static func tasks_for(id: Variant) -> Array:
	var i := index_of(id)
	if i < 0:
		return []
	var obj := objective_for(id)
	while i >= 0 and objective_for(STEPS[i].id) == obj:
		if STEPS[i].has("tasks"):
			return STEPS[i].tasks
		i -= 1
	return []


static func optional_for(chapter: String) -> Array:
	return OPTIONAL.get(chapter, [])
