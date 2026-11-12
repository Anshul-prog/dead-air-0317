extends BotScenario
## The complete sound-detection loop against the real server AI.
## Server flags: --start=fuses --debug-listener --test-hooks

const S := ListenerAI.State


func run() -> void:
	await check(await bot.connect_and_hello(), "connect failed: %s" % bot.rejected_reason)
	await check(await bot.enter_match(1), "match did not start")
	await bot.wait(1.0)
	await check(String(GameState.data.checkpoint) == "admin", "debug start did not reach the admin checkpoint")
	Net.c_chat.rpc_id(1, "/listener_here")
	await check(await bot.wait_until(func() -> bool: return bot.listener_state() >= 0, 5.0), "listener never appeared in snapshots")
	var me: Vector3 = bot.pos

	# 1. Silence: standing still must not attract it.
	await bot.wait(3.0)
	await check(bot.listener_state() == S.PATROL, "listener left PATROL without any noise (state %d)" % bot.listener_state())
	await check(int(bot.my().get("state", 0)) == Config.PState.NORMAL, "player harmed while silent")

	# 2. Distraction: it must stop, turn (LISTEN) and investigate the impact point, not the player.
	Net.c_throw.rpc_id(1, Vector3(1, 0.12, 0).normalized())
	await check(await bot.wait_until(func() -> bool: return bot.count_events(&"throw_land") > 0, 6.0), "throw never landed")
	var impacts: Array[Dictionary] = bot.noises_of(&"distraction", bot.slot)
	await check(not impacts.is_empty(), "no distraction noise")
	var impact: Vector3 = impacts[0].pos
	var seen := {}
	var ok: bool = await bot.wait_until(func() -> bool:
		seen[bot.listener_state()] = true
		return seen.has(S.SEARCH), 30.0)
	await check(seen.has(S.LISTEN), "listener never entered LISTEN after the impact (saw %s)" % str(seen.keys()))
	await check(seen.has(S.INVESTIGATE) or seen.has(S.HUNT), "listener never investigated (saw %s)" % str(seen.keys()))
	await check(ok, "listener never reached SEARCH (saw %s)" % str(seen.keys()))
	var target: Vector3 = bot.listener[4]
	await check(target.distance_to(impact) < 7.0, "investigation target %s is not the impact %s" % [target, impact])
	await check(target.distance_to(me) > 3.0, "listener targeted the silent player instead of the noise")
	var lpos: Vector3 = bot.listener[0]
	await check(lpos.distance_to(impact) < 9.0, "listener searched %.1f m away from the impact" % lpos.distance_to(impact))

	# 3. With no further noise it gives up and goes back to patrolling.
	ok = await bot.wait_until(func() -> bool:
		seen[bot.listener_state()] = true
		return bot.listener_state() == S.PATROL, 60.0)
	await check(ok, "listener never returned to patrol (saw %s)" % str(seen.keys()))
	await check(seen.has(S.RETURN), "listener skipped RETURN")
	await check(int(bot.my().get("state", 0)) == Config.PState.NORMAL, "silent player was attacked during search")

	# 4. Sprinting back and forth: it comes for the noise, escalates to HUNT and attacks.
	Net.c_chat.rpc_id(1, "/listener_here")   # within earshot, so the outcome is not patrol-luck
	var a: Vector3 = bot.cell(14, 9)
	var b: Vector3 = bot.cell(18, 9)
	var t0 := Time.get_ticks_msec()
	while bot.count_events(&"downed") == 0 and Time.get_ticks_msec() - t0 < 60000:
		await bot.walk_to(b, 5.8)
		await bot.walk_to(a, 5.8)
		seen[bot.listener_state()] = true
	await check(bot.count_events(&"downed") > 0, "sprinting player was never caught")
	await check(bot.count_events(&"listener_attack") > 0, "no attack event observed")
	await check(int(bot.last_event(&"downed").slot) == bot.slot, "wrong player downed")

	# 5. Solo: nobody can revive, so the team fails and restarts from the checkpoint.
	await check(await bot.wait_until(func() -> bool: return bot.count_events(&"checkpoint_restored") > 0, 15.0), "no checkpoint restore after team failure")
	await bot.wait(0.5)
	await check(int(bot.my().get("state", -1)) == Config.PState.NORMAL, "player not restored to NORMAL")
	await check(bot.pos.distance_to(bot.cell(14, 9)) < 8.0, "player not returned to the checkpoint")
	var names: Array = []
	for s: int in seen:
		if s >= 0:
			names.append(S.keys()[s])
	detail = "states seen %s; impact->target %.1f m" % [str(names), target.distance_to(impact)]
