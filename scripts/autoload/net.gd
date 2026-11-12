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
	# A few spare connection slots so a 5th joiner gets a clean "full" rejection.
	var err := peer.create_server(port, Config.MAX_PLAYERS + 4)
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
@rpc("any_peer", "call_remote", "reliable")
func c_hello(ticket: String, display_name: String, client_id: String, proto: int) -> void:
	if _srv(): session.on_hello(_sender(), ticket, display_name, client_id, proto)


@rpc("any_peer", "call_remote", "reliable")
func c_lobby_set(role: int, ready: bool) -> void:
	if _srv(): session.on_lobby_set(_sender(), role, ready)


@rpc("any_peer", "call_remote", "reliable")
func c_lobby_start() -> void:
	if _srv(): session.on_lobby_start(_sender())


@rpc("any_peer", "call_remote", "unreliable_ordered")
func c_move(pos: Vector3, yaw: float, pitch: float, flags: int) -> void:
	if _srv(): session.on_move(_sender(), pos, yaw, pitch, flags)


@rpc("any_peer", "call_remote", "reliable")
func c_interact(id: StringName, arg: int) -> void:
	if _srv(): session.on_action(_sender(), &"interact", [id, arg])


@rpc("any_peer", "call_remote", "reliable")
func c_throw(dir: Vector3) -> void:
	if _srv(): session.on_action(_sender(), &"throw", [dir])


@rpc("any_peer", "call_remote", "reliable")
func c_decoy() -> void:
	if _srv(): session.on_action(_sender(), &"decoy", [])


@rpc("any_peer", "call_remote", "reliable")
func c_revive(target_slot: int, active: bool) -> void:
	if _srv(): session.on_action(_sender(), &"revive", [target_slot, active])


@rpc("any_peer", "call_remote", "reliable")
func c_call_help() -> void:
	if _srv(): session.on_action(_sender(), &"call_help", [])


@rpc("any_peer", "call_remote", "reliable")
func c_ping(pos: Vector3, kind: int) -> void:
	if _srv(): session.on_action(_sender(), &"ping", [pos, kind])


@rpc("any_peer", "call_remote", "reliable")
func c_quick_msg(index: int) -> void:
	if _srv(): session.on_action(_sender(), &"quick_msg", [index])


@rpc("any_peer", "call_remote", "reliable")
func c_chat(text: String) -> void:
	if _srv(): session.on_action(_sender(), &"chat", [text])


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
