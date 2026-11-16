class_name ScareDirector
extends Node
## Server-authored scares (data: ScareData.SCARES). Triggers are evaluated against the
## authoritative state on a slow poll; pacing decides whether an eligible scare may play
## now; the result is broadcast as a "scare" event (event_all / event_to). Clients only
## render it - there is no client->server path into this node.
##
## Phantom scares (sounds, figures, lights) register NO NoiseManager event: they are not
## real sounds in the world and The Listener cannot hear them. Two kinds touch the real
## world: "door_creak" opens a real (closed, unlocked) door through Door.force_open, which
## makes the door's normal noise; "lure" emits a genuine world noise at an authored cell.
## Neither ever closes or locks anything.

const POLL := 0.5
const MIN_GAP := 25.0          # seconds between any two scares
const STRONG_GAP := 120.0      # seconds between two strong jumpscares
const RESTORE_QUIET := 4.0     # nothing right after a checkpoint restore
const TENSION_MAX := 0.5       # above this the real monster is the scare: no authored ones
const CALM_FOR_STRONG := 12.0  # seconds of calm (tension < CALM_LEVEL) before a strong one
const CALM_LEVEL := 0.2
const TENSION_DECAY := 0.025   # per second
const NOISE_MIN_DIST := 5.0    # a lure noise never lands this close to a living player
const DOOR_CLEAR := 4.0        # a door only creaks open with nobody this close
const COOLDOWN: Dictionary = {
	"object": 40.0, "audio": 35.0, "visual": 45.0, "whisper": 60.0, "light": 70.0,
	"door": 80.0, "threat": 60.0, "lure": 100.0,
}
const CHAPTER_ZONE: Dictionary = {
	StoryData.CH_REC: "entrance", StoryData.CH_ADM: "admin", StoryData.CH_RES: "research",
	StoryData.CH_SIG: "signal", StoryData.CH_BRO: "chamber",
}
## Noise categories that raise tension (footsteps do not: walking is not an event).
const TENSION_NOISE: Dictionary = {
	&"sprint": 0.03, &"land": 0.05, &"door": 0.06, &"door_locked": 0.04, &"distraction": 0.1,
	&"decoy": 0.1, &"drop": 0.1, &"machine": 0.12, &"generator": 0.12, &"call": 0.15,
	&"downed": 0.2, &"revive": 0.08,
}

var m: ServerMatch
var fired: Dictionary = {}          # id -> true (saved in checkpoints)
var tension := 0.0
var log_fired: Array[String] = []   # for the server log / tests
var _poll := 0.0
var _last_any := -1000.0
var _last_strong := -1000.0
var _last_kind := ""
var _class_time: Dictionary = {}    # cls -> time
var _calm := 0.0
var _hold_until := 0.0
var _chapter := ""
var _chapter_t := 0.0
var _strong_this_visit := false
var _pending: Array[Dictionary] = []   # delayed server-side effects {time, fn}


func setup(p_match: ServerMatch) -> void:
	m = p_match
	NoiseManager.noise_emitted.connect(_on_noise)
	_validate()
	# Dev / test flag: measurements of The Listener alone (no staged noises).
	if Config.cmd_args().has("no-scares"):
		set_physics_process(false)


func now() -> float:
	return Time.get_ticks_msec() / 1000.0


## Authoring check: every position must be a floor cell, every door id real.
func _validate() -> void:
	var ids := {}
	for s: Dictionary in ScareData.SCARES:
		if ids.has(s.id):
			m.session.log_line("scare data warning: duplicate id %s" % s.id)
		ids[s.id] = true
		if not m.facility.is_walkable(m.facility.cell_pos(s.at)):
			m.session.log_line("scare data warning: %s at %s is not walkable" % [s.id, str(s.at)])
		var p: Dictionary = s.get("params", {})
		if p.has("door") and m.facility.items.get(StringName(p.door)) == null:
			m.session.log_line("scare data warning: %s door %s missing" % [s.id, p.door])
		for key: String in ["to", "noise"]:
			if p.has(key) and not m.facility.is_walkable(m.facility.cell_pos(p[key])):
				m.session.log_line("scare data warning: %s %s %s is not walkable" % [s.id, key, str(p[key])])


func save() -> Dictionary:
	return {"fired": fired.keys()}


## Checkpoint restore: fired scares stay fired (the union of the save and what already
## played this session), so a team wipe never replays them.
func load_save(d: Dictionary) -> void:
	for id: Variant in d.get("fired", []):
		fired[String(id)] = true
	_hold_until = now() + RESTORE_QUIET
	_pending.clear()
	tension = 0.3
	_calm = 0.0


func _on_noise(ev: Dictionary) -> void:
	tension = minf(1.0, tension + float(TENSION_NOISE.get(ev.category, 0.0)) * clampf(float(ev.loudness), 0.3, 1.5))


# --- main loop -----------------------------------------------------------------------------
func _physics_process(delta: float) -> void:
	if m == null or m.story == null or m.story.index < 0:
		return
	var t := now()
	for p: Dictionary in _pending.duplicate():
		if t >= float(p.time):
			_pending.erase(p)
			(p.fn as Callable).call()
	_update_tension(delta)
	var ch := StoryData.chapter_for(GameState.objective())
	if ch != _chapter:
		_chapter = ch
		_chapter_t = 0.0
		_strong_this_visit = false
	_chapter_t += delta
	_poll -= delta
	if _poll > 0.0:
		return
	_poll = POLL
	if not _globally_allowed(t):
		return
	var zone := String(CHAPTER_ZONE.get(_chapter, ""))
	for s: Dictionary in ScareData.SCARES:
		var id := String(s.id)
		if fired.has(id) and bool(s.get("once", true)):
			continue
		if String(s.zone) != zone:
			continue   # only the current chapter's scares (no stale ones after a jump / backtrack)
		if _chapter_t < float(s.get("after", 0.0)):
			continue
		if not _pacing_ok(s, t):
			continue
		if String(s.get("scope", "all")) == "player":
			for rec in _living():
				if _sat(s.when, rec) and _safe_for(s, rec) and _fire(s, rec):
					return
		elif _sat(s.when, null) and _safe_for(s, null) and _fire(s, null):
			return


func _update_tension(delta: float) -> void:
	var l := m.listener
	if l != null and l.state != ListenerAI.State.DORMANT:
		var near := 999.0
		for rec in _living():
			near = minf(near, rec.pos.distance_to(l.global_position))
		if l.state == ListenerAI.State.HUNT or l.state == ListenerAI.State.ATTACK:
			tension = maxf(tension, 0.9)
		if near < 10.0:
			tension = minf(1.0, tension + 0.12 * delta)
		elif near < 18.0 and l.state in [ListenerAI.State.INVESTIGATE, ListenerAI.State.SEARCH, ListenerAI.State.LISTEN]:
			tension = minf(1.0, tension + 0.05 * delta)
	tension = maxf(0.0, tension - TENSION_DECAY * delta)
	_calm = _calm + delta if tension < CALM_LEVEL else 0.0


func _globally_allowed(t: float) -> bool:
	if t < _hold_until or m._failing or not m._ready_for_players:
		return false
	if t - _last_any < MIN_GAP:
		return false
	if not m._holds.is_empty():
		return false   # someone is in the middle of a timed puzzle interaction
	if m.listener != null and m.listener.state == ListenerAI.State.ATTACK:
		return false
	if GameState.data.get("ending", "") != "" or m.story.ending_running:
		return false
	return not _living().is_empty()


func _pacing_ok(s: Dictionary, t: float) -> bool:
	if tension >= TENSION_MAX:
		return false
	if String(s.kind) == _last_kind:
		return false   # nothing identical twice in a row
	var cls := String(s.get("cls", s.kind))
	if t - float(_class_time.get(cls, -1000.0)) < float(COOLDOWN.get(cls, 40.0)):
		return false
	if bool(s.get("strong", false)):
		if _strong_this_visit or t - _last_strong < STRONG_GAP or _calm < CALM_FOR_STRONG:
			return false
	return true


## Never for (or near) a downed player.
func _safe_for(s: Dictionary, rec: PlayerRecord) -> bool:
	if rec != null and rec.state > Config.PState.INJURED:
		return false
	if rec != null and rec.hidden_in != &"":
		return false
	var pos := m.facility.cell_pos(s.at)
	for r in m.session.all_records():
		if (r.state == Config.PState.DOWNED or r.state == Config.PState.BEING_REVIVED) \
				and (r.pos.distance_to(pos) < 20.0 or (rec != null and r.pos.distance_to(rec.pos) < 20.0)):
			return false
	return true


func _living() -> Array[PlayerRecord]:
	var out: Array[PlayerRecord] = []
	for rec in m.session.all_records():
		if rec.alive() and rec.connected:
			out.append(rec)
	return out


# --- conditions ----------------------------------------------------------------------------
## StoryData condition syntax plus objective / alone / players_ge. With `rec` set,
## room / zone conditions are about that player only (player-scope scares).
func _sat(cond: Array, rec: PlayerRecord) -> bool:
	match String(cond[0]):
		"any":
			for i in range(1, cond.size()):
				if _sat(cond[i], rec):
					return true
			return false
		"all":
			for i in range(1, cond.size()):
				if not _sat(cond[i], rec):
					return false
			return true
		"objective":
			return String(GameState.objective()) == String(cond[1])
		"players_ge":
			return _living().size() >= int(cond[1])
		"alone":
			if rec == null or _living().size() < 2:
				return false
			for r in _living():
				if r != rec and r.pos.distance_to(rec.pos) < float(cond[1]):
					return false
			return true
		"room":
			if rec != null:
				return m.facility.room_name_at(rec.pos) == String(cond[1])
		"zone":
			if rec != null:
				return String(rec.zone) == String(cond[1])
	return m.story._satisfied(cond)


# --- firing ----------------------------------------------------------------------------------
## Returns true when the scare actually played (or was consumed).
func _fire(s: Dictionary, rec: PlayerRecord) -> bool:
	var kind := String(s.kind)
	var params: Dictionary = (s.get("params", {}) as Dictionary).duplicate(true)
	var at: Array = s.at
	match kind:
		"door_creak":
			var door: Door = m.facility.items.get(StringName(params.get("door", "")))
			if door == null or bool(door.state.open) or bool(door.state.locked) or _player_near(door.global_position, DOOR_CLEAR):
				return false
		"lure":
			var noise_pos := m.facility.cell_pos(params.noise)
			if _player_near(noise_pos, NOISE_MIN_DIST):
				return false
			if _listener_can_hear(noise_pos, String(params.get("cat", "machine")), float(params.get("loud", 0.7))):
				_stage_lure(noise_pos, params)
			else:
				var fb: Dictionary = params.get("fallback", {})
				if fb.is_empty():
					_mark(s, t_now(), kind)
					return true   # consumed: nothing plausible to show
				kind = String(fb.kind)
				params = (fb.get("params", {}) as Dictionary).duplicate(true)
				if fb.has("at"):
					at = fb.at
	var pos := m.facility.cell_pos(at)
	var data := {"id": String(s.id), "kind": kind, "pos": pos, "params": params,
		"strong": bool(s.get("strong", false)), "srv_ms": Time.get_ticks_msec()}
	if params.has("to"):
		data["pos2"] = m.facility.cell_pos(params.to)
	if kind == "lights_out":
		data["room"] = String(params.get("room", ""))
	if kind == "radio":
		data["text"] = String(ScareData.RADIO.get(String(params.get("line", "")), ""))
	if kind == "door_creak" or kind == "door_slam":
		var d: Interactable = m.facility.items.get(StringName(params.get("door", "")))
		if d != null:
			data["pos"] = d.global_position
	if String(s.get("scope", "all")) == "player" and rec != null:
		data["slot"] = rec.slot
		m.event_to(rec.slot, &"scare", data)
	else:
		m.event_all(&"scare", data)
	if kind == "door_creak":
		var door_id := StringName(params.door)
		_later(1.4, func() -> void:
			var door: Door = m.facility.items.get(door_id)
			if door != null and not bool(door.state.open) and not bool(door.state.locked):
				door.force_open(m))
	_mark(s, t_now(), kind)
	m.session.log_line("scare %s (%s) fired%s; tension %.2f" % [s.id, kind,
		(" for slot %d" % rec.slot) if rec != null and String(s.get("scope", "all")) == "player" else "", tension])
	return true


func t_now() -> float:
	return now()


func _mark(s: Dictionary, t: float, kind: String) -> void:
	fired[String(s.id)] = true
	log_fired.append(String(s.id))
	_last_any = t
	_last_kind = String(s.kind) if kind == "" else kind
	_class_time[String(s.get("cls", s.kind))] = t
	var strong := bool(s.get("strong", false))
	if strong:
		_last_strong = t
		_strong_this_visit = true
	tension = minf(1.0, tension + (0.4 if strong else 0.25))
	_calm = 0.0
	# Write-through into the current checkpoint, so a restore (and the next disk save)
	# already knows it played.
	if not m._checkpoint.is_empty():
		m._checkpoint["scares"] = save()


func _later(secs: float, fn: Callable) -> void:
	_pending.append({"time": now() + secs, "fn": fn})


func _player_near(pos: Vector3, radius: float) -> bool:
	for rec in _living():
		if Vector2(rec.pos.x - pos.x, rec.pos.z - pos.z).length() < radius:
			return true
	return false


## Would The Listener, where it is now, actually hear a noise there? (Same maths as its
## own hearing.) Asleep, switched off, hunting or attacking = no.
func _listener_can_hear(pos: Vector3, cat: String, loud: float) -> bool:
	var l := m.listener
	if l == null or l.disabled or l.state in [ListenerAI.State.DORMANT, ListenerAI.State.HUNT, ListenerAI.State.ATTACK]:
		return false
	var ev := {"pos": pos, "radius": float(Config.noise_radius.get(StringName(cat), 6.0)) * clampf(loud, 0.0, 3.0)}
	return NoiseManager.perceived(ev, l.global_position, l.hearing_mult) > 0.0


## A REAL world noise at an authored cell; The Listener reacts through its normal hearing.
func _stage_lure(pos: Vector3, params: Dictionary) -> void:
	var cat := StringName(params.get("cat", "machine"))
	var loud := float(params.get("loud", 0.7))
	var extra := {"linger": float(params.get("linger", 0.0))}
	NoiseManager.emit_noise(pos, loud, cat, -1, &"", extra)
	if int(params.get("repeat", 0)) > 0:
		_later(1.5, func() -> void:
			if not _player_near(pos, NOISE_MIN_DIST):
				NoiseManager.emit_noise(pos, loud, cat, -1, &"", extra))
