extends "res://scripts/test/scenarios/qa_lib.gd"
## Objective panel data, 4 clients. Server: --listener-off
## Walks the zone 1-2 slice (entrance, card, gate, lift, fuses, panel, generator) and, at
## every stage, all four clients publish "objective.taskbits" (chat) and must agree with
## each other and with the expected value. Tasks must tick in order; an optional "found"
## by one bot is visible to all and must not change the main objective.

var history: Array[String] = []


func _ready() -> void:
	GameState.changed.connect(func() -> void:
		var f := fp()
		if history.is_empty() or history[-1] != f:
			history.append(f))


func fp() -> String:
	var bits := ""
	for b in (GameState.data.get("tasks", []) as Array):
		bits += "1" if bool(b) else "0"
	return "%s.%s" % [GameState.data.objective, bits]


## All four clients must show `expected`, publish it and see the same from everybody.
func agree(tag: String, expected: String) -> void:
	await check(await bot.wait_until(func() -> bool: return fp() == expected, 8.0),
		"slot %d at %s: shows '%s', expected '%s' (history %s)" % [bot.slot, tag, fp(), expected, str(history)])
	say("%s%d:%s" % [tag, bot.slot, fp()])
	for s in 4:
		var prefix := "%s%d:" % [tag, s]
		await check(await bot.wait_until(func() -> bool:
			for e: Array in bot.events:
				if e[0] == &"chat" and String((e[1] as Dictionary).get("text", "")).begins_with(prefix):
					return true
			return false, 20.0), "slot %d never heard slot %d report at %s" % [bot.slot, s, tag])
		var heard := ""
		for e: Array in bot.events:
			if e[0] == &"chat" and String((e[1] as Dictionary).get("text", "")).begins_with(prefix):
				heard = String((e[1] as Dictionary).text).substr(prefix.length())
		await check(heard == expected, "slot %d reported '%s' at %s, expected '%s'" % [s, heard, tag, expected])


func _open_or_wait(door: StringName, opener: int) -> void:
	if bot.slot == opener:
		await open_door(door)
	else:
		await check(await bot.wait_until(func() -> bool: return is_open(door), 8.0), "slot %d never saw %s open" % [bot.slot, door])


func run() -> void:
	await join(4)
	var me: int = bot.slot
	var t0 := now_ms()
	await agree("a", "enter.0000")

	# ---- 1. entrance; slot 2 reads an optional document -------------------------------------
	await go([[4, 5]])
	await _open_or_wait(&"door_1", 0)
	await go([[4, 6], [4, 7], [4, 9], [6, 9]])
	await agree("b", "card.1000")
	if me == 2:
		await go([[4, 9], [4, 8]])
		bot.interact(&"doc_decom")
	await check(await bot.wait_until(func() -> bool: return GameState.is_found(&"doc_decom"), 8.0), "slot %d: optional document never became found" % me)
	await agree("c", "card.1000")      # optional found: main objective + tasks unchanged
	if me == 2:
		await go([[4, 9], [6, 9]])

	# ---- 2. card -> gate -> lift ---------------------------------------------------------------
	if me == 0:
		await go([[4, 9], [2, 10]])
		await open_door(&"door_a")
		await go([[2, 11], [2, 12]])
		bot.interact(&"card")
	await check(await bot.wait_until(func() -> bool: return GameState.has_item(&"access_card"), 8.0), "slot %d: no access card" % me)
	if me == 0:
		await go([[2, 11], [2, 10], [4, 9], [6, 9]])
	await agree("d", "gate.1100")
	await _open_or_wait(&"door_2", 0)
	await go([[7, 9], [8, 9], [9, 9]])
	await _open_or_wait(&"door_3", 0)
	await agree("e", "descend.1110")
	await go([[10, 9], [11, 9], [12, 9]])
	await _open_or_wait(&"door_4", 0)
	await go([[13, 9], [14, 9]])
	await agree("f", "fuses.0000")

	# ---- 3. fuses, one after the other ------------------------------------------------------------
	if me == 0:
		await go([[16, 9]])
		await open_door(&"door_5")
		await go([[16, 8], [16, 7], [16, 6], [15, 5]])
		bot.interact(&"fuse_b")
		await check(await bot.wait_until(func() -> bool: return bool(bot.state_of(&"fuse_b").get("taken", false)), 6.0), "fuse_b not taken")
		await go([[16, 6], [16, 7], [16, 8], [16, 9], [20, 9]])
	else:
		await go([[16, 9], [20, 9]])
	await agree("g", "fuses.1000")
	if me == 1:
		await go([[23, 9]])
		await open_door(&"door_6")
		await go([[23, 8], [23, 7], [23, 6], [24, 6]])
		bot.interact(&"fuse_a")
		await check(await bot.wait_until(func() -> bool: return bool(bot.state_of(&"fuse_a").get("taken", false)), 6.0), "fuse_a not taken")
		await go([[23, 6], [23, 7], [23, 8], [23, 9], [20, 9]])
	elif me > 1:
		await go([[23, 9], [20, 9]])
	await agree("h", "fuses.1100")

	# ---- 4. install both fuses (slot 0) ---------------------------------------------------------------
	await go([[20, 10], [20, 11], [20, 12]])
	await _open_or_wait(&"door_7", 0)
	await go([[19, 12], [18, 12], [15, 12]])
	await go([[14, 11]] if me == 0 else [[14, 13]])
	if me == 0:
		bot.interact(&"fuse_panel")
		await check(await bot.wait_until(func() -> bool: return int(bot.state_of(&"fuse_panel").get("fuses", 0)) == 1, 8.0), "first install never completed")
	await agree("i", "fuses.1100")     # one seated, one carried: still two found, not installed
	if me == 0:
		bot.interact(&"fuse_panel")
	await agree("j", "generator.1110")

	# ---- 5. generator -----------------------------------------------------------------------------------
	await go([[18, 12], [19, 12], [20, 12], [20, 13]])
	await _open_or_wait(&"door_8", 0)
	await go([[20, 14], [20, 15], [24, 15]])
	await _open_or_wait(&"door_9", 0)
	await go([[24, 14], [24, 13]])
	if me == 0:
		await go([[26, 12]])
		bot.interact(&"generator")
	await agree("k", "restricted.00")

	# History must show the ticks in order (identical snapshot never skipped past a stage).
	var want := ["fuses.0000", "fuses.1000", "fuses.1100", "generator.1110", "restricted.00"]
	var at := 0
	for h in history:
		if at < want.size() and h == want[at]:
			at += 1
	await check(at == want.size(), "slot %d: task history out of order: %s" % [me, str(history)])
	detail = "slot %d: %d stages agreed in %.0f s; history %s" % [me, 11, (now_ms() - t0) / 1000.0, str(history)]
