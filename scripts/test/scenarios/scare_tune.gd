extends "res://scripts/test/scenarios/qa_lib.gd"
## Difficulty scaling. Run twice (tests/cases_scares.py stages): --start=fuses (zone 2
## tuning) and --start=txpower (zone 4 tuning), both --debug-listener --test-hooks.
## The bot stands in a straight corridor, puts The Listener 8 m east of itself
## (/listener_here), drops a distraction at its own feet and measures how long the Listener
## takes to reach the impact. Prints "TUNE_RESULT t=<s> d0=<m> t8=<s normalised to 8 m>".


func run() -> void:
	await join(1)
	await bot.wait(1.0)
	var spot: Vector3
	if String(GameState.data.checkpoint) == "signal":
		await go([[55, 18], [44, 18]], 1.9, true)
		spot = bot.cell(44, 18)
	else:
		spot = bot.cell(14, 9)
		await bot.walk_to(spot, 3.0, true)
	await bot.wait(1.0)
	note("downed so far: %d" % bot.count_events(&"downed"))
	for e: Array in bot.events:
		if e[0] in [&"listener_attack", &"downed", &"teleport", &"checkpoint_restored"]:
			note("event %s %s" % [e[0], str(e[1])])
	# Place it 8 m east, patrolling (not already coming for us); retry if it is not.
	var placed := false
	for attempt in 4:
		# Let any earlier search finish first: the measurement starts from PATROL.
		await bot.wait_until(func() -> bool: return l_state() < 0 or l_state() == LS.PATROL, 40.0)
		say("/listener_here")
		await bot.wait(1.2)
		var d := flat(l_pos(), spot)
		note("placement %d: state %s, %.1f m" % [attempt, l_state_name(), d])
		if l_state() == LS.PATROL and d > 5.5 and d < 9.5:
			placed = true
			break
		await bot.wait(1.5)
	await check(placed, "could not place the listener 8 m away in PATROL")
	Net.c_throw.rpc_id(1, Vector3(0, -1, 0))
	# The clock starts when the impact noise arrives (not the later throw_land after bounces).
	await check(await bot.wait_until(func() -> bool: return not bot.noises_of(&"distraction").is_empty(), 4.0), "no impact noise")
	var t0 := now_ms()
	var impact: Vector3 = bot.noises_of(&"distraction")[0].pos
	var d0 := flat(l_pos(), impact)
	var trace: Array[String] = []
	# Travel speed while investigating (server-replicated), independent of the distance
	# and of the fixed stop-and-listen pause before it sets off.
	var peak := [0.0]
	var ok: bool = await bot.wait_until(func() -> bool:
		if l_state() == LS.INVESTIGATE and bot.listener.size() >= 4:
			peak[0] = maxf(peak[0], float(bot.listener[3]))
		if trace.is_empty() or not trace[-1].begins_with(l_state_name() + "@"):
			trace.append("%s@%.2f d%.1f a%.2f" % [l_state_name(), (now_ms() - t0) / 1000.0, flat(l_pos(), impact), l_alert()])
		# Arrived = it reached its investigation point (SEARCH begins there) or is on top of the impact.
		return flat(l_pos(), impact) < 1.6 or l_state() == LS.SEARCH or bot.count_events(&"listener_attack") > 0, 20.0)
	note("states during approach: %s" % str(trace))
	await check(ok, "the Listener never reached the impact (state %s, %.1f m away)" % [l_state_name(), flat(l_pos(), impact)])
	var t := (now_ms() - t0) / 1000.0
	var t8 := t * 8.0 / maxf(d0, 1.0)
	print("TUNE_RESULT t=%.2f d0=%.2f t8=%.2f checkpoint=%s speed=%.2f" % [t, d0, t8, GameState.data.checkpoint, peak[0]])
	detail = "checkpoint %s: reached the impact %.1f m away in %.2f s (%.2f s per 8 m), investigate speed %.2f m/s" % [GameState.data.checkpoint, d0, t, t8, peak[0]]
