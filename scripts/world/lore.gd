class_name Lore
extends RefCounted
## All written and spoken story content. Original text for DEAD AIR: 03:17.
##   DOCS:  readable id -> {title, body}            (documents, terminals)
##   TAPES: readable id -> {title, lines: [[speaker, text, seconds], ...], voice}
##   LINES: line id -> {speaker, text, seconds, voice}   (radio / team subtitles)
##   ITEMS: item id -> {name, desc}
##
## Premise: a small team of researchers and emergency responders, led by former
## station technician Rowan Hale, enters the sealed listening station Northline-9.
## Rowan's sister Mara, a signal analyst, vanished there on 14 November 2013.
## Lines attributed to ROWAN are team radio.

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

	# --- Zone 3 -------------------------------------------------------------------------
	"doc_notes": {
		"title": "D. OKONKWO - PERSONAL NOTES (NOT FOR FILE)",
		"body": "9 Nov.\nMara has stopped calling it interference. She calls it 'the other end'. I told her that is not a technical term. She said neither is 'echo' when it arrives early.\n\n11 Nov.\nIrene will not work nights in Lab 2 any more. She says the foam walls breathe. They do not. I measured.\n\n12 Nov.\nI measured again.\n\n13 Nov.\nWe are going down tonight to cut a clean master before the Directorate takes the array away from us. Mara wants the full sweep, every band, starting on the hour the return is strongest. She already knows the hour. She has always known the hour.\n\nLab key is in my desk if anyone needs it. If we are not back by morning, do not come down talking.",
	},
	"doc_hush": {
		"title": "PROJECT HUSH - INITIAL RESEARCH REPORT",
		"body": "COASTAL SIGNALS DIRECTORATE - RESTRICTED\nNorthline-9 Lower Acoustic Array\n\nPURPOSE\nHUSH is a passive deep-listening programme. The lower array does not transmit. It was built to hear: a chamber tuned so finely that it resolves sound below the noise floor of the sea itself.\n\nFINDING\nSince commissioning, the array has recorded a structured return on a single carrier. The return is not an echo of any signal we produce. It predates our test pulses by 0.4 seconds. It is strongest once every night, for under a minute.\n\nINTERPRETATION (HALE)\nSomething on that carrier is doing what we are doing. It is listening. When we are quiet it is quiet. When we make sound, it turns toward the sound.\n\nRECOMMENDATION (OKONKWO)\nRecord one clean master of the return. Do not answer it. Under no circumstances connect the listening array to the emergency broadcast transmitter.\n\n[Stamped] DIRECTORATE RESPONSE: CONNECT THE ARRAY. WE WOULD LIKE TO KNOW WHAT IT SAYS BACK.",
	},
	"doc_incident": {
		"title": "INCIDENT REPORT 03:17",
		"body": "Filed from the observation chamber, 14 November 2013. Unsigned.\n\n02:50  Master recording started. Hale and Okonkwo in Lab 2, Voss on the relay, Pryce at the door.\n03:10  Directorate order received by wire: patch array to transmitter, send one acknowledgement tone.\n03:16  Tone sent. Eleven seconds.\n03:17  Return arrives at full strength. Not on the speakers. In the room.\n03:17  Lab 2 glass is intact. I can see four people in there and I can hear five.\n03:17  Hale is shouting at the others to stop talking. She is right. It goes where the voices are.\n03:17  The clocks in here have stopped agreeing with each other. All of them say 03:17.\n03:19  Evacuation alarm. I am leaving. I am going to walk, and I am not going to say anything, and I suggest whoever reads this does the same.\n\nThe archive lock releases from the panel on the west wall. Mara put the reel away herself. I watched her do it on the monitor, after.",
	},
	"term_observation": {
		"title": "OBSERVATION TERMINAL - LAB 2 MICROPHONES",
		"body": "> CHANNEL STATUS\n\nMIC 1  LAB 2 NORTH      LIVE   -61 dB\nMIC 2  LAB 2 SOUTH      LIVE   -60 dB\nMIC 3  ISOLATION BOOTH  LIVE   -22 dB\nMIC 4  CONCOURSE        LIVE   -48 dB\n\n> NOTE: MIC 3 LEVEL INCONSISTENT WITH EMPTY ROOM\n> NOTE: LAST OPERATOR LOGOUT 14-11-2013 03:19\n> NOTE: RECORDING CONTINUOUS - 4,749 DAYS\n> _",
	},
	"doc_index": {
		"title": "AUDIO ARCHIVE - INDEX CARD, REEL 0317",
		"body": "REEL        0317  (MASTER - DO NOT DUPLICATE)\nCUT         14 NOV 2013, 02:50 - 03:17\nOPERATOR    M. HALE\nCONTENT     Full-band capture of the HUSH return\n\nPLAYBACK    Reel is cut for one carrier only. The transmitter must be\n            locked to the same carrier or the reel plays as static.\n\nCARRIER     Set by the hour of strongest return. Mara's rule, in her\n            hand on the back of this card:\n\n            'It answers at seventeen minutes past three. Every night.\n             Three dials on the control panel. Hour, then the minutes.\n             3 - 1 - 7. Do not round it. It notices.'\n\nSHELF       Bay 1, bottom drawer, west wall.",
	},

	# --- Zone 4 -------------------------------------------------------------------------
	"term_txlog": {
		"title": "TRANSMISSION CONTROL - ORIGINAL LOG",
		"body": "> EMERGENCY BROADCAST ARRAY - LAST SESSION\n\n14-11-2013 03:10:02  DIRECTORATE WIRE: PATCH LISTENING ARRAY TO TX\n14-11-2013 03:15:40  CARRIER LOCK 3-1-7            OPERATOR VOSS, I.\n14-11-2013 03:16:00  TX START  ACK TONE 11 s\n14-11-2013 03:16:11  TX END\n14-11-2013 03:17:00  RX ON TX ANTENNA  ** NOT POSSIBLE - ARRAY IS ONE-WAY **\n14-11-2013 03:17:04  RX LEVEL EXCEEDS SCALE\n14-11-2013 03:17:31  MANUAL NOTE (HALE): it is not a message. it is a door and we knocked.\n14-11-2013 03:17:52  MANUAL NOTE (HALE): two ways to finish this. send the whole master back down the carrier and let them hear what it is - or break the array so nothing here can ever answer again.\n14-11-2013 03:18:20  CARRIER LOCK RESET 0-0-0      OPERATOR HALE, M.\n14-11-2013 03:18:25  RELAY PANELS A+B TRIPPED      OPERATOR HALE, M.\n14-11-2013 03:19:00  EVACUATION ALARM\n\n> TX FEED: OFFLINE AT GENERATOR MONITORING\n> CARRIER: UNLOCKED\n> _",
	},
	"doc_relay_memo": {
		"title": "MEMO - MAIN RELAY, TWO-PERSON RULE",
		"body": "To all night technicians.\n\nThe main relay will not close unless panels A (Generator Monitoring) and B (Signal Processing) are thrown inside the same four seconds. This is deliberate. Nobody powers the broadcast chamber alone.\n\nIf you are genuinely alone - and you should not be - the interlock notices that only one badge is moving on this level and holds the first panel for twenty-five seconds. That is enough to walk it through the link doors if they are already open. It is not enough to stop and think.\n\nBoth panels are loud. Throw them and move.\n\n- I. Voss",
	},

	# --- Zone 5 -------------------------------------------------------------------------
	"term_gallery": {
		"title": "GALLERY MONITOR - CHAMBER STATUS",
		"body": "> FINAL TRANSMISSION CHAMBER\n\nTRANSMITTER      STANDBY - NEEDS FEED, KEY, REEL\nCONSOLE WEST     BROADCAST   (send loaded reel on locked carrier)\nCONSOLE EAST     SILENCE     (overload and destroy the acoustic array)\n\nBoth consoles require a five-second hold.\nWith more than one operator present, a second operator must confirm\nat the same console within twenty seconds.\n\nFLOOR MICROPHONES   31 LIVE\nOCCUPANCY           1\n\n> NOTE: OCCUPANCY HAS READ 1 SINCE 14-11-2013 03:17\n> _",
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
	"tape_voices": {
		"title": "TAPE 02 - NIGHT SHIFT REPORT, I. VOSS",
		"voice": "voice_radio_3",
		"lines": [
			["I. VOSS", "Night log, Voss. I want it on tape that I reported this.", 4.0],
			["I. VOSS", "There are voices in the baffle passage. Not loud. Like a room next door.", 4.5],
			["I. VOSS", "They say what I said. A few minutes after I said it. Same words, wrong order.", 5.0],
			["I. VOSS", "I stopped talking on shift two nights ago. Last night it was still using my voice.", 5.0],
			["I. VOSS", "The rubber floor is fine. Stay off the metal. That's all. Voss out.", 4.5],
		],
	},
	"tape_evac": {
		"title": "TAPE 03 - EVACUATION ORDER, 14 NOV 03:19",
		"voice": "voice_radio_4",
		"lines": [
			["PUBLIC ADDRESS", "All personnel. Leave the lower levels by the nearest stair. This is not a drill.", 5.0],
			["PUBLIC ADDRESS", "Do not use the lifts. Do not run. Do not call out to one another.", 4.5],
			["PUBLIC ADDRESS", "Repeat. Do not call out. Supervisors will count you at the surface.", 4.5],
			["T. PRYCE", "Control, Pryce. I have four still inside Lab 2 and the door won't - who is that on the channel?", 5.5],
			["PUBLIC ADDRESS", "All personnel. Leave the lower levels.", 3.0],
		],
	},
	"tape_mara": {
		"title": "TAPE 04 - M. HALE, FINAL ENTRY",
		"voice": "voice_radio_6",
		"lines": [
			["M. HALE", "Mara Hale. I don't know the date any more. The clocks all say the same thing.", 5.0],
			["M. HALE", "The reel is in the archive. Bottom drawer. It's the only clean copy of what answered us.", 5.0],
			["M. HALE", "It only plays on its own carrier. Three-one-seven. The time it comes. Seventeen past three.", 5.5],
			["M. HALE", "Rowan, if they ever let you down here: you can send it, or you can break the array. I couldn't choose.", 6.0],
			["M. HALE", "Whatever you do, do it quietly. I've been quiet for a very long time. It's how I'm still here.", 6.0],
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

	# --- Zone 3 -------------------------------------------------------------------------
	"wing_arrival": {"speaker": "ROWAN", "text": "Research wing. Metal deck down the middle, rubber in the side passage. Pick your floor.", "seconds": 5.0, "voice": ""},
	"labkey_found": {"speaker": "ROWAN", "text": "Okonkwo's lab key. Lab two is off the concourse.", "seconds": 3.5, "voice": ""},
	"lab_open": {"speaker": "ROWAN", "text": "Foam on every wall. You could scream in here and the corridor would never know.", "seconds": 4.5, "voice": ""},
	"hush_read": {"speaker": "ROWAN", "text": "They built a room to listen, and something was already listening back. The reel is in the archive. The lock is run from observation.", "seconds": 6.5, "voice": ""},
	"archive_enter": {"speaker": "ROWAN", "text": "Audio archive. Reel zero-three-one-seven. She would have filed it herself.", "seconds": 4.5, "voice": ""},
	"master_taken": {"speaker": "ROWAN", "text": "That's her handwriting. We have the master. Something in the server room just fell over.", "seconds": 5.0, "voice": ""},
	"clue_found": {"speaker": "ROWAN", "text": "Seventeen past three. Three, one, seven. That's the carrier. The east bulkhead should take us down to signal control now.", "seconds": 6.0, "voice": ""},
	"signal_arrival": {"speaker": "ROWAN", "text": "Signal control. The transmitter feed was cut from generator monitoring - west end.", "seconds": 5.0, "voice": ""},

	# --- Zone 4 -------------------------------------------------------------------------
	"txpower_on": {"speaker": "ROWAN", "text": "Feed is live. The logs are in transmission control. I want to know what they sent.", "seconds": 5.0, "voice": ""},
	"logs_read": {"speaker": "ROWAN", "text": "One tone. Eleven seconds. And then it answered on an antenna that cannot receive. Lock the carrier - three dials and the lever.", "seconds": 6.5, "voice": ""},
	"frequency_done": {"speaker": "ROWAN", "text": "Carrier locked. Now the main relay - panel A in monitoring, panel B in processing. Together.", "seconds": 5.5, "voice": ""},
	"relay_done": {"speaker": "ROWAN", "text": "Relay is closed. That was not quiet. The activation key is in the relay chamber.", "seconds": 5.0, "voice": ""},
	"txkey_found": {"speaker": "ROWAN", "text": "Activation key. It opens the blast door, and it arms what is behind it.", "seconds": 4.5, "voice": ""},
	"chamber_arrival": {"speaker": "ROWAN", "text": "This is the chamber. Every surface in here is a microphone. It hears better in this room than anywhere.", "seconds": 6.0, "voice": ""},
	"analyst_clue": {"speaker": "RECEIVER", "text": "...carrier repeating... zero three one seven... zero three one seven...", "seconds": 4.5, "voice": "voice_radio_2"},
	"hint_freq_1": {"speaker": "ROWAN", "text": "The carrier is a time. Think about what every clock down here says.", "seconds": 4.5, "voice": ""},
	"hint_freq_2": {"speaker": "ROWAN", "text": "Seventeen minutes past three. Hour on the first dial, minutes on the other two.", "seconds": 5.0, "voice": ""},
	"hint_freq_3": {"speaker": "ROWAN", "text": "Dials to three, one, seven. Then throw the lock lever.", "seconds": 4.0, "voice": ""},
	"hint_relay_1": {"speaker": "ROWAN", "text": "Open both link doors first. Panel A, straight through transmission control, panel B. One line.", "seconds": 5.5, "voice": ""},

	# --- Zone 5 -------------------------------------------------------------------------
	"armed": {"speaker": "ROWAN", "text": "Key is seated, reel is loaded. West console sends it. East console ends it. We decide this together.", "seconds": 6.5, "voice": ""},

	# --- Environmental beats ------------------------------------------------------------
	"beat_obs_glass": {"speaker": "ROWAN", "text": "Microphone three. The isolation booth. Tell me that level is a fault.", "seconds": 4.5, "voice": ""},
	"beat_server": {"speaker": "RADIO", "text": "...same words... wrong order... same words...", "seconds": 4.5, "voice": "voice_radio_8"},
	"beat_badges": {"speaker": "ROWAN", "text": "Four badges on the relay cage. Hale. Okonkwo. Voss. Pryce. Hung up like coats.", "seconds": 5.5, "voice": ""},
	"beat_chamber": {"speaker": "RADIO", "text": "...Rowan... quietly...", "seconds": 4.0, "voice": "voice_radio_6"},

	# --- Ending: Broadcast --------------------------------------------------------------
	"end_b_1": {"speaker": "ROWAN", "text": "Carrier is up. Reel zero-three-one-seven is going out on every band this station ever had.", "seconds": 5.0, "voice": ""},
	"end_b_2": {"speaker": "ROWAN", "text": "The array is alive. Look at it. It has stopped hunting - it is just standing there, listening to her.", "seconds": 5.5, "voice": ""},
	"end_b_3": {"speaker": "M. HALE (REEL)", "text": "...this is Northline-9. This is what answered us. If you can hear it, you know now. You all know now...", "seconds": 5.5, "voice": "voice_radio_6"},
	"end_b_4": {"speaker": "ROWAN", "text": "Transmission complete. The whole coast heard that. Mara - they heard you.", "seconds": 5.5, "voice": ""},
	"end_b_5": {"speaker": "UNKNOWN", "text": "...we hear you, Northline. Keep transmitting. We are almost there.", "seconds": 6.0, "voice": "voice_radio_7"},

	# --- Ending: Silence ----------------------------------------------------------------
	"end_s_1": {"speaker": "ROWAN", "text": "Overload is running. The array is tearing itself apart. Stay back from the mast.", "seconds": 4.5, "voice": ""},
	"end_s_2": {"speaker": "ROWAN", "text": "Power is gone. All of it. And it has stopped. It is just... standing in the dark. Nothing left to hear.", "seconds": 5.5, "voice": ""},
	"end_s_3": {"speaker": "ROWAN", "text": "The reel went with the array. Her last recording. Nobody will ever know what she heard down here.", "seconds": 6.0, "voice": ""},
	"end_s_4": {"speaker": "ROWAN", "text": "It's quiet, Mara. It's finally quiet. We're walking out. Nobody say a word until we see the sky.", "seconds": 6.0, "voice": ""},
}

const QUICK_MESSAGES: Array[String] = [
	"Quiet.", "It's close.", "Over here.", "I need help!", "Wait.", "Go, go.", "I'll distract it.", "Hide!",
]


static func item_name(id: String) -> String:
	return String(ITEMS.get(id, {}).get("name", id.capitalize()))
