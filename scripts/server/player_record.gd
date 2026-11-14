class_name PlayerRecord
extends RefCounted
## Authoritative server-side record of one team member. Survives disconnects
## (keyed by the backend player id) so a reconnecting player gets everything back.

var slot := -1
var pid := ""
var name := "Player"
var peer_id := 0
var connected := false
var owner := false
var role: int = Config.Role.TECHNICIAN
var ready := false
var limiter := RateLimiter.new()

# --- in-match state ---
var state: int = Config.PState.NORMAL
var pos := Vector3.ZERO
var yaw := 0.0
var pitch := 0.0
var flags := 0
var hidden_in: StringName = &""
var distractions := 0
var decoys := 0
var medkits := 0
var downs := 0
var bleed := 0.0
var stabilised := false
var revive_progress := 0.0
var reviver := -1          # slot reviving me
var reviving := -1         # slot I am reviving
var step_accum := 0.0
var last_move_msec := 0
var last_noise_time := -100.0
var last_call_time := -100.0
var last_ping_time := -100.0
var disconnect_time := 0.0
var correction_sent_msec := 0
var speed := 0.0
var move_budget := 1.5
var airborne := false
var air_start_msec := 0
var land_msec := 0
var peak_y := 0.0
var zone: StringName = &""


func alive() -> bool:
	return state == Config.PState.NORMAL or state == Config.PState.INJURED


func is_down() -> bool:
	return state == Config.PState.DOWNED or state == Config.PState.BEING_REVIVED


func crouching() -> bool:
	return flags & Config.MF_CROUCH != 0


func public_state() -> int:
	return state if connected else Config.PState.DISCONNECTED


func to_lobby() -> Dictionary:
	return {"slot": slot, "name": name, "role": role, "ready": ready, "owner": owner, "connected": connected}


func to_public() -> Dictionary:
	return {
		"slot": slot, "name": name, "role": role, "state": public_state(), "connected": connected,
		"distractions": distractions, "decoys": decoys, "medkits": medkits, "downs": downs,
		"bleed": bleed, "stabilised": stabilised, "revive": revive_progress, "reviver": reviver,
		"hidden": String(hidden_in),
	}


func to_save() -> Dictionary:
	return {"pid": pid, "name": name, "role": role, "slot": slot,
		"distractions": distractions, "decoys": decoys, "medkits": medkits}
