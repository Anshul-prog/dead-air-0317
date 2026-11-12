class_name StoryData
extends RefCounted
## Shared story progression data. The server's StoryDirector walks STEPS in order;
## clients only read the objective text.
##
## Each step: id, text (objective shown to the team), when (completion condition),
## then (actions run once on completion).
##
## Conditions:  ["zone", zone]            any living player stands in that zone
##              ["item", item_id]         team inventory holds the item
##              ["flag", flag_id]         GameState flag is set
##              ["found", collectible_id] somebody read / played it
##              ["open", door_id]         that door is open
## Actions:     ["checkpoint", id] ["line", lore_line_id] ["notify", text]
##              ["listener_route", patrol_id]   wake The Listener / change its patrol
##              ["listener_hear", object_id]    make a world noise at an object
##              ["listener_dormant"] ["flag", id] ["finish", ending]

const STEPS: Array[Dictionary] = [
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
	{"id": "slice_end", "text": "Find a way deeper into the research wing",
		"when": ["flag", "never"], "then": []},
]


static func text_for(id: StringName) -> String:
	for s: Dictionary in STEPS:
		if s.id == String(id):
			return s.text
	return ""
