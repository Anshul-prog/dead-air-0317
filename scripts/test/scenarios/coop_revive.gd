extends BotScenario
## Two bots: --part=victim goes down, is revived, drops its connection and
## reconnects; --part=helper revives it and watches the disconnect / return.
## Server flags: --listener-off --test-hooks


func _state(slot: int) -> int:
	return int(bot.players.get(slot, {}).get("state", -1))


func run() -> void:
	var part := String(bot.args.get("part", "victim"))
	await check(await bot.connect_and_hello(), "connect failed: %s" % bot.rejected_reason)
	await check(await bot.enter_match(2), "match did not start")
	await check(await bot.wait_until(func() -> bool: return bot.players.size() >= 2, 8.0), "second player never appeared")
	var other := -1
	for s: int in bot.players:
		if s != bot.slot:
			other = s
	if part == "victim":
		await _victim(other)
	else:
		await _helper(other)


func _victim(_other: int) -> void:
	await bot.wait(1.0)
	Net.c_chat.rpc_id(1, "/down")
	await check(await bot.wait_until(func() -> bool: return _state(bot.slot) == Config.PState.DOWNED, 5.0), "not downed")
	await check(float(bot.my().get("bleed", 0.0)) > 10.0, "no bleed-out timer")
	# A downed player cannot revive themself or move fast.
	Net.c_revive.rpc_id(1, bot.slot, true)
	var before: Vector3 = bot.pos
	# Try to run for 1.5 s: the server may only let us crawl (0.8 m/s + small burst).
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < 1500:
		bot.pos += Vector3(0, 0, 4.0 * get_physics_process_delta_time())
		await get_tree().physics_frame
	await bot.wait(0.3)
	var crawled: float = (bot.positions[bot.slot] as Vector3).distance_to(before)
	await check(crawled < 2.2, "downed player covered %.2f m in 1.5 s (walking speed)" % crawled)
	bot.pos = bot.positions[bot.slot]
	await check(await bot.wait_until(func() -> bool: return _state(bot.slot) == Config.PState.BEING_REVIVED, 15.0), "revive never started")
	await check(await bot.wait_until(func() -> bool: return _state(bot.slot) <= Config.PState.INJURED, 12.0), "revive never completed")
	var my_slot: int = bot.slot
	var distractions := int(bot.my().get("distractions", -1))
	var where: Vector3 = bot.positions[bot.slot]
	# Abrupt drop (no leave message), then come back with the same identity.
	await bot.wait(1.0)
	Net.close()
	await bot.wait(3.0)
	await check(await bot.connect_and_hello(), "reconnect failed: %s" % bot.rejected_reason)
	await check(bool(bot.welcome.get("reconnect", false)), "server did not recognise the reconnect")
	await check(bot.slot == my_slot, "slot changed after reconnect (%d -> %d)" % [my_slot, bot.slot])
	await check(await bot.wait_until(func() -> bool: return bot.in_match, 8.0), "no match state after reconnect")
	await check(int(bot.my().get("distractions", -2)) == distractions, "inventory not preserved")
	await check((bot.match_data.pos as Vector3).distance_to(where) < 1.0, "position not preserved")
	await check(bot.match_data.world.size() > 5, "world state missing after reconnect")
	await bot.wait(2.0)
	detail = "downed, revived, reconnected into slot %d with inventory and position intact" % my_slot


func _helper(other: int) -> void:
	await check(await bot.wait_until(func() -> bool: return _state(other) == Config.PState.DOWNED, 12.0), "teammate never went down")
	await check(bot.count_events(&"downed") > 0, "no downed event")
	var kits := int(bot.my().get("medkits", 0))
	# Too far away: must be refused.
	var home: Vector3 = bot.pos
	await bot.walk_to(bot.cell(6, 4), 4.0)
	Net.c_revive.rpc_id(1, other, true)
	await bot.wait(0.6)
	await check(_state(other) == Config.PState.DOWNED, "revive started from out of range")
	await bot.walk_to(home, 4.0)
	await bot.wait(2.5)   # let the victim finish its own checks
	var target: Vector3 = bot.positions[other]
	await bot.walk_to(target + (bot.pos - target).normalized() * 1.2, 3.0)
	bot.noises.clear()
	var t0 := Time.get_ticks_msec()
	Net.c_revive.rpc_id(1, other, true)
	await check(await bot.wait_until(func() -> bool: return _state(other) == Config.PState.BEING_REVIVED, 3.0), "revive did not start in range")
	await check(await bot.wait_until(func() -> bool: return _state(other) <= Config.PState.INJURED, 10.0), "revive did not finish")
	var took := (Time.get_ticks_msec() - t0) / 1000.0
	var expected: float = Config.revive_time_medic if int(bot.my().get("role", 0)) == Config.Role.MEDIC else Config.revive_time
	await check(absf(took - expected) < 1.2, "revive took %.1f s, expected about %.1f s" % [took, expected])
	await check(not bot.noises_of(&"revive").is_empty(), "reviving made no noise")
	await check(int(bot.my().get("medkits", 0)) == kits - 1 and _state(other) == Config.PState.NORMAL, "med kit not used for a full recovery")
	await check(await bot.wait_until(func() -> bool: return _state(other) == Config.PState.DISCONNECTED, 12.0), "teammate's disconnect was not reported")
	await check(await bot.wait_until(func() -> bool: return _state(other) == Config.PState.NORMAL, 15.0), "teammate's reconnect was not reported")
	detail = "revive took %.1f s; saw disconnect and reconnect" % took
