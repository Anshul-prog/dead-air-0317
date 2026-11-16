extends "res://scripts/test/scenarios/qa_lib.gd"
## Listener fairness regression with the new AI (smart search, escalation, distraction memory).
## Server: --start=fuses --debug-listener --test-hooks. part=
##   quiet    (2 bots) slot 1 stands silent in the storage room; slot 0 throws distractions
##            down the corridor every ~18 s for 60 s. The Listener's target (INVESTIGATE /
##            HUNT / LISTEN) must never be within 3 m of the silent player, who is never touched.
##   hidden   (2 bots) slot 1 hides in the storage locker; after > 4 s of silence slot 0
##            throws a distraction to the corridor end right outside. The Listener must check
##            the locker (come within 3 m of it) and not attack the silent hidden player.
##   escalate (1 bot) time from a single impact to HUNT vs from three impacts 1.2 s apart.

const STORAGE_SPOT := Vector3(45.0, 0.05, 11.0)    # cell (22,5): storage room, NW corner
const LOCKER_FRONT := Vector3(51.3, 0.05, 14.2)    # in front of hide_storage

var _mon := {"on": false, "quiet": 1, "closest_target": 999.0, "closest": 999.0, "states": {}, "anchor": Vector3.ZERO}


func _physics_process(_d: float) -> void:
	if not bool(_mon.on) or l_state() < 0:
		return
	var st := l_state()
	_mon.states[l_state_name()] = true
	var q: Vector3 = _mon.anchor if _mon.anchor != Vector3.ZERO else ppos(int(_mon.quiet))
	_mon.closest = minf(float(_mon.closest), flat(l_pos(), q))
	if st == LS.INVESTIGATE or st == LS.HUNT or st == LS.LISTEN:
		var t := l_target()
		if t.x > -900:
			_mon.closest_target = minf(float(_mon.closest_target), flat(t, q))


func run() -> void:
	match part():
		"quiet":
			await _quiet()
		"hidden":
			await _hidden()
		"escalate":
			await _escalate()


func _attacked(slot: int) -> bool:
	for e: Array in bot.events:
		if e[0] == &"listener_attack" and int((e[1] as Dictionary).get("slot", -1)) == slot:
			return true
	return saw_state(slot, PS.DOWNED)


# ------------------------------------------------------------------------------------------------
func _quiet() -> void:
	await join(2)
	var me: int = bot.slot
	await bot.wait(1.0)
	if me == 1:
		await go([[17, 9], [23, 9]])
		await open_door(&"door_6")
		await go([[23, 8], [23, 7]], 2.0, true)
		await bot.walk_to(STORAGE_SPOT, 2.0, true)
	else:
		await go([[16, 9]])
	await sync_all("q", 2)
	_mon.on = true
	if me == 0:
		say("/listener_here")
		await check(await bot.wait_until(func() -> bool: return l_state() >= 0, 6.0), "listener never appeared")
		for i in 3:
			# Down the corridor to the west (away from the silent player in the storage room).
			Net.c_throw.rpc_id(1, Vector3(-1, 0.2, 0).normalized() if i % 2 == 0 else Vector3(1, 0.22, 0).normalized())
			await bot.wait(18.0)
		await bot.wait(6.0)
		say("qdone")
	await wait_said("qdone", 90.0)
	_mon.on = false
	note("quiet: closest target to silent player %.1f m, closest body %.1f m, states %s" % [_mon.closest_target, _mon.closest, str(_mon.states.keys())])
	await check(not _attacked(1), "the silent player was attacked")
	await check(float(_mon.closest_target) > 3.0, "the Listener targeted the silent player (target %.1f m from them)" % _mon.closest_target)
	await check(_mon.states.has("INVESTIGATE") or _mon.states.has("HUNT") or _mon.states.has("SEARCH"), "the Listener never investigated anything (%s)" % str(_mon.states.keys()))
	detail = "slot %d; 60 s of noise elsewhere: target never nearer than %.1f m, body never nearer than %.1f m to the silent player; states %s" % [me, _mon.closest_target, _mon.closest, str(_mon.states.keys())]


# ------------------------------------------------------------------------------------------------
func _hidden() -> void:
	await join(2)
	var me: int = bot.slot
	await bot.wait(1.0)
	if me == 1:
		await go([[17, 9], [23, 9]])
		await open_door(&"door_6")
		await go([[23, 8], [23, 7]], 2.0, true)
		await bot.walk_to(LOCKER_FRONT, 1.5, true)
		bot.interact(&"hide_storage")
		await check(await bot.wait_until(func() -> bool: return String(pl(1).get("hidden", "")) == "hide_storage", 4.0), "could not hide: %s" % str(pl(1)))
	else:
		await go([[18, 9]], 3.0, true)
	await sync_all("h", 2)
	await bot.wait(5.5)                     # > 4 s of silence since the locker closed
	_mon.anchor = Vector3(51.5, 0, 15.5)    # the locker
	_mon.on = true
	if me == 0:
		say("/listener_here")
		await check(await bot.wait_until(func() -> bool: return l_state() >= 0, 6.0), "listener never appeared")
		await bot.wait(0.5)
		Net.c_throw.rpc_id(1, Vector3(1, 0.25, 0).normalized())   # lands at the corridor end, outside the storage room
	var t0 := now_ms()
	while now_ms() - t0 < 45000 and not _attacked(1):
		await bot.wait(0.2)
	_mon.on = false
	note("hidden: closest Listener approach to the locker %.2f m, states %s, impacts %s" % [_mon.closest, str(_mon.states.keys()), str(bot.noises_of(&"distraction").map(func(n: Dictionary) -> Vector3: return n.pos))])
	await check(not _attacked(1), "the Listener attacked the silent hidden player")
	await check(float(_mon.closest) < 3.0, "the Listener never checked the locker (closest %.1f m) - case not exercised" % _mon.closest)
	await check(pstate(1) == PS.NORMAL or pstate(1) == PS.DISCONNECTED, "hidden player's state %d" % pstate(1))
	detail = "slot %d; Listener checked the locker (closest %.2f m) and left the silent hidden player alone; states %s" % [me, _mon.closest, str(_mon.states.keys())]


# ------------------------------------------------------------------------------------------------
func _time_to_hunt(throws: int, limit: float) -> float:
	var first := -1
	for i in throws:
		Net.c_throw.rpc_id(1, Vector3(1, 0.12, 0).normalized())
		if i == 0:
			await bot.wait_until(func() -> bool: return bot.count_events(&"throw_land") > 0, 4.0)
			first = now_ms()
		if i < throws - 1:
			await bot.wait(1.2)
	if first < 0:
		first = now_ms()
	var ok: bool = await bot.wait_until(func() -> bool: return l_state() == LS.HUNT, limit)
	return (now_ms() - first) / 1000.0 if ok else 999.0


func _escalate() -> void:
	await join(1, Config.Role.OPERATIVE)
	await bot.wait(1.0)
	await check(int(bot.my().get("distractions", 0)) >= 4, "need 4 distractions, have %d" % int(bot.my().get("distractions", 0)))
	say("/listener_here")
	await check(await bot.wait_until(func() -> bool: return l_state() >= 0, 6.0), "listener never appeared")
	await bot.wait(1.0)
	var lands0: int = bot.count_events(&"throw_land")
	var single := await _time_to_hunt(1, 20.0)
	note("single impact -> HUNT: %s s (states seen until now: %s)" % [single, l_state_name()])
	# Let it calm down completely before the second measurement.
	await check(await bot.wait_until(func() -> bool: return l_state() == LS.PATROL and l_alert() < 0.02, 90.0), "Listener never calmed down (state %s alert %.2f)" % [l_state_name(), l_alert()])
	await bot.wait(1.0)
	say("/listener_here")
	await bot.wait(1.5)
	var multi := await _time_to_hunt(3, 20.0)
	note("three impacts -> HUNT: %s s" % multi)
	await bot.wait(4.0)
	await check(bot.count_events(&"throw_land") >= lands0 + 4, "throws did not land")
	await check(multi < 900.0, "three impacts in 2.4 s never made it HUNT")
	await check(multi < single, "repeated noise did not escalate faster (single %.1f s, repeated %.1f s)" % [single, multi])
	print("ESCALATE single=%.2f repeated=%.2f" % [single, multi])
	detail = "single impact -> HUNT %s; three impacts -> HUNT in %.1f s" % ["never (20 s)" if single > 900.0 else "%.1f s" % single, multi]
