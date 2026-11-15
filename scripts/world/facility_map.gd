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
##
## Zones 1-2 (columns 0-33, rows 0-15) are frozen: tests depend on them. Zones 3-5
## were appended to the right and below and hang off the two dead ends of 'K'.

const CELL := 2.0

const GRID: Array[String] = [
	"..........................................................",
	".XXXXXXX..................................................",
	".XXXXXXX.............................JJJJJJJJJJJJJJJJJJJ..",
	".XXXXXXX..............................g................H..",
	".XXXXXXX......OOOOO.................FFFFF..BBBBBBB.WWW.H..",
	".XXXXXXX......OOOOO...TTTT..........FFFFF..BBBBBBB.WWWiH..",
	"....1.........OOOOO...TTTT..........FFFFF..BBBBBBB.WWW.H..",
	".RRRRRR.......OOOOO...TTTT..........FFFFF..BBBBBBB.....H..",
	".RRRRRR.SS......5......6..............f.......h........H..",
	".RRRRRR2SS3EE4CCCCCCCCCCCCCbKKKKKKdHHHHHHHHHHHHHHHHHHHHH..",
	".RRRRRR.SS..........C.........K........j...............H..",
	"..a...........LLLLL.C.GGGGGG..K.....VVVVVVV.DDDDDDDDDD.H..",
	".AAA..........LLLLL7C.GGGGGG..K.....VVVVVVVkDDDDDDDDDD.H..",
	".AAA..........LLLLL.C.GGGGGG..K.....VVVVVVV.DDDDDDDDDDlH..",
	"....................8...9.....K.....VVVVVVV.DDDDDDDDDD.H..",
	"....................MMMMMMMMcKK........................m..",
	"..............................s........................N..",
	"..............................N........................N..",
	"..............................NNNNNNNNNNNNNNNNNNNNNNNNNN..",
	"..................................n......o.......p........",
	"................................UUUUUU.QQQQQQ.PPPPPP......",
	"................................UUUUUUtQQQQQQuPPPPPP......",
	"................................UUUUUU.QQQQQQ.PPPPPP......",
	".......................................QQQQQQ.............",
	"..........................................q...............",
	".......................................YYYYYYY............",
	".......................................YYYYYYY............",
	".......................................YYYYYYY............",
	"..........................................r...............",
	"....................................IIIIIIIIIIIII.........",
	"....................................IIIIIIIIIIIII.........",
	"....................................ZZZZZZZZZZZZZ.........",
	"....................................ZZZZZZZZZZZZZ.........",
	"....................................ZZZZZZZZZZZZZ.........",
	"....................................ZZZZZZZZZZZZZ.........",
	"....................................ZZZZZZZZZZZZZ.........",
	"....................................ZZZZZZZZZZZZZ.........",
	"..........................................................",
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
	# --- Zone 3: Research and Audio Archives ---
	"H": {"name": "Research Concourse", "zone": "research", "surface": "metal", "height": 3.2,
		"light": [Color(0.35, 0.5, 0.6), 0.3, 7.0, 5, 0.4], "powered_light": [Color(0.85, 0.3, 0.2), 0.7, 8.0, 4, 0.2]},
	"J": {"name": "Baffle Passage", "zone": "research", "surface": "rubber", "height": 2.6,
		"light": [Color(0.3, 0.4, 0.55), 0.25, 6.0, 5, 0.0], "powered_light": [Color(0.5, 0.6, 0.8), 0.4, 7.0, 5, 0.0]},
	"F": {"name": "Research Offices", "zone": "research", "surface": "rubber", "height": 3.0,
		"light": [Color(0.55, 0.65, 0.7), 0.35, 7.0, 4, 0.0], "powered_light": [Color(0.9, 0.8, 0.6), 0.6, 8.0, 3, 0.3]},
	"B": {"name": "Acoustic Testing Laboratory", "zone": "research", "surface": "rubber", "height": 4.0,
		"light": [Color(0.4, 0.55, 0.75), 0.3, 8.0, 4, 0.0], "powered_light": [Color(0.75, 0.85, 1.0), 0.9, 10.0, 3, 0.0]},
	"W": {"name": "Observation Chamber", "zone": "research", "surface": "metal", "height": 2.8,
		"light": [Color(0.3, 0.7, 0.55), 0.35, 6.0, 3, 0.0], "powered_light": [Color(0.4, 0.9, 0.7), 0.6, 7.0, 3, 0.1]},
	"V": {"name": "Audio Archive", "zone": "research", "surface": "concrete", "height": 3.4,
		"light": [Color(0.7, 0.6, 0.4), 0.3, 7.0, 4, 0.0], "powered_light": [Color(0.95, 0.8, 0.5), 0.7, 8.0, 3, 0.4]},
	"D": {"name": "Server Room", "zone": "research", "surface": "grate", "height": 3.0,
		"light": [Color(0.2, 0.5, 0.9), 0.4, 6.0, 4, 0.0], "powered_light": [Color(0.3, 0.6, 1.0), 0.8, 7.0, 3, 0.15]},
	# --- Zone 4: Signal Control Centre ---
	"N": {"name": "Signal Corridor", "zone": "signal", "surface": "concrete", "height": 3.0,
		"light": [Color(0.4, 0.5, 0.45), 0.3, 7.0, 5, 0.3], "powered_light": [Color(0.9, 0.6, 0.2), 0.7, 8.0, 4, 0.0]},
	"U": {"name": "Generator Monitoring Station", "zone": "signal", "surface": "concrete", "height": 3.0,
		"light": [Color(0.5, 0.6, 0.4), 0.35, 7.0, 4, 0.0], "powered_light": [Color(0.95, 0.85, 0.5), 0.8, 8.0, 3, 0.0]},
	"Q": {"name": "Transmission Control Room", "zone": "signal", "surface": "metal", "height": 3.4,
		"light": [Color(0.3, 0.7, 0.6), 0.35, 7.0, 4, 0.0], "powered_light": [Color(0.5, 0.95, 0.8), 0.8, 9.0, 3, 0.0]},
	"P": {"name": "Signal Processing Room", "zone": "signal", "surface": "rubber", "height": 3.0,
		"light": [Color(0.35, 0.45, 0.7), 0.35, 7.0, 4, 0.0], "powered_light": [Color(0.6, 0.7, 1.0), 0.7, 8.0, 3, 0.2]},
	"Y": {"name": "Main Relay Chamber", "zone": "signal", "surface": "grate", "height": 5.0,
		"light": [Color(0.8, 0.5, 0.2), 0.3, 8.0, 4, 0.5], "powered_light": [Color(1.0, 0.7, 0.3), 1.0, 10.0, 3, 0.0]},
	# --- Zone 5: Final Transmission Chamber ---
	"I": {"name": "Observation Gallery", "zone": "chamber", "surface": "grate", "height": 9.0,
		"light": [Color(0.3, 0.45, 0.6), 0.5, 14.0, 5, 0.0], "powered_light": [Color(0.9, 0.25, 0.15), 0.8, 14.0, 6, 0.2]},
	"Z": {"name": "Final Transmission Chamber", "zone": "chamber", "surface": "rubber", "height": 9.0,
		"light": [Color(0.3, 0.4, 0.6), 0.6, 18.0, 4, 0.0], "powered_light": [Color(0.7, 0.8, 1.0), 1.1, 20.0, 5, 0.0]},
}

## Door options: name, locked (bool), key (item id that unlocks it for the whole team),
## power (needs auxiliary power), flag (GameState flag that releases it), why (text shown
## while a flag door is still locked), sealed (never opens), open (starts open).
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
	# Zone 3
	"d": {"name": "Research Wing Door"},
	"f": {"name": "Research Offices"},
	"g": {"name": "Baffle Passage Door"},
	"h": {"name": "Acoustic Laboratory", "key": "research_key"},
	"i": {"name": "Observation Chamber"},
	"j": {"name": "Audio Archive", "flag": "archive_release", "why": "Magnetic lock. Released from the observation chamber."},
	"k": {"name": "Server Room"},
	"l": {"name": "Server Room Service Door", "flag": "archive_release", "why": "Magnetic lock. Released from the observation chamber."},
	"m": {"name": "Signal Centre Bulkhead", "flag": "signal_access", "why": "Interlocked. It wants the master reel logged out of the archive and a carrier frequency to go with it."},
	# Zone 4
	"s": {"name": "Service Stair (shortcut)", "flag": "signal_access", "why": "Bolted from the Signal Centre side."},
	"n": {"name": "Generator Monitoring"},
	"o": {"name": "Transmission Control"},
	"p": {"name": "Signal Processing"},
	"t": {"name": "Monitoring Link Door"},
	"u": {"name": "Processing Link Door"},
	"q": {"name": "Main Relay Chamber", "flag": "relay_synced", "why": "No relay power. Two panels must be thrown together."},
	# Zone 5
	"r": {"name": "Broadcast Chamber Blast Door", "key": "transmitter_key"},
}

## Interactables and markers. cell = [col, row]; off = [x, z] metres from cell centre;
## rot = degrees around Y. Types are resolved in Facility._spawn_object().
const OBJECTS: Array[Dictionary] = [
	{"t": "pickup", "id": "card", "cell": [2, 13], "item": "access_card", "name": "Maintenance Access Card"},
	# Explicit offset: this cell is the "reception" checkpoint (slot 0) and has no wall to
	# put the (solid) stand against, so keep the stand clear of the respawn point.
	{"t": "readable", "id": "doc_decom", "cell": [3, 8], "off": [0.0, -0.62], "kind": "doc", "name": "Decommissioning Notice"},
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

	# --- Zone 3: Research and Audio Archives -------------------------------------------
	{"t": "pickup", "id": "research_key", "cell": [40, 4], "item": "research_key", "name": "Research Laboratory Key"},
	{"t": "readable", "id": "doc_notes", "cell": [36, 4], "kind": "doc", "name": "Researcher's Personal Notes"},
	{"t": "readable", "id": "tape_voices", "cell": [36, 7], "kind": "tape", "name": "Tape: Night Shift Report"},
	{"t": "hide", "id": "hide_offices", "cell": [40, 7], "off": [0.5, 0.5], "name": "Supply Cabinet"},
	{"t": "pickup", "id": "dist_offices", "cell": [40, 6], "item": "distraction", "count": 2, "name": "Glass Paperweights"},
	{"t": "readable", "id": "doc_hush", "cell": [44, 4], "kind": "doc", "name": "Project HUSH - Initial Research Report"},
	{"t": "readable", "id": "tape_evac", "cell": [49, 7], "kind": "tape", "name": "Tape: Evacuation Order"},
	{"t": "pickup", "id": "med_lab", "cell": [49, 4], "item": "medkit", "name": "Med Kit"},
	{"t": "hide", "id": "hide_lab", "cell": [43, 7], "off": [-0.5, 0.5], "name": "Isolation Booth"},
	{"t": "switch", "id": "archive_release", "cell": [51, 5], "off": [-0.8, 0.0], "rot": 90.0,
		"name": "Archive Lock Release", "flag": "archive_release", "hold": 2.0, "hold_tech": 0.8,
		"done_text": "Somewhere below, two magnetic locks let go."},
	{"t": "readable", "id": "doc_incident", "cell": [53, 4], "kind": "doc", "name": "Incident Report 03:17"},
	{"t": "readable", "id": "term_observation", "cell": [53, 6], "kind": "terminal", "name": "Observation Terminal"},
	{"t": "hide", "id": "hide_concourse", "cell": [50, 9], "off": [0.0, -0.55], "name": "Locker"},
	{"t": "pickup", "id": "dist_concourse", "cell": [55, 12], "off": [0.5, 0.0], "item": "distraction", "count": 2, "name": "Loose Rivets"},
	{"t": "readable", "id": "doc_index", "cell": [37, 11], "kind": "doc", "name": "Archive Index - Reel 0317"},
	{"t": "pickup", "id": "master_recording", "cell": [36, 14], "item": "master_recording", "name": "Master Audio Recording"},
	{"t": "hide", "id": "hide_archive", "cell": [42, 14], "off": [0.5, 0.5], "name": "Reel Cabinet"},
	{"t": "readable", "id": "tape_mara", "cell": [50, 11], "kind": "tape", "name": "Tape: M. Hale - Final Entry"},
	{"t": "pickup", "id": "dist_server", "cell": [45, 14], "item": "distraction", "count": 2, "name": "Dead Drive Platters"},
	{"t": "hide", "id": "hide_server", "cell": [53, 11], "off": [0.5, -0.5], "name": "Rack Enclosure"},

	# --- Zone 4: Signal Control Centre -------------------------------------------------
	{"t": "switch", "id": "tx_power", "cell": [35, 22], "off": [0.0, 0.8], "rot": 180.0,
		"name": "Transmitter Feed Breaker", "flag": "transmitter_power", "hold": 3.0, "hold_tech": 1.2,
		"noise": "machine", "done_text": "The transmitter feed is live."},
	{"t": "sync_panel", "id": "sync_a", "cell": [32, 21], "off": [-0.8, 0.0], "rot": 90.0,
		"name": "Relay Panel A", "partner": "sync_b", "flag": "relay_synced"},
	{"t": "sync_panel", "id": "sync_b", "cell": [51, 21], "off": [0.8, 0.0], "rot": -90.0,
		"name": "Relay Panel B", "partner": "sync_a", "flag": "relay_synced"},
	{"t": "hide", "id": "hide_monitoring", "cell": [37, 22], "off": [0.5, 0.5], "name": "Locker"},
	{"t": "pickup", "id": "med_monitoring", "cell": [32, 20], "off": [0.0, -0.4], "item": "medkit", "name": "Med Kit"},
	{"t": "readable", "id": "term_txlog", "cell": [39, 23], "kind": "terminal", "name": "Transmission Log Terminal"},
	{"t": "frequency_dial", "id": "freq_dial_0", "cell": [43, 23], "off": [-0.4, 0.7], "rot": 180.0,
		"name": "Frequency Dial 1", "index": 0, "console": "freq_console"},
	{"t": "frequency_dial", "id": "freq_dial_1", "cell": [43, 23], "off": [0.4, 0.7], "rot": 180.0,
		"name": "Frequency Dial 2", "index": 1, "console": "freq_console"},
	{"t": "frequency_dial", "id": "freq_dial_2", "cell": [44, 23], "off": [-0.8, 0.7], "rot": 180.0,
		"name": "Frequency Dial 3", "index": 2, "console": "freq_console"},
	{"t": "frequency_console", "id": "freq_console", "cell": [44, 23], "off": [0.2, 0.7], "rot": 180.0,
		"name": "Carrier Lock Lever", "dials": ["freq_dial_0", "freq_dial_1", "freq_dial_2"],
		"code": "317", "flag": "frequency_set", "needs": "transmitter_power"},
	{"t": "pickup", "id": "dist_control", "cell": [39, 20], "item": "distraction", "count": 2, "name": "Valve Caps"},
	{"t": "readable", "id": "doc_relay_memo", "cell": [46, 20], "kind": "doc", "name": "Relay Safety Memo"},
	{"t": "hide", "id": "hide_processing", "cell": [46, 22], "off": [-0.5, 0.5], "name": "Locker"},
	{"t": "pickup", "id": "decoy_processing", "cell": [51, 20], "off": [0.0, -0.4], "item": "decoy", "name": "Tone Generator"},
	{"t": "pickup", "id": "transmitter_key", "cell": [45, 26], "item": "transmitter_key", "name": "Transmitter Activation Key"},
	{"t": "hide", "id": "hide_relay", "cell": [39, 27], "off": [-0.5, 0.5], "name": "Relay Cage"},

	# --- Zone 5: Final Transmission Chamber --------------------------------------------
	{"t": "readable", "id": "term_gallery", "cell": [36, 29], "kind": "terminal", "name": "Gallery Monitor"},
	{"t": "hide", "id": "hide_gallery", "cell": [48, 29], "off": [0.5, -0.5], "name": "Equipment Locker"},
	{"t": "pickup", "id": "dist_gallery", "cell": [47, 30], "item": "distraction", "count": 3, "name": "Ceramic Insulators"},
	{"t": "transmitter", "id": "transmitter", "cell": [42, 33], "name": "Transmitter"},
	{"t": "decision_console", "id": "console_broadcast", "cell": [37, 33], "off": [-0.5, 0.0], "rot": 90.0,
		"name": "Emergency Console - BROADCAST", "choice": "broadcast"},
	{"t": "decision_console", "id": "console_silence", "cell": [47, 33], "off": [0.5, 0.0], "rot": -90.0,
		"name": "Emergency Console - SILENCE", "choice": "silence"},
	{"t": "hide", "id": "hide_chamber_w", "cell": [36, 36], "off": [-0.5, 0.5], "name": "Baffle Alcove"},
	{"t": "hide", "id": "hide_chamber_e", "cell": [48, 36], "off": [0.5, 0.5], "name": "Baffle Alcove"},
]

## Team spawn cells (one per slot) for a fresh match.
const SPAWN_CELLS: Array = [[3, 2], [4, 2], [5, 2], [4, 3]]

## Checkpoint id -> [cell for slot 0, 1, 2, 3]. Spawn cells are kept off the patrol
## routes below (The Listener attacks by touch, so nobody may respawn in its path).
const CHECKPOINTS: Dictionary = {
	"start": [[3, 2], [4, 2], [5, 2], [4, 3]],
	"reception": [[3, 8], [4, 8], [3, 9], [4, 9]],
	"admin": [[14, 9], [15, 9], [16, 9], [17, 9]],
	"power": [[23, 12], [24, 12], [23, 13], [24, 13]],
	"research": [[33, 9], [32, 9], [31, 9], [30, 10]],
	"recording": [[36, 12], [37, 12], [36, 13], [37, 13]],
	"signal": [[55, 17], [54, 18], [53, 18], [52, 18]],
	"frequency": [[39, 22], [40, 22], [40, 23], [41, 23]],
	"chamber": [[41, 29], [42, 29], [43, 29], [40, 29]],
}

## Listener patrol routes: route id -> cells. And named single cells.
const PATROLS: Dictionary = {
	"admin": [[21, 15], [20, 12], [25, 9], [23, 6], [16, 5], [15, 9], [16, 12], [26, 15]],
	"admin_powered": [[25, 12], [26, 15], [21, 15], [20, 11], [15, 9], [25, 9], [31, 9], [30, 14]],
	# Zone 3 before the archive is released: loud concourse, east spine, quiet baffle, offices.
	"research": [[44, 9], [55, 9], [55, 13], [55, 4], [47, 2], [38, 5], [41, 9], [52, 5]],
	# Zone 3 once the archive is open: adds the archive / server room loop and the lab.
	"research_open": [[41, 12], [48, 12], [55, 13], [55, 5], [46, 2], [38, 5], [41, 9], [46, 6], [53, 9]],
	"signal": [[42, 18], [34, 21], [43, 20], [49, 21], [50, 18], [46, 18], [31, 18]],
	"signal_relay": [[43, 21], [42, 26], [49, 21], [50, 18], [34, 18], [35, 21]],
	# Zone 5: a tight loop around the transmitter.
	"chamber": [[38, 32], [46, 32], [46, 35], [42, 35], [38, 35]],
}
const MARKERS: Dictionary = {
	"listener_spawn": [26, 15],
	"listener_lair": [23, 12],
	"lair_research": [55, 4],
	"lair_signal": [32, 21],
	"lair_chamber": [42, 36],
}
