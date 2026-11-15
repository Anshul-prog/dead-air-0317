extends Interactable
## Puzzle 4: one of the two emergency consoles (BROADCAST / SILENCE) at opposite
## ends of the final chamber. Live only once the transmitter is armed. A choice is a
## 5 s hold; with two or more living connected players a SECOND player must hold the
## same console within CONFIRM_WINDOW seconds, so the ending is a team decision.
## The first completed choice wins and starts the ending (StoryDirector.run_ending).
## def: choice ("broadcast" | "silence")
## state: {stage, by}   stage: 0 idle, 1 waiting for a second player, 2 committed

const HOLD := 5.0
const CONFIRM_WINDOW := 20.0

var _until := -1.0             # server clock
var _m: Node = null
var _lamp: MeshInstance3D


func _build() -> void:
	state = {"stage": 0, "by": -1}
	var broadcast := String(def.get("choice", "")) == "broadcast"
	var col := Color(0.3, 0.75, 1.0) if broadcast else Color(0.95, 0.2, 0.12)
	add_box_mesh(Vector3(1.3, 1.0, 0.7), Vector3(0, 0.5, 0), Color(0.16, 0.17, 0.19), 0.0, 0.7)
	add_box_mesh(Vector3(1.1, 0.5, 0.08), Vector3(0, 1.3, -0.2), col, 0.9)
	_lamp = add_box_mesh(Vector3(0.3, 0.12, 0.3), Vector3(0, 1.06, 0.1), col, 0.3)
	add_interact_box(Vector3(1.4, 1.6, 0.9), Vector3(0, 0.8, 0))
	add_solid_box(Vector3(1.3, 1.6, 0.7), Vector3(0, 0.8, 0))
	if visual:
		var label := Label3D.new()
		label.text = "BROADCAST" if broadcast else "SILENCE"
		label.font_size = 72
		label.pixel_size = 0.003
		label.modulate = Color(0.05, 0.05, 0.05)
		label.position = Vector3(0, 1.3, -0.15)
		add_child(label)
	set_physics_process(false)


func reach_bonus() -> float:
	return 0.4


func _now() -> float:
	return Time.get_ticks_msec() / 1000.0


func _verb() -> String:
	return "BROADCAST reel 0317" if String(def.get("choice", "")) == "broadcast" else "SILENCE the array (destroy it)"


func prompt(my: Dictionary) -> String:
	if GameState.flag(&"ending_chosen") or int(state.stage) == 2:
		return ""
	if not GameState.flag(&"transmitter_armed"):
		return "%s (transmitter not armed)" % display_name
	if int(state.stage) == 1:
		if int(state.by) == int(my.get("slot", -2)):
			return "%s - waiting for a second team member to confirm" % display_name
		return "Hold to CONFIRM: %s" % _verb()
	return "Hold to %s" % _verb()


func hold_time(_rec: PlayerRecord, _arg: int) -> float:
	return HOLD if GameState.flag(&"transmitter_armed") else 0.0


func can_interact(rec: PlayerRecord, _m2: Node) -> bool:
	if GameState.flag(&"ending_chosen") or int(state.stage) == 2:
		return false
	# The player who proposed cannot also be the one who confirms.
	return not (int(state.stage) == 1 and int(state.by) == rec.slot and _until > _now())


func _living(m: Node) -> int:
	var n := 0
	for rec: PlayerRecord in m.session.connected_records():
		if rec.alive():
			n += 1
	return n


func server_interact(rec: PlayerRecord, _arg: int, m: Node) -> void:
	_m = m
	if not GameState.flag(&"transmitter_armed"):
		m.notify(rec.slot, "%s: dark. Arm the transmitter first." % display_name)
		return
	var waiting := int(state.stage) == 1 and _until > _now()
	if _living(m) >= 2 and not waiting:
		state.stage = 1
		state.by = rec.slot
		_until = _now() + CONFIRM_WINDOW
		set_physics_process(true)
		m.emit_noise(global_position, 1.0, &"panel", rec.slot)
		m.push_world(self)
		m.notify(-1, "%s chose to %s. A second team member must confirm at the same console within %d seconds." % [rec.name, _verb(), int(CONFIRM_WINDOW)])
		m.event_all(&"decision", {"choice": String(def.choice), "stage": 1, "slot": rec.slot})
		return
	# Solo, or the second player's confirmation: commit.
	state.stage = 2
	_until = -1.0
	set_physics_process(false)
	GameState.set_flag(&"ending_chosen")
	GameState.set_flag(StringName("chose_" + String(def.choice)))
	m.emit_noise(global_position, 1.0, &"panel", rec.slot)
	m.push_world(self)
	m.event_all(&"decision", {"choice": String(def.choice), "stage": 2, "slot": rec.slot})
	m.story_event(&"flag", &"ending_chosen")
	m.story.run_ending(String(def.choice))


## Server only: an unconfirmed proposal lapses.
func _physics_process(_delta: float) -> void:
	if int(state.stage) != 1:
		set_physics_process(false)
		return
	if _now() < _until:
		return
	set_physics_process(false)
	_until = -1.0
	state.stage = 0
	state.by = -1
	if _m != null:
		_m.push_world(self)
		_m.notify(-1, "%s: nobody confirmed. The choice is open again." % display_name)


func apply_state(instant: bool) -> void:
	# A restored checkpoint cannot carry a half-made decision.
	if not visual and int(state.get("stage", 0)) == 1 and _until < 0.0:
		state.stage = 0
		state.by = -1
	if not visual:
		return
	var mat: StandardMaterial3D = _lamp.material_override
	mat.emission_energy_multiplier = [0.3, 2.5, 5.0][clampi(int(state.get("stage", 0)), 0, 2)]
	if not instant and int(state.get("stage", 0)) > 0:
		AudioManager.play_3d(&"panel_arm" if int(state.stage) == 1 else &"switch_heavy", global_position, 2.0)
