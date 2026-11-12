extends "res://scripts/test/scenarios/qa_lib.gd"
## Hiding. Server: --start=fuses --debug-listener --test-hooks   (2 bots: slot 0 = helper, slot 1 = hider)
##   hider enters locker `hide_office` -> replicated; server ignores its movement / actions while hidden;
##   after >4 s of silence the helper teleports the Listener next to the locker (/listener_here from the
##   cell 8 m west of it); the Listener must not attack the hidden player; hider leaves and can move.

var closest := 999.0
var attacked_hider := false


func _physics_process(_d: float) -> void:
	if bot.in_match and l_state() >= 0:
		closest = minf(closest, flat(l_pos(), Vector3(37.5, 0, 8.5)))


func run() -> void:
	await join(2)
	var me: int = bot.slot
	await check(String(GameState.data.checkpoint) == "admin", "debug start did not reach 'admin'")
	await bot.wait(1.0)
	# ---- walk both into the office (room O) ----------------------------------------------------------------
	await go([[16, 9]])
	if me == 0:
		await open_door(&"door_5")
	else:
		await check(await bot.wait_until(func() -> bool: return is_open(&"door_5"), 6.0), "door_5 never opened")
	await go([[16, 8], [16, 7], [16, 6]])
	if me == 0:
		await go([[14, 4]], 4.0, true)
	else:
		await go([[17, 5], [17, 4]], 4.0, true)
	await sync_all("in", 2)
	var d0 := int(pl(1).get("distractions", -1))

	# ---- hide ------------------------------------------------------------------------------------------------
	if me == 1:
		bot.interact(&"hide_office")
	await check(await bot.wait_until(func() -> bool: return int(bot.state_of(&"hide_office").get("occupant", -1)) == 1, 4.0), "slot %d: locker not shown occupied by slot 1: %s" % [me, str(bot.state_of(&"hide_office"))])
	await check(await bot.wait_until(func() -> bool: return String(pl(1).get("hidden", "")) == "hide_office", 4.0), "slot %d: player 1 not listed as hidden: %s" % [me, str(pl(1))])
	await bot.wait(0.5)
	await check(flat(ppos(1), Vector3(37.5, 0, 8.5)) < 0.8, "slot %d: hidden player's position is %s, not at the locker" % [me, str(ppos(1))])

	# ---- the server ignores a hidden player's movement and other actions ----------------------------------------
	if me == 1:
		var locker: Vector3 = ppos(1)
		bot.pos = bot.cell(16, 6)
		bot.interact(&"door_5")                          # closes it if it were honoured
		Net.c_throw.rpc_id(1, Vector3(1, 0.1, 0))
		await bot.wait(2.0)
		await check(flat(ppos(1), locker) < 0.5, "hidden player moved: now %s (locker %s)" % [str(ppos(1)), str(locker)])
		await check(is_open(&"door_5"), "a hidden player operated another object")
		await check(int(pl(1).get("distractions", -1)) == d0 and bot.count_events(&"throw") == 0, "a hidden player threw something")
		await check(pstate(1) == PS.NORMAL, "state changed to %d" % pstate(1))
		# also keep the hidden spot's noise out of the picture: stay quiet
		bot.pos = locker
	await sync_all("hid", 2)
	await bot.wait(5.0)                                  # > 4 s of silence since entering

	# ---- the Listener arrives on top of the locker ----------------------------------------------------------------
	if me == 0:
		say("/listener_here")
	await check(await bot.wait_until(func() -> bool: return l_state() >= 0, 8.0), "slot %d never saw the Listener" % me)
	var t0 := now_ms()
	while now_ms() - t0 < 18000 and not attacked_hider:
		for e: Array in bot.events:
			if e[0] == &"listener_attack" and int((e[1] as Dictionary).get("slot", -1)) == 1:
				attacked_hider = true
		await bot.wait(0.2)
	note("closest Listener approach to the locker: %.2f m; states now %s; hider state %d" % [closest, l_state_name(), pstate(1)])
	await check(closest < 3.0, "the Listener never came near the locker (closest %.1f m) - test did not exercise the case" % closest)
	await check(not attacked_hider and not saw_state(1, PS.DOWNED), "the Listener attacked a silent hidden player")
	await check(pstate(1) == PS.NORMAL, "hidden player's state is %d" % pstate(1))
	await sync_all("pass", 2)

	# ---- leave -------------------------------------------------------------------------------------------------------
	if me == 1:
		bot.pos = ppos(1)
		bot.interact(&"hide_office")
	await check(await bot.wait_until(func() -> bool: return int(bot.state_of(&"hide_office").get("occupant", 0)) == -1, 4.0), "slot %d: locker still occupied after leaving" % me)
	await check(await bot.wait_until(func() -> bool: return String(pl(1).get("hidden", "x")) == "", 4.0), "slot %d: player 1 still hidden" % me)
	if me == 1:
		var out: Vector3 = bot.cell(17, 4)
		await bot.walk_to(out, 3.0)
		await bot.wait(0.8)
		await check(flat(ppos(1), out) < 0.6, "after leaving, movement is not tracked (server %s, wanted %s)" % [str(ppos(1)), str(out)])
	await bot.wait(1.0)
	detail = "slot %d; Listener passed within %.2f m of the hidden player without attacking; movement ignored while hidden; leave + move works" % [me, closest]
