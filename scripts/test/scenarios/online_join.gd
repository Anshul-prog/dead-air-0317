extends BotScenario
## Online-flow bot used by tests/online_helper.py against a backend-spawned,
## ticket-authenticated dedicated server.
##
##   --ticket=<join ticket>     presented in c_hello
##   --expect=N                 players that must be in the match / snapshots
##   --expect-reject=<text>     the server must refuse us with a reason containing <text>
##   --reconnect=1              we are returning: welcome.reconnect must be true and,
##                              with --expect-slot=S, we must get slot S back
##   --lobby-only=1             stop after the lobby shows --expect players; stays not ready
##                              unless --ready=1 (with --role=0..3)
##   --stop-file=<path>         after success stay in the match until this file exists
##   --drop-file=<path>         like --stop-file but drop the connection WITHOUT leaving
##                              (simulated crash; the server keeps our slot)
##   --hold=<sec>               upper bound for the waits above (default 120)
##
## Progress lines the helper waits for:  "[name] WELCOME slot=.. reconnect=.."
## and "[name] IN_MATCH slot=.. players=..".


func run() -> void:
	var a: Dictionary = bot.args
	var expect := int(a.get("expect", 1))
	var ok: bool = await bot.connect_and_hello()
	if a.has("expect-reject"):
		var want := String(a["expect-reject"]).replace("_", " ")
		if ok:
			await check(false, "server accepted a ticket it had to reject (slot %d)" % bot.slot)
		await bot.wait_until(func() -> bool: return bot.rejected_reason != "", 3.0)
		await check(bot.rejected_reason.to_lower().contains(want.to_lower()),
			"rejected with '%s', expected a reason containing '%s'" % [bot.rejected_reason, want])
		detail = "rejected: %s" % bot.rejected_reason
		return
	await check(ok, "could not connect/authenticate: %s" % bot.rejected_reason)
	var reconnect := bool(bot.welcome.get("reconnect", false))
	bot.log_line("WELCOME slot=%d reconnect=%s in_game=%s" % [bot.slot, reconnect, bool(bot.welcome.get("in_game", false))])
	if a.has("reconnect"):
		await check(reconnect, "welcome.reconnect is false for a returning player")
		if a.has("expect-slot"):
			await check(bot.slot == int(a["expect-slot"]), "got slot %d back, expected slot %s" % [bot.slot, a["expect-slot"]])
	if a.has("lobby-only"):
		if a.has("role") or a.has("ready"):
			Net.c_lobby_set.rpc_id(1, int(a.get("role", bot.slot % 4)), a.has("ready"))
		await check(await bot.wait_until(func() -> bool: return (bot.lobby.get("players", []) as Array).size() >= expect, 30.0),
			"lobby lists %d players, expected %d" % [(bot.lobby.get("players", []) as Array).size(), expect])
		detail = "slot %d, lobby with %d players" % [bot.slot, (bot.lobby.get("players", []) as Array).size()]
		await _hold(a)
		return
	if bool(bot.welcome.get("in_game", false)):
		# Returning into a running match: the server sends the match state again.
		await check(await bot.wait_until(func() -> bool: return bot.in_match, 15.0), "no match state after rejoining")
	else:
		await check(await bot.enter_match(expect), "match did not start")
	await check(await bot.wait_until(func() -> bool: return bot.positions.size() >= expect, 15.0),
		"snapshots list %d players, expected %d" % [bot.positions.size(), expect])
	bot.log_line("IN_MATCH slot=%d players=%d" % [bot.slot, bot.positions.size()])
	detail = "slot %d, %d players in snapshots, reconnect=%s" % [bot.slot, bot.positions.size(), reconnect]
	await _hold(a)


func _hold(a: Dictionary) -> void:
	var limit := float(a.get("hold", 120.0))
	var stop := String(a.get("stop-file", ""))
	var drop := String(a.get("drop-file", ""))
	if stop == "" and drop == "":
		await bot.wait(1.0)
		_leave()
		await bot.wait(0.3)
		return
	var t := 0.0
	while t < limit:
		await bot.wait(0.25)
		t += 0.25
		await check(Net.is_online() and not bot.disconnected, "lost the connection while waiting in the session")
		if drop != "" and FileAccess.file_exists(drop):
			bot.log_line("DROP (no leave message)")
			return      # bot.finish() closes the socket without c_leave
		if stop != "" and FileAccess.file_exists(stop):
			_leave()
			await bot.wait(0.3)
			return
	await check(false, "hold timed out after %.0f s" % limit)


func _leave() -> void:
	if Net.is_online():
		Net.c_leave.rpc_id(1)
