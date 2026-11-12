extends BotScenario
## Sound system: different actions must register different noise events, with
## radii that follow action and floor surface, all decided by the server.
## Server flags: --listener-off


func _radius(cat: StringName) -> float:
	var list: Array[Dictionary] = bot.noises_of(cat, bot.slot)
	return float(list[-1].radius) if not list.is_empty() else -1.0


func run() -> void:
	await check(await bot.connect_and_hello(), "connect failed: %s" % bot.rejected_reason)
	await check(await bot.enter_match(1), "match did not start")
	await bot.wait(0.5)
	bot.log_line("stage 1")
	# Gravel yard: crouch, walk, sprint.
	await bot.walk_cells([[3, 4]], 1.8, true)
	var r_crouch := _radius(&"crouch")
	await check(r_crouch > 0.0, "no crouch noise registered")
	await check(bot.noises_of(&"walk", bot.slot).is_empty(), "crouching produced walk noise")
	await bot.walk_cells([[6, 4]], 4.0)
	var r_walk := _radius(&"walk")
	await check(r_walk > 0.0, "no walk noise registered")
	await bot.walk_cells([[6, 1], [2, 1]], 5.8)
	var r_sprint := _radius(&"sprint")
	await check(r_sprint > 0.0, "no sprint noise registered")
	await check(r_crouch < r_walk and r_walk < r_sprint, "radii not ordered: crouch %.1f walk %.1f sprint %.1f" % [r_crouch, r_walk, r_sprint])
	await check(r_crouch >= 2.0 and r_crouch <= 4.5, "crouch radius %.1f outside 2-4.5 m" % r_crouch)
	await check(r_sprint >= 12.0 and r_sprint <= 20.0, "sprint radius %.1f outside 12-20 m" % r_sprint)

	bot.log_line("stage 2")
	# Lying about crouching while moving at sprint speed must not reduce noise.
	bot.noises.clear()
	await bot.walk_cells([[6, 1]], 5.8, true)
	await check(bot.noises_of(&"crouch", bot.slot).is_empty() and not bot.noises_of(&"sprint", bot.slot).is_empty(),
		"server accepted a fake crouch flag at sprint speed")
	bot.flags &= ~Config.MF_CROUCH

	bot.log_line("stage 3")
	# Teleport hack: must be rejected and corrected.
	var honest: Vector3 = bot.pos
	var before: int = bot.count_events(&"teleport")
	bot.streaming = false
	Net.c_move.rpc_id(1, bot.cell(20, 9), 0.0, 0.0, 0)
	await bot.wait(0.6)
	await check(bot.count_events(&"teleport") > before, "no correction after teleport attempt")
	await check((bot.positions[bot.slot] as Vector3).distance_to(honest) < 0.5, "server accepted a teleport")
	bot.pos = honest
	bot.streaming = true

	bot.log_line("stage 4")
	# Door: loud, replicated.
	await bot.walk_cells([[4, 4], [4, 5]], 3.5)
	bot.noises.clear()
	bot.interact(&"door_1")
	await check(await bot.wait_until(func() -> bool: return bool(bot.state_of(&"door_1").get("open", false)), 3.0), "door did not open")
	var r_door := _radius(&"door")
	await check(r_door >= 8.0 and r_door <= 14.0, "door radius %.1f outside 8-14 m" % r_door)

	bot.log_line("stage 5")
	# Interacting through a wall / from far away must do nothing.
	bot.interact(&"fuse_panel")
	bot.interact(&"door_3")
	await bot.wait(0.4)
	await check(not bool(bot.state_of(&"door_3").get("open", false)), "remote interaction was accepted")

	bot.log_line("stage 6")
	# Concrete reception: quieter than gravel for the same gait.
	await bot.walk_cells([[4, 7], [4, 9]], 4.0)
	var r_walk_concrete := _radius(&"walk")
	await check(r_walk_concrete < r_walk, "surface made no difference (gravel %.1f vs concrete %.1f)" % [r_walk, r_walk_concrete])

	bot.log_line("stage 7")
	# Throwing a distraction: consumes one, lands, registers the loudest player noise.
	var had := int(bot.my().get("distractions", 0))
	await check(had >= Config.start_distractions, "unexpected starting distractions %d" % had)
	Net.c_throw.rpc_id(1, Vector3(-1, 0.2, 0).normalized())
	await check(await bot.wait_until(func() -> bool: return bot.count_events(&"throw_land") > 0, 6.0), "distraction never landed")
	var r_throw := _radius(&"distraction")
	await check(r_throw >= 20.0 and r_throw <= 25.0, "distraction radius %.1f outside 20-25 m" % r_throw)
	await check(int(bot.my().get("distractions", 0)) == had - 1, "distraction count not decremented")
	bot.log_line("stage 8")
	# Cannot throw more than you carry.
	for i in 10:
		Net.c_throw.rpc_id(1, Vector3(-1, 0.2, 0).normalized())
		await bot.wait(0.15)
	await bot.wait(1.0)
	await check(bot.count_events(&"throw") == had, "threw %d distractions with only %d" % [bot.count_events(&"throw"), had])
	detail = "crouch %.1f < walk %.1f (concrete %.1f) < sprint %.1f; door %.1f; throw %.1f" % [r_crouch, r_walk, r_walk_concrete, r_sprint, r_door, r_throw]
