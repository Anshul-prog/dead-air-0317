class_name Lore
extends RefCounted
## All written and spoken story content. Original text for DEAD AIR: 03:17.
##   DOCS:  readable id -> {title, body}            (documents, terminals)
##   TAPES: readable id -> {title, lines: [[speaker, text, seconds], ...], voice}
##   LINES: line id -> {speaker, text, seconds, voice}   (radio / team subtitles)
##   ITEMS: item id -> {name, desc}

const ITEMS: Dictionary = {
	"access_card": {"name": "Maintenance Access Card", "desc": "Grade-2 clearance. The photo has been scratched off."},
	"fuse": {"name": "Electrical Fuse", "desc": "40 A ceramic cartridge fuse for the auxiliary distribution panel."},
	"research_key": {"name": "Research Laboratory Key", "desc": "Brass key on a tag marked HUSH - LAB 2."},
	"master_recording": {"name": "Master Audio Recording", "desc": "Reel 0317. The label is in Mara Hale's handwriting."},
	"transmitter_key": {"name": "Transmitter Activation Key", "desc": "Two-stage arming key for the emergency broadcast array."},
}

const DOCS: Dictionary = {
	"doc_decom": {
		"title": "NORTHLINE-9 - DECOMMISSIONING NOTICE",
		"body": "14 NOVEMBER 2013\n\nBy order of the Coastal Signals Directorate, listening station NORTHLINE-9 is closed with immediate effect following an equipment fault in the lower acoustic array.\n\nAll personnel have been evacuated. Mains supply is isolated at the surface. The emergency broadcast system has been disabled and its activation key removed from site.\n\nNo further entry is authorised.\n\n[Handwritten underneath, different ink]\nAll personnel? Count the lockers.",
	},
	"term_security": {
		"title": "SECURITY TERMINAL - GATE LOG",
		"body": "> LAST 5 ENTRIES\n\n13-11-2013 23:52  HALE, M.      IN   LEVEL -2\n13-11-2013 23:58  OKONKWO, D.   IN   LEVEL -2\n14-11-2013 03:17  ----          --   AUDIO ALARM: ALL LEVELS\n14-11-2013 03:19  EVAC ORDER    OUT  41 BADGES\n14-11-2013 03:41  GATE SEALED   --   45 BADGES ISSUED\n\n> NOTE: 4 BADGES NOT RETURNED\n> NOTE: MICROPHONE FEED 'RECEPTION' STILL ACTIVE\n> _",
	},
	"doc_missing": {
		"title": "PERSONNEL - UNACCOUNTED",
		"body": "Submitted to the Directorate, never acknowledged.\n\n  HALE, Mara - Signal Analyst\n  OKONKWO, Daniel - Acoustics Lead\n  VOSS, Irene - Night Technician\n  PRYCE, Tomas - Security\n\nAll four badged down to Level -2 before the alarm. None badged out.\n\nThe official report says everyone left. I was on the surface with the headcount sheet. I counted forty-one.\n\nIf you are reading this inside the station: move slowly. Close nothing you do not have to. It does not look for you. It listens.",
	},
}

const TAPES: Dictionary = {
	"tape_systemtest": {
		"title": "TAPE 01 - INITIAL SYSTEM TEST",
		"voice": "voice_radio_1",
		"lines": [
			["D. OKONKWO", "Array test one. Sweep is clean from forty hertz up. Mara, are you getting return?", 4.5],
			["M. HALE", "Getting return. Getting... more return than we sent, actually.", 4.0],
			["D. OKONKWO", "Echo off the cliff face.", 2.2],
			["M. HALE", "Echoes don't arrive before the pulse, Daniel.", 3.5],
		],
	},
}

const LINES: Dictionary = {
	"rowan_inside": {"speaker": "ROWAN", "text": "Thirteen years and the emergency lights still remember how to flicker.", "seconds": 4.5, "voice": ""},
	"card_found": {"speaker": "ROWAN", "text": "Maintenance card. Grade two - that opens the checkpoint.", "seconds": 3.5, "voice": ""},
	"lift_power": {"speaker": "ROWAN", "text": "The lift is on battery. It will get us down. I would not count on it twice.", "seconds": 4.5, "voice": ""},
	"admin_arrival": {"speaker": "RADIO", "text": "...if you can hear this... don't answer...", "seconds": 5.0, "voice": "voice_radio_5"},
	"fuses_done": {"speaker": "ROWAN", "text": "Both fuses are seated. The generator is going to be loud. Be ready to move.", "seconds": 4.5, "voice": ""},
	"power_on": {"speaker": "ROWAN", "text": "Auxiliary power is up. Everything in this place just heard that.", "seconds": 4.0, "voice": ""},
	"restricted_enter": {"speaker": "ROWAN", "text": "Restricted corridor. Mara's lab is somewhere past this.", "seconds": 4.0, "voice": ""},
}

const QUICK_MESSAGES: Array[String] = [
	"Quiet.", "It's close.", "Over here.", "I need help!", "Wait.", "Go, go.", "I'll distract it.", "Hide!",
]


static func item_name(id: String) -> String:
	return String(ITEMS.get(id, {}).get("name", id.capitalize()))
