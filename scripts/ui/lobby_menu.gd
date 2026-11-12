extends Control
## Team lobby (state lives on the dedicated server): players, roles, ready state,
## connection status, owner, invitation code, start countdown.

const C_TEXT := Color(0.82, 0.88, 0.87)
const C_DIM := Color(0.5, 0.58, 0.58)
const C_ACCENT := Color(0.86, 0.24, 0.18)

var app: Node
var _rows: VBoxContainer
var _code: Label
var _info: Label
var _role_desc: Label
var _ready_btn: Button
var _start_btn: Button
var _role := 0
var _ready_state := false
var _lobby: Dictionary = {}
var _countdown := 0.0
var _last_tick := -1


func _ready() -> void:
	app = get_tree().get_first_node_in_group(&"app")
	set_anchors_preset(Control.PRESET_FULL_RECT)
	_role = int(Settings.get_value("role"))
	var bg := ColorRect.new()
	bg.color = Color(0.012, 0.018, 0.022)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var col := VBoxContainer.new()
	col.position = Vector2(120, 90)
	col.custom_minimum_size = Vector2(900, 0)
	col.add_theme_constant_override(&"separation", 12)
	add_child(col)
	col.add_child(_lbl("TEAM LOBBY", 44, C_TEXT))
	_code = _lbl("", 26, C_ACCENT)
	col.add_child(_code)
	var invite := HBoxContainer.new()
	col.add_child(invite)
	_btn(invite, "Invite Friends (copy code)", func() -> void:
		DisplayServer.clipboard_set(String(_lobby.get("code", "")))
		_info.text = "Invitation code copied. Friends use Join With Code.")
	col.add_child(_lbl("NORTHLINE-9 RESPONSE TEAM", 15, C_DIM))
	_rows = VBoxContainer.new()
	_rows.add_theme_constant_override(&"separation", 6)
	col.add_child(_rows)
	col.add_child(_lbl("EQUIPMENT ROLE", 15, C_DIM))
	var roles := HBoxContainer.new()
	roles.add_theme_constant_override(&"separation", 18)
	col.add_child(roles)
	for i in 4:
		var idx := i
		_btn(roles, Config.ROLE_NAMES[i], func() -> void:
			_role = idx
			Settings.set_value("role", idx)
			_send())
	_role_desc = _lbl("", 16, C_DIM)
	col.add_child(_role_desc)
	var actions := HBoxContainer.new()
	actions.add_theme_constant_override(&"separation", 30)
	col.add_child(actions)
	_ready_btn = _btn(actions, "Ready", func() -> void:
		_ready_state = not _ready_state
		_send())
	_start_btn = _btn(actions, "Start Mission", func() -> void: Net.c_lobby_start.rpc_id(1))
	_btn(actions, "Leave Lobby", func() -> void: app.call(&"leave"))
	_info = _lbl("", 18, C_ACCENT)
	col.add_child(_info)
	Net.lobby_updated.connect(_on_lobby)
	Net.event.connect(func(ev: StringName, d: Dictionary) -> void:
		if ev == &"notify":
			_info.text = String(d.text))
	_on_lobby(app.get(&"lobby"))
	_send()


func _lbl(text: String, size: int, color: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override(&"font_size", size)
	l.add_theme_color_override(&"font_color", color)
	return l


func _btn(parent: Control, text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.flat = true
	b.add_theme_font_size_override(&"font_size", 22)
	b.add_theme_color_override(&"font_color", C_DIM)
	b.add_theme_color_override(&"font_hover_color", Color.WHITE)
	b.pressed.connect(func() -> void:
		AudioManager.play_ui(&"ui_click")
		cb.call())
	parent.add_child(b)
	return b


func _send() -> void:
	if Net.is_online():
		Net.c_lobby_set.rpc_id(1, _role, _ready_state)


func _on_lobby(l: Dictionary) -> void:
	if l.is_empty():
		return
	_lobby = l
	_code.text = "INVITATION CODE   %s" % String(l.get("code", "")) if String(l.get("code", "")) != "" else "DIRECT SESSION"
	for c in _rows.get_children():
		c.queue_free()
	var me_owner := false
	var all_ready := true
	var players: Array = l.get("players", [])
	for p: Dictionary in players:
		var mine := int(p.slot) == Net.my_slot
		if mine:
			me_owner = bool(p.owner)
			_ready_state = bool(p.ready)
		if bool(p.connected) and not bool(p.ready):
			all_ready = false
		var row := HBoxContainer.new()
		row.add_theme_constant_override(&"separation", 16)
		var chip := ColorRect.new()
		chip.color = Config.ROLE_COLORS[clampi(int(p.role), 0, 3)]
		chip.custom_minimum_size = Vector2(26, 26)
		row.add_child(chip)
		var name_l := _lbl("%s%s" % [String(p.name), "  (you)" if mine else ""], 22, C_TEXT)
		name_l.custom_minimum_size = Vector2(300, 0)
		row.add_child(name_l)
		var role_l := _lbl(Config.role_name(int(p.role)), 18, C_DIM)
		role_l.custom_minimum_size = Vector2(180, 0)
		row.add_child(role_l)
		row.add_child(_lbl("READY" if bool(p.ready) else "not ready", 18, Color(0.4, 0.85, 0.5) if bool(p.ready) else C_DIM))
		row.add_child(_lbl("connected" if bool(p.connected) else "NO SIGNAL", 16, C_DIM if bool(p.connected) else C_ACCENT))
		if bool(p.owner):
			row.add_child(_lbl("LOBBY OWNER", 16, C_ACCENT))
		_rows.add_child(row)
	for i in range(players.size(), int(l.get("max", 4))):
		_rows.add_child(_lbl("   - open slot -", 20, Color(1, 1, 1, 0.18)))
	_rows.add_child(_lbl("%d / %d players" % [players.size(), int(l.get("max", 4))], 15, C_DIM))
	_role_desc.text = "%s - %s" % [Config.role_name(_role), Config.ROLE_DESC[_role]]
	_ready_btn.text = "Cancel Ready" if _ready_state else "Ready"
	_start_btn.visible = me_owner
	_start_btn.disabled = not all_ready
	if int(l.get("phase", 0)) == ServerSession.Phase.COUNTDOWN:
		_countdown = float(l.get("countdown", 0.0))
	else:
		_countdown = 0.0
		if _info.text.begins_with("Deploying"):
			_info.text = ""


func _process(delta: float) -> void:
	if _countdown > 0.0:
		_countdown -= delta
		var tick := ceili(_countdown)
		_info.text = "Deploying in %d..." % maxi(tick, 0)
		if tick != _last_tick:
			_last_tick = tick
			AudioManager.play_ui(&"countdown_tick" if tick > 0 else &"countdown_go")
