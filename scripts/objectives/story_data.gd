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

const STEPS: Array[Dictionary] = [
	# ------------------------------------------------------------------ zones 1-2
	{"id": "enter", "text": "Get inside Northline-9",
		"when": ["zone", "entrance"],
		"then": [["line", "rowan_inside"], ["checkpoint", "reception"]]},
	{"id": "card", "text": "Find a maintenance access card",
		"when": ["item", "access_card"],
		"then": [["line", "card_found"]]},
	{"id": "gate", "text": "Open the security checkpoint gate",
		"when": ["open", "door_3"],
		"then": [["line", "lift_power"]]},
	{"id": "descend", "text": "Take the maintenance lift into the administration level",
		"when": ["zone", "admin"],
		"then": [["checkpoint", "admin"], ["line", "admin_arrival"], ["listener_route", "admin"]]},
	{"id": "fuses", "text": "Find two fuses and seat them in the electrical room panel",
		"when": ["flag", "fuses_installed"],
		"then": [["line", "fuses_done"]]},
	{"id": "generator", "text": "Restore auxiliary power at the generator",
		"when": ["flag", "power"],
		"then": [["line", "power_on"], ["listener_hear", "generator"], ["listener_route", "admin_powered"], ["checkpoint", "power"]]},
	{"id": "restricted", "text": "Enter the restricted maintenance corridor",
		"when": ["zone", "research"],
		"then": [["line", "restricted_enter"]]},

	# ------------------------------------------------------------------ zone 3
	{"id": "wing", "text": "Follow the corridor east into the research wing",
		"when": ["room", "Research Concourse"],
		"then": [["checkpoint", "research"], ["line", "wing_arrival"],
			["listener_lair", "lair_research"], ["listener_route", "research"]]},
	{"id": "labkey", "text": "Find the research laboratory key",
		"when": ["item", "research_key"],
		"then": [["line", "labkey_found"]]},
	{"id": "lab", "text": "Unlock the acoustic testing laboratory",
		"when": ["open", "door_h"],
		"then": [["line", "lab_open"]]},
	{"id": "hush", "text": "Find out what the laboratory was built for",
		"when": ["found", "doc_hush"],
		"then": [["line", "hush_read"]]},
	{"id": "archive", "text": "Release the audio archive lock from the observation chamber and get inside",
		"when": ["room", "Audio Archive"],
		"then": [["line", "archive_enter"], ["listener_route", "research_open"]]},
	{"id": "master", "text": "Recover the master recording - reel 0317",
		"when": ["item", "master_recording"],
		"then": [["line", "master_taken"], ["noise", "tape_mara", "distraction", 0.7], ["checkpoint", "recording"]]},
	{"id": "clue", "text": "Work out what carrier frequency reel 0317 was cut for (archive index, or Mara's last tape)",
		"when": ["any", ["found", "doc_index"], ["found", "tape_mara"]],
		"then": [["flag", "signal_access"], ["line", "clue_found"]]},
	{"id": "to_signal", "text": "Go down to the Signal Control Centre through the east bulkhead",
		"when": ["zone", "signal"],
		"then": [["checkpoint", "signal"], ["line", "signal_arrival"],
			["listener_lair", "lair_signal"], ["listener_route", "signal"]]},

	# ------------------------------------------------------------------ zone 4
	{"id": "txpower", "text": "Restore transmitter power at the generator monitoring station",
		"when": ["flag", "transmitter_power"],
		"then": [["line", "txpower_on"], ["listener_hear", "tx_power"]]},
	{"id": "logs", "text": "Read the original transmission logs in the transmission control room",
		"when": ["found", "term_txlog"],
		"then": [["line", "logs_read"]]},
	{"id": "frequency", "text": "Set the carrier frequency on the control panel and throw the lock lever",
		"when": ["flag", "frequency_set"],
		"hints": [[90.0, "hint_freq_1"], [180.0, "hint_freq_2"], [270.0, "hint_freq_3"]],
		"then": [["line", "frequency_done"], ["checkpoint", "frequency"]]},
	{"id": "relay", "text": "Power the main relay: throw relay panels A and B at the same time",
		"when": ["flag", "relay_synced"],
		"hints": [[120.0, "hint_relay_1"]],
		"then": [["line", "relay_done"], ["listener_hear", "sync_b"], ["listener_route", "signal_relay"]]},
	{"id": "txkey", "text": "Take the transmitter activation key from the main relay chamber",
		"when": ["item", "transmitter_key"],
		"then": [["line", "txkey_found"]]},
	{"id": "to_chamber", "text": "Unlock the final broadcast chamber",
		"when": ["zone", "chamber"],
		"then": [["checkpoint", "chamber"], ["line", "chamber_arrival"],
			["listener_lair", "lair_chamber"], ["listener_route", "chamber"],
			["listener_tune", {"hearing_mult": 1.3, "speed_hunt": 5.6, "speed_patrol": 1.9, "speed_investigate": 3.0, "alert_decay": 0.025}]]},

	# ------------------------------------------------------------------ zone 5
	{"id": "arm", "text": "Arm the transmitter: seat the activation key and load reel 0317",
		"when": ["flag", "transmitter_armed"],
		"then": [["line", "armed"], ["listener_hear", "transmitter"]]},
	{"id": "decide", "text": "Decide together: BROADCAST the recording, or SILENCE the array",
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
