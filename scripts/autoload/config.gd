extends Node
## Global tunables and shared constants. Gameplay values are plain vars so they
## can be adjusted during playtesting (or overridden by tests) without code edits.

const PROTOCOL := 3
const MAX_PLAYERS := 4
const DEFAULT_PORT := 24500
const BACKEND_URL_DEFAULT := "http://127.0.0.1:8317"

# Collision layers (bit values).
const L_WORLD := 1
const L_DOOR := 2
const L_INTERACT := 4
const L_PLAYER := 8
const L_CEIL := 16
## Furniture, machinery and solid interactables: they stop bodies, thrown objects and the
## navmesh, but NOT sound - noise occlusion only looks at walls (L_WORLD) and doors.
const L_PROP := 32

enum PState { NORMAL, INJURED, DOWNED, BEING_REVIVED, ELIMINATED, SPECTATING, DISCONNECTED }
enum Role { TECHNICIAN, ANALYST, OPERATIVE, MEDIC }

const ROLE_NAMES: Array[String] = ["Technician", "Signal Analyst", "Field Operative", "Medic"]
const ROLE_DESC: Array[String] = [
	"Installs fuses and arms panels faster. Reads damaged electrical panels.",
	"Portable receiver: senses acoustic disturbances and decodes extra frequency clues.",
	"Carries extra distractions and one deployable noise decoy.",
	"Revives teammates faster, stabilises the downed, carries a spare med kit.",
]
const ROLE_COLORS: Array[Color] = [Color(0.95, 0.7, 0.2), Color(0.3, 0.8, 0.85), Color(0.55, 0.75, 0.35), Color(0.85, 0.3, 0.3)]

# Move flag bits sent by clients.
const MF_CROUCH := 1
const MF_LIGHT := 2

# --- Movement -----------------------------------------------------------------
var walk_speed := 4.2
var sprint_speed := 6.0
var crouch_speed := 2.0
var downed_speed := 0.8
var jump_velocity := 4.8            # m/s
var gravity := 14.0                 # m/s^2 (jump apex ~0.82 m, ~0.7 s in the air)
var jump_cooldown := 0.25           # seconds on the ground between jumps
var jump_max_height := 1.05         # server ceiling for a legal jump (apex + tolerance)
var jump_max_air_time := 1.2        # server limit for one continuous airborne stretch
var air_control := 0.35             # fraction of ground acceleration available in the air
var injured_sprint_speed := 5.0
var stand_height := 1.8
var crouch_height := 1.1
var eye_height := 1.62
var crouch_eye_height := 0.95

# --- Networking ---------------------------------------------------------------
var snapshot_hz := 20.0
var move_send_hz := 30.0
var auth_timeout := 3.0
var max_connections := 32          # ENet sockets (players + not-yet-authenticated)
var max_pending := 8               # unauthenticated sockets kept at once; oldest is evicted
var reconnect_window := 120.0
var empty_lobby_timeout := 300.0
var lobby_countdown := 5.0
var listener_relevance_range := 48.0

# --- Noise (detection radius in metres before surface/occlusion modifiers) ------
var noise_radius: Dictionary = {
	&"crouch": 3.0,
	&"land": 9.0,
	&"walk": 6.5,
	&"sprint": 15.0,
	&"door": 11.0,
	&"door_locked": 7.0,
	&"drop": 17.0,
	&"distraction": 23.0,
	&"decoy": 20.0,
	&"generator": 34.0,
	&"machine": 26.0,
	&"panel": 9.0,
	&"pickup": 2.5,
	&"revive": 5.0,
	&"call": 14.0,
	&"downed": 12.0,
	&"elevator": 22.0,
}
var surface_noise_mult: Dictionary = {
	&"concrete": 1.0, &"metal": 1.3, &"gravel": 1.25, &"rubber": 0.6, &"grate": 1.6,
}
var occlusion_wall_mult := 0.62      # per solid wall between source and ear (max 3)
var occlusion_door_mult := 0.8       # per closed door
var step_len_walk := 1.5
var step_len_sprint := 1.9
var step_len_crouch := 1.1

# --- Co-op survival -------------------------------------------------------------
var interact_range := 2.6
var bleedout_time := 75.0
var bleedout_time_stabilised := 150.0
var revive_time := 5.0
var revive_time_medic := 2.5
var revive_range := 2.4
var max_downs := 3                  # third time down = eliminated until next checkpoint
var start_distractions := 3
var operative_bonus_distractions := 2
var throw_speed := 13.0
var sync_panel_window := 4.0        # two panels must be armed within this window
var sync_panel_solo_window := 25.0  # solo / single-survivor fallback


func _ready() -> void:
	_setup_input()


func _setup_input() -> void:
	var keys := {
		"move_forward": KEY_W, "move_back": KEY_S, "move_left": KEY_A, "move_right": KEY_D,
		"sprint": KEY_SHIFT, "jump": KEY_SPACE, "crouch": KEY_CTRL, "interact": KEY_E, "flashlight": KEY_F,
		"throw": KEY_G, "journal": KEY_TAB, "pause": KEY_ESCAPE, "ping": KEY_Q,
		"quick_msg": KEY_C, "chat": KEY_T, "decoy": KEY_H, "call_help": KEY_V,
		"debug_toggle": KEY_F3,
	}
	for action: String in keys:
		if InputMap.has_action(action):
			continue
		InputMap.add_action(action)
		var ev := InputEventKey.new()
		ev.physical_keycode = keys[action]
		InputMap.action_add_event(action, ev)


static func role_name(r: int) -> String:
	return ROLE_NAMES[clampi(r, 0, 3)]


## Parses "--key=value" / "--flag" user args (after "--" on the command line).
static func cmd_args() -> Dictionary:
	var out := {}
	for a: String in OS.get_cmdline_user_args():
		if not a.begins_with("--"):
			continue
		var kv := a.substr(2).split("=", true, 1)
		out[kv[0]] = kv[1] if kv.size() > 1 else "1"
	return out
