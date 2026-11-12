extends "res://scripts/test/scenarios/qa_lib.gd"
## Replication + race conditions between N clients (default 4). Server: --listener-off
## Bots are identical; behaviour depends on the slot the server assigns.
##   1. door_1 opened by slot 0 -> every client sees it open
##   2. door_3 (key door) stays shut without the access card
##   3. ALL clients request the same pickup (access card) in the same instant, twice each
##      -> exactly one `pickup` event, item count 1, same on every client
##   4. key item is in GameState for everybody; the key door opens for slot 0 and everyone sees it
##   5. distraction pickup raises only the picker's count (the others never change)
## Extra args: --n=<players>   --lossy=1 relaxes timing (used by qa_netcond).

var _n := 4


func barrier(tag: String, timeout: float = 40.0) -> void:
	say("%s%d" % [tag, bot.slot])
	for s in _n:
		await wait_said("%s%d" % [tag, s], timeout)


func _stand(cx: int, cz: int) -> void:
	await bot.walk_to(bot.cell(cx, cz), 4.0)


func _distractions() -> Dictionary:
	var out := {}
	for s: int in bot.players:
		out[s] = int(pl(s).get("distractions", -1))
	return out


func _pickups_of(item_id: String) -> int:
	var c := 0
	for e: Array in bot.events:
		if e[0] == &"pickup" and String((e[1] as Dictionary).get("id", "")) == item_id:
			c += 1
	return c


func run() -> void:
	_n = int(arg("n", "4"))
	var me := 0
	await join(_n)
	me = bot.slot
	var t_start := now_ms()

	# ---- 1. door_1 --------------------------------------------------------------------------
	var yard := [[4, 5], [3, 5], [5, 5], [4, 4]]
	await go([yard[me]])
	await barrier("a")
	if me == 0:
		await check(not is_open(&"door_1"), "door_1 already open at start")
		await open_door(&"door_1")
	else:
		await check(await bot.wait_until(func() -> bool: return is_open(&"door_1"), 5.0), "slot %d never saw door_1 open" % me)
	await go([[4, 5], [4, 6], [4, 7]])
	await barrier("b")

	# ---- 2. security door + the locked gate ---------------------------------------------------
	var recep := [[6, 9], [6, 8], [6, 10], [5, 9]]
	await go([recep[me]])
	if me == 0:
		await open_door(&"door_2")
	else:
		await check(await bot.wait_until(func() -> bool: return is_open(&"door_2"), 5.0), "slot %d never saw door_2 open" % me)
	await go([[6, 9], [7, 9], [8, 9]])
	await barrier("c")
	if me == 0:
		await go([[9, 9]])
		bot.interact(&"door_3")
		await bot.wait(1.2)
		await check(not is_open(&"door_3"), "key door door_3 opened without the access card: %s" % str(bot.state_of(&"door_3")))
		await check(not GameState.has_item(&"access_card"), "access card already owned")
	await barrier("d")

	# ---- 3. same-frame pickup race ------------------------------------------------------------
	await go([[7, 9], [6, 9], [4, 9], [2, 10]])
	if me == 0:
		await open_door(&"door_a")
	else:
		await check(await bot.wait_until(func() -> bool: return is_open(&"door_a"), 6.0), "slot %d never saw door_a open" % me)
	await go([[2, 11], [2, 12]])
	var posts := [[1, 12], [2, 12], [3, 12], [1, 13], [3, 13]]
	await go([posts[me]])
	await barrier("e")
	await check(not bool(bot.state_of(&"card").get("taken", true)), "card already taken")
	if me == 0:
		say("go%d" % (int(Time.get_unix_time_from_system() * 1000.0) + 2500))
	var got := {"tag": ""}
	await bot.wait_until(func() -> bool:
		for e: Array in bot.events:
			if e[0] == &"chat" and String((e[1] as Dictionary).get("text", "")).begins_with("go"):
				got.tag = String((e[1] as Dictionary).text)
				return true
		return false, 10.0)
	var go_tag: String = got.tag
	await check(go_tag != "", "no go signal")
	var fire_at := go_tag.substr(2).to_int()
	await bot.wait_until(func() -> bool: return Time.get_unix_time_from_system() * 1000.0 >= fire_at, 8.0)
	var fired_late := int(Time.get_unix_time_from_system() * 1000.0) - fire_at
	bot.interact(&"card")
	bot.interact(&"card")
	await bot.wait(2.5)
	await check(bool(bot.state_of(&"card").get("taken", false)), "slot %d: card not shown as taken" % me)
	await check(_pickups_of("card") == 1, "slot %d saw %d pickup events for one card (double grant)" % [me, _pickups_of("card")])
	await check(GameState.item_count(&"access_card") == 1, "slot %d: access_card count is %d (expected exactly 1)" % [me, GameState.item_count(&"access_card")])
	var winner := int(bot.last_event(&"pickup").get("slot", -1))
	await check(winner >= 0 and winner < _n, "pickup event names slot %d" % winner)
	say("win%d_%d" % [me, winner])
	await bot.wait(1.2)
	for s in _n:
		var t := "win%d_%d" % [s, winner]
		await check(await bot.wait_until(func() -> bool: return said(t), 8.0), "slot %d saw winner %d but slot %d disagrees" % [me, winner, s])
	await barrier("f")

	# ---- 4. key door opens for the whole team ---------------------------------------------------
	await go([[2, 12], [2, 11], [2, 10], [4, 9], [6, 9], [7, 9], [8, 9]])
	var sec := [[9, 9], [8, 8], [9, 8], [8, 10]]
	await go([sec[me]])
	await barrier("g")
	if me == 0:
		await open_door(&"door_3")
	await check(await bot.wait_until(func() -> bool: return is_open(&"door_3"), 5.0), "slot %d: door_3 not open after the card was collected" % me)

	# ---- 5. distraction pickup: only the picker's count rises ---------------------------------------
	await barrier("h")
	var before := _distractions()
	var picker := 1
	if me == picker:
		await go([[9, 10]])
		bot.interact(&"dist_sec")
	await check(await bot.wait_until(func() -> bool: return bool(bot.state_of(&"dist_sec").get("taken", false)), 5.0), "slot %d: dist_sec not taken" % me)
	await bot.wait(1.0)
	var after := _distractions()
	for s in _n:
		var want := int(before.get(s, -1)) + (2 if s == picker else 0)
		await check(int(after.get(s, -2)) == want, "slot %d sees slot %d with %d distractions, expected %d (before %d)" % [me, s, int(after.get(s, -2)), want, int(before.get(s, -1))])
	if me != picker:
		bot.interact(&"dist_sec")           # already taken: must not give anything
	await bot.wait(1.2)
	var final := _distractions()
	await check(str(final) == str(after), "a second claim on a taken pickup changed counts: %s -> %s" % [str(after), str(final)])
	await check(_pickups_of("dist_sec") == 1, "slot %d saw %d pickup events for dist_sec" % [me, _pickups_of("dist_sec")])
	if not bot.args.has("latency") and not bot.args.has("loss"):
		await check(corrections() == 0, "honest walking was corrected %d times" % corrections())
	detail = "slot %d; card winner slot %d (my fire %+d ms vs target); distractions %s; %.0f s" % [me, winner, fired_late, str(final), (now_ms() - t_start) / 1000.0]
