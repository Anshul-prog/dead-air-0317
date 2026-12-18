extends Node
## Entry point for every build flavour of the same project:
##   dedicated server:  godot --headless -- --server --port=24500 --session=<id> [--no-auth] [--solo]
##   automated client:  godot --headless -- --bot=<scenario> --port=24500
##   game client:       no arguments (menus)
## As a client it is the "app" the menus talk to: connecting, solo practice
## (which launches a private local dedicated server), lobby and match scenes.

signal status(text: String)
signal failed(reason: String)
signal lobby_entered
signal menu_entered

const MENU_SCRIPT := "res://scripts/ui/main_menu.gd"
const LOBBY_SCRIPT := "res://scripts/ui/lobby_menu.gd"

var solo := false
var _solo_session := ""
var _solo_continue := false
var _solo_attempt := 0
var lobby: Dictionary = {}
var last_join: Dictionary = {}       # {host, port, ticket, code} for reconnects
var game: Node = null
var screen: Node = null
var _server_pid := -1
var _connect_tries := 0
var _connect_timer := 0.0
var _connecting := false
var _target_host := ""
var _target_port := 0
var _ticket := ""
var _welcomed := false
var _intentional_close := false


func _ready() -> void:
	add_to_group(&"app")
	var args := Config.cmd_args()
	if args.has("server"):
		_run_server(args)
		return
	if args.has("bot"):
		var bot: Node = (load("res://scripts/test/bot.gd") as Script).new()
		bot.name = "Bot"
		add_child(bot)
		return
	Net.connected.connect(_on_connected)
	Net.connection_failed.connect(_on_connect_failed)
	Net.disconnected.connect(_on_disconnected)
	Net.rejected.connect(_on_rejected)
	Net.welcomed.connect(_on_welcomed)
	Net.lobby_updated.connect(func(l: Dictionary) -> void: lobby = l)
	Net.match_started.connect(_on_match_started)
	Net.event.connect(_on_event)
	show_menu()
	if args.has("screenshot"):
		_screenshot_run(args)
	if args.has("autosolo"):
		start_solo(false)
	if args.has("connect"):
		# Developer shortcut: --connect=host:port joins a --no-auth server directly.
		var hp := String(args.connect).split(":")
		join(hp[0], int(hp[1]) if hp.size() > 1 else Config.DEFAULT_PORT, "", "")


## Developer / QA aid: --screenshot=<png path> [--shot-delay=sec] [--shot-pos=x,z] [--shot-yaw=deg]
## saves the rendered frame and quits. Used to review visuals without a human at the keyboard.
func _screenshot_run(args: Dictionary) -> void:
	await get_tree().create_timer(float(args.get("shot-delay", 8.0))).timeout
	if game != null and args.has("shot-ending"):
		# Shows the real ending presentation in the real HUD, then captures it later.
		(game.get(&"hud") as Node).call(&"show_ending", String(args["shot-ending"]))
		await get_tree().create_timer(float(args.get("shot-wait", 6.0))).timeout
	if game != null and args.has("shot-pos"):
		var xy := String(args["shot-pos"]).split(",")
		var p: Node3D = game.get(&"player")
		p.global_position = Vector3(float(xy[0]), 0.05, float(xy[1]))
		p.call(&"set_look", deg_to_rad(float(args.get("shot-yaw", 0.0))), deg_to_rad(float(args.get("shot-pitch", 0.0))))
		p.set_physics_process(false)
		(p.get(&"light") as Node3D).global_transform = (p.get(&"camera") as Node3D).global_transform
		await get_tree().create_timer(1.5).timeout
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(String(args.screenshot))
	_hard_close()
	await get_tree().create_timer(0.3).timeout
	get_tree().quit()


# --- dedicated server -----------------------------------------------------------------
func _run_server(args: Dictionary) -> void:
	Engine.max_fps = 60
	var s := ServerSession.new()
	s.name = "Session"
	s.port = int(args.get("port", Config.DEFAULT_PORT))
	s.session_id = String(args.get("session", OS.get_environment("DEADAIR_SESSION_ID")))
	s.invite_code = String(args.get("code", OS.get_environment("DEADAIR_INVITE_CODE")))
	s.secret = OS.get_environment("DEADAIR_TICKET_SECRET")
	s.server_key = OS.get_environment("DEADAIR_SERVER_API_KEY")
	s.backend_url = String(args.get("backend", ""))
	s.no_auth = args.has("no-auth")
	s.solo = args.has("solo")
	s.continue_save = args.has("continue")
	if args.has("reconnect-window"):
		Config.reconnect_window = float(args["reconnect-window"])
	if args.has("empty-timeout"):
		Config.empty_lobby_timeout = float(args["empty-timeout"])
	if args.has("countdown"):
		Config.lobby_countdown = float(args["countdown"])
	if not s.no_auth and s.secret == "":
		printerr("[server] DEADAIR_TICKET_SECRET is not set. Refusing to start without ticket authentication (use --no-auth for local development only).")
		get_tree().quit(2)
		return
	# Unauthenticated development servers are only reachable from this machine.
	var bind := "127.0.0.1" if (s.no_auth and not args.has("lan")) else "*"
	var err := Net.start_server(s.port, bind)
	if err != OK:
		printerr("[server] cannot listen on UDP %d (error %d)" % [s.port, err])
		get_tree().quit(3)
		return
	Net.session = s
	add_child(s)
	s.log_line("DEAD AIR dedicated server listening on %s:%d (session '%s', auth %s%s)" % [
		bind, s.port, s.session_id, "OFF" if s.no_auth else "tickets", ", solo" if s.solo else ""])
	get_tree().set_auto_accept_quit(false)


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		if Net.is_server and Net.session != null:
			Net.session.end_session("server closed")
		else:
			_kill_local_server()
			get_tree().quit()


# --- screens ------------------------------------------------------------------------------
func _set_screen(script_path: String) -> void:
	if screen != null:
		screen.queue_free()
		screen = null
	if script_path != "" and ResourceLoader.exists(script_path):
		screen = (load(script_path) as Script).new()
		add_child(screen)


func show_menu() -> void:
	if game != null:
		game.queue_free()
		game = null
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	get_tree().paused = false
	_set_screen(MENU_SCRIPT)
	menu_entered.emit()


# --- connecting ------------------------------------------------------------------------------
func has_solo_save() -> bool:
	return SaveManager.exists("solo")


func start_solo(continue_game: bool, attempt: int = 0) -> void:
	_hard_close()
	solo = true
	_solo_continue = continue_game
	_solo_attempt = attempt
	# A unique session id: if the random port is already taken by another server, the
	# client would otherwise join that one. _on_welcomed checks the id and retries.
	_solo_session = "solo-%08x%08x" % [randi(), randi()]
	var port := 24600 + randi() % 380
	var args: PackedStringArray = ["--headless"]
	if OS.has_feature("editor"):
		args.append_array(["--path", ProjectSettings.globalize_path("res://")])
	args.append_array(["--", "--server", "--solo", "--no-auth", "--port=%d" % port, "--session=" + _solo_session])
	if continue_game:
		args.append("--continue")
	_server_pid = OS.create_process(OS.get_executable_path(), args)
	if _server_pid <= 0:
		failed.emit("Could not start the local game server.")
		return
	status.emit("Starting local server...")
	_begin_connect("127.0.0.1", port, "", 14)


func join(host: String, port: int, ticket: String, code: String) -> void:
	_hard_close()
	solo = false
	last_join = {"host": host, "port": port, "ticket": ticket, "code": code}
	status.emit("Connecting...")
	_begin_connect(host, port, ticket, 3)


func _begin_connect(host: String, port: int, ticket: String, tries: int) -> void:
	_target_host = host
	_target_port = port
	_ticket = ticket
	_connect_tries = tries
	_welcomed = false
	_intentional_close = false
	_try_connect()


func _try_connect() -> void:
	_connect_tries -= 1
	_connecting = true
	_connect_timer = 2.5
	if Net.connect_to(_target_host, _target_port) != OK:
		_on_connect_failed()


func _process(delta: float) -> void:
	if _connecting:
		_connect_timer -= delta
		if _connect_timer <= 0.0:
			_on_connect_failed()


func _on_connected() -> void:
	_connecting = false
	status.emit("Authenticating...")
	Net.c_hello.rpc_id(1, _ticket, String(Settings.get_value("player_name")), String(Settings.get_value("client_id")), Config.PROTOCOL)


func _on_connect_failed() -> void:
	_connecting = false
	_intentional_close = true
	Net.close()
	if _connect_tries > 0:
		_intentional_close = false
		_try_connect()
		return
	_kill_local_server()
	failed.emit("Could not reach the game server.")


func _on_rejected(reason: String) -> void:
	_intentional_close = true
	_connecting = false
	Net.close()
	_kill_local_server()
	if game != null:
		show_menu()
	failed.emit(reason)


func _on_welcomed(_slot: int, info: Dictionary) -> void:
	if solo and String(info.get("session_id", "")) != _solo_session:
		# Reached somebody else's server on that port: never play there.
		_intentional_close = true
		Net.close()
		_kill_local_server()
		if _solo_attempt < 4:
			start_solo(_solo_continue, _solo_attempt + 1)
		else:
			failed.emit("Could not start the local game server (no free port).")
		return
	_welcomed = true
	if solo:
		Net.c_lobby_set.rpc_id(1, int(Settings.get_value("role")), true)
		status.emit("Entering Northline-9...")
	elif not bool(info.get("in_game", false)):
		_set_screen(LOBBY_SCRIPT)
		lobby_entered.emit()
	else:
		status.emit("Rejoining match...")


func _on_match_started(data: Dictionary) -> void:
	_set_screen("")
	if game != null:
		game.queue_free()
	game = ClientGame.new()
	game.name = "Game"
	add_child(game)
	game.start(data, self)
	if Config.cmd_args().has("demo"):
		# Promo / QA aid: the client plays the first zones by itself (see demo_driver.gd).
		var drv: Node = (load("res://scripts/client/demo_driver.gd") as Script).new()
		drv.name = "DemoDriver"
		add_child(drv)
		drv.call(&"begin", game, self)


func _on_disconnected() -> void:
	if _intentional_close:
		return
	_kill_local_server()
	var was_in_game := game != null
	show_menu()
	failed.emit("Connection to the server was lost." + (" Use Rejoin to return to your team." if was_in_game and not solo else ""))


func _on_event(ev: StringName, data: Dictionary) -> void:
	if ev == &"session_end" and game == null:
		leave()
		failed.emit("The session was closed (%s)." % String(data.get("reason", "")))


func _hard_close() -> void:
	_intentional_close = true
	_connecting = false
	Net.close()
	_kill_local_server()


## Leave the current lobby / match and return to the menu.
func leave() -> void:
	_intentional_close = true
	_connecting = false
	if Net.is_online():
		Net.c_leave.rpc_id(1)
		# Let the reliable leave message flush before the socket closes.
		await get_tree().create_timer(0.15).timeout
	_hard_close()
	show_menu()


func _kill_local_server() -> void:
	if _server_pid > 0:
		# The solo server exits by itself when its player leaves; make sure of it.
		var pid := _server_pid
		_server_pid = -1
		get_tree().create_timer(3.0).timeout.connect(func() -> void:
			if OS.is_process_running(pid):
				OS.kill(pid))


func _exit_tree() -> void:
	if _server_pid > 0 and OS.is_process_running(_server_pid):
		OS.kill(_server_pid)
