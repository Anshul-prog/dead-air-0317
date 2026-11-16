extends "res://scripts/test/scenarios/qa_lib.gd"
## Scare synchronisation. Server: --start=card --listener-off --test-hooks, 4 bots.
##   All four wait in Reception (z1_chair, "all" scope). Slot 0 then goes into the reception
##   office (z1_whisper, "player" scope: only slot 0 may receive it); slots 1-3 go to the
##   security checkpoint (z1_monitor, "all"). Then every bot sends "/down" -> team wipe ->
##   checkpoint restore; for 40 s afterwards no fired scare may come again.
## Each bot prints "SCARE_SEQ id|kind|x,y,z;..." of the "all"-scope scares it received;
## tests/cases_scares.py compares the four sequences (identical ids / kinds / positions / order).

const MIN_GAP := 25.0


func scares() -> Array:
	var out: Array = []
	for i in bot.events.size():
		var e: Array = bot.events[i]
		if e[0] == &"scare":
			out.append([e[1], bot.event_msec[i]])
	return out


func has_scare(id: String) -> bool:
	for s: Array in scares():
		if String((s[0] as Dictionary).id) == id:
			return true
	return false


func run() -> void:
	await join(4)
	var me: int = bot.slot
	await check(String(GameState.data.checkpoint) == "reception", "debug start did not reach 'reception' (%s)" % GameState.data.checkpoint)
	# ---- 1. everyone in Reception: z1_chair --------------------------------------------------------
	await check(await bot.wait_until(func() -> bool: return has_scare("z1_chair"), 30.0), "slot %d: z1_chair never arrived" % me)
	await sync_all("a", 4)
	# ---- 2. split: slot 0 into the office, the others to the security checkpoint ---------------------
	if me == 0:
		await go([[3, 10], [2, 10]])
		await open_door(&"door_a")
		await go([[2, 11], [2, 12]])
		await check(await bot.wait_until(func() -> bool: return has_scare("z1_whisper"), 45.0), "slot 0: z1_whisper never arrived")
	else:
		await go([[5, 9], [6, 9]])
		if me == 1:
			await open_door(&"door_2")
		else:
			await check(await bot.wait_until(func() -> bool: return is_open(&"door_2"), 10.0), "door_2 never opened")
		await go([[7, 9], [8, 9], [9, 9 + (me - 2)]])
	await check(await bot.wait_until(func() -> bool: return has_scare("z1_monitor"), 70.0), "slot %d: z1_monitor never arrived" % me)
	await sync_all("b", 4)
	var before := scares().size()
	note("scares before the wipe: %s" % _ids())
	# ---- 3. team wipe -> checkpoint restore ------------------------------------------------------------
	say("/down")
	await check(await bot.wait_until(func() -> bool: return bot.count_events(&"checkpoint_restored") > 0, 25.0), "no checkpoint restore after the wipe")
	await bot.wait(40.0)
	# ---- assertions --------------------------------------------------------------------------------------
	var seen := {}
	var last_ms := -1
	var min_gap := 9999.0
	var seq: Array[String] = []
	for s: Array in scares():
		var d: Dictionary = s[0]
		var id := String(d.id)
		await check(not seen.has(id), "slot %d: scare %s arrived twice (%s)" % [me, id, _ids()])
		seen[id] = true
		if last_ms >= 0:
			min_gap = minf(min_gap, (int(s[1]) - last_ms) / 1000.0)
		last_ms = int(s[1])
		if d.has("slot"):
			await check(int(d.slot) == me, "slot %d received the player-scope scare %s meant for slot %d" % [me, id, int(d.slot)])
		else:
			var p: Vector3 = d.pos
			seq.append("%s|%s|%.2f,%.2f,%.2f" % [id, d.kind, p.x, p.y, p.z])
	await check(seen.has("z1_chair") and seen.has("z1_monitor"), "slot %d: missing all-scope scares (%s)" % [me, _ids()])
	await check((me == 0) == seen.has("z1_whisper"), "slot %d: z1_whisper delivery wrong (got it: %s)" % [me, seen.has("z1_whisper")])
	# Arrival-time gaps include network jitter; the server's gap is MIN_GAP.
	await check(min_gap >= MIN_GAP - 1.0, "slot %d: two scares only %.1f s apart (%s)" % [me, min_gap, _ids()])
	print("SCARE_SEQ %s %s" % [bot.bot_name, ";".join(seq)])
	detail = "slot %d; %d scares (%d before the wipe, none replayed after it); min gap %.1f s; ids %s" % [me, scares().size(), before, min_gap, _ids()]


func _ids() -> String:
	var a: Array[String] = []
	for s: Array in scares():
		a.append(String((s[0] as Dictionary).id))
	return ",".join(a)
