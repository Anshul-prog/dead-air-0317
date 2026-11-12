extends "res://scripts/test/scenarios/qa_lib.gd"
## Session lifecycle. Server: --listener-off --reconnect-window=4
##   stay  stays for the whole case; sees the dropped player turn DISCONNECTED, then removed
##   drop  joins the match, then drops the connection abruptly and never comes back in time
##   late  same identity as `drop`, joins after the window expired: must be a NEW player (not a reconnect)
## (Empty-lobby timeout and owner-leave transfer are covered by qa_lobby_empty / qa_lobby_owner_leave.)


func run() -> void:
	match part():
		"stay":
			await _stay()
		"drop":
			await _drop()
		"late":
			await _late()
		_:
			await check(false, "unknown part")


func _drop() -> void:
	await join(2)
	await bot.wait(2.5)
	Net.close()
	detail = "dropped the connection abruptly in the match as slot %d" % bot.slot


func _stay() -> void:
	await join(2)
	var other := -1
	for s: int in bot.players:
		if s != bot.slot:
			other = s
	await check(await bot.wait_until(func() -> bool: return pstate(other) == PS.DISCONNECTED, 10.0), "dropped player never shown as DISCONNECTED (state %d)" % pstate(other))
	var t0 := now_ms()
	await check(await bot.wait_until(func() -> bool: return bot.count_events(&"player_removed") > 0, 12.0), "dropped player's slot was never removed after the reconnect window")
	var took := (now_ms() - t0) / 1000.0
	await check(took > 2.0 and took < 7.0, "slot removed %.1f s after the disconnect was shown; window is 4 s" % took)
	await check(int(bot.last_event(&"player_removed").get("slot", -1)) == other, "player_removed names slot %s" % str(bot.last_event(&"player_removed").get("slot")))
	bot.positions.clear()
	await bot.wait(0.6)
	await check(not bot.positions.has(other), "removed player still in snapshots")
	# a newcomer takes the free slot
	await check(await bot.wait_until(func() -> bool: return pstate(other) == PS.NORMAL and String(pl(other).get("name", "")) == "Late", 25.0), "the late joiner never appeared in the match (state %d, %s)" % [pstate(other), str(pl(other))])
	await check(await bot.wait_until(func() -> bool: return bot.positions.has(other), 4.0), "late joiner not in snapshots")
	detail = "disconnect shown, slot removed %.1f s later, newcomer got slot %d" % [took, other]


func _late() -> void:
	var ok: bool = await bot.connect_and_hello()
	await check(ok, "late join failed: %s" % bot.rejected_reason)
	await check(not bool(bot.welcome.get("reconnect", false)), "server treated a join after the window as a reconnect")
	await check(await bot.wait_until(func() -> bool: return bot.in_match, 8.0), "late joiner not put into the running match")
	await bot.wait(3.0)
	await check(pstate(bot.slot) == PS.NORMAL, "late joiner state %d" % pstate(bot.slot))
	detail = "joined the running match as new slot %d (reconnect=%s)" % [bot.slot, str(bot.welcome.get("reconnect"))]
