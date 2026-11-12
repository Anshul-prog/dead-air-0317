extends BotScenario
## Shared helpers for the independent QA scenarios (qa_*.gd). Not a scenario itself.
## Scenarios extend this file by path:  extends "res://scripts/test/scenarios/qa_lib.gd"
## Everything goes through the real protocol; assertions read replicated state only.
##
## Bots of one case coordinate through the game itself: chat lines ("tags") that the
## server relays to everybody (c_chat is limited to ~1 msg/s, burst 4), or simply by
## watching replicated state.

const PS := Config.PState
const LS := ListenerAI.State


func arg(key: String, default: String = "") -> String:
	return String(bot.args.get(key, default))


func part() -> String:
	return arg("part", "a")


func now_ms() -> int:
	return Time.get_ticks_msec()


func note(msg: String) -> void:
	bot.log_line(msg)


## Connect, authenticate, ready up and wait for the match with `expect` players.
func join(expect: int, role: int = -1) -> void:
	await check(await bot.connect_and_hello(), "connect/hello failed: '%s'" % bot.rejected_reason)
	await check(await bot.enter_match(expect, role), "match did not start")
	var ok: bool = await bot.wait_until(func() -> bool:
		return bot.players.size() >= expect and bot.positions.size() >= expect, 10.0)
	await check(ok, "only %d players / %d snapshot entries, expected %d" % [bot.players.size(), bot.positions.size(), expect])


## Raw hello with full control over every argument (does not touch the lobby).
func hello_raw(ticket: String, display_name: String, cid: String, proto: int, wait_s: float = 8.0) -> bool:
	bot.connected = false
	bot.disconnected = false
	bot.rejected_reason = ""
	bot.slot = -1
	bot.welcome = {}
	bot.in_match = false
	var host := String(bot.args.get("host", "127.0.0.1"))
	var port := int(bot.args.get("port", Config.DEFAULT_PORT))
	for attempt in 8:
		Net.connect_to(host, port)
		if await bot.wait_until(func() -> bool: return bot.connected or bot.disconnected, 3.0) and bot.connected:
			break
		Net.close()
		bot.disconnected = false
		await bot.wait(0.5)
	if not bot.connected:
		return false
	Net.c_hello.rpc_id(1, ticket, display_name, cid, proto)
	await bot.wait_until(func() -> bool: return bot.slot >= 0 or bot.rejected_reason != "" or bot.disconnected, wait_s)
	return bot.slot >= 0


# --- chat tags ---------------------------------------------------------------------------
func say(tag: String) -> void:
	Net.c_chat.rpc_id(1, tag)


func said(tag: String) -> bool:
	for e: Array in bot.events:
		if e[0] == &"chat" and String((e[1] as Dictionary).get("text", "")) == tag:
			return true
	return false


func wait_said(tag: String, timeout: float = 30.0) -> void:
	var ok: bool = await bot.wait_until(func() -> bool: return said(tag), timeout)
	await check(ok, "never received tag '%s'" % tag)


# --- players -----------------------------------------------------------------------------
func slot_of(pname: String) -> int:
	for s: int in bot.players:
		if String((bot.players[s] as Dictionary).get("name", "")) == pname:
			return s
	return -1


func pl(slot: int) -> Dictionary:
	return bot.players.get(slot, {})


func pstate(slot: int) -> int:
	return int(pl(slot).get("state", -1))


func ppos(slot: int) -> Vector3:
	return bot.positions.get(slot, Vector3(-999, 0, -999))


func saw_state(slot: int, st: int) -> bool:
	for h: Array in bot.state_history.get(slot, []):
		if int(h[1]) == st:
			return true
	return false


func corrections() -> int:
	var n := 0
	for e: Array in bot.events:
		if e[0] == &"teleport" and bool((e[1] as Dictionary).get("correction", false)):
			n += 1
	return n


func notified(fragment: String) -> bool:
	for e: Array in bot.events:
		if e[0] == &"notify" and String((e[1] as Dictionary).get("text", "")).contains(fragment):
			return true
	return false


func event_index(ev: StringName, from: int = 0) -> int:
	for i in range(from, bot.events.size()):
		if bot.events[i][0] == ev:
			return i
	return -1


# --- world -------------------------------------------------------------------------------
func is_open(door: StringName) -> bool:
	return bool(bot.state_of(door).get("open", false))


## Opens a door we are standing next to (no-op when it is already open).
func open_door(door: StringName, timeout: float = 4.0) -> void:
	if not is_open(door):
		bot.interact(door)
		var ok: bool = await bot.wait_until(func() -> bool: return is_open(door), timeout)
		await check(ok, "door %s did not open (state %s)" % [door, str(bot.state_of(door))])
	await bot.wait(0.2)   # the server disables the collider deferred


func go(cells: Array, speed: float = 4.0, crouch: bool = false) -> void:
	await bot.walk_cells(cells, speed, crouch)


func at_cell(cx: int, cz: int, tol: float = 0.4) -> bool:
	return ppos(bot.slot).distance_to(bot.cell(cx, cz)) < tol


## Server-side position of `slot` is within `tol` of the cell centre.
func slot_at(slot: int, cx: int, cz: int, tol: float = 0.4) -> bool:
	var p := ppos(slot)
	var c: Vector3 = bot.cell(cx, cz)
	return Vector2(p.x - c.x, p.z - c.z).length() < tol


func snap_hz() -> float:
	var span: int = bot.snap_last_msec - bot.snap_first_msec
	return (bot.snapshots - 1) * 1000.0 / span if span > 0 else 0.0


# --- Listener (needs the server flag --debug-listener for target / alertness) --------------
func l_pos() -> Vector3:
	return bot.listener[0] if bot.listener.size() >= 1 else Vector3(-999, 0, -999)


func l_state() -> int:
	return bot.listener_state()


func l_target() -> Vector3:
	return bot.listener[4] if bot.listener.size() >= 5 else Vector3(-999, 0, -999)


func l_alert() -> float:
	return float(bot.listener[5]) if bot.listener.size() >= 6 else 0.0


func l_state_name() -> String:
	var s := l_state()
	return LS.keys()[s] if s >= 0 and s < LS.size() else "none"


func flat(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


## All `n` bots (slots 0..n-1) rendezvous on a unique chat tag. Needs the chat budget (1 msg/s).
func sync_all(tag: String, n: int, timeout: float = 60.0) -> void:
	note("sync %s at %.1f s pos %s" % [tag, now_ms() / 1000.0, str(bot.pos)])
	say("%s%d" % [tag, bot.slot])
	for s in n:
		await wait_said("%s%d" % [tag, s], timeout)


func holds_with_time(t: float) -> int:
	var c := 0
	for e: Array in bot.events:
		if e[0] == &"hold" and absf(float((e[1] as Dictionary).get("time", -1.0)) - t) < 0.05:
			c += 1
	return c


func flag_set(f: StringName) -> bool:
	return GameState.flag(f)


func autosaves(cp: String) -> int:
	var c := 0
	for e: Array in bot.events:
		if e[0] == &"autosave" and String((e[1] as Dictionary).get("checkpoint", "")) == cp:
			c += 1
	return c
