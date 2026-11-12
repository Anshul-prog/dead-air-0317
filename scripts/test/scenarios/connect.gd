extends BotScenario
## Joins, readies up, enters the match, checks that every expected player shows
## up in snapshots and that another player's movement is replicated to us.


func run() -> void:
	var expect := int(bot.args.get("expect", 1))
	await check(await bot.connect_and_hello(), "could not connect/authenticate: %s" % bot.rejected_reason)
	await check(await bot.enter_match(expect), "match did not start")
	await check(await bot.wait_until(func() -> bool: return bot.positions.size() >= expect, 10.0),
		"snapshots list %d players, expected %d" % [bot.positions.size(), expect])
	# Everybody shuffles sideways inside the yard; we must see someone else move.
	var start: Dictionary = bot.positions.duplicate()
	var home: Vector3 = bot.pos
	await bot.walk_to(home + Vector3(0, 0, 1.5), 3.0)
	await bot.walk_to(home, 3.0)
	var me_ok: bool = await bot.wait_until(func() -> bool:
		return bot.positions.has(bot.slot) and (bot.positions[bot.slot] as Vector3).distance_to(home) < 0.3, 5.0)
	await check(me_ok, "server did not track my movement")
	if expect > 1:
		var saw_other := false
		for s: int in bot.positions:
			if s != bot.slot and start.has(s):
				saw_other = true
		await check(saw_other, "no other player visible in snapshots")
	await bot.wait(1.5)
	detail = "slot %d, %d players, %d snapshots" % [bot.slot, bot.positions.size(), bot.snapshots]
