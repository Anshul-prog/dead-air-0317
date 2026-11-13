extends "res://scripts/test/scenarios/qa_lib.gd"
## Lobby rules in --no-auth mode (matrix items 1, 2, 3, 5, 20).
## Parts:
##   owner / g1 / g2 / g3     qa_lobby_rules  (server: --countdown=3)
##   member / fifth           qa_lobby_full
##   leaver / mid / last      qa_lobby_owner_leave (server: --reconnect-window=2)
##   visit                    qa_lobby_empty  (server: --empty-timeout=4)
## Lobby bots talk to each other through the lobby itself (role / ready changes).

const PH := ServerSession.Phase
const RAW_OWNER_NAME := "  <b>[Own]\ter\n</b>WithAVeryLongNameThatIsTooLong  "
const CLEAN_OWNER_NAME := "bOwner/bWithAVeryLon"

var phases: Array[int] = []


func _ready() -> void:
	Net.lobby_updated.connect(func(l: Dictionary) -> void:
		var p := int(l.get("phase", -1))
		if phases.is_empty() or phases[-1] != p:
			phases.append(p))


func run() -> void:
	match part():
		"owner":
			await _owner()
		"g1", "g2", "g3":
			await _guest(part())
		"member":
			await _member()
		"fifth":
			await _fifth()
		"leaver":
			await _leaver()
		"mid", "last":
			await _stay(part())
		"visit":
			await _visit()
		_:
			await check(false, "unknown part")


func lplayers() -> Array:
	return bot.lobby.get("players", [])


func lp(slot: int) -> Dictionary:
	for p: Dictionary in lplayers():
		if int(p.slot) == slot:
			return p
	return {}


func lp_named(pname: String) -> Dictionary:
	for p: Dictionary in lplayers():
		if String(p.name) == pname:
			return p
	return {}


func phase() -> int:
	return int(bot.lobby.get("phase", -1))


func ready_count() -> int:
	var n := 0
	for p: Dictionary in lplayers():
		if bool(p.ready) and bool(p.connected):
			n += 1
	return n


func owners() -> Array:
	var out: Array = []
	for p: Dictionary in lplayers():
		if bool(p.owner):
			out.append(int(p.slot))
	return out


func _check_roster(n: int) -> void:
	var slots := {}
	for p: Dictionary in lplayers():
		slots[int(p.slot)] = true
		await check(bool(p.connected), "lobby lists a disconnected player: %s" % str(p))
		for k: String in ["slot", "name", "role", "ready", "owner", "connected"]:
			await check(p.has(k), "lobby entry lacks '%s': %s" % [k, str(p)])
		var nm := String(p.name)
		await check(nm.length() >= 1 and nm.length() <= 20, "name length %d: '%s'" % [nm.length(), nm])
		for i in nm.length():
			var c := nm.unicode_at(i)
			await check(c >= 32 and c != 127 and c != 60 and c != 62 and c != 91 and c != 93, "unsanitised character %d in name '%s'" % [c, nm])
	await check(slots.size() == n and lplayers().size() == n, "expected %d unique slots, lobby has %s" % [n, str(lplayers())])
	for s: int in slots:
		await check(s >= 0 and s < Config.MAX_PLAYERS, "slot %d out of range" % s)
	await check(owners().size() == 1, "expected exactly one owner, got %s" % str(owners()))
	await check(int(bot.lobby.get("max", 0)) == 4, "lobby max is %s" % str(bot.lobby.get("max")))


# --- qa_lobby_rules ---------------------------------------------------------------------------
func _owner() -> void:
	await check(await hello_raw("", RAW_OWNER_NAME, "own", Config.PROTOCOL), "hello failed: %s" % bot.rejected_reason)
	await check(await bot.wait_until(func() -> bool: return not bot.lobby.is_empty(), 5.0), "no lobby state received")
	await check(lplayers().size() == 1, "first player sees %d players" % lplayers().size())
	var me := lp(bot.slot)
	await check(bot.slot == 0, "first player got slot %d" % bot.slot)
	await check(bool(me.get("owner", false)), "first player is not the owner")
	await check(not bool(me.get("ready", true)), "new player starts ready")
	await check(String(me.get("name", "")) == CLEAN_OWNER_NAME, "name not sanitised as specified: '%s'" % me.get("name", ""))
	await check(phase() == PH.LOBBY and int(bot.lobby.get("max", 0)) == 4, "bad lobby header %s" % str(bot.lobby))
	await check(bool(bot.welcome.has("session_id")) and not bool(bot.welcome.get("reconnect", true)) and not bool(bot.welcome.get("in_game", true)),
		"bad welcome %s" % str(bot.welcome))
	await check(await bot.wait_until(func() -> bool: return lplayers().size() == 4, 25.0), "lobby never reached 4 players (%d)" % lplayers().size())
	await _check_roster(4)
	await check(owners() == [bot.slot], "owner changed to %s when others joined" % str(owners()))
	# 1. Owner cannot start while nobody is ready.
	Net.c_lobby_start.rpc_id(1)
	await check(await bot.wait_until(func() -> bool: return notified("Everyone must be ready"), 3.0), "no 'Everyone must be ready' notice")
	await check(phase() == PH.LOBBY and not bot.in_match, "start accepted although nobody was ready")
	Net.c_lobby_set.rpc_id(1, 1, false)      # signal S1: guests may ready up
	await check(await bot.wait_until(func() -> bool: return ready_count() == 3, 15.0), "guests never readied (%d ready)" % ready_count())
	# Still one player (me) not ready.
	Net.c_lobby_start.rpc_id(1)
	await bot.wait(1.0)
	await check(phase() == PH.LOBBY and not bot.in_match, "start accepted with 3/4 ready")
	Net.c_lobby_set.rpc_id(1, 0, true)
	# 2. g1 (not the owner) now tries to start with 4/4 ready, then signals with role 3.
	await check(await bot.wait_until(func() -> bool: return int(lp_named("G1").get("role", -1)) == 3, 15.0), "g1 never signalled")
	await check(phase() == PH.LOBBY and not bot.in_match and not phases.has(PH.COUNTDOWN), "a non-owner started the countdown (phases %s)" % str(phases))
	# 3. Start -> COUNTDOWN; g2 un-readies -> back to LOBBY, no match.
	Net.c_lobby_start.rpc_id(1)
	await check(await bot.wait_until(func() -> bool: return phases.has(PH.COUNTDOWN), 3.0), "owner start with 4/4 ready did not begin the countdown")
	await check(await bot.wait_until(func() -> bool: return phase() == PH.LOBBY, 3.0), "countdown was not cancelled by an un-ready (phase %d)" % phase())
	await bot.wait(4.0)
	await check(not bot.in_match and phase() == PH.LOBBY, "match started although the countdown was cancelled")
	# 4. Everyone ready again -> start -> countdown -> match for everybody.
	await check(await bot.wait_until(func() -> bool: return ready_count() == 4, 10.0), "g2 never readied again")
	var t0 := now_ms()
	Net.c_lobby_start.rpc_id(1)
	await check(await bot.wait_until(func() -> bool: return bot.in_match, 12.0), "match did not start after the second countdown")
	var took := (now_ms() - t0) / 1000.0
	await check(took >= 2.5, "match started %.1f s after start although the countdown is 3 s" % took)
	await _in_match_checks()
	detail = "sanitised name '%s'; phases seen %s; countdown->match %.1f s" % [CLEAN_OWNER_NAME, str(phases), took]


func _guest(which: String) -> void:
	var gname := which.to_upper()
	await check(await hello_raw("", gname, which, Config.PROTOCOL), "hello failed: %s" % bot.rejected_reason)
	await check(await bot.wait_until(func() -> bool: return lplayers().size() == 4, 25.0), "lobby never reached 4 players")
	await _check_roster(4)
	await check(not bool(lp(bot.slot).get("owner", true)), "a later joiner is owner")
	var owner_slot: int = owners()[0]
	await check(String(lp(owner_slot).name) == CLEAN_OWNER_NAME, "owner name seen as '%s'" % lp(owner_slot).name)
	# Wait for the owner's signal S1 (role 1).
	await check(await bot.wait_until(func() -> bool: return int(lp(owner_slot).get("role", -1)) == 1, 15.0), "owner signal S1 not seen")
	var my_role := {"g1": 1, "g2": 2, "g3": 3}[which] as int
	if which == "g3":
		# Out-of-range roles must be ignored completely (role and ready unchanged).
		Net.c_lobby_set.rpc_id(1, 999, true)
		Net.c_lobby_set.rpc_id(1, -1, true)
		Net.c_lobby_set.rpc_id(1, 4, true)
		await bot.wait(1.0)
		await check(int(lp(bot.slot).role) == 0 and not bool(lp(bot.slot).ready), "invalid role accepted: %s" % str(lp(bot.slot)))
	Net.c_lobby_set.rpc_id(1, my_role, true)
	await check(await bot.wait_until(func() -> bool: return ready_count() == 4, 15.0), "never saw 4/4 ready")
	await check(int(lp(bot.slot).role) == my_role and bool(lp(bot.slot).ready), "my role/ready not replicated: %s" % str(lp(bot.slot)))
	if which == "g1":
		Net.c_lobby_start.rpc_id(1)          # not the owner: must be ignored
		await bot.wait(2.0)
		await check(phase() == PH.LOBBY and not phases.has(PH.COUNTDOWN) and not bot.in_match, "non-owner start was accepted (phases %s)" % str(phases))
		my_role = 3
		Net.c_lobby_set.rpc_id(1, 3, true)   # signal: done
	await check(await bot.wait_until(func() -> bool: return phases.has(PH.COUNTDOWN), 15.0), "never saw the countdown")
	await check(float(bot.lobby.get("countdown", 99.0)) <= 3.01, "countdown value %s" % str(bot.lobby.get("countdown")))
	if which == "g2":
		Net.c_lobby_set.rpc_id(1, 2, false)  # cancel
	await check(await bot.wait_until(func() -> bool: return phase() == PH.LOBBY, 3.0), "countdown not cancelled for me (phase %d)" % phase())
	await bot.wait(4.0)
	await check(not bot.in_match, "match started after a cancelled countdown")
	if which == "g2":
		Net.c_lobby_set.rpc_id(1, 2, true)
	await check(await bot.wait_until(func() -> bool: return bot.in_match, 20.0), "match never started for me")
	await check(int(pl(bot.slot).get("role", -1)) == my_role, "my in-match role is %s, lobby role was %d" % [str(pl(bot.slot).get("role")), my_role])
	await _in_match_checks()
	detail = "slot %d role %d; phases seen %s" % [bot.slot, my_role, str(phases)]


func _in_match_checks() -> void:
	await check((bot.match_data.get("players", {}) as Dictionary).size() == 4, "match start lists %d players" % (bot.match_data.get("players", {}) as Dictionary).size())
	await check(int(bot.match_data.get("slot", -1)) == bot.slot, "match start slot mismatch")
	await check(await bot.wait_until(func() -> bool: return bot.positions.size() == 4 and phase() == PH.IN_GAME, 5.0),
		"snapshots list %d players / lobby phase %d after start" % [bot.positions.size(), phase()])
	var roles := {}
	for s: int in bot.players:
		roles[String(pl(s).name)] = int(pl(s).role)
	await check(roles.get(CLEAN_OWNER_NAME, -1) == 0 and roles.get("G1", -1) == 3 and roles.get("G2", -1) == 2 and roles.get("G3", -1) == 3,
		"in-match roles differ from the lobby: %s" % str(roles))
	await bot.wait(1.0)


# --- qa_lobby_full -----------------------------------------------------------------------------
## Who is in the lobby (slot, name, connected). Ready/role are left out on purpose:
## members that finished their wait earlier legitimately ready up while others still wait.
func _membership() -> String:
	var out: Array = []
	for p: Dictionary in lplayers():
		out.append([int(p.slot), String(p.name), bool(p.connected)])
	out.sort()
	return str(out)


func _member() -> void:
	await check(await bot.connect_and_hello(), "hello failed: %s" % bot.rejected_reason)
	await check(await bot.wait_until(func() -> bool: return lplayers().size() == 4, 20.0), "lobby never reached 4 players")
	await _check_roster(4)
	var roster := _membership()
	await bot.wait(8.0)      # the fifth client tries to join during this time
	await check(Net.is_online() and bot.rejected_reason == "", "a lobby member was disturbed by the 5th joiner: '%s'" % bot.rejected_reason)
	await check(lplayers().size() == 4 and _membership() == roster, "lobby roster changed while the 5th client was rejected: %s" % str(lplayers()))
	await check(await bot.enter_match(4), "the 4 members could not start a match afterwards")
	await check(await bot.wait_until(func() -> bool: return bot.positions.size() == 4, 5.0), "snapshots list %d players" % bot.positions.size())
	await bot.wait(1.0)
	detail = "slot %d; roster stable with 4; match started with 4" % bot.slot


func _fifth() -> void:
	var ok := await hello_raw("", "Fifth", "fifth", Config.PROTOCOL)
	await check(not ok and bot.slot < 0, "a 5th player was let in (slot %d)" % bot.slot)
	await check(bot.rejected_reason == "Lobby is full.", "expected 'Lobby is full.', got '%s'" % bot.rejected_reason)
	await check(await bot.wait_until(func() -> bool: return bot.disconnected, 3.0), "5th player was rejected but not disconnected")
	await check(bot.lobby.is_empty() and not bot.in_match, "5th player received lobby/match data")
	detail = "rejected with '%s' and disconnected" % bot.rejected_reason


# --- qa_lobby_owner_leave ------------------------------------------------------------------------
func _leaver() -> void:
	await check(await bot.connect_and_hello(), "hello failed: %s" % bot.rejected_reason)
	await check(await bot.wait_until(func() -> bool: return lplayers().size() == 3, 20.0), "lobby never reached 3 players")
	await check(owners() == [bot.slot], "first joiner is not the owner: %s" % str(owners()))
	Net.c_lobby_set.rpc_id(1, 0, true)
	await bot.wait(1.0)
	Net.c_leave.rpc_id(1)
	await check(await bot.wait_until(func() -> bool: return bot.disconnected or not Net.is_online(), 3.0), "server did not close my connection after c_leave")
	detail = "owner (slot %d) left the lobby" % bot.slot


func _stay(which: String) -> void:
	await check(await bot.connect_and_hello(), "hello failed: %s" % bot.rejected_reason)
	await check(await bot.wait_until(func() -> bool: return lplayers().size() == 3, 20.0), "lobby never reached 3 players")
	var old_owner: int = owners()[0]
	await check(old_owner != bot.slot, "I should not be the owner yet")
	await check(await bot.wait_until(func() -> bool: return lplayers().size() == 2, 10.0), "leaver's slot was not freed")
	await check(lp(old_owner).is_empty(), "the leaver is still listed")
	await check(owners().size() == 1, "after the owner left there are %d owners" % owners().size())
	var new_owner: int = owners()[0]
	var lowest := 99
	for p: Dictionary in lplayers():
		lowest = mini(lowest, int(p.slot))
	await check(new_owner == lowest, "ownership went to slot %d, expected the lowest remaining slot %d" % [new_owner, lowest])
	# The new owner can start a match.
	await check(await bot.enter_match(2), "match did not start under the new owner")
	await check(await bot.wait_until(func() -> bool: return bot.positions.size() == 2 and bot.players.size() == 2, 5.0), "match has %d players" % bot.positions.size())
	await bot.wait(1.0)
	var other := -1
	for s: int in bot.players:
		if s != bot.slot:
			other = s
	if which == "mid":
		# Graceful leave in a match.
		Net.c_leave.rpc_id(1)
		await check(await bot.wait_until(func() -> bool: return bot.disconnected or not Net.is_online(), 3.0), "server did not close my connection after c_leave")
		detail = "new owner slot %d; left the match gracefully" % new_owner
		return
	var t0 := now_ms()
	await check(await bot.wait_until(func() -> bool: return bot.count_events(&"player_removed") > 0, 10.0), "no player_removed after a graceful leave")
	await check(int(bot.last_event(&"player_removed").slot) == other, "player_removed names slot %s" % str(bot.last_event(&"player_removed").slot))
	await check(not saw_state(other, PS.DISCONNECTED), "a graceful leave was shown as DISCONNECTED (reconnect window) first")
	await check(await bot.wait_until(func() -> bool: return lplayers().size() == 1, 3.0), "lobby still lists the leaver")
	await check(owners() == [bot.slot], "last remaining player is not the owner")
	await bot.wait(0.5)
	await check(not bot.positions.has(other) or true, "")
	var still_in_snapshot: bool = false
	bot.positions.clear()
	await bot.wait(0.5)
	still_in_snapshot = bot.positions.has(other)
	await check(not still_in_snapshot, "snapshots still contain the removed player")
	Net.c_leave.rpc_id(1)
	await bot.wait(0.4)
	detail = "new owner slot %d; saw player_removed %.1f s after the leave; then left (server must shut down by itself)" % [new_owner, (now_ms() - t0) / 1000.0]


# --- qa_lobby_empty ------------------------------------------------------------------------------
func _visit() -> void:
	await check(await bot.connect_and_hello(), "hello failed: %s" % bot.rejected_reason)
	await check(await bot.wait_until(func() -> bool: return lplayers().size() == 1, 5.0), "no lobby")
	await bot.wait(0.5)
	Net.c_leave.rpc_id(1)
	await bot.wait(0.4)
	detail = "joined the lobby and left; server must stop after --empty-timeout"
