class_name HidingSpot
extends Interactable
## Locker a single player can hide in. A hidden player cannot move and makes no
## footstep noise; The Listener only finds them if they were heard going in.
## state: {occupant: slot or -1}


func _build() -> void:
	state = {"occupant": -1}
	add_box_mesh(Vector3(0.8, 2.0, 0.7), Vector3(0, 1.0, 0), Color(0.2, 0.26, 0.28), 0.0, 0.6)
	add_box_mesh(Vector3(0.5, 0.06, 0.02), Vector3(0, 1.6, 0.36), Color(0.05, 0.05, 0.05))
	add_interact_box(Vector3(0.9, 2.0, 0.9), Vector3(0, 1.0, 0))
	# Solid on both sides. The hidden player sits inside it, but neither side moves a
	# hidden player (server ignores c_move, the client skips move_and_slide) and leaving
	# teleports 1 m out of the front (SolidProps.object_placement faces it into the room).
	add_solid_box(Vector3(0.8, 2.0, 0.7), Vector3(0, 1.0, 0))


func prompt(my: Dictionary) -> String:
	if int(state.occupant) == int(my.get("slot", -2)):
		return "Leave %s" % display_name
	if int(state.occupant) >= 0:
		return "%s (Occupied)" % display_name
	return "Hide in %s" % display_name


func can_interact(rec: PlayerRecord, _m: Node) -> bool:
	return int(state.occupant) < 0 or int(state.occupant) == rec.slot


func server_interact(rec: PlayerRecord, _arg: int, m: Node) -> void:
	if int(state.occupant) == rec.slot:
		m.leave_hiding(rec)
		return
	state.occupant = rec.slot
	rec.hidden_in = id
	rec.pos = global_position
	m.emit_noise(global_position, 0.5, &"door_locked", rec.slot)
	m.push_world(self)
	m.mark_player(rec)


func apply_state(instant: bool) -> void:
	if visual and not instant:
		AudioManager.play_3d(&"door_locked", global_position, -6.0)
