class_name ServerMatch
extends Node3D
## The authoritative match simulation (dedicated server only): validated player
## movement, footstep noise, interactions, thrown distractions, downed / revive,
## checkpoints, team failure and state replication to clients.

const GRAVITY := 9.8
const QUICK_MESSAGES := 8

var session: ServerSession
var facility: Facility
var listener: ListenerAI
var story: StoryDirector
var scares: ScareDirector
var debug_listener := false

var _snap_accum := 0.0
var _projectiles: Array[Dictionary] = []
var _decoys: Array[Dictionary] = []
var _holds: Dictionary = {}          # slot -> {id, arg, end, pos}
var _dirty_players: Dictionary = {}  # slot -> true
var _next_obj_id := 1
var _checkpoint: Dictionary = {}
var _failing := false
var _revive_noise := 0.0
var _progress_push := 0.0
var _ready_for_players := false


func now() -> float:
	return Time.get_ticks_msec() / 1000.0


# --- start-up -------------------------------------------------------------------------
func begin(load_save: bool) -> void:
	debug_listener = Config.cmd_args().has("debug-listener")
	GameState.reset()
	NoiseManager.clear()
	facility = Facility.new()
	facility.name = "Facility"
	add_child(facility)
	facility.build(false)
	facility.bake_navigation()
	NoiseManager.space_owner = self
	NoiseManager.noise_emitted.connect(_on_noise)
	listener = ListenerAI.new()
	listener.name = "Listener"
	add_child(listener)
	listener.setup(self, facility)
	story = StoryDirector.new()
	story.name = "Story"
	add_child(story)
	story.setup(self)
	scares = ScareDirector.new()
	scares.name = "Scares"
	add_child(scares)
	scares.setup(self)
	for rec in session.all_records():
		_init_loadout(rec)
		_place(rec, "start")
	var save: Dictionary = SaveManager.load_json(_save_name()) if load_save else {}
	if not save.is_empty():
		_checkpoint = save
		_restore_checkpoint(false)
		session.log_line("continued from checkpoint '%s'" % GameState.data.checkpoint)
	else:
		story.start()
		make_checkpoint("start", false)
		var dbg := Config.cmd_args()
		if dbg.has("start"):
			story.debug_jump(String(dbg.start))
		if dbg.has("listener-off"):
			listener.disabled = true
			listener.go_dormant()
	# Let physics + navigation register everything before players are let in.
	await get_tree().physics_frame
	await get_tree().physics_frame
	_ready_for_players = true
	for rec in session.connected_records():
		_send_full_state(rec)


func _init_loadout(rec: PlayerRecord) -> void:
	rec.state = Config.PState.NORMAL
	rec.downs = 0
	rec.hidden_in = &""
	rec.distractions = Config.start_distractions
	rec.decoys = 0
	rec.medkits = 1
	match rec.role:
		Config.Role.OPERATIVE:
			rec.distractions += Config.operative_bonus_distractions
			rec.decoys = 1
		Config.Role.MEDIC:
			rec.medkits = 2


func _place(rec: PlayerRecord, checkpoint: String) -> void:
	rec.pos = facility.spawn_point(checkpoint, rec.slot)
	rec.move_budget = 1.5
	rec.step_accum = 0.0
	rec.speed = 0.0
	rec.last_move_msec = Time.get_ticks_msec()
	rec.zone = facility.zone_at(rec.pos)


func _send_full_state(rec: PlayerRecord) -> void:
	if not rec.connected:
		return
	var players := {}
	for r in session.all_records():
		players[r.slot] = r.to_public()
		players[r.slot]["pos"] = r.pos
		players[r.slot]["yaw"] = r.yaw
	Net.s_game_state.rpc_id(rec.peer_id, GameState.snapshot())
	Net.s_match_start.rpc_id(rec.peer_id, {
		"slot": rec.slot, "pos": rec.pos, "yaw": rec.yaw, "players": players,
		"world": facility.dump_states(), "solo": session.solo,
		"listener_active": listener.state != ListenerAI.State.DORMANT,
	})


# --- players joining / leaving ----------------------------------------------------------
func on_player_joined(rec: PlayerRecord, reconnect: bool) -> void:
	if not reconnect:
		_init_loadout(rec)
		_place(rec, String(GameState.data.checkpoint) if GameState.data.checkpoint != "" else "start")
	rec.last_move_msec = Time.get_ticks_msec()
	rec.move_budget = 1.5
	if _ready_for_players:
		_send_full_state(rec)
	mark_player(rec)
	event_all(&"notify", {"text": "%s %s." % [rec.name, "reconnected" if reconnect else "joined"]})


func on_player_disconnected(rec: PlayerRecord) -> void:
	_cancel_revive_by(rec)
	_holds.erase(rec.slot)
	mark_player(rec)
	event_all(&"notify", {"text": "%s lost connection." % rec.name})
	_check_team_fail()


func on_player_removed(rec: PlayerRecord) -> void:
	_cancel_revive_by(rec)
	if rec.hidden_in != &"":
		leave_hiding(rec)
	if rec.reviver >= 0:
		var rv: PlayerRecord = session.records.get(rec.reviver)
		if rv != null:
			rv.reviving = -1
	for peer_id: int in session.live_peers():
		Net.s_event.rpc_id(peer_id, &"player_removed", {"slot": rec.slot, "name": rec.name})
	_check_team_fail.call_deferred()


# --- replication helpers -------------------------------------------------------------------
func push_world(item: Interactable) -> void:
	item.apply_state(false)   # the server's own colliders must follow the state too
	for peer_id: int in session.live_peers():
		Net.s_world_state.rpc_id(peer_id, item.id, item.state)


func mark_player(rec: PlayerRecord) -> void:
	_dirty_players[rec.slot] = true


func event_all(ev: StringName, data: Dictionary) -> void:
	for peer_id: int in session.live_peers():
		Net.s_event.rpc_id(peer_id, ev, data)


func event_to(slot: int, ev: StringName, data: Dictionary) -> void:
	var rec: PlayerRecord = session.records.get(slot)
	if rec != null and rec.connected:
		Net.s_event.rpc_id(rec.peer_id, ev, data)


func notify(slot: int, text: String) -> void:
	if slot < 0:
		event_all(&"notify", {"text": text})
	else:
		event_to(slot, &"notify", {"text": text})


func subtitle(line_id: StringName) -> void:
	event_all(&"line", {"id": line_id})


func story_event(_kind: StringName, _value: Variant) -> void:
	if story != null:
		story.poke()


func emit_noise(pos: Vector3, loudness: float, category: StringName, slot: int, surface: StringName = &"") -> void:
	var rec: PlayerRecord = session.records.get(slot)
	if rec != null:
		rec.last_noise_time = now()
	NoiseManager.emit_noise(pos, loudness, category, slot, surface)


func _on_noise(ev: Dictionary) -> void:
	var slim := {"id": ev.id, "pos": ev.pos, "category": ev.category, "radius": ev.radius,
		"slot": ev.slot, "surface": ev.surface, "loudness": ev.loudness}
	for peer_id: int in session.live_peers():
		Net.s_noise.rpc_id(peer_id, slim)


func anyone_near(pos: Vector3, radius: float) -> bool:
	for rec in session.all_records():
		if rec.state < Config.PState.ELIMINATED and rec.pos.distance_to(pos) < radius:
			return true
	return listener != null and listener.state != ListenerAI.State.DORMANT and listener.global_position.distance_to(pos) < radius


# --- movement (client-predicted, server-validated) ----------------------------------------------
func on_move(rec: PlayerRecord, pos: Vector3, yaw: float, pitch: float, flags: int) -> void:
	if not (pos.is_finite() and is_finite(yaw) and is_finite(pitch)):
		return
	if rec.state >= Config.PState.ELIMINATED or _failing:
		return
	rec.yaw = wrapf(yaw, -PI, PI)
	rec.pitch = clampf(pitch, -1.6, 1.6)
	rec.flags = flags & (Config.MF_CROUCH | Config.MF_LIGHT)
	var t := Time.get_ticks_msec()
	var dt := clampf((t - rec.last_move_msec) / 1000.0, 0.0, 0.5)
	rec.last_move_msec = t
	if rec.hidden_in != &"":
		return
	var max_speed := Config.sprint_speed
	if rec.is_down():
		max_speed = Config.downed_speed
	elif rec.state == Config.PState.INJURED:
		max_speed = Config.injured_sprint_speed
	# Token bucket of metres: tolerant of packet bursts, immune to speed hacks.
	# The bucket size scales with the allowed speed so a downed player cannot spend
	# a full sprint-sized burst.
	rec.move_budget = minf(rec.move_budget + max_speed * dt * 1.2, maxf(0.4, max_speed * 0.42))
	var delta := pos - rec.pos
	var dist := Vector2(delta.x, delta.z).length()
	if dist > rec.move_budget or not facility.is_walkable(pos) or _blocked(rec.pos, pos) or not _vertical_ok(rec, pos.y, t):
		_correct(rec)
		return
	if dist < 0.0005 and not rec.airborne and absf(delta.y) < 0.05:
		rec.speed = lerpf(rec.speed, 0.0, 0.35)
		return
	rec.move_budget -= dist
	if dt > 0.0:
		rec.speed = lerpf(rec.speed, minf(dist / dt, max_speed * 1.3), 0.35)
	rec.pos = pos
	if rec.airborne:
		return   # no footsteps in the air; the landing is the noise
	# Footsteps: gait comes from server-measured speed, never from a client claim.
	rec.step_accum += dist
	var gait: StringName = &"walk"
	var step_len := Config.step_len_walk
	if rec.is_down() or (rec.crouching() and rec.speed <= Config.crouch_speed * 1.35):
		gait = &"crouch"
		step_len = Config.step_len_crouch
	elif rec.speed > Config.walk_speed * 1.12:
		gait = &"sprint"
		step_len = Config.step_len_sprint
	if rec.step_accum >= step_len:
		rec.step_accum = 0.0
		emit_noise(rec.pos, 1.0, gait, rec.slot, facility.surface_at(rec.pos))
	var zone := facility.zone_at(rec.pos)
	if zone != rec.zone:
		rec.zone = zone
		story.poke()


## Horizontal wall / door / furniture test at a fixed height: a jumping player gets
## exactly the same answer as a walking one, so nothing can be hopped over.
func _blocked(from: Vector3, to: Vector3) -> bool:
	var a := Vector3(from.x, 0.65, from.z)
	var b := Vector3(to.x, 0.65, to.z)
	if a.is_equal_approx(b):
		return false
	var q := PhysicsRayQueryParameters3D.create(a, b, Config.L_WORLD | Config.L_DOOR | Config.L_PROP)
	return not get_world_3d().direct_space_state.intersect_ray(q).is_empty()


## Server-side jump rules. The client simulates the arc; the server only accepts
## heights and durations a real jump can produce, one jump per landing, and never
## for downed players. A landing registers a noise event The Listener can hear.
func _vertical_ok(rec: PlayerRecord, y: float, t: int) -> bool:
	var bad := y < -0.3 or y > Config.jump_max_height or (rec.is_down() and y > 0.3)
	if not bad and y > 0.12:
		if not rec.airborne:
			if t - rec.land_msec < int(Config.jump_cooldown * 1000.0) - 60:
				bad = true          # bunny-hop spam / hover hack
			else:
				rec.airborne = true
				rec.air_start_msec = t
				rec.peak_y = y
		elif t - rec.air_start_msec > int(Config.jump_max_air_time * 1000.0):
			bad = true              # staying up longer than gravity allows
		rec.peak_y = maxf(rec.peak_y, y)
	elif not bad and rec.airborne:
		rec.airborne = false
		rec.land_msec = t
		if rec.peak_y > 0.3:
			rec.step_accum = 0.0
			emit_noise(Vector3(rec.pos.x, 0.0, rec.pos.z), 1.0, &"land", rec.slot, facility.surface_at(rec.pos))
		rec.peak_y = 0.0
	if bad:
		# Put the player back on the floor where they last legitimately stood.
		rec.airborne = false
		rec.land_msec = t
		rec.peak_y = 0.0
		rec.pos.y = 0.05
	return not bad


func _correct(rec: PlayerRecord) -> void:
	var t := Time.get_ticks_msec()
	if t - rec.correction_sent_msec < 200:
		return
	rec.correction_sent_msec = t
	event_to(rec.slot, &"teleport", {"pos": rec.pos, "correction": true})


func teleport(rec: PlayerRecord, pos: Vector3) -> void:
	rec.pos = pos
	rec.move_budget = 1.5
	rec.step_accum = 0.0
	rec.zone = facility.zone_at(pos)
	event_to(rec.slot, &"teleport", {"pos": pos, "correction": false})


# --- actions --------------------------------------------------------------------------------
func on_action(rec: PlayerRecord, action: StringName, args: Array) -> void:
	if _failing:
		return
	match action:
		&"interact":
			_act_interact(rec, args[0], args[1])
		&"throw":
			_act_throw(rec, args[0])
		&"decoy":
			_act_decoy(rec)
		&"revive":
			_act_revive(rec, args[0], args[1])
		&"call_help":
			if rec.is_down() and now() - rec.last_call_time > 4.0:
				rec.last_call_time = now()
				emit_noise(rec.pos, 1.0, &"call", rec.slot)
				event_all(&"call_help", {"slot": rec.slot, "pos": rec.pos})
		&"ping":
			var p: Vector3 = args[0]
			var kind: int = args[1]
			if p.is_finite() and kind >= 0 and kind < 4 and now() - rec.last_ping_time > 0.6 \
					and rec.state < Config.PState.ELIMINATED and p.distance_to(rec.pos) < 60.0:
				rec.last_ping_time = now()
				event_all(&"ping", {"slot": rec.slot, "pos": p, "kind": kind})
		&"quick_msg":
			var idx: int = args[0]
			if idx >= 0 and idx < QUICK_MESSAGES:
				event_all(&"quick_msg", {"slot": rec.slot, "index": idx})
		&"chat":
			var text := _clean_chat(String(args[0]))
			if text.begins_with("/") and Config.cmd_args().has("test-hooks"):
				_test_hook(rec, text)
			elif text != "":
				event_all(&"chat", {"slot": rec.slot, "text": text})
		&"restart":
			# Only the lobby owner (or a solo player) may send the team back.
			if rec.owner or session.solo:
				force_restart()


## Only reachable when the server was started with --test-hooks (never in production).
func _test_hook(rec: PlayerRecord, cmd: String) -> void:
	match cmd:
		"/down":
			down_player(rec)
		"/checkpoint":
			make_checkpoint(String(GameState.data.checkpoint))
		"/listener_here":
			listener.set_route(listener.route_name if listener.route_name != "" else "admin")
			listener.global_position = listener._snap(rec.pos + Vector3(8, 0, 0))


func _clean_chat(raw: String) -> String:
	var out := ""
	for i in mini(raw.length(), 120):
		var c := raw.unicode_at(i)
		if c >= 32 and c != 127 and c != 91 and c != 93:
			out += raw[i]
	return out.strip_edges()


func _act_interact(rec: PlayerRecord, id: StringName, arg: int) -> void:
	if not rec.alive():
		return
	var item: Interactable = facility.items.get(id)
	if item == null:
		return
	if rec.hidden_in != &"" and rec.hidden_in != id:
		return
	var eye := rec.pos + Vector3.UP * 1.2
	var target := item.global_position + Vector3.UP * 1.0
	if rec.hidden_in == &"":
		if Vector2(eye.x - target.x, eye.z - target.z).length() > Config.interact_range + item.reach_bonus() + 0.6:
			return
		# No reaching through walls.
		var q := PhysicsRayQueryParameters3D.create(eye, target, Config.L_WORLD)
		var hit := get_world_3d().direct_space_state.intersect_ray(q)
		if not hit.is_empty() and (hit.position as Vector3).distance_to(target) > 1.3:
			return
	if not item.can_interact(rec, self):
		return
	var hold := item.hold_time(rec, arg)
	if hold > 0.0:
		_holds[rec.slot] = {"id": id, "arg": arg, "end": now() + hold, "pos": rec.pos}
		event_to(rec.slot, &"hold", {"id": id, "time": hold})
		return
	item.server_interact(rec, arg, self)


func _tick_holds() -> void:
	for slot: int in _holds.keys():
		var h: Dictionary = _holds[slot]
		var rec: PlayerRecord = session.records.get(slot)
		var item: Interactable = facility.items.get(h.id)
		if rec == null or item == null or not rec.alive() or not rec.connected or rec.pos.distance_to(h.pos) > 0.9:
			_holds.erase(slot)
			event_to(slot, &"hold", {"id": h.id, "time": 0.0})
			continue
		if now() >= float(h.end):
			_holds.erase(slot)
			if item.can_interact(rec, self):
				item.server_interact(rec, int(h.arg), self)


func leave_hiding(rec: PlayerRecord) -> void:
	var spot: Interactable = facility.items.get(rec.hidden_in)
	rec.hidden_in = &""
	if spot != null:
		spot.state.occupant = -1
		push_world(spot)
		var out := spot.global_position + spot.global_transform.basis.z * 1.0
		if not facility.is_walkable(out):
			out = spot.global_position
		teleport(rec, Vector3(out.x, 0.05, out.z))
	mark_player(rec)


func _act_throw(rec: PlayerRecord, dir: Vector3) -> void:
	if not rec.alive() or rec.hidden_in != &"" or rec.distractions <= 0:
		return
	if not dir.is_finite() or dir.length_squared() < 0.5:
		return
	dir = dir.normalized()
	rec.distractions -= 1
	mark_player(rec)
	var eye_h := Config.crouch_eye_height if rec.crouching() else Config.eye_height
	var origin := rec.pos + Vector3.UP * eye_h + dir * 0.4
	var p := {"id": _next_obj_id, "pos": origin, "vel": dir * Config.throw_speed + Vector3.UP * 1.5,
		"slot": rec.slot, "bounces": 0, "life": 0.0}
	_next_obj_id += 1
	_projectiles.append(p)
	event_all(&"throw", {"id": p.id, "pos": p.pos, "vel": p.vel, "slot": rec.slot})


func _tick_projectiles(delta: float) -> void:
	var space := get_world_3d().direct_space_state
	for p: Dictionary in _projectiles.duplicate():
		p.life += delta
		p.vel += Vector3.DOWN * GRAVITY * delta
		var next: Vector3 = p.pos + p.vel * delta
		var q := PhysicsRayQueryParameters3D.create(p.pos, next, Config.L_WORLD | Config.L_DOOR | Config.L_CEIL | Config.L_PROP)
		var hit := space.intersect_ray(q)
		if hit.is_empty():
			p.pos = next
			if p.life < 8.0 and (p.pos as Vector3).y > -2.0:
				continue
		else:
			p.pos = (hit.position as Vector3) + (hit.normal as Vector3) * 0.05
			var speed: float = (p.vel as Vector3).length()
			# First impact is the full distraction; bounces are quieter clatter.
			emit_noise(p.pos, 1.0 if p.bounces == 0 else 0.45, &"distraction" if p.bounces == 0 else &"drop", p.slot)
			p.bounces += 1
			p.vel = (p.vel as Vector3).bounce(hit.normal) * 0.35
			if p.bounces < 3 and speed > 3.0:
				continue
		_projectiles.erase(p)
		event_all(&"throw_land", {"id": p.id, "pos": p.pos})


func _act_decoy(rec: PlayerRecord) -> void:
	if not rec.alive() or rec.hidden_in != &"" or rec.decoys <= 0:
		return
	rec.decoys -= 1
	mark_player(rec)
	var d := {"id": _next_obj_id, "pos": rec.pos, "slot": rec.slot, "arm": 4.0, "life": 14.0, "beep": 0.0}
	_next_obj_id += 1
	_decoys.append(d)
	event_all(&"decoy", {"id": d.id, "pos": d.pos, "arm": d.arm, "life": d.life})


func _tick_decoys(delta: float) -> void:
	for d: Dictionary in _decoys.duplicate():
		if d.arm > 0.0:
			d.arm -= delta
			continue
		d.life -= delta
		d.beep -= delta
		if d.beep <= 0.0:
			d.beep = 1.6
			emit_noise(d.pos, 1.0, &"decoy", d.slot)
		if d.life <= 0.0:
			_decoys.erase(d)
			event_all(&"decoy_end", {"id": d.id})


# --- downed / revive ---------------------------------------------------------------------------
## Called by The Listener when it physically reaches a player.
func down_player(rec: PlayerRecord) -> void:
	if not rec.alive():
		return
	if rec.hidden_in != &"":
		leave_hiding(rec)
	_cancel_revive_by(rec)
	_holds.erase(rec.slot)
	rec.downs += 1
	rec.revive_progress = 0.0
	rec.stabilised = false
	if rec.downs >= Config.max_downs:
		_eliminate(rec)
	else:
		rec.state = Config.PState.DOWNED
		rec.bleed = Config.bleedout_time
		event_all(&"downed", {"slot": rec.slot, "pos": rec.pos})
	mark_player(rec)
	_check_team_fail()


func _eliminate(rec: PlayerRecord) -> void:
	rec.state = Config.PState.SPECTATING
	rec.reviver = -1
	event_all(&"eliminated", {"slot": rec.slot, "pos": rec.pos})
	mark_player(rec)


func _act_revive(rec: PlayerRecord, target_slot: int, active: bool) -> void:
	if not active:
		_cancel_revive_by(rec)
		return
	var target: PlayerRecord = session.records.get(target_slot)
	if target == null or target == rec or not rec.alive() or rec.hidden_in != &"":
		return
	if not target.is_down() or (target.reviver >= 0 and target.reviver != rec.slot):
		return
	if rec.pos.distance_to(target.pos) > Config.revive_range + 0.5:
		return
	rec.reviving = target.slot
	target.reviver = rec.slot
	target.state = Config.PState.BEING_REVIVED
	if rec.role == Config.Role.MEDIC:
		# Stabilise: a medic's touch buys extra time even if the revive is interrupted.
		if not target.stabilised:
			target.stabilised = true
			target.bleed = maxf(target.bleed, Config.bleedout_time_stabilised)
	mark_player(target)


func _cancel_revive_by(rec: PlayerRecord) -> void:
	if rec.reviving < 0:
		return
	var target: PlayerRecord = session.records.get(rec.reviving)
	rec.reviving = -1
	if target != null and target.reviver == rec.slot:
		target.reviver = -1
		if target.state == Config.PState.BEING_REVIVED:
			target.state = Config.PState.DOWNED
		target.revive_progress = 0.0
		mark_player(target)


func _tick_survival(delta: float) -> void:
	_revive_noise -= delta
	_progress_push -= delta
	var push := _progress_push <= 0.0
	if push:
		_progress_push = 0.25
	for rec in session.all_records():
		if rec.state == Config.PState.DOWNED:
			rec.bleed -= delta
			if push:
				mark_player(rec)
			if rec.bleed <= 0.0:
				_eliminate(rec)
				_check_team_fail()
		elif rec.state == Config.PState.BEING_REVIVED:
			var helper: PlayerRecord = session.records.get(rec.reviver)
			if helper == null or not helper.alive() or not helper.connected or helper.reviving != rec.slot \
					or helper.pos.distance_to(rec.pos) > Config.revive_range + 0.5:
				if helper != null:
					helper.reviving = -1
				rec.reviver = -1
				rec.state = Config.PState.DOWNED
				rec.revive_progress = 0.0
				mark_player(rec)
				continue
			var t := Config.revive_time_medic if helper.role == Config.Role.MEDIC else Config.revive_time
			rec.revive_progress += delta / t
			if _revive_noise <= 0.0:
				_revive_noise = 1.2
				emit_noise(rec.pos, 1.0, &"revive", helper.slot)
			if push:
				mark_player(rec)
			if rec.revive_progress >= 1.0:
				helper.reviving = -1
				rec.reviver = -1
				rec.revive_progress = 0.0
				# A med kit patches the player up completely; otherwise they stay injured.
				if helper.medkits > 0:
					helper.medkits -= 1
					rec.state = Config.PState.NORMAL
					mark_player(helper)
				else:
					rec.state = Config.PState.INJURED
				event_all(&"revived", {"slot": rec.slot, "by": helper.slot})
				mark_player(rec)


func force_restart() -> void:
	if _failing or not _ready_for_players:
		return
	_failing = true
	event_all(&"team_fail", {})
	await get_tree().create_timer(2.5).timeout
	_restore_checkpoint(true)
	_failing = false


func _check_team_fail() -> void:
	if _failing or not _ready_for_players:
		return
	var anyone_connected := false
	for rec in session.connected_records():
		anyone_connected = true
		if rec.alive():
			return
	if not anyone_connected:
		return
	_failing = true
	session.log_line("team failed; restoring checkpoint '%s'" % String(GameState.data.checkpoint))
	event_all(&"team_fail", {})
	await get_tree().create_timer(4.5).timeout
	_restore_checkpoint(true)
	_failing = false


# --- checkpoints / saving --------------------------------------------------------------------------
func _save_name() -> String:
	return "solo" if session.solo else "session_" + session.session_id.validate_filename()


func make_checkpoint(id: String, announce: bool = true) -> void:
	GameState.data.checkpoint = id
	GameState.dirty = true
	var players: Array = []
	for rec in session.all_records():
		players.append(rec.to_save())
	_checkpoint = {
		"version": 1, "checkpoint": id, "game": GameState.snapshot(),
		"world": _json_keys(facility.dump_states()), "players": players,
		"story": story.save(), "listener": listener.save(), "scares": scares.save(),
	}
	save_to_disk()
	if announce:
		event_all(&"autosave", {"checkpoint": id})


func save_to_disk() -> void:
	if not _checkpoint.is_empty():
		SaveManager.save_json(_save_name(), _checkpoint)


func _json_keys(d: Dictionary) -> Dictionary:
	var out := {}
	for k: Variant in d:
		out[String(k)] = d[k]
	return out


func _restore_checkpoint(announce: bool) -> void:
	var cp: Dictionary = _checkpoint
	GameState.data = (cp.game as Dictionary).duplicate(true)
	GameState.dirty = true
	facility.load_states(cp.world)
	_projectiles.clear()
	_decoys.clear()
	_holds.clear()
	NoiseManager.clear()
	story.load_save(cp.get("story", {}))
	listener.load_save(cp.get("listener", {}))
	scares.load_save(cp.get("scares", {}))
	var saved := {}
	for p: Dictionary in cp.get("players", []):
		saved[String(p.pid)] = p
	for rec in session.all_records():
		var sp: Dictionary = saved.get(rec.pid, {})
		_init_loadout(rec)
		if not sp.is_empty():
			rec.distractions = int(sp.distractions)
			rec.decoys = int(sp.decoys)
			rec.medkits = int(sp.medkits)
		rec.reviver = -1
		rec.reviving = -1
		rec.revive_progress = 0.0
		_place(rec, String(cp.checkpoint))
		mark_player(rec)
	if announce:
		for peer_id: int in session.live_peers():
			Net.s_world_full.rpc_id(peer_id, facility.dump_states())
		for rec in session.connected_records():
			event_to(rec.slot, &"teleport", {"pos": rec.pos, "correction": false})
		event_all(&"checkpoint_restored", {"checkpoint": cp.checkpoint})


## Called by the story when an ending has been chosen and played out.
func finish(ending: String) -> void:
	GameState.data.ending = ending
	GameState.dirty = true
	SaveManager.record_ending(ending)
	SaveManager.delete(_save_name())
	_checkpoint = {}
	event_all(&"ending", {"ending": ending})
	await get_tree().create_timer(60.0).timeout
	session.end_session("match complete")


# --- main loop ---------------------------------------------------------------------------------
func _physics_process(delta: float) -> void:
	if not _ready_for_players:
		return
	GameState.data.time = float(GameState.data.time) + delta
	if not _failing:
		_tick_projectiles(delta)
		_tick_decoys(delta)
		_tick_holds()
		_tick_survival(delta)
	if GameState.dirty:
		GameState.dirty = false
		var snap := GameState.snapshot()
		for peer_id: int in session.live_peers():
			Net.s_game_state.rpc_id(peer_id, snap)
	if not _dirty_players.is_empty():
		for slot: int in _dirty_players:
			var rec: PlayerRecord = session.records.get(slot)
			if rec != null:
				var pub := rec.to_public()
				for peer_id: int in session.live_peers():
					Net.s_player_state.rpc_id(peer_id, slot, pub)
		_dirty_players.clear()
	_snap_accum += delta
	if _snap_accum >= 1.0 / Config.snapshot_hz:
		_snap_accum = 0.0
		_send_snapshots()


func _send_snapshots() -> void:
	var players: Array = []
	for rec in session.all_records():
		players.append([rec.slot, rec.pos, rec.yaw, rec.pitch, rec.flags])
	var t := Time.get_ticks_msec()
	var active := listener.state != ListenerAI.State.DORMANT
	var lst: Array = []
	if active:
		lst = [listener.global_position, listener.yaw, listener.state, listener.current_speed]
		if debug_listener:
			lst.append(listener.target_pos)
			lst.append(listener.alertness)
	for rec in session.connected_records():
		var near := active and (debug_listener or rec.pos.distance_to(listener.global_position) < Config.listener_relevance_range)
		Net.s_snapshot.rpc_id(rec.peer_id, t, players, lst if near else [])
