extends "res://scripts/test/scenarios/qa_lib.gd"
## Listener target selection with two players. Server: --start=fuses --debug-listener --test-hooks
## Slot 0 = "A", slot 1 = "B". Both start at the admin checkpoint (corridor, row 9).
##   B walks into the storage room (silent, standing still); A sprints in the corridor.
##   Phase 1: every INVESTIGATE / HUNT target must be on A's side, never on B.
##   Phase 2 (roles swapped): B sprints, A stands still; the Listener must retarget to B
##   (no permanent lock on its first victim).


var _live := {"on": false, "noisy": 0, "quiet": 1, "stats": {}}


func _physics_process(_d: float) -> void:
	if bool(_live.on):
		_sample(int(_live.noisy), int(_live.quiet), _live.stats)


func _sample(noisy: int, quiet: int, stats: Dictionary) -> void:
	var st := l_state()
	if st < 0:
		return
	if st == LS.ATTACK and bool(stats.get("count_attack", false)):
		# Lunging at someone: it is heading for the right player if it is standing nearer to the noisy one.
		if flat(l_pos(), ppos(noisy)) < flat(l_pos(), ppos(quiet)):
			stats.good += 1
		stats.states[l_state_name()] = true
		stats["closest"] = minf(float(stats.get("closest", 999.0)), flat(l_pos(), ppos(noisy)))
		return
	stats.states[l_state_name()] = true
	stats["closest"] = minf(float(stats.get("closest", 999.0)), flat(l_pos(), ppos(noisy)))
	if st == LS.INVESTIGATE or st == LS.HUNT or st == LS.LISTEN:
		var t := l_target()
		if t.x < -900:
			return
		var dn := flat(t, ppos(noisy))
		var dq := flat(t, ppos(quiet))
		if dn < dq:
			stats.good += 1
		else:
			stats.bad += 1
			stats.bad_note = "state %s target %s noisy@%s quiet@%s" % [l_state_name(), str(t), str(ppos(noisy)), str(ppos(quiet))]


func run() -> void:
	await join(2)
	var me: int = bot.slot
	await check(String(GameState.data.checkpoint) == "admin", "debug start did not reach 'admin'")
	await bot.wait(1.0)
	# ---- set-up: B goes into the storage room and stands still -------------------------------------------
	if me == 1:
		await go([[17, 9], [23, 9]])
		await open_door(&"door_6")
		await go([[23, 8], [23, 7], [24, 6]], 4.0, true)
	await sync_all("r", 2)
	var a_cell := [[14, 9], [18, 9]]
	var stats := {"good": 0, "bad": 0, "states": {}, "bad_note": ""}

	# ---- phase 1: A noisy ------------------------------------------------------------------------------
	if me == 0:
		say("/listener_here")
		await check(await bot.wait_until(func() -> bool: return l_state() >= 0, 6.0), "listener never appeared in A's snapshots")
		var t0 := now_ms()
		_live = {"on": true, "noisy": 0, "quiet": 1, "stats": stats}
		while stats.good < 12 and now_ms() - t0 < 30000 and bot.count_events(&"downed") == 0:
			await bot.walk_to(bot.cell(a_cell[1][0], a_cell[1][1]), 5.8)
			await bot.walk_to(bot.cell(a_cell[0][0], a_cell[0][1]), 5.8)
		_live.on = false
		note("phase 1: good %d bad %d states %s downed %d" % [stats.good, stats.bad, str(stats.states.keys()), bot.count_events(&"downed")])
		await check(stats.bad == 0, "Listener targeted the silent player: %s" % stats.bad_note)
		await check(stats.good >= 1, "Listener never investigated the noisy player (states %s)" % str(stats.states.keys()))
	else:
		var t0 := now_ms()
		_live = {"on": true, "noisy": 0, "quiet": 1, "stats": stats}
		while now_ms() - t0 < 32000 and not said("p1done"):
			await bot.wait(0.1)
		_live.on = false
		await check(stats.bad == 0, "[B view] Listener targeted the silent player: %s" % stats.bad_note)
	if me == 0:
		say("p1done")
	await check(await bot.wait_until(func() -> bool: return said("p1done"), 5.0), "phase-1 end tag missing")
	var silent_down_1: bool = bot.count_events(&"downed") > 0 and int(bot.last_event(&"downed").get("slot", -1)) == 1
	await check(not silent_down_1, "the silent player (B) was downed during phase 1")
	var a_down := saw_state(0, PS.DOWNED)
	note("A downed during phase 1: %s" % a_down)

	# ---- phase 2: swap -----------------------------------------------------------------------------------
	stats = {"good": 0, "bad": 0, "states": {}, "bad_note": "", "count_attack": true}
	# The Listener now roams freely after phase 1 (may be anywhere, even in PATROL out of earshot), so place it
	# within earshot (8 m from A, i.e. the corridor outside B's room) with A standing still, then start phase 2.
	if me == 0:
		# A stops at corridor cell (19,9): "/listener_here" puts the Listener 8 m east at (23,9),
		# right outside the storage door. From (14,9) it was 10-15 m from B behind a 2 m wall -
		# beyond the 9.3 m a sprint carries through one wall - so the case passed only by luck.
		await bot.walk_to(bot.cell(a_cell[0][0], a_cell[0][1]), 5.8)
		await bot.walk_to(bot.cell(19, 9), 3.0, true)
		await bot.wait(1.0)
		say("/listener_here")
		await bot.wait(0.5)
		say("p2start")
	await check(await bot.wait_until(func() -> bool: return said("p2start"), 8.0), "phase-2 start tag missing")
	if me == 1:
		var t0 := now_ms()
		_live = {"on": true, "noisy": 1, "quiet": 0, "stats": stats}
		while stats.good < 6 and now_ms() - t0 < 45000 and not saw_state(1, PS.DOWNED):
			await bot.walk_to(bot.cell(22, 6), 5.8)
			await bot.walk_to(bot.cell(25, 6), 5.8)
		_live.on = false
		note("phase 2: good %d bad %d states %s" % [stats.good, stats.bad, str(stats.states.keys())])
		say("p2done")
		await check(float(stats.get("closest", 999.0)) <= 9.0, "Listener never came within 9 m of the newly noisy player B (closest %.1f m, states %s)" % [float(stats.get("closest", 999.0)), str(stats.states.keys())])
		await check(stats.good >= 1, "Listener never retargeted to the newly noisy player B in 45 s (states %s, bad %d: %s)" % [str(stats.states.keys()), stats.bad, stats.bad_note])
	else:
		var t0 := now_ms()
		_live = {"on": true, "noisy": 1, "quiet": 0, "stats": stats}
		while now_ms() - t0 < 50000 and not said("p2done"):
			await bot.wait(0.1)
		_live.on = false
		note("phase 2 (A view): good %d bad %d" % [stats.good, stats.bad])
		await check(stats.good >= 1 or l_state() < 0, "[A view] no sample showed the Listener heading for B (states %s, bad %d: %s)" % [str(stats.states.keys()), stats.bad, stats.bad_note])
	await check(await bot.wait_until(func() -> bool: return said("p2done"), 10.0), "phase-2 end tag missing")
	detail = "slot %d; phase 2 samples good %d bad %d, Listener closest to B %.1f m; A downed in phase 1: %s" % [me, stats.good, stats.bad, float(stats.get("closest", 999.0)), str(a_down)]
