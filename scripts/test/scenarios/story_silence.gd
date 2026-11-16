extends "res://scripts/test/scenarios/story_lib.gd"
## Two bots play the whole game together and choose SILENCE.
##   --part=lead    (Technician) drives the objective chain
##   --part=follow  (Signal Analyst) fetches the second fuse, throws the archive
##                  release, plays Mara's tape, arms relay panel B inside the 4 s
##                  team window and confirms the final decision.
## Server flags: --listener-off


func _other_slot() -> int:
	for s: int in bot.players:
		if s != bot.slot:
			return s
	return -1


func _other_pos() -> Vector3:
	return bot.positions.get(_other_slot(), Vector3(-999, 0, -999))


func run() -> void:
	var lead := String(bot.args.get("part", "lead")) == "lead"
	await check(await bot.connect_and_hello(), "connect failed: %s" % bot.rejected_reason)
	await check(await bot.enter_match(2, Config.Role.TECHNICIAN if lead else Config.Role.ANALYST), "match did not start")
	await bot.wait(0.5)
	if lead:
		await _lead()
	else:
		await _follow()
	await wait_ending("silence", 120.0)
	await check(flag(&"chose_silence") and not flag(&"chose_broadcast"), "ending flags wrong")
	await check(String(bot.state_of(&"transmitter").get("mode", "")) == "destroyed", "array was not destroyed")
	await check(not flag(&"power"), "power should be dead after the silence ending")
	await check(line_seen("end_s_3"), "'recording lost' line missing")


func _lead() -> void:
	await leg_entrance()
	await leg_fuse_b()
	await leg_power()                 # waits at the panel until the follower's fuse arrives
	await leg_lab()
	# The follower throws the release in the observation chamber.
	await go([[39, 9]])
	await wait_flag(&"archive_release", 120.0)
	await open_door(&"door_j")
	await go([[39, 11]])
	await expect_obj("master")
	await go([[37, 14]])
	await take(&"master_recording")
	# The follower's tape (or nothing yet) provides the clue; make sure via the index if needed.
	if not await bot.wait_until(func() -> bool: return flag(&"signal_access"), 30.0):
		await go([[37, 12]])
		await read(&"doc_index")
	await wait_flag(&"signal_access", 10.0)
	await go([[37, 12], [42, 12]])
	await open_door(&"door_k")
	await go([[44, 12], [53, 13]])
	await open_door(&"door_l")
	await go([[55, 13], [55, 14]])
	await open_door(&"door_m")
	await go([[55, 17]])
	await expect_obj("txpower", 15.0)
	await leg_signal_power_logs()
	await set_code(3, 1, 7)
	await use(&"freq_console", func() -> bool: return flag(&"frequency_set"), "carrier lock lever")
	await expect_obj("relay")
	# Team sync: stand at panel A; the follower arms B when it sees us there.
	await go([[40, 21], [33, 21]])
	await check(await bot.wait_until(func() -> bool: return bool(bot.state_of(&"sync_b").get("armed", false)), 60.0), "follower never armed panel B")
	var _notes: Array = []
	for e: Array in bot.events:
		if e[0] == &"notify":
			_notes.append(String(e[1].get("text", "")))
	await check(notify_containing("within 4 seconds"), "team window (4 s) was not announced; notifies: %s" % str(_notes.slice(-5)))
	await use(&"sync_a", func() -> bool: return flag(&"relay_synced"), "arm panel A", 6.0)
	await expect_obj("txkey")
	await go([[39, 21]])
	await leg_key_and_chamber()
	await go([[46, 33]])
	# Propose SILENCE: with two living players this must NOT end the game yet.
	await use(&"console_silence", func() -> bool: return int(bot.state_of(&"console_silence").get("stage", 0)) == 1, "propose silence", 9.0)
	await check(not flag(&"ending_chosen"), "one player alone decided the ending in a 2-player team")
	# Holding it again ourselves must not count as the confirmation.
	bot.interact(&"console_silence")
	await bot.wait(1.0)
	await check(bot.count_events(&"ending") == 0 and not flag(&"ending_chosen"), "proposer confirmed their own choice")
	detail = "lead: proposed silence, teammate confirmed"


func _follow() -> void:
	# Out of the yard once the lead has the entrance open.
	await check(await bot.wait_until(func() -> bool: return is_open(&"door_1"), 30.0), "lead never opened the entrance")
	await go([[4, 4], [4, 7]])
	await check(await bot.wait_until(func() -> bool: return is_open(&"door_3"), 60.0), "lead never opened the gate")
	await go([[6, 9]])
	await open_door(&"door_2")
	await go([[12, 9]])
	await open_door(&"door_4")
	await go([[14, 9]])
	# Split: this bot fetches the storage-room fuse.
	await leg_fuse_a()
	await go([[26, 9]])
	await wait_flag(&"power", 120.0)
	await open_door(&"door_b")
	await go([[33, 9]])
	await open_door(&"door_d")
	await go([[36, 9]])
	# Observation chamber: wait for the team to need the archive, then release it.
	await go([[55, 9], [55, 5]])
	await open_door(&"door_i")
	await go([[51, 5]])
	await check(await bot.wait_until(func() -> bool: return obj() == "archive", 150.0), "objective never reached 'archive' (is %s)" % obj())
	await use(&"archive_release", func() -> bool: return flag(&"archive_release"), "archive release")
	# Server room through the service door; Mara's tape carries the frequency clue.
	await go([[55, 5], [55, 13]])
	await open_door(&"door_l")
	await go([[53, 13], [50, 12]])
	await read(&"tape_mara")
	await wait_flag(&"signal_access", 90.0)
	await go([[53, 13], [55, 13], [55, 14]])
	await open_door(&"door_m")
	await go([[55, 18], [49, 18]])
	await open_door(&"door_p")
	await go([[49, 20], [50, 21]])
	# Relay panel B: arm when the lead is standing at panel A.
	await check(await bot.wait_until(func() -> bool: return obj() == "relay", 200.0), "objective never reached 'relay' (is %s)" % obj())
	await check(await bot.wait_until(func() -> bool: return _other_pos().distance_to(bot.cell(33, 21)) < 2.5, 60.0), "lead never reached panel A")
	await use(&"sync_b", func() -> bool: return bool(bot.state_of(&"sync_b").get("armed", false)), "arm panel B", 6.0)
	await wait_flag(&"relay_synced", 8.0)
	# Follow into the chamber.
	await go([[49, 20], [49, 18], [41, 18]])
	await open_door(&"door_o")
	await go([[41, 20], [42, 23]])
	await open_door(&"door_q", 30.0)
	await go([[42, 27]])
	await check(await bot.wait_until(func() -> bool: return GameState.has_item(&"transmitter_key") or is_open(&"door_r"), 60.0), "no activation key")
	await open_door(&"door_r", 30.0)
	await go([[42, 29], [46, 32]])
	await check(await bot.wait_until(func() -> bool: return int(bot.state_of(&"console_silence").get("stage", 0)) == 1, 120.0), "lead never proposed silence")
	await bot.wait(1.5)
	bot.interact(&"console_silence")
	detail = "follow: fuse, archive release, tape clue, panel B, confirmed silence"
