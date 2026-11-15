class_name StoryDirector
extends Node
## Server-side objective progression. Conditions are evaluated against the
## authoritative state, so progression cannot be forged by a client and never
## depends on which player (or how many) triggered it.
##
## Besides the linear STEPS it runs StoryData.BEATS (one-shot environmental triggers),
## timed objective hints and the two ENDINGS sequences.

var m: ServerMatch
var index := -1
var ending_running := false
var _poll := 0.0
var _step_time := 0.0          # seconds the current step has been the objective
var _hints_sent := 0
var _hint_delay := -1.0        # --hint-delay=N (tests): hints at N, 2N, 3N ...


func setup(p_match: ServerMatch) -> void:
	m = p_match
	var args := Config.cmd_args()
	if args.has("hint-delay"):
		_hint_delay = maxf(0.5, float(args["hint-delay"]))


func start() -> void:
	index = 0
	_reset_step_clock()
	GameState.set_objective(StringName(StoryData.STEPS[0].id))
	_eval_tasks()


## Development / test aid (server flag --start=<step id>): fast-forwards the story
## to a step, running the skipped steps' actions and granting what they required.
func debug_jump(step_id: String) -> void:
	while index < StoryData.STEPS.size() and String(StoryData.STEPS[index].id) != step_id:
		var step: Dictionary = StoryData.STEPS[index]
		_grant(step.when)
		index += 1
		if index < StoryData.STEPS.size():
			GameState.set_objective(StringName(StoryData.STEPS[index].id))
		for action: Array in step.get("then", []):
			# Skipped steps must not replay their world noises: the Listener would
			# go and investigate sounds that happened "in the past".
			if String(action[0]) not in ["listener_hear", "noise", "line"]:
				_run(action)
	_reset_step_clock()
	_eval_tasks()
	# Doors the team would have unlocked on the way are unlocked (not opened), so
	# The Listener can follow its route exactly as it could in a real playthrough.
	for door in m.facility.doors:
		if not bool(door.state.get("locked", false)) or bool(door.def.get("sealed", false)):
			continue
		var ok := false
		if door.def.has("key"):
			ok = GameState.has_item(StringName(door.def.key))
		elif bool(door.def.get("power", false)):
			ok = GameState.flag(&"power")
		elif door.def.has("flag"):
			ok = GameState.flag(StringName(door.def.flag))
		if ok:
			door.state.locked = false
			door.apply_state(true)
	# Put the team at the newest checkpoint reached.
	for rec in m.session.all_records():
		m._place(rec, String(GameState.data.checkpoint))
	# ...and an awake Listener at its current lair, as after a checkpoint restore, rather
	# than walking in from the station's far end straight through the team's spawn.
	var l: ListenerAI = m.listener
	if l != null and l.state != ListenerAI.State.DORMANT:
		l.global_position = l._snap(m.facility.marker(l.lair_marker))
		l._last_pos = l.global_position
		l._enter(ListenerAI.State.PATROL)


func _grant(cond: Array) -> void:
	match String(cond[0]):
		"item":
			if not GameState.has_item(StringName(cond[1])):
				GameState.add_item(StringName(cond[1]))
		"flag":
			GameState.set_flag(StringName(cond[1]))
			# Levers that own the flag should look thrown as well.
			for it: Interactable in m.facility.items.values():
				if String(it.def.get("flag", "")) == String(cond[1]) and it.state.has("on"):
					it.state.on = true
					it.apply_state(true)
		"found":
			GameState.mark_found(StringName(cond[1]))
		"open":
			var d: Interactable = m.facility.items.get(StringName(cond[1]))
			if d != null:
				d.state.locked = false
				d.state.open = true
				d.apply_state(true)
		"any":
			_grant(cond[1])
		"all":
			for i in range(1, cond.size()):
				_grant(cond[i])


func poke() -> void:
	_poll = 0.0


func save() -> Dictionary:
	return {"index": index}


func load_save(d: Dictionary) -> void:
	index = int(d.get("index", 0))
	_reset_step_clock()
	if index >= 0 and index < StoryData.STEPS.size():
		GameState.set_objective(StringName(StoryData.STEPS[index].id))
	# Listener settings that outlive a checkpoint (lair, tuning) are not part of its
	# own save: replay them from the steps already completed. Runs before
	# ListenerAI.load_save, so the lair is in place when it respawns.
	for i in mini(index, StoryData.STEPS.size()):
		for action: Array in StoryData.STEPS[i].get("then", []):
			if String(action[0]) in ["listener_lair", "listener_tune"]:
				_run(action)
	_eval_tasks()


func _reset_step_clock() -> void:
	_step_time = 0.0
	_hints_sent = 0


func _physics_process(delta: float) -> void:
	if index < 0 or ending_running:
		return
	_step_time += delta
	_poll -= delta
	if _poll > 0.0:
		return
	_poll = 0.25
	# A step may already be satisfied when it becomes current; advance through all of them.
	while index < StoryData.STEPS.size() and _satisfied(StoryData.STEPS[index].when):
		var step: Dictionary = StoryData.STEPS[index]
		index += 1
		_reset_step_clock()
		if index < StoryData.STEPS.size():
			GameState.set_objective(StringName(StoryData.STEPS[index].id))
		for action: Array in step.get("then", []):
			_run(action)
	_eval_tasks()
	_tick_hints()
	for beat: Dictionary in StoryData.BEATS:
		var flag := StringName("beat_" + String(beat.id))
		if not GameState.flag(flag) and _satisfied(beat.when):
			GameState.set_flag(flag)
			for action: Array in beat.get("then", []):
				_run(action)


## Evaluates the current objective group's task conditions and replicates the result
## (GameState.data.tasks, only when it changes). Display only: never drives progression.
func _eval_tasks() -> void:
	var out: Array = []
	if index >= 0 and index < StoryData.STEPS.size():
		for t: Array in StoryData.tasks_for(StoryData.STEPS[index].id):
			out.append(_satisfied(t[1]))
	GameState.set_tasks(out)


func _number(src: Array) -> int:
	match String(src[0]):
		"item":
			return GameState.item_count(StringName(src[1]))
		"state":
			var o: Interactable = m.facility.items.get(StringName(src[1]))
			return int(o.state.get(String(src[2]), 0)) if o != null else 0
	return 0


## Progressive hints for the current objective (see StoryData "hints").
func _tick_hints() -> void:
	if index >= StoryData.STEPS.size():
		return
	var hints: Array = StoryData.STEPS[index].get("hints", [])
	if _hints_sent >= hints.size():
		return
	var due: float = float(hints[_hints_sent][0])
	if _hint_delay > 0.0:
		due = _hint_delay * (_hints_sent + 1)
	if _step_time < due:
		return
	var line_id := String(hints[_hints_sent][1])
	_hints_sent += 1
	m.subtitle(StringName(line_id))
	m.event_all(&"hint", {"id": line_id, "n": _hints_sent,
		"text": String(Lore.LINES.get(line_id, {}).get("text", ""))})


func _living_records() -> Array:
	var out: Array = []
	for rec in m.session.all_records():
		if rec.alive():
			out.append(rec)
	return out


func _satisfied(cond: Array) -> bool:
	match String(cond[0]):
		"zone":
			for rec: PlayerRecord in _living_records():
				if String(rec.zone) == String(cond[1]):
					return true
			return false
		"room":
			for rec: PlayerRecord in _living_records():
				if m.facility.room_name_at(rec.pos) == String(cond[1]):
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
		"any":
			for i in range(1, cond.size()):
				if _satisfied(cond[i]):
					return true
			return false
		"all":
			for i in range(1, cond.size()):
				if not _satisfied(cond[i]):
					return false
			return true
		"stepdone":
			var si := StoryData.index_of(cond[1])
			return si >= 0 and si < index
		"state_ge":
			return _number(["state", cond[1], cond[2]]) >= int(cond[3])
		"sum_ge":
			var total := 0
			for i in range(2, cond.size()):
				total += _number(cond[i])
			return total >= int(cond[1])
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
		"unflag":
			GameState.set_flag(StringName(action[1]), false)
		"listener_route":
			m.listener.set_route(String(action[1]))
			# Already awake: head for the new route now instead of finishing the old leg.
			if m.listener.state == ListenerAI.State.PATROL:
				m.listener._enter(ListenerAI.State.PATROL)
		"listener_lair":
			m.listener.lair_marker = String(action[1])
		"listener_tune":
			var tune: Dictionary = action[1]
			for key: String in tune:
				if key in m.listener:
					m.listener.set(key, tune[key])
		"listener_dormant":
			m.listener.go_dormant()
		"listener_hear":
			var it: Interactable = m.facility.items.get(StringName(action[1]))
			if it != null:
				m.emit_noise(it.global_position, 1.0, &"machine", -1)
		"noise":
			var src: Interactable = m.facility.items.get(StringName(action[1]))
			if src != null:
				m.emit_noise(src.global_position, float(action[3]) if action.size() > 3 else 1.0, StringName(action[2]), -1)
		"world":
			var obj: Interactable = m.facility.items.get(StringName(action[1]))
			if obj != null:
				obj.state[String(action[2])] = action[3]
				m.push_world(obj)
		"finish":
			m.finish(String(action[1]))


## Plays one of StoryData.ENDINGS (lines, world changes, waits) and finishes the match.
## Called by the decision console once the team has committed to a choice.
func run_ending(ending: String) -> void:
	if ending_running or not StoryData.ENDINGS.has(ending):
		return
	ending_running = true
	m.session.log_line("ending chosen: %s" % ending)
	for action: Array in StoryData.ENDINGS[ending]:
		if String(action[0]) == "wait":
			await get_tree().create_timer(float(action[1])).timeout
		else:
			_run(action)
