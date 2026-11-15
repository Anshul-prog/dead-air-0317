extends Interactable
## Puzzle 3 (co-op): one of two relay panels in different rooms. Arming a panel keeps
## it armed for Config.sync_panel_window seconds; if the partner is armed inside that
## window both lock in and the team flag is set. With a single living connected
## player the window is Config.sync_panel_solo_window so one person can run between
## them. Arming is a short hold (faster for the Technician) and makes noise.
## def: partner (id), flag
## state: {armed, locked}

var armed_until := -1.0        # server clock (seconds); <= now means "not armed"
var _m: Node = null
var _lamp: MeshInstance3D
var _handle: MeshInstance3D


func _build() -> void:
	state = {"armed": false, "locked": false}
	add_box_mesh(Vector3(1.0, 1.2, 0.2), Vector3(0, 1.3, 0), Color(0.22, 0.2, 0.17), 0.0, 0.6)
	_handle = add_box_mesh(Vector3(0.5, 0.1, 0.1), Vector3(0, 1.15, 0.16), Color(0.9, 0.6, 0.1), 0.5)
	_lamp = add_box_mesh(Vector3(0.2, 0.2, 0.06), Vector3(0, 1.65, 0.11), Color(0.9, 0.15, 0.1), 1.6)
	add_interact_box(Vector3(1.1, 1.3, 0.45), Vector3(0, 1.3, 0.1))
	# Floor-standing cabinet under the panel (node is 0.2 m from the wall).
	add_box_mesh(Vector3(1.0, 0.7, 0.3), Vector3(0, 0.35, -0.05), Color(0.17, 0.16, 0.14), 0.0, 0.5)
	add_solid_box(Vector3(1.0, 1.9, 0.4), Vector3(0, 0.95, 0))
	set_physics_process(false)


func _now() -> float:
	return Time.get_ticks_msec() / 1000.0


func _partner() -> Interactable:
	return facility.items.get(StringName(def.get("partner", "")))


func _is_armed() -> bool:
	return bool(state.armed) and armed_until > _now()


func prompt(_my: Dictionary) -> String:
	if state.locked:
		return ""
	if state.armed:
		return "%s (ARMED - throw the other panel now)" % display_name
	var p := _partner()
	if p != null and bool(p.state.get("armed", false)):
		return "Hold to arm %s - partner is ARMED" % display_name
	return "Hold to arm %s (both panels within %d s)" % [display_name, int(Config.sync_panel_window)]


func hold_time(rec: PlayerRecord, _arg: int) -> float:
	return 0.8 if rec.role == Config.Role.TECHNICIAN else 2.0


func can_interact(_rec: PlayerRecord, _m2: Node) -> bool:
	return not state.locked and not _is_armed()


## Seconds the pair has, decided when the first panel is armed.
func window_for(m: Node) -> float:
	var living := 0
	for rec: PlayerRecord in m.session.connected_records():
		if rec.alive():
			living += 1
	return Config.sync_panel_solo_window if living <= 1 else Config.sync_panel_window


func server_interact(rec: PlayerRecord, _arg: int, m: Node) -> void:
	_m = m
	var p := _partner()
	m.emit_noise(global_position, 1.0, &"panel", rec.slot)
	if p != null and bool(p.call(&"_is_armed")):
		# Second panel inside the window: both lock in.
		for panel: Interactable in [self, p]:
			panel.state.armed = true
			panel.state.locked = true
			panel.set(&"armed_until", -1.0)
			panel.set_physics_process(false)
			m.push_world(panel)
		var flag := StringName(def.get("flag", "relay_synced"))
		GameState.set_flag(flag)
		m.notify(-1, "Relay panels synchronised. The main relay is live.")
		m.event_all(&"puzzle", {"id": id, "ok": true, "slot": rec.slot})
		m.story_event(&"flag", flag)
		return
	var window := window_for(m)
	armed_until = _now() + window
	state.armed = true
	set_physics_process(true)
	m.push_world(self)
	m.notify(-1, "%s armed. Throw the other panel within %d seconds." % [display_name, int(window)])


## Server only (enabled while armed): the window runs out and the panel resets.
func _physics_process(_delta: float) -> void:
	if bool(state.locked) or not bool(state.armed):
		set_physics_process(false)
		return
	if _now() < armed_until:
		return
	set_physics_process(false)
	armed_until = -1.0
	state.armed = false
	if _m != null:
		_m.push_world(self)
		_m.emit_noise(global_position, 0.5, &"panel", -1)
		_m.notify(-1, "%s dropped out - too slow. Both panels are safe again." % display_name)
		_m.event_all(&"puzzle", {"id": id, "ok": false, "timeout": true})


func apply_state(instant: bool) -> void:
	# A checkpoint restore may hand back "armed" without a running timer: treat as idle.
	if not bool(state.get("locked", false)) and bool(state.get("armed", false)) and armed_until < 0.0 and not visual:
		state.armed = false
	if not visual:
		return
	var col := Color(0.9, 0.15, 0.1)
	if state.locked:
		col = Color(0.2, 0.9, 0.4)
	elif state.armed:
		col = Color(0.95, 0.75, 0.1)
	var mat: StandardMaterial3D = _lamp.material_override
	mat.albedo_color = col
	mat.emission = col
	_handle.position.y = 1.45 if (state.armed or state.locked) else 1.15
	if not instant:
		if state.locked:
			AudioManager.play_3d(&"switch_heavy", global_position)
			AudioManager.play_3d(&"puzzle_ok", global_position, 1.0)
		elif state.armed:
			AudioManager.play_3d(&"panel_arm", global_position)
		else:
			AudioManager.play_3d(&"puzzle_fail", global_position, -2.0)
