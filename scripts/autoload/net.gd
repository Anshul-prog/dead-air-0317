extends Node
## Transport + the complete RPC surface of the game. Lives at /root/Net on both
## the dedicated server and every client so RPC paths always match.
##
##   c_*  client -> server requests ("any_peer"). Never trusted: each one is
##        rate-limited and forwarded to the ServerSession, which validates the
##        sender, its state and every argument before anything changes.
##   s_*  server -> client state ("authority"). Only peer 1 may call them.

signal connected
signal connection_failed
signal disconnected
signal rejected(reason: String)
signal welcomed(slot: int, info: Dictionary)
signal lobby_updated(lobby: Dictionary)
signal match_started(data: Dictionary)
signal snapshot(t: int, players: Array, listener: Array)
signal world_state(id: StringName, state: Dictionary)
signal world_full(states: Dictionary)
signal player_state(slot: int, data: Dictionary)
signal noise(ev: Dictionary)
signal event(name: StringName, data: Dictionary)

var is_server := false
## ServerSession instance (server only).
var session: Node = null
var my_slot := -1
var peer: ENetMultiplayerPeer = null
## Test hooks: artificial latency (seconds) and loss (0..1) applied to c_move sends.
var sim_latency := 0.0
var sim_loss := 0.0


func _ready() -> void:
	multiplayer.connected_to_server.connect(func() -> void: connected.emit())
	multiplayer.connection_failed.connect(func() -> void:
		_drop_peer()
		connection_failed.emit())
	multiplayer.server_disconnected.connect(func() -> void:
		_drop_peer()
		disconnected.emit())


# --- lifecycle --------------------------------------------------------------------
func start_server(port: int, bind_ip: String = "*") -> Error:
	peer = ENetMultiplayerPeer.new()
	peer.set_bind_ip(bind_ip)
	# Far more sockets than players: unauthenticated peers are capped and evicted by the
	# session, so they can never use up the slots honest players need.
	var err := peer.create_server(port, Config.max_connections)
	if err != OK:
		peer = null
		return err
	multiplayer.multiplayer_peer = peer
	multiplayer.server_relay = false   # clients never talk to (or learn about) each other
	is_server = true
	return OK


func connect_to(host: String, port: int) -> Error:
	close()
	peer = ENetMultiplayerPeer.new()
	var err := peer.create_client(host, port)
	if err != OK:
		peer = null
		return err
	multiplayer.multiplayer_peer = peer
	is_server = false
	my_slot = -1
	return OK


func close() -> void:
	if peer != null:
		peer.close()
	_drop_peer()


func _drop_peer() -> void:
	peer = null
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	my_slot = -1


func is_online() -> bool:
	return peer != null and peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED


func _sender() -> int:
	return multiplayer.get_remote_sender_id()


func _srv() -> bool:
	return is_server and session != null


# --- client -> server ---------------------------------------------------------------
# Parameters are deliberately untyped: a typed parameter makes the engine reject a
# malformed call before any script runs (no rate limiting, two log lines per packet).
# _args() validates the types itself and reports junk to the session, which counts
# strikes and disconnects the sender.
func _args(values: Array, types: Array) -> bool:
	if not _srv():
		return false
	for i in types.size():
		var t := typeof(values[i])
		var want: int = types[i]
		var ok := t == want or (want == TYPE_FLOAT and t == TYPE_INT) 			or (want == TYPE_STRING_NAME and t == TYPE_STRING) or (want == TYPE_STRING and t == TYPE_STRING_NAME)
		if not ok:
			session.on_malformed(_sender())
			return false
	return true


@rpc("any_peer", "call_remote", "reliable")
func c_hello(ticket = null, display_name = null, client_id = null, proto = null) -> void:
	if _args([ticket, display_name, client_id, proto], [TYPE_STRING, TYPE_STRING, TYPE_STRING, TYPE_INT]):
		session.on_hello(_sender(), ticket, display_name, client_id, proto)


@rpc("any_peer", "call_remote", "reliable")
func c_lobby_set(role = null, ready = null) -> void:
	if _args([role, ready], [TYPE_INT, TYPE_BOOL]):
		session.on_lobby_set(_sender(), role, ready)


@rpc("any_peer", "call_remote", "reliable")
func c_lobby_start() -> void:
	if _srv(): session.on_lobby_start(_sender())


@rpc("any_peer", "call_remote", "unreliable_ordered")
func c_move(pos = null, yaw = null, pitch = null, flags = null) -> void:
	if _args([pos, yaw, pitch, flags], [TYPE_VECTOR3, TYPE_FLOAT, TYPE_FLOAT, TYPE_INT]):
		session.on_move(_sender(), pos, float(yaw), float(pitch), flags)


@rpc("any_peer", "call_remote", "reliable")
func c_interact(id = null, arg = null) -> void:
	if _args([id, arg], [TYPE_STRING_NAME, TYPE_INT]):
		session.on_action(_sender(), &"interact", [StringName(id), arg])


@rpc("any_peer", "call_remote", "reliable")
func c_throw(dir = null) -> void:
	if _args([dir], [TYPE_VECTOR3]):
		session.on_action(_sender(), &"throw", [dir])


@rpc("any_peer", "call_remote", "reliable")
func c_decoy() -> void:
	if _srv(): session.on_action(_sender(), &"decoy", [])


@rpc("any_peer", "call_remote", "reliable")
func c_revive(target_slot = null, active = null) -> void:
	if _args([target_slot, active], [TYPE_INT, TYPE_BOOL]):
		session.on_action(_sender(), &"revive", [target_slot, active])


@rpc("any_peer", "call_remote", "reliable")
func c_call_help() -> void:
	if _srv(): session.on_action(_sender(), &"call_help", [])


@rpc("any_peer", "call_remote", "reliable")
func c_ping(pos = null, kind = null) -> void:
	if _args([pos, kind], [TYPE_VECTOR3, TYPE_INT]):
		session.on_action(_sender(), &"ping", [pos, kind])


@rpc("any_peer", "call_remote", "reliable")
func c_quick_msg(index = null) -> void:
	if _args([index], [TYPE_INT]):
		session.on_action(_sender(), &"quick_msg", [index])


@rpc("any_peer", "call_remote", "reliable")
func c_chat(text = null) -> void:
	if _args([text], [TYPE_STRING]):
		session.on_action(_sender(), &"chat", [text])


@rpc("any_peer", "call_remote", "reliable")
func c_request_restart() -> void:
	if _srv(): session.on_action(_sender(), &"restart", [])


@rpc("any_peer", "call_remote", "reliable")
func c_leave() -> void:
	if _srv(): session.on_leave(_sender())


# --- server -> client ---------------------------------------------------------------
@rpc("authority", "call_remote", "reliable")
func s_welcome(slot: int, info: Dictionary) -> void:
	my_slot = slot
	welcomed.emit(slot, info)


@rpc("authority", "call_remote", "reliable")
func s_reject(reason: String) -> void:
	rejected.emit(reason)


@rpc("authority", "call_remote", "reliable")
func s_lobby(lobby: Dictionary) -> void:
	lobby_updated.emit(lobby)


@rpc("authority", "call_remote", "reliable")
func s_match_start(data: Dictionary) -> void:
	match_started.emit(data)


@rpc("authority", "call_remote", "unreliable_ordered")
func s_snapshot(t: int, players: Array, listener: Array) -> void:
	snapshot.emit(t, players, listener)


@rpc("authority", "call_remote", "reliable")
func s_world_state(id: StringName, state: Dictionary) -> void:
	world_state.emit(id, state)


@rpc("authority", "call_remote", "reliable")
func s_world_full(states: Dictionary) -> void:
	world_full.emit(states)


@rpc("authority", "call_remote", "reliable")
func s_game_state(data: Dictionary) -> void:
	GameState.apply_remote(data)


@rpc("authority", "call_remote", "reliable")
func s_player_state(slot: int, data: Dictionary) -> void:
	player_state.emit(slot, data)


@rpc("authority", "call_remote", "reliable")
func s_noise(ev: Dictionary) -> void:
	NoiseManager.mirror(ev)
	noise.emit(ev)


@rpc("authority", "call_remote", "reliable")
func s_event(name: StringName, data: Dictionary) -> void:
	event.emit(name, data)


# --- client helpers -------------------------------------------------------------------
func send_move(pos: Vector3, yaw: float, pitch: float, flags: int) -> void:
	if not is_online():
		return
	if sim_loss > 0.0 and randf() < sim_loss:
		return
	if sim_latency > 0.0:
		await get_tree().create_timer(sim_latency).timeout
		if not is_online():
			return
	c_move.rpc_id(1, pos, yaw, pitch, flags)
