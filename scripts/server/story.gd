class_name StoryDirector
extends Node
## Server-side objective progression. Conditions are evaluated against the
## authoritative state, so progression cannot be forged by a client and never
## depends on which player (or how many) triggered it.

var m: ServerMatch
var index := -1
var _poll := 0.0


func setup(p_match: ServerMatch) -> void:
	m = p_match


func start() -> void:
	index = 0
	GameState.set_objective(StringName(StoryData.STEPS[0].id))


## Development / test aid (server flag --start=<step id>): fast-forwards the story
## to a step, running the skipped steps' actions and granting what they required.
func debug_jump(step_id: String) -> void:
	while index < StoryData.STEPS.size() and String(StoryData.STEPS[index].id) != step_id:
		var step: Dictionary = StoryData.STEPS[index]
		var cond: Array = step.when
		match String(cond[0]):
			"item":
				GameState.add_item(StringName(cond[1]))
			"flag":
				GameState.set_flag(StringName(cond[1]))
			"open":
				var d: Interactable = m.facility.items.get(StringName(cond[1]))
				if d != null:
					d.state.locked = false
					d.state.open = true
					d.apply_state(true)
		index += 1
		if index < StoryData.STEPS.size():
			GameState.set_objective(StringName(StoryData.STEPS[index].id))
		for action: Array in step.get("then", []):
			_run(action)
	# Put the team at the newest checkpoint reached.
	for rec in m.session.all_records():
		m._place(rec, String(GameState.data.checkpoint))


func poke() -> void:
	_poll = 0.0


func save() -> Dictionary:
	return {"index": index}


func load_save(d: Dictionary) -> void:
	index = int(d.get("index", 0))
	if index >= 0 and index < StoryData.STEPS.size():
		GameState.set_objective(StringName(StoryData.STEPS[index].id))


func _physics_process(delta: float) -> void:
	if index < 0 or index >= StoryData.STEPS.size():
		return
	_poll -= delta
	if _poll > 0.0:
		return
	_poll = 0.25
	# A step may already be satisfied when it becomes current; advance through all of them.
	while index < StoryData.STEPS.size() and _satisfied(StoryData.STEPS[index].when):
		var step: Dictionary = StoryData.STEPS[index]
		index += 1
		if index < StoryData.STEPS.size():
			GameState.set_objective(StringName(StoryData.STEPS[index].id))
		for action: Array in step.get("then", []):
			_run(action)


func _satisfied(cond: Array) -> bool:
	match String(cond[0]):
		"zone":
			for rec in m.session.all_records():
				if rec.alive() and String(rec.zone) == String(cond[1]):
					return true
			return false
		"item":
			return GameState.has_item(StringName(cond[1]))
		"flag":
			return GameState.flag(StringName(cond[1]))
		"found":
			return GameState.is_found(StringName(cond[1]))
		"open":
			var d: Interactable = m.facility.items.get(StringName(cond[1]))
			return d != null and bool(d.state.get("open", false))
	return false


func _run(action: Array) -> void:
	match String(action[0]):
		"checkpoint":
			m.make_checkpoint(String(action[1]))
		"line":
			m.subtitle(StringName(action[1]))
		"notify":
			m.notify(-1, String(action[1]))
		"flag":
			GameState.set_flag(StringName(action[1]))
		"listener_route":
			m.listener.set_route(String(action[1]))
		"listener_dormant":
			m.listener.go_dormant()
		"listener_hear":
			var it: Interactable = m.facility.items.get(StringName(action[1]))
			if it != null:
				m.emit_noise(it.global_position, 1.0, &"machine", -1)
		"finish":
			m.finish(String(action[1]))
