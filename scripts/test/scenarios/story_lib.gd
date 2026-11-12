extends BotScenario
## Shared helpers for the story_* playthrough scenarios (not a scenario itself).
## Everything goes through the real protocol: walking is c_move along straight
## lines between cell centres, every action is c_interact, every assertion reads
## replicated state (GameState, world states, events).

const SPEED := 5.5


func obj() -> String:
	return String(GameState.objective())


func say(msg: String) -> void:
	bot.log_line(msg)


func go(cells: Array, speed: float = SPEED) -> void:
	await bot.walk_cells(cells, speed)


## Waits for the objective to become `id`.
func expect_obj(id: String, timeout: float = 8.0) -> void:
	# In co-op a teammate may already have pushed the story past `id`: that still counts.
	var ok: bool = await bot.wait_until(func() -> bool: return obj() == id or (GameState.data.done as Array).has(id), timeout)
	await check(ok, "objective is '%s', expected '%s'" % [obj(), id])
	say("objective -> %s%s" % [id, "" if obj() == id else " (already passed, now %s)" % obj()])


func expect_checkpoint(id: String) -> void:
	var ok: bool = await bot.wait_until(func() -> bool: return String(GameState.data.checkpoint) == id, 5.0)
	await check(ok, "checkpoint is '%s', expected '%s'" % [String(GameState.data.checkpoint), id])


func is_open(door: StringName) -> bool:
	return bool(bot.state_of(door).get("open", false))


## Opens a door we are standing next to (no-op if a teammate already did).
func open_door(door: StringName, timeout: float = 8.0) -> void:
	await bot.wait(0.15)
	var t := 0.0
	while not is_open(door) and t < timeout:
		bot.interact(door)
		await bot.wait_until(func() -> bool: return is_open(door), 0.8)
		t += 0.8
	await check(is_open(door), "door %s did not open (state %s)" % [door, str(bot.state_of(door))])


## Interacts and waits until `done` holds (covers timed holds too).
func use(id: StringName, done: Callable, what: String, timeout: float = 12.0, arg: int = 0) -> void:
	await bot.wait(0.15)
	bot.interact(id, arg)
	var ok: bool = await bot.wait_until(done, timeout)
	await check(ok, "%s failed (%s state %s, objective %s)" % [what, id, str(bot.state_of(id)), obj()])


func take(id: StringName) -> void:
	await use(id, func() -> bool: return bool(bot.state_of(id).get("taken", false)), "pick up %s" % id, 5.0)


func read(id: StringName) -> void:
	await use(id, func() -> bool: return GameState.is_found(id), "read %s" % id, 5.0)


func flag(id: StringName) -> bool:
	return GameState.flag(id)


func wait_flag(id: StringName, timeout: float = 60.0) -> void:
	var ok: bool = await bot.wait_until(func() -> bool: return GameState.flag(id), timeout)
	await check(ok, "flag '%s' never set (objective %s)" % [id, obj()])


## Turns one frequency dial until it shows `digit`.
func set_dial(id: StringName, digit: int) -> void:
	for i in 12:
		var v := int(bot.state_of(id).get("v", 0))
		if v == digit:
			return
		bot.interact(id)
		await bot.wait_until(func() -> bool: return int(bot.state_of(id).get("v", 0)) != v, 2.0)
	await check(int(bot.state_of(id).get("v", 0)) == digit, "dial %s stuck at %s" % [id, str(bot.state_of(id))])


func set_code(a: int, b: int, c: int) -> void:
	await set_dial(&"freq_dial_0", a)
	await set_dial(&"freq_dial_1", b)
	await set_dial(&"freq_dial_2", c)


func notify_containing(text: String) -> bool:
	for e: Array in bot.events:
		if e[0] == &"notify" and String(e[1].get("text", "")).contains(text):
			return true
	return false


func line_seen(id: String) -> bool:
	for e: Array in bot.events:
		if e[0] == &"line" and String(e[1].get("id", "")) == id:
			return true
	return false


func wait_ending(expected: String, timeout: float = 70.0) -> void:
	var ok: bool = await bot.wait_until(func() -> bool: return bot.count_events(&"ending") > 0, timeout)
	await check(ok, "no ending event (objective %s)" % obj())
	var got := String(bot.last_event(&"ending").get("ending", ""))
	await check(got == expected, "ending '%s', expected '%s'" % [got, expected])
	await bot.wait(0.3)
	await check(String(GameState.data.ending) == expected, "GameState.ending is '%s'" % String(GameState.data.ending))


# --- shared route legs (cells are [col, row]) ------------------------------------------
## Yard -> reception -> card -> gate -> lift -> administration corridor (14, 9).
func leg_entrance() -> void:
	await go([[4, 4], [4, 5]])
	await open_door(&"door_1")
	await go([[4, 7]])
	await expect_obj("card")
	await expect_checkpoint("reception")
	await go([[2, 10]])
	await open_door(&"door_a")
	await go([[2, 12]])
	await take(&"card")
	await expect_obj("gate")
	await go([[2, 10], [6, 9]])
	await open_door(&"door_2")
	await go([[9, 9]])
	await open_door(&"door_3")
	await expect_obj("descend")
	await go([[12, 9]])
	await open_door(&"door_4")
	await go([[14, 9]])
	await expect_obj("fuses")
	await expect_checkpoint("admin")


func leg_fuse_b() -> void:
	await go([[16, 9]])
	await open_door(&"door_5")
	await go([[16, 7], [15, 4]])
	await take(&"fuse_b")
	await go([[16, 7], [16, 9]])


func leg_fuse_a() -> void:
	await go([[23, 9]])
	await open_door(&"door_6")
	await go([[23, 7], [24, 5]])
	await take(&"fuse_a")
	await go([[23, 7], [23, 9]])


## From the admin corridor: seat both fuses, start the generator, enter corridor K.
func leg_power() -> void:
	await go([[20, 9], [20, 12]])
	await open_door(&"door_7")
	await go([[18, 12], [14, 12]])
	await check(await bot.wait_until(func() -> bool: return GameState.item_count(&"fuse") >= 2, 90.0), "team never had two fuses")
	await use(&"fuse_panel", func() -> bool: return int(bot.state_of(&"fuse_panel").get("fuses", 0)) >= 1, "first fuse")
	await use(&"fuse_panel", func() -> bool: return int(bot.state_of(&"fuse_panel").get("fuses", 0)) >= 2, "second fuse")
	await expect_obj("generator")
	await go([[18, 12], [20, 12], [20, 13]])
	await open_door(&"door_8")
	await go([[20, 15], [24, 15]])
	await open_door(&"door_9")
	await go([[24, 13], [26, 12]])
	await use(&"generator", func() -> bool: return flag(&"power"), "generator")
	await expect_obj("restricted")
	await expect_checkpoint("power")
	await go([[24, 13], [24, 15], [27, 15]])
	await open_door(&"door_c")
	await go([[30, 15]])
	await expect_obj("wing")
	await go([[30, 9], [33, 9]])
	await open_door(&"door_d")
	await go([[36, 9]])
	await expect_obj("labkey")
	await expect_checkpoint("research")


## Concourse (36, 9): offices key, lab, Project HUSH. Ends on the concourse at (46, 9).
func leg_lab() -> void:
	await go([[38, 9]])
	await open_door(&"door_f")
	await go([[38, 7], [40, 5]])
	await take(&"research_key")
	await expect_obj("lab")
	await go([[38, 7], [38, 9], [46, 9]])
	await open_door(&"door_h")
	await expect_obj("hush")
	await go([[46, 7], [45, 4]])
	await read(&"doc_hush")
	await expect_obj("archive")
	await go([[46, 7], [46, 9]])


## Concourse -> observation chamber, throw the archive release. Ends at (51, 5).
func leg_release() -> void:
	await go([[55, 9], [55, 5]])
	await open_door(&"door_i")
	await go([[51, 5]])
	await check(await bot.wait_until(func() -> bool: return flag(&"beat_obs_glass"), 3.0), "observation beat did not fire")
	await check(line_seen("beat_obs_glass"), "observation beat line missing")


## Signal corridor east end (55, 17) -> breaker, logs. Ends in front of the dials (43, 23).
func leg_signal_power_logs() -> void:
	await go([[55, 18], [34, 18]])
	await open_door(&"door_n")
	await go([[34, 20], [35, 22]])
	await use(&"tx_power", func() -> bool: return flag(&"transmitter_power"), "transmitter breaker")
	await expect_obj("logs")
	await go([[37, 21]])
	await open_door(&"door_t")
	await go([[39, 21], [39, 22]])
	await read(&"term_txlog")
	await expect_obj("frequency")
	await go([[43, 23]])


## Q (anywhere on row 21+) -> relay chamber key -> blast door -> gallery (42, 29).
func leg_key_and_chamber() -> void:
	await go([[42, 21], [42, 23]])
	await open_door(&"door_q")
	await go([[42, 25]])
	await check(await bot.wait_until(func() -> bool: return flag(&"beat_relay_badges"), 3.0), "relay chamber beat did not fire")
	await go([[44, 26]])
	await take(&"transmitter_key")
	await expect_obj("to_chamber")
	await go([[42, 27]])
	await open_door(&"door_r")
	await go([[42, 29]])
	await expect_obj("arm")
	await expect_checkpoint("chamber")
	await go([[42, 32]])
	await use(&"transmitter", func() -> bool: return flag(&"transmitter_armed"), "arm transmitter", 10.0)
	await check(String(bot.state_of(&"transmitter").get("mode", "")) == "armed", "transmitter mode not 'armed'")
	await expect_obj("decide")
