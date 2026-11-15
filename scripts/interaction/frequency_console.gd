extends Interactable
## Puzzle 2: carrier lock lever of the frequency calibration console. Reads the three
## dials (frequency_dial.gd); the correct code sets the team flag. A wrong code only
## costs a short buzz of noise - never a punishment.
## def: dials [ids], code "317", flag, needs (flag required for power)
## state: {set, fails}

var analyst_told: Dictionary = {}    # server: shared with the dials
var _lever: MeshInstance3D
var _lamp: MeshInstance3D
var _seen_fails := 0


func _build() -> void:
	state = {"set": false, "fails": 0}
	add_box_mesh(Vector3(0.6, 0.9, 0.2), Vector3(0, 1.2, 0), Color(0.2, 0.2, 0.18), 0.0, 0.6)
	_lever = add_box_mesh(Vector3(0.1, 0.45, 0.1), Vector3(0, 1.2, 0.15), Color(0.85, 0.15, 0.1), 0.7)
	_lamp = add_box_mesh(Vector3(0.14, 0.14, 0.06), Vector3(0, 1.58, 0.1), Color(0.9, 0.15, 0.1), 1.6)
	add_interact_box(Vector3(0.62, 1.0, 0.45), Vector3(0, 1.2, 0.1))
	# Pedestal down to the floor (node is 0.3 m from the wall).
	add_box_mesh(Vector3(0.6, 0.85, 0.4), Vector3(0, 0.425, -0.1), Color(0.15, 0.16, 0.17), 0.0, 0.5)
	add_solid_box(Vector3(0.6, 1.65, 0.45), Vector3(0, 0.825, -0.075))


## Current dial values as text, e.g. "3-1-7" (works on server and clients).
func shown_code(sep: String = "-") -> String:
	var parts: PackedStringArray = []
	for d: String in def.get("dials", []):
		var dial: Interactable = facility.items.get(StringName(d))
		parts.append(str(int(dial.state.get("v", 0))) if dial != null else "?")
	return sep.join(parts)


func _powered() -> bool:
	return not def.has("needs") or GameState.flag(StringName(def.needs))


func prompt(_my: Dictionary) -> String:
	if state.set:
		return ""
	if not _powered():
		return "%s (No Power)" % display_name
	return "Throw %s - lock carrier at %s" % [display_name, shown_code()]


func can_interact(_rec: PlayerRecord, _m: Node) -> bool:
	return not state.set


func server_interact(rec: PlayerRecord, _arg: int, m: Node) -> void:
	if not _powered():
		m.notify(rec.slot, "%s: dead. The transmitter feed is off." % display_name)
		return
	if shown_code("") == String(def.get("code", "")):
		state.set = true
		var flag := StringName(def.get("flag", "frequency_set"))
		GameState.set_flag(flag)
		m.emit_noise(global_position, 1.0, &"panel", rec.slot)
		m.push_world(self)
		m.notify(-1, "Carrier locked at %s." % shown_code())
		m.event_all(&"puzzle", {"id": id, "ok": true, "slot": rec.slot})
		m.story_event(&"flag", flag)
		return
	state.fails = int(state.fails) + 1
	m.emit_noise(global_position, 0.6, &"panel", rec.slot)
	m.push_world(self)
	m.notify(-1, "Carrier rejected at %s. The lever springs back." % shown_code())
	m.event_all(&"puzzle", {"id": id, "ok": false, "slot": rec.slot, "code": shown_code("")})


func apply_state(instant: bool) -> void:
	if not visual:
		_seen_fails = int(state.get("fails", 0))
		return
	var ok := bool(state.get("set", false))
	_lever.rotation_degrees.x = 55.0 if ok else -35.0
	var mat: StandardMaterial3D = _lamp.material_override
	var col := Color(0.2, 0.9, 0.4) if ok else Color(0.9, 0.15, 0.1)
	mat.albedo_color = col
	mat.emission = col
	if not instant:
		if ok:
			AudioManager.play_3d(&"switch_heavy", global_position)
			AudioManager.play_3d(&"puzzle_ok", global_position, 2.0)
		elif int(state.get("fails", 0)) > _seen_fails:
			AudioManager.play_3d(&"puzzle_fail", global_position, 2.0)
	_seen_fails = int(state.get("fails", 0))
