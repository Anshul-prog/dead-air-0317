extends Interactable
## The emergency broadcast transmitter in the centre of the final chamber.
## Arming it needs transmitter power (zone 4 breaker), the activation key and the
## master recording; it is a long, loud hold. Its `mode` drives the look and sound of
## both endings on every client.
## state: {armed, mode}   mode: "idle" | "armed" | "broadcast" | "destroyed"

var _core: MeshInstance3D
var _rings: Array[MeshInstance3D] = []
var _light: OmniLight3D
var _t := 0.0


func _build() -> void:
	state = {"armed": false, "mode": "idle"}
	# Plinth, mast and three emitter rings reaching toward the ceiling.
	add_box_mesh(Vector3(2.2, 0.5, 2.2), Vector3(0, 0.25, 0), Color(0.14, 0.15, 0.16), 0.0, 0.7)
	add_box_mesh(Vector3(0.9, 1.1, 0.9), Vector3(0, 1.05, 0), Color(0.19, 0.2, 0.22), 0.0, 0.7)
	add_box_mesh(Vector3(0.35, 6.4, 0.35), Vector3(0, 4.7, 0), Color(0.22, 0.24, 0.26), 0.0, 0.8)
	_core = add_box_mesh(Vector3(0.5, 0.5, 0.5), Vector3(0, 1.85, 0), Color(0.5, 0.6, 0.7), 0.4)
	for i in 3:
		_rings.append(add_box_mesh(Vector3(2.6 - i * 0.6, 0.1, 2.6 - i * 0.6), Vector3(0, 3.6 + i * 1.6, 0), Color(0.35, 0.4, 0.45), 0.2, 0.9))
	add_interact_box(Vector3(2.3, 2.2, 2.3), Vector3(0, 1.1, 0))
	add_solid_box(Vector3(2.2, 2.0, 2.2), Vector3(0, 1.0, 0))
	if visual:
		_light = OmniLight3D.new()
		_light.position = Vector3(0, 3.0, 0)
		_light.omni_range = 22.0
		_light.light_energy = 0.0
		add_child(_light)


func reach_bonus() -> float:
	return 1.4


func _missing() -> PackedStringArray:
	var out: PackedStringArray = []
	if not GameState.flag(&"transmitter_power"):
		out.append("no feed power")
	if not GameState.has_item(&"transmitter_key"):
		out.append("activation key")
	if not GameState.has_item(&"master_recording"):
		out.append("master recording")
	return out


func prompt(_my: Dictionary) -> String:
	if state.armed:
		return ""
	var miss := _missing()
	if not miss.is_empty():
		return "Transmitter (missing: %s)" % ", ".join(miss)
	return "Hold to arm the Transmitter (seat key, load reel 0317)"


func hold_time(rec: PlayerRecord, _arg: int) -> float:
	if not _missing().is_empty():
		return 0.0
	return 2.0 if rec.role == Config.Role.TECHNICIAN else 4.0


func can_interact(_rec: PlayerRecord, _m: Node) -> bool:
	return not state.armed


func server_interact(rec: PlayerRecord, _arg: int, m: Node) -> void:
	var miss := _missing()
	if not miss.is_empty():
		m.emit_noise(global_position, 0.5, &"panel", rec.slot)
		m.notify(rec.slot, "Transmitter will not arm. Missing: %s." % ", ".join(miss))
		return
	state.armed = true
	state.mode = "armed"
	GameState.set_flag(&"transmitter_armed")
	m.emit_noise(global_position, 1.0, &"machine", rec.slot)
	m.push_world(self)
	m.notify(-1, "Transmitter armed. Reel 0317 is loaded. The emergency consoles are live.")
	m.story_event(&"flag", &"transmitter_armed")


func apply_state(instant: bool) -> void:
	if not visual:
		return
	var mode := String(state.get("mode", "idle"))
	var col := Color(0.5, 0.6, 0.7)
	var energy := 0.0
	match mode:
		"armed":
			col = Color(0.95, 0.7, 0.2)
			energy = 1.2
		"broadcast":
			col = Color(0.55, 0.85, 1.0)
			energy = 4.0
		"destroyed":
			col = Color(0.08, 0.08, 0.08)
	var mat: StandardMaterial3D = _core.material_override
	mat.albedo_color = col
	mat.emission = col
	mat.emission_energy_multiplier = 0.4 + energy * 1.5
	for r in _rings:
		var rm: StandardMaterial3D = r.material_override
		rm.emission = col
		rm.emission_energy_multiplier = energy
		if mode == "destroyed":
			r.rotation_degrees = Vector3(18.0 * (_rings.find(r) + 1), 0, -12.0 * (_rings.find(r) + 1))
			r.position.y = 1.2 + _rings.find(r) * 0.5
	_light.light_color = col
	_light.light_energy = energy
	match mode:
		"armed":
			AudioManager.start_loop_3d(&"transmitter", &"transmitter_loop", global_position, -6.0, 45.0)
			if not instant:
				AudioManager.play_3d(&"switch_heavy", global_position, 2.0)
		"broadcast":
			AudioManager.start_loop_3d(&"transmitter", &"transmitter_loop", global_position, 3.0, 70.0)
			if not instant:
				AudioManager.play_3d(&"puzzle_ok", global_position, 3.0)
		"destroyed":
			AudioManager.stop_loop(&"transmitter", 0.2)
			if not instant:
				AudioManager.play_3d(&"array_destroy", global_position, 6.0)
				AudioManager.play_variant_3d(&"spark", 2, global_position, 3.0)
		_:
			AudioManager.stop_loop(&"transmitter")


func _process(delta: float) -> void:
	if not visual or String(state.get("mode", "")) != "broadcast":
		return
	_t += delta
	_light.light_energy = 4.0 + sin(_t * 9.0) * 1.2
	for i in _rings.size():
		_rings[i].rotation.y += delta * (0.8 + i * 0.5)
