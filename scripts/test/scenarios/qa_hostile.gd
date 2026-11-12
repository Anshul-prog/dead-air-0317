extends "res://scripts/test/scenarios/qa_lib.gd"
## Hostile / malformed input (matrix item 21). The server must not crash, hang or
## change state. Parts (one bot process each, same server):
##   good      honest player; starts the match, keeps measuring responsiveness
##   prehello  gameplay RPCs before c_hello -> ignored; kicked after the auth timeout
##   proto     wrong protocol number -> rejected
##   types     joins the running match, sends wrong types / NaN / INF / huge strings /
##             out-of-range values / server->client RPCs / double hello
##   flood     joins the running match, 2000 c_move + 2000 c_interact in one burst
## Server flags: --listener-off


func run() -> void:
	match part():
		"good":
			await _good()
		"prehello":
			await _prehello()
		"proto":
			await _proto()
		"types":
			await _types()
		"flood":
			await _flood()
		"typeflood":
			await _typeflood()
		"slotfill":
			await _slotfill()
		"joiner":
			await _joiner()
		_:
			await check(false, "unknown part")


# --- honest observer ---------------------------------------------------------------------
func _good() -> void:
	await join(1)
	var duration := float(arg("duration", "34"))
	var obj0 := String(GameState.data.objective)
	var cp0 := String(GameState.data.checkpoint)
	await go([[4, 4], [4, 5]], 4.0)
	bot.reset_snap_stats()
	var t0 := now_ms()
	var rt: Array[int] = []
	var toggles := 0
	var want_open := true
	# Toggle door_1 every 1.5 s and measure the request -> replicated state round trip.
	while now_ms() - t0 < int(duration * 1000.0):
		var sent := now_ms()
		bot.interact(&"door_1")
		var target := want_open
		var ok: bool = await bot.wait_until(func() -> bool: return is_open(&"door_1") == target, 3.0)
		await check(ok, "honest player's door interaction got no answer within 3 s at t=%.1fs (server stalled?)" % ((now_ms() - t0) / 1000.0))
		rt.append(now_ms() - sent)
		toggles += 1
		want_open = not want_open
		await bot.wait(1.5)
	var hz := snap_hz()
	var worst := 0
	for v in rt:
		worst = maxi(worst, v)
	await check(Net.is_online(), "honest player lost its connection")
	await check(hz > 17.0, "snapshot rate fell to %.1f Hz while hostile clients were active" % hz)
	await check(bot.snap_gap_max_msec < 500, "snapshot gap of %d ms while hostile clients were active" % bot.snap_gap_max_msec)
	await check(worst < 800, "door round trip peaked at %d ms" % worst)
	# Nothing a hostile client did may have changed shared state.
	await check(String(GameState.data.objective) == obj0 and String(GameState.data.checkpoint) == cp0,
		"shared state changed: objective %s->%s checkpoint %s->%s" % [obj0, GameState.data.objective, cp0, GameState.data.checkpoint])
	await check((GameState.data.items as Dictionary).is_empty(), "items appeared: %s" % str(GameState.data.items))
	await check(pstate(bot.slot) == PS.NORMAL, "honest player state is %d" % pstate(bot.slot))
	var bad_chat := 0
	for e: Array in bot.events:
		if e[0] == &"chat" and String((e[1] as Dictionary).get("text", "")).length() > 120:
			bad_chat += 1
	await check(bad_chat == 0, "oversized chat was relayed")
	await check(bot.count_events(&"qa_forged") == 0 and not notified("FORGED"), "a client-forged s_event reached another client")
	detail = "%d door round trips, worst %d ms; snapshots %.1f Hz, max gap %d ms; chat events relayed: %d" % [
		toggles, worst, hz, bot.snap_gap_max_msec, bot.count_events(&"chat")]


# --- before hello -------------------------------------------------------------------------
func _prehello() -> void:
	var host := String(bot.args.get("host", "127.0.0.1"))
	var port := int(bot.args.get("port", Config.DEFAULT_PORT))
	for attempt in 8:
		Net.connect_to(host, port)
		if await bot.wait_until(func() -> bool: return bot.connected or bot.disconnected, 3.0) and bot.connected:
			break
		Net.close()
		bot.disconnected = false
		await bot.wait(0.5)
	await check(bot.connected, "could not connect")
	var t0 := now_ms()
	Net.c_lobby_set.rpc_id(1, 0, true)
	Net.c_lobby_start.rpc_id(1)
	Net.c_move.rpc_id(1, bot.cell(20, 9), 0.0, 0.0, 0)
	Net.c_interact.rpc_id(1, &"door_1", 0)
	Net.c_throw.rpc_id(1, Vector3(1, 0, 0))
	Net.c_chat.rpc_id(1, "unauthenticated hello")
	Net.c_request_restart.rpc_id(1)
	Net.c_leave.rpc_id(1)
	await bot.wait(1.5)
	await check(bot.slot < 0 and bot.lobby.is_empty() and not bot.in_match and bot.events.is_empty() and bot.snapshots == 0,
		"server answered an unauthenticated peer (slot %d, lobby %s, events %d, snapshots %d)" % [bot.slot, str(bot.lobby), bot.events.size(), bot.snapshots])
	var ok: bool = await bot.wait_until(func() -> bool: return bot.rejected_reason != "" or bot.disconnected, 12.0)
	var waited := (now_ms() - t0) / 1000.0
	await check(ok, "unauthenticated peer was not kicked within 12 s")
	await check(bot.rejected_reason.contains("timed out"), "expected an auth-timeout rejection, got '%s'" % bot.rejected_reason)
	await check(await bot.wait_until(func() -> bool: return bot.disconnected, 3.0), "rejected but the connection stayed open")
	detail = "ignored before hello; kicked after %.1f s with '%s'" % [waited, bot.rejected_reason]


func _proto() -> void:
	var ok := await hello_raw("", "Proto", "proto", Config.PROTOCOL + 96)
	await check(not ok, "server accepted protocol %d" % (Config.PROTOCOL + 96))
	await check(bot.rejected_reason.contains("Version"), "expected a version rejection, got '%s'" % bot.rejected_reason)
	await check(await bot.wait_until(func() -> bool: return bot.disconnected, 3.0), "rejected but not disconnected")
	detail = "rejected: %s" % bot.rejected_reason


# --- malformed payloads -------------------------------------------------------------------
func _types() -> void:
	await check(await bot.connect_and_hello(), "connect failed: %s" % bot.rejected_reason)
	await check(await bot.enter_match(1), "late join did not put me in the match")
	await bot.wait(0.8)
	var my_slot: int = bot.slot
	var my_name := String(bot.my().get("name", ""))
	var home: Vector3 = bot.pos
	var d0 := int(bot.my().get("distractions", -1))
	bot.streaming = false
	var sent := 0

	# 1. second hello (different identity) must be ignored.
	Net.c_hello.rpc_id(1, "", "Impostor", "someone-else", Config.PROTOCOL)
	Net.c_hello.rpc_id(1, "", "Impostor2", "good", Config.PROTOCOL)
	sent += 2
	await bot.wait(0.6)
	await check(bot.slot == my_slot and String(bot.my().get("name", "")) == my_name and Net.is_online(),
		"second c_hello changed identity (slot %d name %s)" % [bot.slot, bot.my().get("name", "")])

	# 2. non-finite / absurd movement.
	for v: Vector3 in [Vector3(NAN, 0, 0), Vector3(INF, 0, 0), Vector3(0, -INF, 0), Vector3(1e30, 0, 1e30),
			Vector3(home.x, 500.0, home.z), Vector3(home.x, -500.0, home.z), bot.cell(20, 9), bot.cell(-5, -5)]:
		Net.c_move.rpc_id(1, v, 0.0, 0.0, 0)
		sent += 1
	Net.c_move.rpc_id(1, home, NAN, 0.0, 0)
	Net.c_move.rpc_id(1, home, 0.0, INF, 0)
	Net.c_move.rpc_id(1, home, 1e30, -1e30, 0x7fffffff)
	Net.c_move.rpc_id(1, home, 0.0, 0.0, -1)
	sent += 4
	await bot.wait(0.6)
	await check(ppos(my_slot).distance_to(home) < 0.3, "bad movement moved me to %s" % ppos(my_slot))
	var sp: Array = bot.snap_players.get(my_slot, [])
	await check(sp.size() >= 5 and is_finite(float(sp[2])) and is_finite(float(sp[3])) and absf(float(sp[2])) <= PI + 0.01,
		"non-finite / unwrapped yaw was replicated: %s" % str(sp))
	await check(int(sp[4]) & ~(Config.MF_CROUCH | Config.MF_LIGHT) == 0, "unknown flag bits were replicated: %d" % int(sp[4]))

	# 3. out-of-range / unknown arguments on every action.
	Net.c_interact.rpc_id(1, &"no_such_object", 0)
	Net.c_interact.rpc_id(1, &"", -99999)
	Net.c_interact.rpc_id(1, &"generator", 2147483647)
	Net.c_interact.rpc_id(1, &"door_3", 0)
	Net.c_throw.rpc_id(1, Vector3.ZERO)
	Net.c_throw.rpc_id(1, Vector3(NAN, NAN, NAN))
	Net.c_throw.rpc_id(1, Vector3(INF, 0, 0))
	Net.c_revive.rpc_id(1, -1, true)
	Net.c_revive.rpc_id(1, 99999, true)
	Net.c_revive.rpc_id(1, my_slot, true)
	sent += 10
	await bot.wait(0.9)
	Net.c_revive.rpc_id(1, -2147483648, false)
	Net.c_call_help.rpc_id(1)
	Net.c_ping.rpc_id(1, Vector3(NAN, 0, 0), 0)
	Net.c_ping.rpc_id(1, home, 99)
	Net.c_ping.rpc_id(1, home, -1)
	Net.c_ping.rpc_id(1, home + Vector3(5000, 0, 0), 1)
	Net.c_quick_msg.rpc_id(1, -1)
	Net.c_quick_msg.rpc_id(1, 100)
	Net.c_request_restart.rpc_id(1)       # not the owner
	Net.c_lobby_set.rpc_id(1, 999, false)
	Net.c_lobby_set.rpc_id(1, -3, true)
	Net.c_lobby_start.rpc_id(1)
	sent += 12
	await bot.wait(0.9)
	await check(bot.count_events(&"ping") == 0, "an invalid ping was relayed")
	await check(bot.count_events(&"quick_msg") == 0, "an out-of-range quick message was relayed")
	await check(bot.count_events(&"call_help") == 0 and bot.noises_of(&"call").is_empty(), "call_help accepted from a healthy player")
	await check(bot.count_events(&"team_fail") == 0, "a non-owner forced a restart")
	await check(bot.count_events(&"throw") == 0 and int(bot.my().get("distractions", -1)) == d0, "an invalid throw was accepted")
	await check(pstate(my_slot) == PS.NORMAL, "state changed to %d" % pstate(my_slot))
	await check(not is_open(&"door_3"), "remote door interaction accepted")

	# 4. huge strings.
	var huge := "A".repeat(200000)
	Net.c_chat.rpc_id(1, huge)
	Net.c_chat.rpc_id(1, "[b]markup[/b]\n\twith\u0000controls\u007f")
	Net.c_interact.rpc_id(1, StringName(huge), 0)
	sent += 3
	await bot.wait(1.2)
	var longest := 0
	var saw_ctrl := false
	for e: Array in bot.events:
		if e[0] == &"chat":
			var text := String((e[1] as Dictionary).get("text", ""))
			longest = maxi(longest, text.length())
			for i in text.length():
				var c := text.unicode_at(i)
				if c < 32 or c == 127 or c == 91 or c == 93:
					saw_ctrl = true
	await check(longest <= 120, "chat of %d chars was relayed" % longest)
	await check(not saw_ctrl, "control characters / brackets survived chat sanitising")

	# 5. wrong argument TYPES and COUNTS (raw rpc_id bypasses the client-side signature).
	var before_events: int = bot.events.size()
	Net.rpc_id(1, &"c_move", "not a vector", "x", null, [1, 2])
	Net.rpc_id(1, &"c_move", {"x": 1}, 0.0, 0.0, 0)
	Net.rpc_id(1, &"c_move", home, 0.0, 0.0, "flags")
	Net.rpc_id(1, &"c_interact", 12345, "arg")
	Net.rpc_id(1, &"c_interact", [&"door_1"], 0)
	Net.rpc_id(1, &"c_interact", null, null)
	Net.rpc_id(1, &"c_throw", "east")
	Net.rpc_id(1, &"c_throw", 7)
	Net.rpc_id(1, &"c_revive", "zero", "yes")
	Net.rpc_id(1, &"c_revive", Vector3.ONE, 1)
	sent += 10
	await bot.wait(1.3)
	Net.rpc_id(1, &"c_ping", 1, 2)
	Net.rpc_id(1, &"c_ping", "here", "now")
	Net.rpc_id(1, &"c_quick_msg", "one")
	Net.rpc_id(1, &"c_quick_msg", 2.5)
	Net.rpc_id(1, &"c_chat", 12345)
	Net.rpc_id(1, &"c_chat", ["a", "b"])
	Net.rpc_id(1, &"c_hello", 1, 2, 3, "four")
	Net.rpc_id(1, &"c_lobby_set", "medic", "yes")
	sent += 8
	await bot.wait(1.3)
	# wrong argument counts
	Net.rpc_id(1, &"c_move")
	Net.rpc_id(1, &"c_move", home, 0.0, 0.0, 0, 1, 2, 3)
	Net.rpc_id(1, &"c_interact")
	Net.rpc_id(1, &"c_revive", 0)
	Net.rpc_id(1, &"c_leave", "bye", 1)
	sent += 5
	await bot.wait(1.0)
	var still_online_after_types := Net.is_online()

	# 6. server->client RPCs sent by a client (must be refused by the authority check).
	if still_online_after_types:
		Net.rpc_id(1, &"s_event", &"qa_forged", {"text": "FORGED"})
		Net.rpc_id(1, &"s_event", &"notify", {"text": "FORGED by a client"})
		Net.rpc_id(1, &"s_game_state", {"items": {"access_card": 9, "fuse": 9}, "flags": {"power": true}, "objective": "hacked"})
		Net.rpc_id(1, &"s_world_state", &"door_3", {"open": true, "locked": false})
		Net.rpc_id(1, &"s_player_state", 0, {"state": PS.ELIMINATED})
		Net.rpc_id(1, &"s_reject", "FORGED")
		Net.rpc_id(1, &"s_match_start", {})
		Net.rpc_id(1, &"s_welcome", 0, {})
		Net.rpc_id(1, &"s_noise", {"id": 1, "pos": home, "category": &"generator", "radius": 999.0, "slot": 0, "surface": &"", "loudness": 3.0})
		Net.rpc_id(1, &"s_snapshot", 0, [], [])
		Net.rpc_id(1, &"s_lobby", {})
		Net.rpc_id(1, &"s_world_full", {})
		sent += 12
		# A method that does not exist at all.
		Net.rpc_id(1, &"no_such_rpc", 1, 2, 3)
		sent += 1
	await bot.wait(1.5)
	await check(bot.events.size() - before_events <= 2, "malformed payloads produced %d events" % (bot.events.size() - before_events))
	await check(String(GameState.data.objective) != "hacked" and (GameState.data.items as Dictionary).is_empty(), "forged game state took effect")
	await check(bot.noises_of(&"generator").is_empty(), "forged noise came back from the server")

	# The server may legitimately kick a peer for this; what matters is that it stays up and
	# an honest move still works for a peer that is still connected.
	var verdict := "kicked: %s" % (bot.rejected_reason if bot.rejected_reason != "" else "connection closed")
	if Net.is_online():
		bot.pos = home
		bot.streaming = true
		await bot.walk_to(home + Vector3(0, 0, 1.5), 3.0)
		var ok: bool = await bot.wait_until(func() -> bool: return ppos(my_slot).distance_to(home + Vector3(0, 0, 1.5)) < 0.3, 3.0)
		await check(ok, "after the malformed burst the server no longer tracks my honest movement (server pos %s)" % ppos(my_slot))
		verdict = "still connected, honest movement accepted afterwards"
	detail = "%d malformed RPCs sent; %s; online after wrong-type burst: %s" % [sent, verdict, still_online_after_types]


# --- flood ----------------------------------------------------------------------------------
func _flood() -> void:
	await check(await bot.connect_and_hello(), "connect failed: %s" % bot.rejected_reason)
	await check(await bot.enter_match(1), "late join did not put me in the match")
	await bot.wait(0.8)
	var home: Vector3 = bot.pos
	bot.streaming = false
	var t0 := now_ms()
	var sent := 0
	# 2000 moves + 2000 interacts, spread over ~1 second (4 frames x 500 each).
	for burst in 4:
		for i in 500:
			Net.c_move.rpc_id(1, home + Vector3(0.001 * i, 0, 0), 0.0, 0.0, 0)
			Net.c_interact.rpc_id(1, &"door_1", 0)
			sent += 2
		await bot.wait(0.25)
		if not Net.is_online():
			break
	var kicked: bool = await bot.wait_until(func() -> bool: return bot.disconnected or not Net.is_online(), 6.0)
	var took := (now_ms() - t0) / 1000.0
	# Keep hammering if the first wave was not enough (report how much it took).
	var waves := 1
	while not kicked and waves < 6:
		for i in 1000:
			Net.c_interact.rpc_id(1, &"door_1", 0)
			Net.c_chat.rpc_id(1, "spam %d" % i)
			sent += 2
		waves += 1
		kicked = await bot.wait_until(func() -> bool: return bot.disconnected or not Net.is_online(), 3.0)
		took = (now_ms() - t0) / 1000.0
	await check(kicked, "flooder was never disconnected after %d RPCs in %.1f s" % [sent, took])
	detail = "flooder disconnected after %d RPCs, %.1f s (%d wave(s)); door_1 toggles caused by the flood are bounded by the 8/s action budget" % [sent, took, waves]


# --- flood of MALFORMED RPCs (rejected by the engine before the game's rate limiter) --------
## Expected: a peer that keeps sending undecodable RPCs is disconnected like any other flooder.
func _typeflood() -> void:
	await check(await bot.connect_and_hello(), "connect failed: %s" % bot.rejected_reason)
	await check(await bot.enter_match(1), "late join did not put me in the match")
	await bot.wait(0.5)
	bot.streaming = false
	var sent := 0
	var t0 := now_ms()
	for burst in 12:
		for i in 500:
			Net.rpc_id(1, &"c_move", "x", "y", "z", "w")
			sent += 1
		await bot.wait(0.25)
		if not Net.is_online():
			break
	var kicked: bool = await bot.wait_until(func() -> bool: return bot.disconnected or not Net.is_online(), 4.0)
	await check(kicked, "sent %d malformed RPCs in %.1f s and was never rate-limited or disconnected (each one costs the server 2 error-log lines)" % [sent, (now_ms() - t0) / 1000.0])
	detail = "disconnected after %d malformed RPCs" % sent


# --- connection-slot exhaustion by peers that never say hello ---------------------------------
## Holds `n` raw ENet connections open (re-opening each one as soon as the server drops it).
func _slotfill() -> void:
	var host := String(bot.args.get("host", "127.0.0.1"))
	var port := int(bot.args.get("port", Config.DEFAULT_PORT))
	var n := int(arg("n", "8"))
	var duration := float(arg("duration", "24"))
	var conns: Array = []
	var opened := 0
	var dropped := 0
	var max_live := 0
	for i in n:
		conns.append(null)
	var t0 := now_ms()
	while now_ms() - t0 < int(duration * 1000.0):
		var live := 0
		for i in n:
			if conns[i] == null:
				var h := ENetConnection.new()
				if h.create_host(1, 3) == OK:
					var p := h.connect_to_host(host, port, 3, 100000 + randi() % 1000000000)
					if p != null:
						conns[i] = [h, p, false]
						opened += 1
				continue
			var hc: ENetConnection = conns[i][0]
			var ev: Array = hc.service(0)
			while int(ev[0]) > 0:
				if int(ev[0]) == ENetConnection.EVENT_CONNECT:
					conns[i][2] = true
				elif int(ev[0]) == ENetConnection.EVENT_DISCONNECT:
					conns[i] = null
					dropped += 1
					break
				ev = hc.service(0)
			if conns[i] != null and bool(conns[i][2]):
				live += 1
		max_live = maxi(max_live, live)
		await get_tree().process_frame
	for c: Variant in conns:
		if c != null:
			(c[1] as ENetPacketPeer).peer_disconnect_now()
			(c[0] as ENetConnection).destroy()
	detail = "held up to %d simultaneous unauthenticated connections for %.0f s (%d opened, %d dropped by the server)" % [max_live, duration, opened, dropped]


## Honest player trying to join while "slotfill" is running.
func _joiner() -> void:
	var t0 := now_ms()
	var ok: bool = await bot.connect_and_hello()
	var took := (now_ms() - t0) / 1000.0
	await check(ok, "honest player could not join in %.1f s while unauthenticated connections held the server's connection slots (rejected: '%s')" % [took, bot.rejected_reason])
	await check(took < 6.0, "honest player needed %.1f s to get in while unauthenticated connections held the connection slots" % took)
	detail = "joined in %.1f s as slot %d" % [took, bot.slot]
