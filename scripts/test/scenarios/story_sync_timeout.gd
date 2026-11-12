extends "res://scripts/test/scenarios/story_lib.gd"
## Synchronized relay panels: with two living players, arming only ONE panel must
## time out after Config.sync_panel_window (4 s) and reset - no flag, no progress.
## Then the pair does it properly to prove the reset left the puzzle solvable.
##   --part=lead  arms panel A     --part=follow  stays idle first, then arms panel B
## Server flags: --listener-off --start=relay


func _armed(id: StringName) -> bool:
	return bool(bot.state_of(id).get("armed", false))


func run() -> void:
	var lead := String(bot.args.get("part", "lead")) == "lead"
	await check(await bot.connect_and_hello(), "connect failed: %s" % bot.rejected_reason)
	await check(await bot.enter_match(2, Config.Role.TECHNICIAN if lead else Config.Role.ANALYST), "match did not start")
	await bot.wait(1.0)
	await expect_obj("relay")
	if lead:
		await go([[39, 21]])
		await open_door(&"door_t")
		await go([[33, 21]])
		await bot.wait(1.0)
		await use(&"sync_a", func() -> bool: return _armed(&"sync_a"), "arm panel A", 5.0)
		var t0 := Time.get_ticks_msec()
		await check(notify_containing("within 4 seconds"), "team window (4 s) was not announced")
		await check(await bot.wait_until(func() -> bool: return not _armed(&"sync_a"), 10.0), "panel A never timed out")
		var held := (Time.get_ticks_msec() - t0) / 1000.0
		await check(held > 3.0 and held < 5.5, "panel stayed armed %.1f s, expected about 4" % held)
		await check(not flag(&"relay_synced"), "a single panel synchronised the relay")
		await check(not bool(bot.state_of(&"sync_a").get("locked", false)), "panel locked after a timeout")
		await check(notify_containing("dropped out"), "no timeout feedback")
		await expect_obj("relay")
		# Second attempt, together this time (the follower arms B when it sees A armed).
		await bot.wait(1.0)
		await use(&"sync_a", func() -> bool: return _armed(&"sync_a"), "re-arm panel A", 5.0)
		await wait_flag(&"relay_synced", 6.0)
		await expect_obj("txkey")
		detail = "single panel reset after %.1f s; second attempt with a partner synchronised" % held
	else:
		await go([[44, 21]])
		await open_door(&"door_u")
		await go([[50, 21]])
		# First arming: deliberately do nothing and watch it time out.
		await check(await bot.wait_until(func() -> bool: return _armed(&"sync_a"), 40.0), "lead never armed panel A")
		await check(await bot.wait_until(func() -> bool: return not _armed(&"sync_a"), 10.0), "panel A never reset")
		await check(not flag(&"relay_synced"), "relay synchronised without panel B")
		# Second arming: answer inside the window (Analyst hold is 2 s).
		await check(await bot.wait_until(func() -> bool: return _armed(&"sync_a"), 20.0), "lead never re-armed panel A")
		bot.interact(&"sync_b")
		await wait_flag(&"relay_synced", 6.0)
		await check(bool(bot.state_of(&"sync_b").get("locked", false)), "panel B not locked in")
		detail = "watched the timeout, then armed B inside the window"
