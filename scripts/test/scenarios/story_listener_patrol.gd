extends "res://scripts/test/scenarios/story_lib.gd"
## The Listener on the new patrol routes: the bot stands silent at the checkpoint
## and watches the (debug) snapshots. The Listener must keep patrolling, keep moving
## (never stuck in a doorway) and reach the waypoints of the expected route, and
## must not harm a silent player.
## Server flags: --start=<step> --debug-listener      Bot: --route=<patrol id> [--secs=60]

const S := ListenerAI.State

var _last_state := -1


func run() -> void:
	var secs := float(bot.args.get("secs", 60.0))
	var route_id := String(bot.args.get("route", "research"))
	var route: Array = FacilityMap.PATROLS.get(route_id, [])
	await check(await bot.connect_and_hello(), "connect failed: %s" % bot.rejected_reason)
	await check(await bot.enter_match(1), "match did not start")
	await check(await bot.wait_until(func() -> bool: return bot.listener_state() >= 0, 8.0), "listener never appeared in snapshots")
	var last: Vector3 = bot.listener[0]
	var walked := 0.0
	var still := 0.0
	var longest_still := 0.0
	var states := {}
	var reached := {}
	var t := 0.0
	var first_on_route := -1.0
	while t < secs:
		await bot.wait(0.25)
		t += 0.25
		if bot.listener.size() < 3:
			continue
		var p: Vector3 = bot.listener[0]
		var d := p.distance_to(last)
		walked += d
		last = p
		if d < 0.05:
			still += 0.25
			longest_still = maxf(longest_still, still)
		else:
			still = 0.0
		if not states.has(int(bot.listener[2])) or int(bot.listener[2]) != _last_state:
			_last_state = int(bot.listener[2])
			var tp: Vector3 = bot.listener[4] if bot.listener.size() > 4 else Vector3.ZERO
			say("t=%.1f %s at cell (%d,%d) target (%d,%d)" % [t, S.keys()[_last_state],
				int(p.x / 2.0), int(p.z / 2.0), int(tp.x / 2.0), int(tp.z / 2.0)])
		states[int(bot.listener[2])] = true
		for i in route.size():
			if p.distance_to(bot.cell(int(route[i][0]), int(route[i][1]))) < 1.6:
				reached[i] = true
				if first_on_route < 0.0:
					first_on_route = t
	var names: Array = []
	for s: int in states:
		names.append(S.keys()[s])
	var idx: Array = reached.keys()
	idx.sort()
	say("walked %.1f m, longest pause %.2f s, states %s, waypoints %s" % [walked, longest_still, str(names), str(idx)])
	await check(states.size() == 1 and states.has(S.PATROL), "listener left PATROL although the player was silent: %s" % str(names))
	await check(int(bot.my().get("state", 0)) == Config.PState.NORMAL, "silent player was harmed")
	await check(walked > secs * 0.45, "listener only walked %.1f m in %.0f s" % [walked, secs])
	await check(longest_still < 9.0, "listener stood still for %.1f s (stuck?)" % longest_still)
	await check(not reached.is_empty(), "listener never reached any waypoint of route '%s'" % route_id)
	detail = "route '%s': walked %.1f m in %.0f s, longest pause %.1f s, reached waypoints %s of %d (first after %.0f s), ended at cell (%d,%d)" % [
		route_id, walked, secs, longest_still, str(idx), route.size(), first_on_route,
		int(last.x / 2.0), int(last.z / 2.0)]
