extends "res://scripts/test/scenarios/story_lib.gd"
## Frequency calibration console: a wrong code is rejected with feedback and without
## punishment, timed hints arrive (shortened with --hint-delay), the Signal Analyst
## gets the receiver clue on first touch, and 3-1-7 locks the carrier.
## Server flags: --listener-off --start=frequency --hint-delay=3   (bot role = Analyst)


func run() -> void:
	await check(await bot.connect_and_hello(), "connect failed: %s" % bot.rejected_reason)
	await check(await bot.enter_match(1, Config.Role.ANALYST), "match did not start")
	await bot.wait(1.0)
	await expect_obj("frequency")
	await expect_checkpoint("signal")
	await check(flag(&"transmitter_power"), "debug start did not grant transmitter power")
	await go([[55, 18], [41, 18]])
	await open_door(&"door_o")
	await go([[41, 20], [43, 23]])

	# Analyst clue on the first dial touch.
	await set_dial(&"freq_dial_0", 1)
	await check(await bot.wait_until(func() -> bool: return notify_containing("03:17"), 3.0), "analyst never got the receiver clue")
	await check(line_seen("analyst_clue"), "analyst clue line missing")

	# Wrong code 1-0-0: rejected, team told, small noise, nothing unlocked, nobody hurt.
	bot.noises.clear()
	bot.interact(&"freq_console")
	await check(await bot.wait_until(func() -> bool: return int(bot.state_of(&"freq_console").get("fails", 0)) == 1, 3.0), "wrong code was not counted")
	await check(not flag(&"frequency_set"), "wrong code was accepted")
	await check(notify_containing("Carrier rejected at 1-0-0"), "no rejection feedback")
	var pz: Dictionary = bot.last_event(&"puzzle")
	await check(not pz.is_empty() and not bool(pz.get("ok", true)), "no puzzle-fail event")
	var buzz: Array[Dictionary] = bot.noises_of(&"panel", bot.slot)
	await check(not buzz.is_empty() and float(buzz[-1].radius) < 9.0, "wrong code should make a small noise")
	await check(int(bot.my().get("state", 0)) == Config.PState.NORMAL, "player was punished for a wrong code")
	await expect_obj("frequency")

	# Progressive hints (server started with --hint-delay=3: at 3 s, 6 s, 9 s on this objective).
	await check(await bot.wait_until(func() -> bool: return bot.count_events(&"hint") >= 2, 20.0), "only %d hint(s) arrived" % bot.count_events(&"hint"))
	await check(line_seen("hint_freq_1") and line_seen("hint_freq_2"), "hint lines not sent in order")
	var hint_text := String(bot.last_event(&"hint").get("text", ""))

	# Correct code.
	await set_code(3, 1, 7)
	await use(&"freq_console", func() -> bool: return flag(&"frequency_set"), "carrier lock lever")
	await expect_obj("relay")
	await expect_checkpoint("frequency")
	# Dials are frozen once the carrier is locked.
	bot.interact(&"freq_dial_0")
	await bot.wait(0.5)
	await check(int(bot.state_of(&"freq_dial_0").get("v", -1)) == 3, "dial moved after the lock")
	detail = "wrong 1-0-0 rejected (noise %.1f m), %d hints (last: '%s'), analyst clue ok, 3-1-7 accepted" % [
		float(buzz[-1].radius), bot.count_events(&"hint"), hint_text]
