extends Interactable
## Generic one-way lever / breaker. Throwing it sets a GameState flag for the team.
## def: flag (required), hold / hold_tech (seconds, Technician is faster),
##      needs (flag that must be set first) + needs_text, noise (category, default
##      "panel"), done_text (notification to everybody).
## state: {on}

var _lever: MeshInstance3D
var _lamp: MeshInstance3D


func _build() -> void:
	state = {"on": false}
	add_box_mesh(Vector3(0.7, 0.9, 0.18), Vector3(0, 1.25, 0), Color(0.2, 0.22, 0.21), 0.0, 0.6)
	_lever = add_box_mesh(Vector3(0.09, 0.4, 0.09), Vector3(0, 1.25, 0.14), Color(0.85, 0.55, 0.1), 0.6)
	_lamp = add_box_mesh(Vector3(0.12, 0.12, 0.06), Vector3(0.22, 1.55, 0.1), Color(0.2, 0.9, 0.4), 1.6)
	add_interact_box(Vector3(0.9, 1.1, 0.5), Vector3(0, 1.25, 0.1))
	# Floor-standing cabinet under the breaker (node is 0.2 m from the wall).
	add_box_mesh(Vector3(0.7, 0.8, 0.3), Vector3(0, 0.4, -0.05), Color(0.16, 0.17, 0.17), 0.0, 0.5)
	add_solid_box(Vector3(0.7, 1.7, 0.4), Vector3(0, 0.85, 0))


func _is_on() -> bool:
	return bool(state.get("on", false)) or GameState.flag(StringName(def.get("flag", "")))


func prompt(_my: Dictionary) -> String:
	if _is_on():
		return ""
	if def.has("needs") and not GameState.flag(StringName(def.needs)):
		return "%s (%s)" % [display_name, String(def.get("needs_text", "No power"))]
	return "Throw %s" % display_name


func hold_time(rec: PlayerRecord, _arg: int) -> float:
	if def.has("needs") and not GameState.flag(StringName(def.needs)):
		return 0.0
	if rec.role == Config.Role.TECHNICIAN:
		return float(def.get("hold_tech", def.get("hold", 0.0)))
	return float(def.get("hold", 0.0))


func can_interact(_rec: PlayerRecord, _m: Node) -> bool:
	return not _is_on()


func server_interact(rec: PlayerRecord, _arg: int, m: Node) -> void:
	if def.has("needs") and not GameState.flag(StringName(def.needs)):
		m.emit_noise(global_position, 0.6, &"panel", rec.slot)
		m.notify(rec.slot, "%s: %s." % [display_name, String(def.get("needs_text", "No power"))])
		return
	state.on = true
	var flag := StringName(def.get("flag", ""))
	GameState.set_flag(flag)
	m.emit_noise(global_position, 1.0, StringName(def.get("noise", "panel")), rec.slot)
	m.push_world(self)
	if def.has("done_text"):
		m.notify(-1, String(def.done_text))
	m.story_event(&"flag", flag)


func apply_state(instant: bool) -> void:
	if not visual:
		return
	var on := bool(state.get("on", false))
	_lever.rotation_degrees.x = 55.0 if on else -35.0
	_lamp.visible = on
	if on and not instant:
		AudioManager.play_3d(&"switch_heavy", global_position)
