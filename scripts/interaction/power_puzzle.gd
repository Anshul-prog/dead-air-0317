class_name FusePanel
extends Interactable
## Puzzle 1a: electrical distribution panel. Takes two fuses from the shared
## inventory; installing is a short channel (faster for the Technician).
## state: {fuses: 0..2}

var _lamps: Array[Node3D] = []   # the two fuse nodes seated in the bays


func _build() -> void:
	state = {"fuses": 0}
	var model := add_model("fuse_panel")
	for i in 2:
		_lamps.append(model.find_child("Fuse%d" % i, true, false))
	add_interact_box(Vector3(1.1, 1.4, 0.4), Vector3(0, 1.3, 0.05))
	# (the floor-standing housing under the panel is part of the model)
	add_solid_box(Vector3(1.0, 1.95, 0.4), Vector3(0, 0.975, 0))


func prompt(my: Dictionary) -> String:
	if state.fuses >= 2:
		return ""
	if GameState.item_count(&"fuse") <= 0:
		var extra := ""
		if int(my.get("role", -1)) == Config.Role.TECHNICIAN:
			extra = " - diagnostics: fuses missing from bays F1/F2, feed intact"
		return "Distribution Panel (%d/2 fuses)%s" % [state.fuses, extra]
	return "Install Fuse (%d/2)" % state.fuses


func hold_time(rec: PlayerRecord, _arg: int) -> float:
	return 1.2 if rec.role == Config.Role.TECHNICIAN else 3.0


func can_interact(_rec: PlayerRecord, _m: Node) -> bool:
	return state.fuses < 2 and GameState.item_count(&"fuse") > 0


func server_interact(rec: PlayerRecord, _arg: int, m: Node) -> void:
	if not GameState.remove_item(&"fuse", 1):
		return
	state.fuses += 1
	m.emit_noise(global_position, 1.0, &"panel", rec.slot)
	m.push_world(self)
	if state.fuses >= 2:
		GameState.set_flag(&"fuses_installed")
		m.story_event(&"flag", &"fuses_installed")


func apply_state(instant: bool) -> void:
	if not visual:
		return
	for i in 2:
		_lamps[i].visible = i < int(state.fuses)
	if not instant:
		AudioManager.play_3d(&"fuse_insert", global_position)


class Generator:
	extends Interactable
	## Puzzle 1b: generator switch. Works once both fuses are seated. Starting it
	## is the loudest event in the admin wing. state: {on}

	var _lever: Node3D

	func _build() -> void:
		state = {"on": false}
		_lever = add_model("generator").find_child("Lever", true, false)
		add_interact_box(Vector3(1.7, 1.6, 1.3), Vector3(0, 0.9, 0.1))
		add_solid_box(Vector3(1.6, 1.6, 1.0), Vector3(0, 0.8, 0))

	func reach_bonus() -> float:
		return 0.6

	func prompt(_my: Dictionary) -> String:
		if state.on:
			return ""
		if not GameState.flag(&"fuses_installed"):
			return "Generator (No circuit - check the distribution panel)"
		return "Activate Generator"

	func can_interact(_rec: PlayerRecord, _m: Node) -> bool:
		return not state.on

	func server_interact(rec: PlayerRecord, _arg: int, m: Node) -> void:
		if not GameState.flag(&"fuses_installed"):
			m.emit_noise(global_position, 0.6, &"panel", rec.slot)
			m.notify(rec.slot, "Nothing. The distribution panel is missing fuses.")
			return
		state.on = true
		GameState.set_flag(&"power")
		m.emit_noise(global_position, 1.0, &"generator", rec.slot)
		m.push_world(self)
		m.story_event(&"flag", &"power")

	func apply_state(instant: bool) -> void:
		if not visual:
			return
		_lever.rotation_degrees.x = 60.0 if state.on else -30.0
		if state.on:
			if not instant:
				AudioManager.play_3d(&"switch_heavy", global_position)
				AudioManager.play_3d(&"generator_start", global_position, 3.0)
			AudioManager.start_loop_3d(&"generator", &"generator_loop", global_position, -2.0, 35.0)
		else:
			AudioManager.stop_loop(&"generator")
