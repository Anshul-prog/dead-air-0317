class_name FacilityMap
extends RefCounted
## Pure data describing Northline-9. Server and clients build identical worlds
## from this file, so nothing here may depend on randomness or rendering.
##
## GRID: every character is one 2 m x 2 m cell. Row index = +Z, column = +X.
##   '.'            solid rock / wall
##   UPPERCASE      room cell (see ROOMS)
##   digit / lower  door cell (see DOORS) - must sit in a 1-cell wall between two
##                  floor cells on opposite sides; orientation is inferred
##   '+'            open doorway (frame, no door leaf)
## All rows must have the same length.

const CELL := 2.0

const GRID: Array[String] = [
	"....................................",
	".XXXXXXX............................",
	".XXXXXXX............................",
	".XXXXXXX............................",
	".XXXXXXX......OOOOO.................",
	".XXXXXXX......OOOOO...TTTT..........",
	"....1.........OOOOO...TTTT..........",
	".RRRRRR.......OOOOO...TTTT..........",
	".RRRRRR.SS......5......6............",
	".RRRRRR2SS3EE4CCCCCCCCCCCCCbKKKKKK..",
	".RRRRRR.SS..........C.........K.....",
	"..a...........LLLLL.C.GGGGGG..K.....",
	".AAA..........LLLLL7C.GGGGGG..K.....",
	".AAA..........LLLLL.C.GGGGGG..K.....",
	"....................8...9.....K.....",
	"....................MMMMMMMMcKK.....",
	"....................................",
]

## height 0 = open sky. light = [Color, energy, range, spacing_in_cells, flicker(0..1)].
## "powered" lights only switch on once auxiliary power is restored.
const ROOMS: Dictionary = {
	"X": {"name": "Surface Yard", "zone": "exterior", "surface": "gravel", "height": 0.0,
		"light": [Color(0.45, 0.55, 0.75), 0.5, 14.0, 4, 0.0]},
	"R": {"name": "Reception", "zone": "entrance", "surface": "concrete", "height": 3.2,
		"light": [Color(0.95, 0.75, 0.45), 0.9, 8.0, 3, 0.5]},
	"A": {"name": "Reception Office", "zone": "entrance", "surface": "rubber", "height": 2.8,
		"light": [Color(0.5, 0.75, 0.7), 0.5, 6.0, 3, 0.0]},
	"S": {"name": "Security Checkpoint", "zone": "entrance", "surface": "concrete", "height": 3.0,
		"light": [Color(0.9, 0.2, 0.15), 0.6, 6.0, 3, 0.2]},
	"E": {"name": "Maintenance Lift", "zone": "entrance", "surface": "metal", "height": 2.6,
		"light": [Color(0.9, 0.7, 0.4), 0.5, 5.0, 2, 0.7]},
	"C": {"name": "Administration Corridor", "zone": "admin", "surface": "concrete", "height": 3.0,
		"light": [Color(0.4, 0.6, 0.6), 0.45, 7.0, 4, 0.3], "powered_light": [Color(0.9, 0.2, 0.12), 0.9, 8.0, 3, 0.0]},
	"O": {"name": "Administration Offices", "zone": "admin", "surface": "rubber", "height": 3.0,
		"light": [Color(0.5, 0.65, 0.75), 0.35, 7.0, 4, 0.0], "powered_light": [Color(0.9, 0.25, 0.15), 0.7, 8.0, 3, 0.0]},
	"T": {"name": "Storage", "zone": "admin", "surface": "concrete", "height": 3.0,
		"light": [Color(0.5, 0.6, 0.45), 0.3, 6.0, 4, 0.0]},
	"L": {"name": "Electrical Room", "zone": "admin", "surface": "concrete", "height": 3.0,
		"light": [Color(0.95, 0.7, 0.3), 0.5, 6.0, 4, 0.8], "powered_light": [Color(0.9, 0.85, 0.7), 1.0, 9.0, 3, 0.0]},
	"M": {"name": "Maintenance Corridor", "zone": "admin", "surface": "grate", "height": 2.6,
		"light": [Color(0.3, 0.55, 0.5), 0.3, 6.0, 4, 0.4], "powered_light": [Color(0.9, 0.2, 0.12), 0.8, 7.0, 3, 0.0]},
	"G": {"name": "Generator Room", "zone": "admin", "surface": "metal", "height": 4.0,
		"light": [Color(0.4, 0.5, 0.45), 0.3, 8.0, 4, 0.0], "powered_light": [Color(0.95, 0.8, 0.55), 1.2, 10.0, 3, 0.0]},
	"K": {"name": "Restricted Maintenance Corridor", "zone": "research", "surface": "metal", "height": 2.8,
		"powered_light": [Color(0.9, 0.2, 0.12), 0.8, 7.0, 3, 0.2]},
}

## Door options: name, locked (bool), key (item id that unlocks it for the whole team),
## power (needs auxiliary power), sealed (never opens - future expansion), open (starts open).
const DOORS: Dictionary = {
	"1": {"name": "Main Entrance"},
	"2": {"name": "Security Door"},
	"3": {"name": "Checkpoint Gate", "key": "access_card"},
	"4": {"name": "Lift Door"},
	"5": {"name": "Office Door"},
	"6": {"name": "Storage Door"},
	"7": {"name": "Electrical Room"},
	"8": {"name": "Maintenance Hatch"},
	"9": {"name": "Generator Room"},
	"a": {"name": "Office Door"},
	"b": {"name": "Restricted Corridor", "power": true},
	"c": {"name": "Maintenance Bypass", "power": true},
}

## Interactables and markers. cell = [col, row]; off = [x, z] metres from cell centre;
## rot = degrees around Y. Types are resolved in Facility._spawn_object().
const OBJECTS: Array[Dictionary] = [
	{"t": "pickup", "id": "card", "cell": [2, 13], "item": "access_card", "name": "Maintenance Access Card"},
	{"t": "readable", "id": "doc_decom", "cell": [3, 8], "kind": "doc", "name": "Decommissioning Notice"},
	{"t": "readable", "id": "term_security", "cell": [8, 8], "kind": "terminal", "name": "Security Terminal"},
	{"t": "pickup", "id": "dist_sec", "cell": [9, 10], "item": "distraction", "count": 2, "name": "Loose Bolts"},
	{"t": "pickup", "id": "fuse_a", "cell": [25, 5], "item": "fuse", "name": "Electrical Fuse"},
	{"t": "pickup", "id": "fuse_b", "cell": [14, 4], "item": "fuse", "name": "Electrical Fuse"},
	{"t": "pickup", "id": "dist_store", "cell": [22, 6], "item": "distraction", "count": 2, "name": "Scrap Metal"},
	{"t": "pickup", "id": "med_store", "cell": [22, 7], "item": "medkit", "name": "Med Kit"},
	{"t": "readable", "id": "tape_systemtest", "cell": [17, 6], "kind": "tape", "name": "Tape: System Test"},
	{"t": "readable", "id": "doc_missing", "cell": [15, 7], "kind": "doc", "name": "Missing Persons Report"},
	{"t": "fuse_panel", "id": "fuse_panel", "cell": [14, 12], "off": [-0.8, 0.0], "rot": 90.0},
	{"t": "generator", "id": "generator", "cell": [27, 12], "off": [0.6, 0.0], "rot": -90.0},
	{"t": "hide", "id": "hide_office", "cell": [18, 4], "off": [0.5, -0.5], "name": "Locker"},
	{"t": "hide", "id": "hide_storage", "cell": [25, 7], "off": [0.5, 0.5], "name": "Locker"},
	{"t": "hide", "id": "hide_elec", "cell": [18, 13], "off": [0.5, 0.5], "name": "Locker"},
	{"t": "hide", "id": "hide_security", "cell": [8, 10], "off": [-0.5, 0.5], "name": "Locker"},
]

## Team spawn cells (one per slot) for a fresh match.
const SPAWN_CELLS: Array = [[3, 2], [4, 2], [5, 2], [4, 3]]

## Checkpoint id -> [cell for slot 0, 1, 2, 3].
const CHECKPOINTS: Dictionary = {
	"start": [[3, 2], [4, 2], [5, 2], [4, 3]],
	"reception": [[3, 8], [4, 8], [3, 9], [4, 9]],
	"admin": [[14, 9], [15, 9], [16, 9], [17, 9]],
	"power": [[23, 12], [24, 12], [23, 13], [24, 13]],
}

## Listener patrol routes: route id -> cells. And named single cells.
const PATROLS: Dictionary = {
	"admin": [[15, 9], [25, 9], [23, 6], [20, 12], [16, 5], [26, 15], [21, 15], [16, 12]],
	"admin_powered": [[25, 12], [26, 15], [21, 15], [20, 11], [15, 9], [25, 9], [31, 9], [30, 14]],
}
const MARKERS: Dictionary = {
	"listener_spawn": [26, 15],
	"listener_lair": [23, 12],
}
