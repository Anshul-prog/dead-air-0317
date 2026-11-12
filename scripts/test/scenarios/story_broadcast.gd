extends "res://scripts/test/scenarios/story_lib.gd"
## Full solo playthrough, new game -> every objective in order -> BROADCAST ending.
## Server flags: --listener-off


func run() -> void:
	var t0 := Time.get_ticks_msec()
	await check(await bot.connect_and_hello(), "connect failed: %s" % bot.rejected_reason)
	await check(await bot.enter_match(1, Config.Role.TECHNICIAN), "match did not start")
	await bot.wait(0.5)
	await expect_obj("enter")

	# Zones 1-2.
	await leg_entrance()
	await leg_fuse_b()
	await leg_fuse_a()
	await leg_power()

	# Zone 3.
	await leg_lab()
	await leg_release()
	# The archive door must still be locked before the release is thrown.
	await check(bool(bot.state_of(&"door_j").get("locked", false)), "archive door was not locked")
	await use(&"archive_release", func() -> bool: return flag(&"archive_release"), "archive release")
	await go([[55, 5], [55, 9], [39, 9]])
	await open_door(&"door_j")
	await go([[39, 11]])
	await expect_obj("master")
	# The bulkhead to zone 4 stays shut until the reel and the clue are in hand.
	await check(not flag(&"signal_access"), "signal_access set too early")
	await go([[37, 14]])
	await take(&"master_recording")
	await expect_obj("clue")
	await expect_checkpoint("recording")
	await go([[37, 12]])
	await read(&"doc_index")
	await expect_obj("to_signal")
	await check(flag(&"signal_access"), "signal_access not set after the clue")
	await go([[42, 12]])
	await open_door(&"door_k")
	await go([[44, 12]])
	await check(await bot.wait_until(func() -> bool: return flag(&"beat_server_hum"), 3.0), "server room beat did not fire")
	await go([[53, 13]])
	await open_door(&"door_l")
	await go([[55, 13], [55, 14]])
	await open_door(&"door_m")
	await go([[55, 17]])
	await expect_obj("txpower")
	await expect_checkpoint("signal")

	# Zone 4.
	await leg_signal_power_logs()
	await set_code(3, 1, 7)
	await use(&"freq_console", func() -> bool: return flag(&"frequency_set"), "carrier lock lever")
	await expect_obj("relay")
	await expect_checkpoint("frequency")
	# Solo relay sync: open the link door, arm B, walk the straight line to A.
	await go([[44, 21]])
	await open_door(&"door_u")
	await go([[50, 21]])
	await use(&"sync_b", func() -> bool: return bool(bot.state_of(&"sync_b").get("armed", false)), "arm panel B")
	await check(notify_containing("within 25 seconds"), "solo window (25 s) was not announced")
	var t_arm := Time.get_ticks_msec()
	await go([[33, 21]])
	await use(&"sync_a", func() -> bool: return flag(&"relay_synced"), "arm panel A")
	var sync_s := (Time.get_ticks_msec() - t_arm) / 1000.0
	await check(bool(bot.state_of(&"sync_a").get("locked", false)) and bool(bot.state_of(&"sync_b").get("locked", false)), "panels not locked in")
	await expect_obj("txkey")
	await check(bool(bot.state_of(&"door_r").get("locked", true)), "blast door should still be locked")

	# Zone 5.
	await leg_key_and_chamber()
	await go([[38, 33]])
	await check(await bot.wait_until(func() -> bool: return flag(&"beat_gallery_voice"), 3.0), "chamber beat did not fire")
	bot.interact(&"console_broadcast")
	await wait_ending("broadcast")
	await check(flag(&"ending_chosen") and flag(&"chose_broadcast"), "ending flags missing")
	await check(String(bot.state_of(&"transmitter").get("mode", "")) == "broadcast", "transmitter is not broadcasting")
	await check(line_seen("end_b_5"), "final answering voice line missing")
	await check(flag(&"power"), "power should stay on in the broadcast ending")
	var found: Array = GameState.data.found
	detail = "broadcast ending in %.0f s; solo relay sync took %.1f s of 25; %d collectibles read; done=%d objectives" % [
		(Time.get_ticks_msec() - t0) / 1000.0, sync_s, found.size(), (GameState.data.done as Array).size()]
