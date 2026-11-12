extends "res://scripts/test/scenarios/qa_lib.gd"
## Team failure, checkpoint restore, third-down elimination, bleed-out. Two bots, slot 0 = A, 1 = B.
## Server: --start=fuses --listener-off --test-hooks     (/down puts the sender into the downed state)
## --mode=wipe   both down -> team_fail -> checkpoint_restored; world/inventory rolled back
## --mode=downs  A goes down 3 times (B revives it twice) -> eliminated; B alive so no wipe;
##               then B goes down -> wipe -> A (eliminated) is restored too
## --mode=bleed  A downed, nobody helps -> eliminated after the bleed-out time (75 s)

const CP_ADMIN := [[14, 9], [15, 9]]


func _revived_count() -> int:
	return bot.count_events(&"revived")


func run() -> void:
	await join(2)
	var me: int = bot.slot
	await check(String(GameState.data.checkpoint) == "admin", "debug start did not reach 'admin'")
	await bot.wait(1.0)
	match arg("mode", "wipe"):
		"wipe":
			await _wipe(me)
		"downs":
			await _downs(me)
		"bleed":
			await _bleed(me)
		_:
			await check(false, "unknown mode")


func _restored_checks(me: int, what: String) -> void:
	await check(await bot.wait_until(func() -> bool: return bot.count_events(&"checkpoint_restored") > 0, 12.0), "%s: no checkpoint_restored" % what)
	await bot.wait(0.8)
	await check(pstate(0) == PS.NORMAL and pstate(1) == PS.NORMAL, "%s: states after restore are %d / %d" % [what, pstate(0), pstate(1)])
	await check(int(pl(0).get("downs", -1)) == 0 and int(pl(1).get("downs", -1)) == 0, "%s: down counters not reset: %d / %d" % [what, int(pl(0).get("downs", -1)), int(pl(1).get("downs", -1))])
	await check(await bot.wait_until(func() -> bool: return slot_at(0, 14, 9, 1.2) and slot_at(1, 15, 9, 1.2), 4.0), "%s: players not back at the checkpoint: %s / %s" % [what, str(ppos(0)), str(ppos(1))])
	await check(float(pl(me).get("bleed", 0.0)) <= 0.0 or pstate(me) == PS.NORMAL, "bleed state left over")
	await check(bot.pos.distance_to(bot.cell(14 + me, 9)) < 1.5, "%s: bot was not teleported to its checkpoint cell (pos %s)" % [what, str(bot.pos)])


func _wipe(me: int) -> void:
	await go([[16, 9]] if me == 0 else [[20, 9]])
	# world changes AFTER the checkpoint: a door, a fuse
	if me == 0:
		await open_door(&"door_5")
		await go([[16, 8], [16, 7], [16, 6], [15, 5]])
		bot.interact(&"fuse_b")
	await check(await bot.wait_until(func() -> bool: return is_open(&"door_5") and bool(bot.state_of(&"fuse_b").get("taken", false)) and GameState.item_count(&"fuse") == 1, 6.0),
		"slot %d: door_5 / fuse_b changes not visible (open %s taken %s fuse %d)" % [me, str(is_open(&"door_5")), str(bot.state_of(&"fuse_b")), GameState.item_count(&"fuse")])
	await sync_all("w1", 2)
	# A goes down first, B stays up; no wipe yet
	if me == 0:
		say("/down")
	await check(await bot.wait_until(func() -> bool: return pstate(0) == PS.DOWNED, 4.0), "slot %d: A not downed" % me)
	await bot.wait(1.0)
	await check(bot.count_events(&"team_fail") == 0, "team_fail with one player still standing")
	await sync_all("w2", 2)
	if me == 1:
		say("/down")
	await check(await bot.wait_until(func() -> bool: return bot.count_events(&"team_fail") > 0, 5.0), "slot %d: no team_fail after both were down" % me)
	await _restored_checks(me, "wipe")
	await check(not is_open(&"door_5"), "slot %d: door_5, opened after the checkpoint, is still open: %s" % [me, str(bot.state_of(&"door_5"))])
	await check(not bool(bot.state_of(&"fuse_b").get("taken", true)), "slot %d: fuse_b still taken after the restore" % me)
	await check(GameState.item_count(&"fuse") == 0, "slot %d: fuse count %d after the restore (should be rolled back to 0)" % [me, GameState.item_count(&"fuse")])
	await check(String(GameState.data.objective) == "fuses" and String(GameState.data.checkpoint) == "admin", "objective/checkpoint now %s/%s" % [GameState.data.objective, GameState.data.checkpoint])
	# movement works after the rollback
	await bot.walk_to(bot.pos + Vector3(2, 0, 0), 3.0)
	await bot.wait(0.6)
	await check(slot_at(me, 15 + me, 9, 1.5) or flat(ppos(me), bot.pos) < 0.6, "slot %d: movement not tracked after restore (server %s bot %s)" % [me, str(ppos(me)), str(bot.pos)])
	# one correction is benign: a c_move sent before the teleport event arrived is stale and is refused
	await check(corrections() <= 1, "slot %d: %d movement corrections around the wipe" % [me, corrections()])
	detail = "slot %d; team_fail -> checkpoint_restored; both NORMAL at the checkpoint; door closed, fuse and inventory rolled back" % me


func _downs(me: int) -> void:
	# B stands next to A.
	await go([[15, 9]])
	await sync_all("d0", 2)
	for round in 3:
		if me == 0:
			say("/down")
		var want_state: int = PS.DOWNED if round < 2 else PS.SPECTATING
		await check(await bot.wait_until(func() -> bool: return pstate(0) == want_state, 4.0), "slot %d: A is in state %d in round %d, expected %d" % [me, pstate(0), round + 1, want_state])
		await check(int(pl(0).get("downs", 0)) == round + 1, "downs counter %d in round %d" % [int(pl(0).get("downs", 0)), round + 1])
		if round < 2:
			if me == 1:
				Net.c_revive.rpc_id(1, 0, true)
			var want := round + 1
			await check(await bot.wait_until(func() -> bool: return _revived_count() >= want, 12.0), "slot %d: revive %d never finished" % [me, want])
			await check(await bot.wait_until(func() -> bool: return pstate(0) <= PS.INJURED, 3.0), "A not back on its feet after revive %d" % want)
		await sync_all("d%d" % (round + 1), 2)
	# third down: eliminated, not downed; B still up, so no wipe
	await check(await bot.wait_until(func() -> bool: return pstate(0) == PS.SPECTATING, 4.0), "slot %d: A is in state %d after the third down, expected SPECTATING" % [me, pstate(0)])
	await check(bot.count_events(&"eliminated") == 1, "slot %d: %d eliminated events" % [me, bot.count_events(&"eliminated")])
	await bot.wait(1.5)
	await check(bot.count_events(&"team_fail") == 0 and pstate(1) == PS.NORMAL, "wipe although B is still standing")
	# A cannot be revived any more
	if me == 1:
		Net.c_revive.rpc_id(1, 0, true)
	await bot.wait(1.0)
	await check(pstate(0) == PS.SPECTATING, "an eliminated player was revived (state %d)" % pstate(0))
	# B goes down -> wipe -> A comes back
	if me == 1:
		say("/down")
	await check(await bot.wait_until(func() -> bool: return bot.count_events(&"team_fail") > 0, 5.0), "slot %d: no team_fail when the last survivor went down" % me)
	await _restored_checks(me, "downs")
	detail = "slot %d; 3rd down -> SPECTATING, no wipe while B stands, wipe restores the eliminated player too" % me


func _bleed(me: int) -> void:
	await go([[20, 9]] if me == 1 else [[14, 9]])
	await sync_all("b0", 2)
	var t0 := now_ms()
	if me == 0:
		say("/down")
	await check(await bot.wait_until(func() -> bool: return pstate(0) == PS.DOWNED, 4.0), "slot %d: A not downed" % me)
	var bleed0 := float(pl(0).get("bleed", 0.0))
	await check(bleed0 > 60.0 and bleed0 <= 76.0, "initial bleed-out timer %.1f s" % bleed0)
	await bot.wait(10.0)
	var bleed1 := float(pl(0).get("bleed", 0.0))
	await check(bleed1 < bleed0 - 7.0, "bleed timer did not run down: %.1f -> %.1f after 10 s" % [bleed0, bleed1])
	await check(await bot.wait_until(func() -> bool: return pstate(0) == PS.SPECTATING, 80.0), "slot %d: A never bled out (state %d, bleed %.1f)" % [me, pstate(0), float(pl(0).get("bleed", 0.0))])
	var took := (now_ms() - t0) / 1000.0
	await check(took > 66.0 and took < 82.0, "bleed-out took %.1f s, configured 75 s" % took)
	await check(bot.count_events(&"eliminated") == 1 and bot.count_events(&"team_fail") == 0 and pstate(1) == PS.NORMAL, "bad aftermath: eliminated %d team_fail %d B state %d" % [bot.count_events(&"eliminated"), bot.count_events(&"team_fail"), pstate(1)])
	detail = "slot %d; downed timer %.1f s, eliminated after %.1f s without help; no wipe while B stood" % [me, bleed0, took]
