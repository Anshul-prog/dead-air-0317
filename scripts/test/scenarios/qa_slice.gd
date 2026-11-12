extends "res://scripts/test/scenarios/qa_lib.gd"
## Vertical slice of zones 1-2 with two clients (slot 0 = Technician, slot 1 = Signal Analyst).
## Server: --listener-off
##   entrance -> access card -> checkpoint gate -> lift -> admin (checkpoint+autosave) ->
##   one fuse each -> panel (hold 1.2 s Technician / 3.0 s other; walking away cancels the hold) ->
##   generator -> flags fuses_installed + power for both -> objective advances -> powered door.

var objs: Array[String] = []


func _ready() -> void:
	GameState.objective_changed.connect(func(o: StringName) -> void: objs.append(String(o)))


func _open_or_wait(door: StringName, opener: int) -> void:
	if bot.slot == opener:
		await open_door(door)
	else:
		await check(await bot.wait_until(func() -> bool: return is_open(door), 6.0), "slot %d never saw %s open" % [bot.slot, door])


func _obj_seen(o: String) -> bool:
	return objs.has(o) or String(GameState.data.objective) == o


func run() -> void:
	await join(2)
	var me: int = bot.slot
	var a := 0     # Technician, does the door work
	var b := 1     # Analyst
	await check(int(pl(a).get("role", -1)) == Config.Role.TECHNICIAN and int(pl(b).get("role", -1)) != Config.Role.TECHNICIAN,
		"roles are not what the test needs: %s / %s" % [pl(a).get("role"), pl(b).get("role")])
	var t0 := now_ms()

	# ---- 1. entrance ------------------------------------------------------------------------
	await go([[4, 5]])
	await _open_or_wait(&"door_1", a)
	await go([[4, 6], [4, 7], [4, 9], [6, 9]])
	await sync_all("s1", 2)
	await check(await bot.wait_until(func() -> bool: return _obj_seen("card"), 5.0), "objective never became 'card' (now '%s', seen %s)" % [GameState.data.objective, str(objs)])
	await check(autosaves("reception") >= 1, "no autosave at checkpoint 'reception'")

	# ---- 2. access card ----------------------------------------------------------------------
	if me == a:
		await go([[4, 9], [2, 10]])
		await open_door(&"door_a")
		await go([[2, 11], [2, 12]])
		bot.interact(&"card")
	await check(await bot.wait_until(func() -> bool: return GameState.has_item(&"access_card"), 6.0), "slot %d: access card never appeared in the team inventory" % me)
	await check(await bot.wait_until(func() -> bool: return _obj_seen("gate"), 5.0), "objective never became 'gate' (seen %s)" % str(objs))
	if me == a:
		await go([[2, 11], [2, 10], [4, 9], [6, 9]])
	await sync_all("s2", 2)

	# ---- 3. gate + lift -> admin --------------------------------------------------------------
	await _open_or_wait(&"door_2", a)
	await go([[7, 9], [8, 9], [9, 9]])
	await _open_or_wait(&"door_3", a)
	await go([[10, 9], [11, 9], [12, 9]])
	await _open_or_wait(&"door_4", a)
	await go([[13, 9], [14, 9]])
	await check(await bot.wait_until(func() -> bool: return _obj_seen("fuses"), 6.0), "objective never became 'fuses' (seen %s)" % str(objs))
	await check(String(GameState.data.checkpoint) == "admin", "checkpoint is '%s', expected 'admin'" % GameState.data.checkpoint)
	await check(await bot.wait_until(func() -> bool: return autosaves("admin") >= 1, 4.0), "no autosave event for 'admin'")
	await sync_all("s3", 2)

	# ---- 4. one fuse each ------------------------------------------------------------------------
	if me == a:
		await go([[16, 9]])
		await open_door(&"door_5")
		await go([[16, 8], [16, 7], [16, 6], [15, 5]])
		bot.interact(&"fuse_b")
		await check(await bot.wait_until(func() -> bool: return bool(bot.state_of(&"fuse_b").get("taken", false)), 5.0), "fuse_b not taken")
		await go([[16, 6], [16, 7], [16, 8], [16, 9], [20, 9]])
	else:
		await go([[23, 9]])
		await open_door(&"door_6")
		await go([[23, 8], [23, 7], [23, 6], [24, 6]])
		bot.interact(&"fuse_a")
		await check(await bot.wait_until(func() -> bool: return bool(bot.state_of(&"fuse_a").get("taken", false)), 5.0), "fuse_a not taken")
		await go([[23, 6], [23, 7], [23, 8], [23, 9], [20, 9]])
	await check(await bot.wait_until(func() -> bool: return GameState.item_count(&"fuse") == 2, 5.0), "slot %d: fuse count is %d, expected 2" % [me, GameState.item_count(&"fuse")])
	await sync_all("s4", 2)

	# ---- 5. powered door is locked before power; then the fuse panel ----------------------------
	if me == b:
		await go([[26, 9]])
		bot.interact(&"door_b")
		await bot.wait(1.2)
		await check(not is_open(&"door_b"), "powered door_b opened before power was restored")
		await go([[20, 9]])
	await sync_all("s5", 2)
	await go([[20, 10], [20, 11], [20, 12]])
	await _open_or_wait(&"door_7", a)
	await go([[19, 12], [18, 12], [15, 12]])
	await go([[14, 11]] if me == a else [[14, 13]])
	await sync_all("s6", 2)
	var panel_ok := true
	# 5a. Analyst starts the 3 s hold and walks away: cancelled, nothing consumed.
	if me == b:
		bot.interact(&"fuse_panel")
		await check(await bot.wait_until(func() -> bool: return holds_with_time(3.0) >= 1, 3.0), "no 3.0 s hold event for the non-Technician (events: %s)" % str(bot.events.slice(-4)))
		await bot.wait(0.8)
		var zero_before := holds_with_time(0.0)
		await bot.walk_to(bot.cell(16, 13), 4.0)
		await check(await bot.wait_until(func() -> bool: return holds_with_time(0.0) > zero_before, 3.0), "walking away did not cancel the hold")
		await bot.wait(3.5)
		await check(int(bot.state_of(&"fuse_panel").get("fuses", -1)) == 0 and GameState.item_count(&"fuse") == 2, "cancelled hold still installed a fuse")
		await bot.walk_to(bot.cell(14, 13), 4.0)
	await sync_all("s7", 2)
	await check(int(bot.state_of(&"fuse_panel").get("fuses", -1)) == 0, "slot %d: panel has fuses after a cancelled hold" % me)
	# 5b. Technician: 1.2 s
	var took_a := -1.0
	var took_b := -1.0
	if me == a:
		var t := now_ms()
		bot.interact(&"fuse_panel")
		await check(await bot.wait_until(func() -> bool: return holds_with_time(1.2) >= 1, 3.0), "no 1.2 s hold event for the Technician")
		await check(await bot.wait_until(func() -> bool: return int(bot.state_of(&"fuse_panel").get("fuses", 0)) == 1, 4.0), "Technician install never completed")
		took_a = (now_ms() - t) / 1000.0
		await check(took_a > 1.0 and took_a < 2.4, "Technician install took %.2f s (expected about 1.2)" % took_a)
	await sync_all("s8", 2)
	await check(int(bot.state_of(&"fuse_panel").get("fuses", -1)) == 1 and GameState.item_count(&"fuse") == 1, "slot %d: after one install panel=%s fuses=%d" % [me, str(bot.state_of(&"fuse_panel")), GameState.item_count(&"fuse")])
	# 5c. Analyst: 3.0 s
	if me == b:
		var t := now_ms()
		bot.interact(&"fuse_panel")
		await check(await bot.wait_until(func() -> bool: return int(bot.state_of(&"fuse_panel").get("fuses", 0)) == 2, 6.0), "Analyst install never completed")
		took_b = (now_ms() - t) / 1000.0
		await check(took_b > 2.7 and took_b < 4.6, "Analyst install took %.2f s (expected about 3.0)" % took_b)
	await check(await bot.wait_until(func() -> bool: return flag_set(&"fuses_installed"), 8.0), "slot %d: flag fuses_installed not set" % me)
	await check(await bot.wait_until(func() -> bool: return _obj_seen("generator"), 5.0), "objective never became 'generator' (seen %s)" % str(objs))
	await check(GameState.item_count(&"fuse") == 0, "fuses left over: %d" % GameState.item_count(&"fuse"))
	await check(not flag_set(&"power"), "power flag set before the generator was started")
	await sync_all("s9", 2)

	# ---- 6. generator ----------------------------------------------------------------------------------
	await go([[18, 12], [19, 12], [20, 12], [20, 13]])
	await _open_or_wait(&"door_8", a)
	await go([[20, 14], [20, 15], [24, 15]])
	await _open_or_wait(&"door_9", a)
	await go([[24, 14], [24, 13]])
	if me == a:
		await go([[26, 12]])
		bot.interact(&"generator")
	await check(await bot.wait_until(func() -> bool: return flag_set(&"power"), 6.0), "slot %d: flag power not set after the generator" % me)
	await check(bool(bot.state_of(&"generator").get("on", false)), "slot %d: generator not shown as running" % me)
	await check(await bot.wait_until(func() -> bool: return _obj_seen("restricted"), 6.0), "objective never became 'restricted' (seen %s)" % str(objs))
	await check(await bot.wait_until(func() -> bool: return autosaves("power") >= 1, 4.0), "no autosave event for 'power'")
	await check(String(GameState.data.checkpoint) == "power", "checkpoint is '%s', expected 'power'" % GameState.data.checkpoint)
	await sync_all("s10", 2)

	# ---- 7. powered door opens --------------------------------------------------------------------------
	await go([[24, 13], [24, 14], [24, 15], [20, 15], [20, 14], [20, 13], [20, 9], [26, 9]])
	await _open_or_wait(&"door_b", b)
	await sync_all("s11", 2)
	await check(not saw_state(me, PS.DOWNED) and corrections() == 0, "slot %d: %d movement corrections during honest play" % [me, corrections()])
	detail = "slot %d; full zone 1-2 chain in %.0f s; objectives %s; Technician hold %.2f s, Analyst hold %.2f s%s" % [
		me, (now_ms() - t0) / 1000.0, str(objs), took_a, took_b, "" if panel_ok else " (!)"]
