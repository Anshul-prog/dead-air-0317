extends Control
## Multiplayer menu: create a private lobby, find a public match, join with an
## invitation code, plus (under Advanced) the lobby service address and a
## development-only direct connection. All backend calls are asynchronous with a
## visible busy state; nothing can be submitted twice.
##
## Opened by main_menu.gd, which sets `menu` (the main menu) and `join_mode`
## (true = "Join With Code": the code field gets the focus).

const UI := preload("res://scripts/ui/ui_kit.gd")
const WIDTH := 660.0

var join_mode := false
var menu: Node = null
var app: Node
var backend: BackendClient

var _name: LineEdit
var _code: LineEdit
var _url: LineEdit
var _direct: LineEdit
var _adv_box: VBoxContainer
var _adv_btn: Button
var _status: Label
var _actions: Array[Control] = []
var _busy := false
var _busy_text := ""
var _t := 0.0


func _ready() -> void:
	app = UI.app_of(self)
	backend = BackendClient.new()
	add_child(backend)
	var col := UI.screen_column(self, "Join With Code" if join_mode else "Play Online", WIDTH)

	col.add_child(UI.caption("Player name"))
	_name = UI.field("Your name", 420.0)
	_name.max_length = BackendClient.NAME_MAX
	_name.text = BackendClient.clean_name(String(Settings.get_value("player_name")))
	_name.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_name.text_changed.connect(func(t: String) -> void: _filter(_name, BackendClient.clean_name(t)))
	_name.text_submitted.connect(func(_t2: String) -> void: _name.release_focus())
	_name.focus_exited.connect(_commit_name)
	col.add_child(_name)
	_actions.append(_name)
	col.add_child(UI.spacer(6))

	_action(col, "Create Private Lobby", "Get an invitation code to share with up to three friends.", func() -> void: _run("create"))
	_action(col, "Find Match", "Join an open public team, or start one for others to find.", func() -> void: _run("find"))
	col.add_child(UI.spacer(6))

	col.add_child(UI.caption("Join with code"))
	var code_row := HBoxContainer.new()
	code_row.add_theme_constant_override(&"separation", 14)
	col.add_child(code_row)
	_code = UI.field("ABC234", 300.0, 34)
	_code.add_theme_font_override(&"font", UI.spaced_font(10))
	_code.max_length = 24     # room for pasted text with spaces / dashes; filtered to 6 below
	_code.text_changed.connect(func(t: String) -> void: _filter(_code, BackendClient.clean_code(t)))
	_code.text_submitted.connect(func(_t2: String) -> void: _run("join"))
	code_row.add_child(_code)
	var join_btn := UI.button("Join", func() -> void: _run("join"), true, 22)
	join_btn.custom_minimum_size = Vector2(130, 0)
	code_row.add_child(join_btn)
	_actions.append(_code)
	_actions.append(join_btn)
	col.add_child(UI.label("6 characters. Letters and digits; no 0, 1, I, L or O.", 15, UI.FAINT))
	col.add_child(UI.spacer(6))

	_adv_btn = UI.menu_button("Advanced  +", _toggle_advanced, 18)
	col.add_child(_adv_btn)
	_adv_box = VBoxContainer.new()
	_adv_box.add_theme_constant_override(&"separation", 8)
	_adv_box.visible = false
	col.add_child(_adv_box)
	_adv_box.add_child(UI.caption("Lobby service"))
	_url = UI.field(Config.BACKEND_URL_DEFAULT, 520.0, 18)
	_url.text = String(Settings.get_value("backend_url"))
	_url.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_url.focus_exited.connect(_commit_url)
	_url.text_submitted.connect(func(_t2: String) -> void: _url.release_focus())
	_adv_box.add_child(_url)
	_adv_box.add_child(UI.label("Leave empty for the default (%s)." % Config.BACKEND_URL_DEFAULT, 15, UI.FAINT))
	_adv_box.add_child(UI.caption("Direct connect (LAN / dev)"))
	var drow := HBoxContainer.new()
	drow.add_theme_constant_override(&"separation", 14)
	_adv_box.add_child(drow)
	_direct = UI.field("127.0.0.1:%d" % Config.DEFAULT_PORT, 360.0, 18)
	_direct.text_submitted.connect(func(_t2: String) -> void: _run_direct())
	drow.add_child(_direct)
	var dbtn := UI.button("Connect", _run_direct, false, 18)
	drow.add_child(dbtn)
	_adv_box.add_child(UI.label("Development only: works with servers started with --no-auth.", 15, UI.FAINT))
	_actions.append_array([_url, _direct, dbtn])

	_status = UI.wrapped("", 17, UI.DIM, WIDTH)
	_status.custom_minimum_size = Vector2(WIDTH, 48)
	col.add_child(_status)
	var back := UI.menu_button("Back", _close, 26, true)
	col.add_child(back)

	app.connect(&"status", _on_app_status)
	app.connect(&"failed", _on_app_failed)
	if join_mode:
		_code.grab_focus.call_deferred()
	else:
		(_actions[1] as Control).grab_focus.call_deferred()
	# Developer aid for layout screenshots: --open-advanced shows the hidden section.
	if Config.cmd_args().has("open-advanced"):
		_toggle_advanced()


func _action(col: VBoxContainer, text: String, hint: String, cb: Callable) -> void:
	var box := VBoxContainer.new()
	box.add_theme_constant_override(&"separation", 0)
	var b := UI.menu_button(text, cb, 28)
	box.add_child(b)
	var h := UI.label(hint, 15, UI.FAINT)
	var pad := MarginContainer.new()
	pad.add_theme_constant_override(&"margin_left", 21)
	pad.add_child(h)
	box.add_child(pad)
	col.add_child(box)
	_actions.append(b)


## Replace a field's text with its filtered form without losing the caret.
func _filter(f: LineEdit, clean: String) -> void:
	if f.text == clean:
		return
	var caret := f.caret_column - (f.text.length() - clean.length())
	f.text = clean
	f.caret_column = clampi(caret, 0, clean.length())


func _toggle_advanced() -> void:
	_adv_box.visible = not _adv_box.visible
	_adv_btn.text = "Advanced  -" if _adv_box.visible else "Advanced  +"


# --- committing fields -----------------------------------------------------------------
func _commit_name() -> bool:
	var n := BackendClient.clean_name(_name.text).strip_edges()
	if n == "":
		return false
	if n != String(Settings.get_value("player_name")):
		Settings.set_value("player_name", n)
	return true


func _commit_url() -> void:
	var u := _url.text.strip_edges().trim_suffix("/")
	if u != "" and not (u.begins_with("http://") or u.begins_with("https://")):
		u = "http://" + u
	_url.text = u
	if u != String(Settings.get_value("backend_url")):
		Settings.set_value("backend_url", u)


# --- actions -----------------------------------------------------------------------------
func _run(kind: String) -> void:
	if _busy:
		return
	if not _commit_name():
		_error("Enter a player name first (1-20 letters, digits or spaces).")
		_name.grab_focus()
		return
	_commit_url()
	var code := BackendClient.clean_code(_code.text)
	if kind == "join" and code.length() != BackendClient.CODE_LENGTH:
		_error("Enter the 6-character invitation code.")
		_code.grab_focus()
		return
	_set_busy(true, {"create": "Creating a private lobby", "find": "Looking for a team", "join": "Looking up lobby %s" % code}[kind])
	var res: Dictionary
	match kind:
		"create":
			res = await backend.create_lobby(false)
		"find":
			res = await backend.find_match()
		_:
			res = await backend.join_lobby(code)
	if not is_inside_tree():
		return
	if not res.ok:
		_set_busy(false)
		_error(String(res.error))
		if kind == "join":
			_code.grab_focus()
		return
	var d: Dictionary = res.data
	_busy_text = "Lobby %s ready. Connecting to the game server" % String(d.get("code", ""))
	# Stays busy: on success the app replaces this menu with the lobby; on failure
	# the app emits `failed` and _on_app_failed re-enables the form.
	app.call(&"join", String(d.host), int(d.port), String(d.ticket), String(d.get("code", "")))


func _run_direct() -> void:
	if _busy:
		return
	if not _commit_name():
		_error("Enter a player name first (1-20 letters, digits or spaces).")
		return
	var raw := _direct.text.strip_edges()
	if raw == "":
		raw = _direct.placeholder_text
	var host := raw
	var port := Config.DEFAULT_PORT
	if raw.contains(":"):
		host = raw.get_slice(":", 0).strip_edges()
		var p := raw.get_slice(":", 1).strip_edges()
		if not p.is_valid_int() or int(p) < 1 or int(p) > 65535:
			_error("The port must be a number between 1 and 65535 (host:port).")
			return
		port = int(p)
	if host == "" or host.contains(" ") or host.contains("/"):
		_error("Enter the server as host:port, for example 192.168.1.20:%d." % Config.DEFAULT_PORT)
		return
	_set_busy(true, "Connecting to %s:%d" % [host, port])
	app.call(&"join", host, port, "", "")


func _set_busy(on: bool, text: String = "") -> void:
	_busy = on
	_busy_text = text
	_t = 0.0
	for c in _actions:
		if c is BaseButton:
			(c as BaseButton).disabled = on
		elif c is LineEdit:
			(c as LineEdit).editable = not on
	if on:
		_status.add_theme_color_override(&"font_color", UI.TEXT)
		_status.text = text


func _error(text: String) -> void:
	_status.add_theme_color_override(&"font_color", UI.ACCENT)
	_status.text = text


func _on_app_status(text: String) -> void:
	if _busy:
		_busy_text = text.trim_suffix("...")


func _on_app_failed(reason: String) -> void:
	_set_busy(false)
	_error(reason)


func _process(delta: float) -> void:
	if _busy:
		_t += delta
		_status.text = _busy_text + ".".repeat(1 + int(_t * 2.5) % 3)


func _input(event: InputEvent) -> void:
	if event.is_action_pressed(&"ui_cancel"):
		get_viewport().set_input_as_handled()
		UI.sfx_back()
		_close()


func _close() -> void:
	if _busy:
		# Abandon a connection attempt in progress (the lobby request itself is harmless).
		app.call(&"_hard_close")
	_commit_name()
	queue_free()
