extends Node
## Headless automated client used by the multiplayer test-suite (tests/run_tests.py).
## It speaks the real network protocol through the real Net autoload - there is
## no test-only shortcut into the server - and prints one machine-readable line:
##     BOT_RESULT <name> PASS|FAIL <detail>
##
##   godot --headless --path . -- --bot=<scenario> --port=24500 [--host=127.0.0.1]
##         [--name=Bot1] [--id=bot1] [--ticket=...] [--expect=N] [--role=0..3]
##
## Scenarios live in res://scripts/test/scenarios/<scenario>.gd (extends BotScenario).

var args: Dictionary
var bot_name := "Bot"
var client_id := ""
var slot := -1
var welcome: Dictionary = {}
var lobby: Dictionary = {}
var match_data: Dictionary = {}
var in_match := false
var players: Dictionary = {}          # slot -> public dict
var positions: Dictionary = {}        # slot -> Vector3 (from snapshots)
var listener: Array = []              # [pos, yaw, state, speed, (target, alert)]
var listener_seen_msec := 0
var world: Dictionary = {}            # id -> state
var events: Array = []                # [name, data]
var noises: Array[Dictionary] = []
var rejected_reason := ""
var connected := false
var disconnected := false
var pos := Vector3.ZERO
var yaw := 0.0
var flags := Config.MF_LIGHT
var snapshots := 0
var _send_accum := 0.0
var _done := false
var streaming := true                 # send c_move every tick while in a match
# --- QA additions (additive; used by scenarios/qa_*.gd) ---
var snap_players: Dictionary = {}     # slot -> [slot, pos, yaw, pitch, flags] from the latest snapshot
var snap_first_msec := 0
var snap_last_msec := 0
var snap_gap_max_msec := 0
var event_msec: Array[int] = []       # arrival time (ticks msec) of events[i]
var state_history: Dictionary = {}    # slot -> Array of [msec, public state]
var world_msec: Dictionary = {}       # id -> arrival time of the latest world state
var match_starts := 0


func _ready() -> void:
	args = Config.cmd_args()
	bot_name = String(args.get("name", "Bot"))
	client_id = String(args.get("id", bot_name.to_lower()))
	if args.has("latency"):
		Net.sim_latency = float(args.latency)
	if args.has("loss"):
		Net.sim_loss = float(args.loss)
	Net.connected.connect(func() -> void: connected = true)
	Net.connection_failed.connect(func() -> void: disconnected = true)
	Net.disconnected.connect(func() -> void:
		disconnected = true
		connected = false)
	Net.rejected.connect(func(r: String) -> void: rejected_reason = r)
	Net.welcomed.connect(func(s: int, info: Dictionary) -> void:
		slot = s
		welcome = info)
	Net.lobby_updated.connect(func(l: Dictionary) -> void: lobby = l)
	Net.match_started.connect(_on_match)
	Net.snapshot.connect(_on_snapshot)
	Net.world_state.connect(func(id: StringName, st: Dictionary) -> void:
		world[id] = st
		world_msec[id] = Time.get_ticks_msec())
	Net.world_full.connect(func(states: Dictionary) -> void:
		for id: Variant in states:
			world[StringName(id)] = states[id])
	Net.player_state.connect(func(s: int, d: Dictionary) -> void:
		players[s] = d
		_note_state(s, int(d.get("state", -1))))
	Net.noise.connect(func(ev: Dictionary) -> void: noises.append(ev))
	Net.event.connect(_on_event)
	var scenario := String(args.bot)
	var path := "res://scripts/test/scenarios/%s.gd" % scenario
	if not ResourceLoader.exists(path):
		finish(false, "unknown scenario '%s'" % scenario)
		return
	var sc: BotScenario = (load(path) as Script).new()
	sc.bot = self
	add_child(sc)
	# Global watchdog so a hung scenario can never stall the suite.
	get_tree().create_timer(float(args.get("timeout", 90.0))).timeout.connect(func() -> void:
		finish(false, "scenario timed out"))
	await sc.run()
	finish(true, sc.detail)


func finish(ok: bool, detail: String) -> void:
	if _done:
		return
	_done = true
	print("BOT_RESULT %s %s %s" % [bot_name, "PASS" if ok else "FAIL", detail])
	Net.close()
	await get_tree().create_timer(0.1).timeout
	get_tree().quit(0 if ok else 1)


func fail(detail: String) -> void:
	finish(false, detail)


func log_line(msg: String) -> void:
	print("[%s] %s" % [bot_name, msg])


# --- protocol plumbing ---------------------------------------------------------------------
func _on_match(d: Dictionary) -> void:
	match_data = d
	match_starts += 1
	in_match = true
	pos = d.pos
	yaw = float(d.get("yaw", 0.0))
	world.clear()
	for id: Variant in d.world:
		world[StringName(id)] = d.world[id]
	for s: Variant in d.players:
		players[int(s)] = d.players[s]
		_note_state(int(s), int((d.players[s] as Dictionary).get("state", -1)))


func _note_state(s: int, st: int) -> void:
	if not state_history.has(s):
		state_history[s] = []
	var h: Array = state_history[s]
	if h.is_empty() or int(h[-1][1]) != st:
		h.append([Time.get_ticks_msec(), st])


func reset_snap_stats() -> void:
	snapshots = 0
	snap_first_msec = 0
	snap_last_msec = 0
	snap_gap_max_msec = 0


func _on_snapshot(_t: int, plist: Array, lst: Array) -> void:
	snapshots += 1
	var now_msec := Time.get_ticks_msec()
	if snap_first_msec == 0:
		snap_first_msec = now_msec
	elif now_msec - snap_last_msec > snap_gap_max_msec:
		snap_gap_max_msec = now_msec - snap_last_msec
	snap_last_msec = now_msec
	for p: Array in plist:
		positions[int(p[0])] = p[1]
		snap_players[int(p[0])] = p
	listener = lst
	if not lst.is_empty():
		listener_seen_msec = Time.get_ticks_msec()


func _on_event(ev: StringName, d: Dictionary) -> void:
	events.append([ev, d])
	event_msec.append(Time.get_ticks_msec())
	if ev == &"teleport":
		if args.has("verbose"): log_line("teleport %s (was %s)" % [d.pos, pos])
		pos = d.pos


func _physics_process(delta: float) -> void:
	if not in_match or not streaming or not Net.is_online():
		return
	_send_accum += delta
	if _send_accum >= 1.0 / Config.move_send_hz:
		_send_accum = 0.0
		Net.send_move(pos, yaw, 0.0, flags)


# --- helpers for scenarios -------------------------------------------------------------------
func wait(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout


## Polls `cond` until it returns true. Returns false on timeout.
func wait_until(cond: Callable, timeout: float = 10.0) -> bool:
	var t := 0.0
	while t < timeout:
		if cond.call():
			return true
		await get_tree().physics_frame
		t += get_physics_process_delta_time()
	return bool(cond.call())


func connect_and_hello(ticket: String = "", id_override: String = "") -> bool:
	connected = false
	disconnected = false
	rejected_reason = ""
	slot = -1
	welcome = {}
	in_match = false
	var host := String(args.get("host", "127.0.0.1"))
	var port := int(args.get("port", Config.DEFAULT_PORT))
	for attempt in 8:
		Net.connect_to(host, port)
		if await wait_until(func() -> bool: return connected or disconnected, 3.0) and connected:
			break
		Net.close()
		disconnected = false
		await wait(0.5)
	if not connected:
		return false
	var t := ticket if ticket != "" else String(args.get("ticket", ""))
	Net.c_hello.rpc_id(1, t, bot_name, id_override if id_override != "" else client_id, Config.PROTOCOL)
	return await wait_until(func() -> bool: return slot >= 0 or rejected_reason != "" or disconnected, 8.0) and slot >= 0


## Ready up, and (if owner) start once `expect` players are present and ready.
func enter_match(expect: int = 1, role: int = -1) -> bool:
	var r := role if role >= 0 else int(args.get("role", slot % 4))
	Net.c_lobby_set.rpc_id(1, r, true)
	if in_match:
		return true
	var started := false
	var t := 0.0
	while t < 40.0 and not in_match:
		await wait(0.25)
		t += 0.25
		if started or lobby.is_empty():
			continue
		var plist: Array = lobby.get("players", [])
		var ready_n := 0
		var me_owner := false
		for p: Dictionary in plist:
			if bool(p.ready) and bool(p.connected):
				ready_n += 1
			if int(p.slot) == slot and bool(p.owner):
				me_owner = true
		if me_owner and ready_n >= expect and plist.size() >= expect and int(lobby.get("phase", 0)) == ServerSession.Phase.LOBBY:
			Net.c_lobby_start.rpc_id(1)
			started = true
	return in_match


static func cell(cx: int, cz: int) -> Vector3:
	return Vector3((cx + 0.5) * FacilityMap.CELL, 0.05, (cz + 0.5) * FacilityMap.CELL)


## One legal jump on the spot (or drifting by `drift` m/s), simulated like the client does.
func jump(drift: Vector3 = Vector3.ZERO) -> void:
	var vy: float = Config.jump_velocity
	var ground := pos.y
	while Net.is_online():
		var dt := get_physics_process_delta_time()
		vy -= Config.gravity * dt
		pos += Vector3(drift.x * dt, vy * dt, drift.z * dt)
		if pos.y <= ground:
			pos.y = ground
			break
		await get_tree().physics_frame
	await get_tree().physics_frame


## Walk in a straight line to `target` at `speed` m/s (must be an unobstructed line).
func walk_to(target: Vector3, speed: float = 4.0, crouch: bool = false) -> void:
	flags = (flags | Config.MF_CROUCH) if crouch else (flags & ~Config.MF_CROUCH)
	target.y = 0.05
	while pos.distance_to(target) > 0.05 and Net.is_online():
		var before := pos
		var step := speed * get_physics_process_delta_time()
		yaw = atan2(-(target.x - pos.x), -(target.z - pos.z))
		pos = pos.move_toward(target, step)
		await get_tree().physics_frame
		# A server correction (teleport event) moved us: resume from the corrected spot.
		if pos.distance_to(before) > 3.0:
			continue


func walk_cells(cells: Array, speed: float = 4.0, crouch: bool = false) -> void:
	for c: Array in cells:
		await walk_to(cell(int(c[0]), int(c[1])), speed, crouch)


func interact(id: StringName, arg: int = 0) -> void:
	Net.c_interact.rpc_id(1, id, arg)


func state_of(id: StringName) -> Dictionary:
	return world.get(id, {})


func my() -> Dictionary:
	return players.get(slot, {})


func count_events(ev: StringName) -> int:
	var n := 0
	for e: Array in events:
		if e[0] == ev:
			n += 1
	return n


func last_event(ev: StringName) -> Dictionary:
	for i in range(events.size() - 1, -1, -1):
		if events[i][0] == ev:
			return events[i][1]
	return {}


func noises_of(category: StringName, from_slot: int = -99) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for n in noises:
		if n.category == category and (from_slot == -99 or int(n.slot) == from_slot):
			out.append(n)
	return out


func listener_state() -> int:
	return int(listener[2]) if listener.size() >= 3 else -1
