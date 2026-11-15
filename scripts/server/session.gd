class_name ServerSession
extends Node
## Dedicated-server session: authentication, slots, lobby, reconnection and the
## lifetime of the match. Every client request enters the server through here.

enum Phase { LOBBY, COUNTDOWN, IN_GAME, ENDED }

var phase: int = Phase.LOBBY
var session_id := ""
var invite_code := ""
var secret := ""
var no_auth := false
var solo := false
var continue_save := false
var backend_url := ""
var server_key := ""
var port := 0

var records: Dictionary = {}        # slot -> PlayerRecord
var by_peer: Dictionary = {}        # peer id -> PlayerRecord
var pending: Dictionary = {}        # peer id -> connect time (unauthenticated)
var game: ServerMatch = null
var countdown := 0.0
var _empty_time := 0.0
var _heartbeat := 0.0
var _http: HTTPRequest
var _quitting := false


func _ready() -> void:
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	_http = HTTPRequest.new()
	_http.timeout = 4.0
	add_child(_http)
	# The backend answers 410 once it considers this session over: stop lingering.
	_http.request_completed.connect(func(_result: int, code: int, _h: PackedStringArray, _b: PackedByteArray) -> void:
		if code == 410 and phase != Phase.ENDED:
			end_session("backend closed the session"))


func now() -> float:
	return Time.get_ticks_msec() / 1000.0


func log_line(msg: String) -> void:
	print("[server %s] %s" % [Time.get_time_string_from_system(), msg])


# --- connections ----------------------------------------------------------------------
func _on_peer_connected(peer_id: int) -> void:
	pending[peer_id] = now()
	# Slot-exhaustion defence: keep only the newest few unauthenticated sockets.
	while pending.size() > Config.max_pending:
		var oldest := -1
		for id: int in pending:
			if oldest < 0 or float(pending[id]) < float(pending[oldest]):
				oldest = id
		pending.erase(oldest)
		if _peer_alive(oldest):
			Net.peer.disconnect_peer(oldest, true)


## A peer sent an RPC with the wrong argument types. Unauthenticated: drop it at
## once. Authenticated: count heavy strikes; persistent junk gets the player kicked.
func on_malformed(peer_id: int) -> void:
	if pending.has(peer_id):
		pending.erase(peer_id)
		if _peer_alive(peer_id):
			Net.peer.disconnect_peer(peer_id, true)
		return
	var rec: PlayerRecord = by_peer.get(peer_id)
	if rec == null:
		return
	rec.limiter.strikes += 20
	if rec.limiter.strikes > 400:
		log_line("kicking %s for malformed traffic" % rec.name)
		by_peer.erase(peer_id)
		Net.peer.disconnect_peer(peer_id)
		_handle_drop(rec, false)


func _on_peer_disconnected(peer_id: int) -> void:
	pending.erase(peer_id)
	var rec: PlayerRecord = by_peer.get(peer_id)
	if rec != null:
		_handle_drop(rec, false)


func _kick(peer_id: int, reason: String) -> void:
	log_line("reject peer %d: %s" % [peer_id, reason])
	pending.erase(peer_id)
	if not _peer_alive(peer_id):
		return
	Net.s_reject.rpc_id(peer_id, reason)
	# Give the rejection a moment to flush before closing the connection.
	get_tree().create_timer(0.4).timeout.connect(func() -> void:
		if _peer_alive(peer_id) and not by_peer.has(peer_id):
			Net.peer.disconnect_peer(peer_id))


func _peer_alive(peer_id: int) -> bool:
	return Net.peer != null and peer_id in multiplayer.get_peers()


## Authenticated peers whose socket is still open. Several clients can vanish in the
## same frame; sending to one whose disconnect callback has not run yet only logs errors.
func live_peers() -> Array[int]:
	var open_peers := multiplayer.get_peers()
	var out: Array[int] = []
	for peer_id: int in by_peer:
		if peer_id in open_peers and Net.peer.get_peer(peer_id).get_state() == ENetPacketPeer.STATE_CONNECTED:
			out.append(peer_id)
	return out


func connected_records() -> Array[PlayerRecord]:
	var out: Array[PlayerRecord] = []
	for slot: int in records:
		var r: PlayerRecord = records[slot]
		if r.connected:
			out.append(r)
	return out


func all_records() -> Array[PlayerRecord]:
	var out: Array[PlayerRecord] = []
	var slots := records.keys()
	slots.sort()
	for slot: int in slots:
		out.append(records[slot])
	return out


func _free_slot() -> int:
	for s in Config.MAX_PLAYERS:
		if not records.has(s):
			return s
	return -1


static func sanitize_name(raw: String) -> String:
	var out := ""
	for i in raw.length():
		var c := raw.unicode_at(i)
		if c >= 32 and c != 127 and c != 60 and c != 62 and c != 91 and c != 93:
			out += raw[i]
	out = out.strip_edges().left(20)
	return out if out != "" else "Player"


# --- authentication ---------------------------------------------------------------------
func on_hello(peer_id: int, ticket: String, display_name: String, client_id: String, proto: int) -> void:
	if not pending.has(peer_id):
		return   # already authenticated or unknown: ignore repeats
	if proto != Config.PROTOCOL:
		_kick(peer_id, "Version mismatch. Update the game.")
		return
	if phase == Phase.ENDED:
		_kick(peer_id, "Session has ended.")
		return
	var pid := ""
	var pname := sanitize_name(display_name)
	var wants_owner := false
	if no_auth:
		var cid := client_id.left(64).strip_edges()
		pid = "dev:" + (cid if cid != "" else "peer%d" % peer_id)
	else:
		var v := JoinTicket.verify(ticket, secret, session_id)
		if not v.ok:
			_kick(peer_id, "Authentication failed: %s" % v.reason)
			return
		pid = v.pid
		# A pre-provisioned ("static allocator") server learns which session it serves
		# from the first valid ticket and is bound to it from then on.
		if session_id == "":
			session_id = v.sid
			log_line("bound to session %s" % session_id)
		pname = sanitize_name(v.name)
		wants_owner = v.owner

	var rec: PlayerRecord = null
	for r in all_records():
		if r.pid == pid:
			rec = r
			break
	var reconnect := rec != null
	if rec != null and rec.connected and rec.peer_id != peer_id:
		# Same account connected twice: the newest connection wins.
		var old := rec.peer_id
		by_peer.erase(old)
		if _peer_alive(old):
			Net.s_reject.rpc_id(old, "Signed in from another connection.")
			Net.peer.disconnect_peer(old)
	if rec == null:
		if phase == Phase.IN_GAME and not no_auth:
			_kick(peer_id, "Match already in progress.")
			return
		var slot := _free_slot()
		if slot < 0:
			_kick(peer_id, "Lobby is full.")
			return
		rec = PlayerRecord.new()
		rec.slot = slot
		rec.pid = pid
		rec.owner = wants_owner
		records[slot] = rec
	rec.name = pname
	rec.peer_id = peer_id
	rec.connected = true
	rec.limiter = RateLimiter.new()
	pending.erase(peer_id)
	by_peer[peer_id] = rec
	_ensure_owner()
	log_line("%s %s as slot %d (peer %d)" % [rec.name, "reconnected" if reconnect else "joined", rec.slot, peer_id])
	Net.s_welcome.rpc_id(peer_id, rec.slot, {
		"session_id": session_id, "code": invite_code, "solo": solo,
		"reconnect": reconnect, "in_game": phase == Phase.IN_GAME,
	})
	broadcast_lobby()
	if phase == Phase.IN_GAME and game != null:
		game.on_player_joined(rec, reconnect)


func _ensure_owner() -> void:
	var have := false
	for r in connected_records():
		if r.owner:
			if have:
				r.owner = false
			have = true
	if not have:
		for r in all_records():
			r.owner = false
		var conn := connected_records()
		if not conn.is_empty():
			conn[0].owner = true


# --- lobby --------------------------------------------------------------------------------
func lobby_dict() -> Dictionary:
	var players: Array = []
	for r in all_records():
		players.append(r.to_lobby())
	return {"phase": phase, "countdown": countdown, "players": players, "max": Config.MAX_PLAYERS,
		"code": invite_code, "session_id": session_id, "solo": solo}


func broadcast_lobby() -> void:
	var d := lobby_dict()
	for peer_id: int in live_peers():
		Net.s_lobby.rpc_id(peer_id, d)


func _rec(peer_id: int, bucket: StringName) -> PlayerRecord:
	var rec: PlayerRecord = by_peer.get(peer_id)
	if rec == null:
		return null
	if not rec.limiter.allow(bucket):
		if rec.limiter.strikes > 400:
			log_line("kicking %s for flooding" % rec.name)
			by_peer.erase(peer_id)
			Net.peer.disconnect_peer(peer_id)
			_handle_drop(rec, false)
		return null
	return rec


func on_lobby_set(peer_id: int, role: int, ready: bool) -> void:
	var rec := _rec(peer_id, &"lobby")
	if rec == null or phase > Phase.COUNTDOWN:
		return
	if role < 0 or role > 3:
		return
	rec.role = role
	rec.ready = ready
	if phase == Phase.COUNTDOWN and not ready:
		phase = Phase.LOBBY
	broadcast_lobby()
	if solo and ready and phase == Phase.LOBBY:
		_start_match()


func on_lobby_start(peer_id: int) -> void:
	var rec := _rec(peer_id, &"lobby")
	if rec == null or not rec.owner or phase != Phase.LOBBY:
		return
	for r in connected_records():
		if not r.ready:
			Net.s_event.rpc_id(peer_id, &"notify", {"text": "Everyone must be ready."})
			return
	phase = Phase.COUNTDOWN
	countdown = Config.lobby_countdown
	broadcast_lobby()


func _start_match() -> void:
	phase = Phase.IN_GAME
	# Drop lobby members that are not connected right now; pack slots stay stable.
	for r in all_records():
		if not r.connected:
			records.erase(r.slot)
	log_line("match starting with %d player(s)" % records.size())
	game = ServerMatch.new()
	game.name = "Match"
	game.session = self
	add_child(game)
	game.begin(continue_save)
	broadcast_lobby()


# --- gameplay forwarding ------------------------------------------------------------------
func on_move(peer_id: int, pos: Vector3, yaw: float, pitch: float, flags: int) -> void:
	var rec := _rec(peer_id, &"move")
	if rec == null or phase != Phase.IN_GAME or game == null:
		return
	game.on_move(rec, pos, yaw, pitch, flags)


func on_action(peer_id: int, action: StringName, args: Array) -> void:
	var rec := _rec(peer_id, &"chat" if action == &"chat" else &"action")
	if rec == null or phase != Phase.IN_GAME or game == null:
		return
	game.on_action(rec, action, args)


func on_leave(peer_id: int) -> void:
	var rec: PlayerRecord = by_peer.get(peer_id)
	if rec == null:
		return
	by_peer.erase(peer_id)
	_handle_drop(rec, true)
	if _peer_alive(peer_id):
		Net.peer.disconnect_peer(peer_id)


## A player's connection went away. In the lobby the slot is freed; in a match the
## character stays for the reconnect window unless the player left on purpose.
func _handle_drop(rec: PlayerRecord, intentional: bool) -> void:
	by_peer.erase(rec.peer_id)
	rec.peer_id = 0
	rec.connected = false
	rec.ready = false
	rec.disconnect_time = now()
	if phase == Phase.IN_GAME and game != null:
		log_line("%s %s" % [rec.name, "left the match" if intentional else "disconnected (reconnect window open)"])
		if intentional or solo:
			_remove_record(rec)
		else:
			game.on_player_disconnected(rec)
	else:
		records.erase(rec.slot)
		if phase == Phase.COUNTDOWN:
			phase = Phase.LOBBY
	_ensure_owner()
	broadcast_lobby()
	if solo and phase != Phase.ENDED:
		end_session("solo player left")


func _remove_record(rec: PlayerRecord) -> void:
	if game != null:
		game.on_player_removed(rec)
	records.erase(rec.slot)


# --- lifetime ---------------------------------------------------------------------------------
func _process(delta: float) -> void:
	if phase == Phase.ENDED:
		return
	var t := now()
	for peer_id: int in pending.keys():
		if t - float(pending[peer_id]) > Config.auth_timeout:
			_kick(peer_id, "Authentication timed out.")
	if phase == Phase.COUNTDOWN:
		var before := ceili(countdown)
		countdown -= delta
		if countdown <= 0.0:
			_start_match()
		elif ceili(countdown) != before:
			broadcast_lobby()
	if phase == Phase.IN_GAME:
		for r in all_records():
			if not r.connected and t - r.disconnect_time > Config.reconnect_window:
				log_line("%s did not return in time; removed" % r.name)
				_remove_record(r)
				broadcast_lobby()
	# Nobody here: wait a while (lobby) / for the reconnect window (match), then stop.
	if connected_records().is_empty():
		_empty_time += delta
		var limit := Config.empty_lobby_timeout if phase != Phase.IN_GAME else Config.reconnect_window + 5.0
		if _empty_time > limit:
			end_session("empty")
	else:
		_empty_time = 0.0
	_heartbeat -= delta
	if _heartbeat <= 0.0:
		_heartbeat = 5.0
		_send_heartbeat()


func _backend_state() -> String:
	return "lobby" if phase <= Phase.COUNTDOWN else ("in_game" if phase == Phase.IN_GAME else "ended")


func _send_heartbeat() -> void:
	if backend_url == "" or _http.get_http_client_status() != HTTPClient.STATUS_DISCONNECTED:
		return
	var pids: Array = []
	for r in connected_records():
		pids.append(r.pid)
	_http.request("%s/v1/servers/%s/heartbeat" % [backend_url, session_id],
		["Content-Type: application/json", "X-Server-Key: " + server_key], HTTPClient.METHOD_POST,
		JSON.stringify({"state": _backend_state(), "players": pids, "port": port}))


## Stops the session: clients are told, progress is saved, the backend is
## notified and the process exits.
func end_session(reason: String) -> void:
	if _quitting:
		return
	_quitting = true
	log_line("session ending: %s" % reason)
	if game != null and phase == Phase.IN_GAME:
		# Solo keeps its checkpoint for "Continue Solo"; an online session has no resume
		# path once its server is gone, so its save is removed instead of left behind.
		if solo:
			game.save_to_disk()
		else:
			SaveManager.delete(game._save_name())
	phase = Phase.ENDED
	for peer_id: int in live_peers():
		Net.s_event.rpc_id(peer_id, &"session_end", {"reason": reason})
	if backend_url != "":
		_http.cancel_request()
		_http.request("%s/v1/servers/%s/ended" % [backend_url, session_id],
			["Content-Type: application/json", "X-Server-Key: " + server_key], HTTPClient.METHOD_POST,
			JSON.stringify({"reason": reason}))
	await get_tree().create_timer(0.8).timeout
	Net.close()
	log_line("shutdown complete")
	get_tree().quit()
