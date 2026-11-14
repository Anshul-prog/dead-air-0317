extends BotScenario
## Jumping: replicated arc, landing noise heard by the server, and the server's
## refusal of hovering, flying, bunny-hop spam and jumping while downed.
## Server flags: --listener-off --test-hooks. Second bot (--part=watch) observes.


func run() -> void:
	var part := String(bot.args.get("part", "jumper"))
	await check(await bot.connect_and_hello(), "connect failed: %s" % bot.rejected_reason)
	await check(await bot.enter_match(2), "match did not start")
	await bot.wait(1.0)
	if part == "watch":
		await _watch()
		return
	# 1. A legal jump: accepted (no correction), apex replicated, landing noise registered.
	var corrections: int = bot.count_events(&"teleport")
	var apex := [0.0]
	var probe := func() -> void:
		if bot.positions.has(bot.slot):
			apex[0] = maxf(apex[0], (bot.positions[bot.slot] as Vector3).y)
	Net.snapshot.connect(func(_t: int, _p: Array, _l: Array) -> void: probe.call())
	await bot.jump()
	await bot.wait(0.4)
	await check(bot.count_events(&"teleport") == corrections, "a legal jump was corrected by the server")
	await check(apex[0] > 0.5, "server never saw the jump apex (max y %.2f)" % apex[0])
	var lands: Array[Dictionary] = bot.noises_of(&"land", bot.slot)
	await check(lands.size() == 1, "expected 1 landing noise, got %d" % lands.size())
	var r_land := float(lands[0].radius)
	var r_crouch: float = float(Config.noise_radius[&"crouch"]) * float(Config.surface_noise_mult[&"gravel"])
	await check(r_land > r_crouch * 2.0, "landing (%.1f m) is not clearly louder than crouching (%.1f m)" % [r_land, r_crouch])
	# 2. Moving jump keeps its landing position consistent.
	await bot.wait(0.4)
	await bot.jump(Vector3(3.0, 0, 0))
	await bot.wait(0.4)
	await check((bot.positions[bot.slot] as Vector3).distance_to(bot.pos) < 0.4, "server and client disagree after a moving jump")
	await check(bot.count_events(&"teleport") == corrections, "a legal moving jump was corrected")
	# 3. Hover hack: staying in the air must be refused and the player grounded.
	corrections = bot.count_events(&"teleport")
	var t0 := Time.get_ticks_msec()
	bot.pos.y = 0.8
	while Time.get_ticks_msec() - t0 < 2500:
		bot.pos.y = 0.8
		await get_tree().physics_frame
	await check(bot.count_events(&"teleport") > corrections, "hovering for 2.5 s was not corrected")
	await bot.wait(0.5)
	await check((bot.positions[bot.slot] as Vector3).y < 0.2, "server left a hovering player in the air")
	bot.pos = bot.positions[bot.slot]
	# 4. Flying high is refused outright.
	corrections = bot.count_events(&"teleport")
	bot.pos.y = 3.0
	await bot.wait(0.5)
	await check(bot.count_events(&"teleport") > corrections, "y = 3 m was accepted")
	bot.pos = bot.positions[bot.slot]
	await bot.wait(0.6)
	# 5. Bunny-hop spam: taking off again in the same instant as landing is refused.
	corrections = bot.count_events(&"teleport")
	bot.noises.clear()
	for i in 6:
		bot.pos.y = 0.6
		await get_tree().physics_frame
		await get_tree().physics_frame
		bot.pos.y = 0.05
		await get_tree().physics_frame
		await get_tree().physics_frame
	await bot.wait(0.5)
	await check(bot.count_events(&"teleport") > corrections, "instant re-jumps were all accepted")
	await check(bot.noises_of(&"land", bot.slot).size() <= 2, "jump spam produced %d landing noises" % bot.noises_of(&"land", bot.slot).size())
	bot.pos = bot.positions[bot.slot]
	await bot.wait(0.6)
	# 6. Downed players cannot jump.
	Net.c_chat.rpc_id(1, "/down")
	await check(await bot.wait_until(func() -> bool: return int(bot.my().get("state", 0)) == Config.PState.DOWNED, 5.0), "not downed")
	await bot.jump()
	await bot.wait(0.5)
	await check((bot.positions[bot.slot] as Vector3).y < 0.35, "a downed player jumped")
	detail = "apex seen %.2f m; landing %.1f m vs crouch %.1f m; hover, fly, spam and downed jumps refused" % [apex[0], r_land, r_crouch]


func _watch() -> void:
	var other := -1
	for s: int in bot.players:
		if s != bot.slot:
			other = s
	var apex := [0.0]
	Net.snapshot.connect(func(_t: int, _p: Array, _l: Array) -> void:
		if bot.positions.has(other):
			apex[0] = maxf(apex[0], (bot.positions[other] as Vector3).y))
	await check(await bot.wait_until(func() -> bool: return not bot.noises_of(&"land", other).is_empty(), 20.0), "never received the teammate's landing noise")
	await check(apex[0] > 0.5, "teammate's jump arc was not replicated (max y %.2f)" % apex[0])
	await bot.wait(12.0)
	detail = "saw teammate apex %.2f m and the landing noise" % apex[0]
