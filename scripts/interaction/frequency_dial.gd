extends Interactable
## Puzzle 2 (part): one of the three carrier-frequency dials, 0-9.
## Each [E] press advances the digit by one (wrapping); arg 1 steps it back
## (reserved for a richer UI). The lock lever (frequency_console.gd) checks the code.
## def: index (0..2), console (id of the lock lever)
## state: {v}

var _digit: Label3D
var _knob: MeshInstance3D
var _told: Dictionary = {}     # server: slots that already got the Analyst clue


func _build() -> void:
	state = {"v": 0}
	add_box_mesh(Vector3(0.6, 0.7, 0.2), Vector3(0, 1.2, 0), Color(0.16, 0.18, 0.19), 0.0, 0.6)
	_knob = add_box_mesh(Vector3(0.22, 0.22, 0.1), Vector3(0, 1.05, 0.14), Color(0.75, 0.75, 0.7), 0.15, 0.8)
	add_interact_box(Vector3(0.62, 0.8, 0.45), Vector3(0, 1.2, 0.1))
	# Pedestal down to the floor (node is 0.3 m from the wall).
	add_box_mesh(Vector3(0.6, 0.85, 0.4), Vector3(0, 0.425, -0.1), Color(0.15, 0.16, 0.17), 0.0, 0.5)
	add_solid_box(Vector3(0.6, 1.65, 0.45), Vector3(0, 0.825, -0.075))
	if visual:
		_digit = Label3D.new()
		_digit.font_size = 96
		_digit.pixel_size = 0.003
		_digit.modulate = Color(0.4, 1.0, 0.75)
		_digit.position = Vector3(0, 1.4, 0.12)
		_digit.no_depth_test = false
		add_child(_digit)


func _locked() -> bool:
	var console: Interactable = facility.items.get(StringName(def.get("console", ""))) if facility != null else null
	return console != null and bool(console.state.get("set", false))


func _needs() -> StringName:
	var console: Interactable = facility.items.get(StringName(def.get("console", ""))) if facility != null else null
	return StringName(console.def.get("needs", "")) if console != null else &""


func prompt(_my: Dictionary) -> String:
	if _locked():
		return ""
	var need := _needs()
	if need != &"" and not GameState.flag(need):
		return "%s (No Power)" % display_name
	var console: Interactable = facility.items.get(StringName(def.get("console", "")))
	var shown := String(console.call(&"shown_code")) if console != null else str(int(state.v))
	return "Turn %s  [ %d ]   panel reads %s" % [display_name, int(state.v), shown]


func can_interact(_rec: PlayerRecord, _m: Node) -> bool:
	return not _locked()


func server_interact(rec: PlayerRecord, arg: int, m: Node) -> void:
	var need := _needs()
	if need != &"" and not GameState.flag(need):
		m.notify(rec.slot, "%s: dead. The transmitter feed is off." % display_name)
		return
	state.v = posmod(int(state.v) + (-1 if arg == 1 else 1), 10)
	m.emit_noise(global_position, 1.0, &"pickup", rec.slot)
	m.push_world(self)
	# Signal Analyst: the portable receiver gives the answer away on first touch.
	if rec.role == Config.Role.ANALYST and not _told.has(rec.slot):
		var console: Interactable = facility.items.get(StringName(def.get("console", "")))
		var known: Dictionary = console.get(&"analyst_told") if console != null else _told
		if not known.has(rec.slot):
			known[rec.slot] = true
			m.notify(rec.slot, "Portable receiver: a carrier keeps repeating at 03:17. Three digits. 3 - 1 - 7.")
			m.event_to(rec.slot, &"line", {"id": &"analyst_clue"})
		_told[rec.slot] = true


func apply_state(instant: bool) -> void:
	if not visual:
		return
	_digit.text = str(int(state.v))
	_knob.rotation_degrees.z = -36.0 * int(state.v)
	if not instant:
		AudioManager.play_3d(&"dial_click", global_position)
