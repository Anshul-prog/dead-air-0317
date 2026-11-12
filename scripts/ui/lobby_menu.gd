extends Control
## Team lobby. The state lives on the dedicated server and arrives as the lobby
## dictionary (ServerSession.lobby_dict) at any time: players join and leave,
## ownership moves, the countdown starts and stops. This screen only renders it
## and sends role / ready / start requests.

const UI := preload("res://scripts/ui/ui_kit.gd")
const LEFT_W := 900.0
const RIGHT_X := 1110.0
const RIGHT_W := 690.0

var app: Node
var _rows: VBoxContainer
var _code: Label
var _code_caption: Label
var _invite_btn: Button
var _count: Label
var _info: Label
var _role_btns: Array[Button] = []
var _role_desc: Label
var _role_kit: Label
var _ready_btn: Button
var _start_btn: Button
var _start_reason: Label
var _leave_btn: Button
var _count_big: Label
var _count_caption: Label
var _role := 0
var _ready_state := false
var _lobby: Dictionary = {}
var _countdown := 0.0
var _last_tick := -1
var _leaving := false
var _info_left := 0.0
var _known: Dictionary = {}      # slot -> name, to announce joins / leaves
var _was_owner := false
var _first := true


## What each role actually starts a mission with (ServerMatch grants these).
static func equipment(role: int) -> String:
	var d := Config.start_distractions
	match role:
		Config.Role.TECHNICIAN:
			return "Fuse kit  |  %d distractions  |  1 med kit" % d
		Config.Role.ANALYST:
			return "Portable receiver  |  %d distractions  |  1 med kit" % d
		Config.Role.OPERATIVE:
			return "%d distractions (+%d)  |  1 decoy  |  1 med kit" % [d + Config.operative_bonus_distractions, Config.operative_bonus_distractions]
		_:
			return "2 med kits  |  %d distractions  |  fast revive" % d


func _ready() -> void:
	app = get_tree().get_first_node_in_group(&"app")
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_role = clampi(int(Settings.get_value("role")), 0, 3)
	var bg := ColorRect.new()
	bg.color = UI.BG
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var backdrop := "res://scripts/ui/menu_backdrop.gd"
	if ResourceLoader.exists(backdrop):
		add_child((load(backdrop) as Script).new())
		var veil := ColorRect.new()
		veil.color = Color(UI.BG.r, UI.BG.g, UI.BG.b, 0.78)
		veil.set_anchors_preset(Control.PRESET_FULL_RECT)
		veil.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(veil)

	# --- left: session + team ---
	var col := VBoxContainer.new()
	col.position = Vector2(UI.MARGIN_X, UI.TOP_Y)
	col.custom_minimum_size = Vector2(LEFT_W, 0)
	col.add_theme_constant_override(&"separation", 10)
	add_child(col)
	var brand := HBoxContainer.new()
	brand.add_theme_constant_override(&"separation", 14)
	brand.add_child(UI.caption("Dead Air"))
	brand.add_child(UI.caption("03:17", UI.ACCENT))
	col.add_child(brand)
	col.add_child(UI.label("TEAM LOBBY", 44, UI.TEXT, 6))
	col.add_child(UI.rule(LEFT_W))
	col.add_child(UI.spacer(4))
	_code_caption = UI.caption("Invitation code")
	col.add_child(_code_caption)
	var code_row := HBoxContainer.new()
	code_row.add_theme_constant_override(&"separation", 36)
	col.add_child(code_row)
	_code = UI.label("", 72, UI.ACCENT, 14)
	code_row.add_child(_code)
	_invite_btn = UI.button("Invite Friends", _invite, false, 20)
	_invite_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	code_row.add_child(_invite_btn)
	col.add_child(UI.spacer(8))
	var head := HBoxContainer.new()
	var team_cap := UI.caption("Northline-9 response team")
	team_cap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(team_cap)
	_count = UI.label("", 16, UI.DIM, 2)
	head.add_child(_count)
	col.add_child(head)
	_rows = VBoxContainer.new()
	_rows.add_theme_constant_override(&"separation", 8)
	col.add_child(_rows)
	col.add_child(UI.spacer(4))
	_info = UI.wrapped("", 18, UI.TEXT, LEFT_W)
	col.add_child(_info)

	# --- right: role, ready, start ---
	var right := VBoxContainer.new()
	right.position = Vector2(RIGHT_X, UI.TOP_Y + 96)
	right.custom_minimum_size = Vector2(RIGHT_W, 0)
	right.add_theme_constant_override(&"separation", 10)
	add_child(right)
	right.add_child(UI.caption("Equipment role"))
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override(&"h_separation", 10)
	grid.add_theme_constant_override(&"v_separation", 10)
	right.add_child(grid)
	for i in 4:
		var idx := i
		var b := UI.button(Config.ROLE_NAMES[i], func() -> void: _pick_role(idx), false, 20)
		b.custom_minimum_size = Vector2((RIGHT_W - 10) / 2.0, 52)
		grid.add_child(b)
		_role_btns.append(b)
	_role_desc = UI.wrapped("", 18, UI.TEXT, RIGHT_W)
	_role_desc.custom_minimum_size = Vector2(RIGHT_W, 52)
	right.add_child(_role_desc)
	_role_kit = UI.wrapped("", 16, UI.DIM, RIGHT_W)
	right.add_child(_role_kit)
	right.add_child(UI.spacer(14))
	right.add_child(UI.rule(RIGHT_W))
	right.add_child(UI.spacer(8))
	var actions := HBoxContainer.new()
	actions.add_theme_constant_override(&"separation", 12)
	right.add_child(actions)
	_ready_btn = UI.button("Ready", _toggle_ready, true, 24)
	_ready_btn.custom_minimum_size = Vector2(220, 60)
	actions.add_child(_ready_btn)
	_start_btn = UI.button("Start Mission", _start, true, 24)
	_start_btn.custom_minimum_size = Vector2(260, 60)
	actions.add_child(_start_btn)
	_start_reason = UI.wrapped("", 16, UI.DIM, RIGHT_W)
	_start_reason.custom_minimum_size = Vector2(RIGHT_W, 44)
	right.add_child(_start_reason)
	_count_caption = UI.caption("Deploying in", UI.ACCENT)
	_count_caption.visible = false
	right.add_child(_count_caption)
	_count_big = UI.label("", 120, UI.TEXT, 4)
	_count_big.visible = false
	right.add_child(_count_big)

	_leave_btn = UI.menu_button("Leave Lobby", _leave, 24, true)
	_leave_btn.anchor_top = 1.0
	_leave_btn.anchor_bottom = 1.0
	_leave_btn.offset_left = UI.MARGIN_X - 21
	_leave_btn.offset_top = -110
	_leave_btn.offset_bottom = -60
	_leave_btn.custom_minimum_size = Vector2(240, 0)
	add_child(_leave_btn)

	Net.lobby_updated.connect(_on_lobby)
	Net.event.connect(_on_event)
	_on_lobby(app.get(&"lobby"))
	_refresh_role()
	_send()
	_ready_btn.grab_focus.call_deferred()
	modulate.a = 0.0
	create_tween().tween_property(self, "modulate:a", 1.0, 0.3)


# --- requests ----------------------------------------------------------------------------
func _send() -> void:
	if Net.is_online():
		Net.c_lobby_set.rpc_id(1, _role, _ready_state)


func _pick_role(idx: int) -> void:
	_role = idx
	Settings.set_value("role", idx)
	_refresh_role()
	_send()


func _toggle_ready() -> void:
	_ready_state = not _ready_state
	_ready_btn.text = "Cancel Ready" if _ready_state else "Ready"
	_send()


func _start() -> void:
	if Net.is_online() and not _start_btn.disabled:
		Net.c_lobby_start.rpc_id(1)


func _code_text() -> String:
	var c := String(_lobby.get("code", ""))
	if c == "":
		# Backend-allocated servers may not know their code; the client does.
		c = String((app.get(&"last_join") as Dictionary).get("code", ""))
	return c


func _invite() -> void:
	var c := _code_text()
	if c == "":
		_say("This is a direct session - there is no invitation code. Share the server address instead.")
		return
	DisplayServer.clipboard_set(c)
	_say("Code %s copied to the clipboard. Friends choose Join With Code in the main menu." % c)
	_code.modulate = Color(1.6, 1.6, 1.6)
	create_tween().tween_property(_code, "modulate", Color.WHITE, 0.6)


func _leave() -> void:
	if _leaving:
		return
	_leaving = true
	_leave_btn.disabled = true
	_say("Leaving...")
	# Best effort: free our slot at the lobby service too. Runs detached on the
	# app so it survives this screen; never blocks leaving.
	BackendClient.leave_detached(app, _code_text())
	app.call(&"leave")


func _say(text: String, seconds: float = 6.0) -> void:
	_info.text = text
	_info_left = seconds


func _on_event(ev: StringName, d: Dictionary) -> void:
	if ev == &"notify":
		_say(String(d.get("text", "")))


# --- rendering ---------------------------------------------------------------------------
func _refresh_role() -> void:
	for i in _role_btns.size():
		var on := i == _role
		var b := _role_btns[i]
		var c: Color = Config.ROLE_COLORS[i]
		b.add_theme_color_override(&"font_color", UI.TEXT if on else UI.DIM)
		b.add_theme_stylebox_override(&"normal", UI.box(UI.PANEL_HI if on else UI.PANEL, c if on else UI.LINE, 2 if on else 1))
	_role_desc.text = Config.ROLE_DESC[_role]
	_role_kit.text = "CARRIES   " + equipment(_role)


func _on_lobby(l: Dictionary) -> void:
	if l.is_empty():
		return
	_lobby = l
	var code := _code_text()
	_code_caption.text = "INVITATION CODE" if code != "" else "SESSION"
	_code.text = code if code != "" else "DIRECT"
	_invite_btn.visible = code != ""
	for c in _rows.get_children():
		_rows.remove_child(c)
		c.queue_free()
	var me_owner := false
	var owner_name := ""
	var waiting: PackedStringArray = []
	var players: Array = l.get("players", [])
	var max_p := int(l.get("max", Config.MAX_PLAYERS))
	var now_known := {}
	for p: Dictionary in players:
		var mine := int(p.slot) == Net.my_slot
		now_known[int(p.slot)] = String(p.name)
		if mine:
			me_owner = bool(p.owner)
			_ready_state = bool(p.ready)
		if bool(p.owner):
			owner_name = String(p.name)
		if bool(p.connected) and not bool(p.ready):
			waiting.append("you" if mine else String(p.name))
		_rows.add_child(_player_row(p, mine))
	for i in range(players.size(), max_p):
		_rows.add_child(_open_row())
	_count.text = "%d / %d" % [players.size(), max_p]
	_announce(now_known, me_owner)
	_ready_btn.text = "Cancel Ready" if _ready_state else "Ready"
	var counting := int(l.get("phase", 0)) == ServerSession.Phase.COUNTDOWN
	_start_btn.visible = me_owner
	_start_btn.disabled = not waiting.is_empty() or counting
	if counting:
		_start_reason.text = "Cancel Ready to abort the countdown."
	elif me_owner:
		if waiting.is_empty():
			_start_reason.text = "Everyone is ready." if players.size() > 1 else "You are alone - you can start, or invite up to %d more." % (max_p - 1)
		elif waiting.size() == 1 and waiting[0] == "you":
			_start_reason.text = "Ready up to start the mission."
		else:
			_start_reason.text = "Cannot start yet - waiting for: %s." % ", ".join(waiting)
	else:
		_start_reason.text = "%s starts the mission when everyone is ready." % (owner_name if owner_name != "" else "The lobby owner")
	if counting:
		_countdown = float(l.get("countdown", 0.0))
	else:
		_countdown = 0.0
		_last_tick = -1
	_count_big.visible = counting
	_count_caption.visible = counting
	if counting:
		_count_big.text = "%d" % maxi(ceili(_countdown), 0)


func _announce(now_known: Dictionary, me_owner: bool) -> void:
	if not _first:
		for s: int in now_known:
			if not _known.has(s) and s != Net.my_slot:
				_say("%s joined the team." % now_known[s])
		for s: int in _known:
			if not now_known.has(s) and s != Net.my_slot:
				_say("%s left the lobby." % _known[s])
		if me_owner and not _was_owner:
			_say("You are now the lobby owner.")
	_first = false
	_known = now_known
	_was_owner = me_owner


func _player_row(p: Dictionary, mine: bool) -> Control:
	var role := clampi(int(p.role), 0, 3)
	var rc: Color = Config.ROLE_COLORS[role]
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override(&"panel", UI.box(UI.PANEL_HI if mine else UI.PANEL, UI.LINE, 1, 14.0, 9.0))
	panel.custom_minimum_size = Vector2(LEFT_W, 78)
	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 16)
	panel.add_child(row)
	# Avatar chip: role colour + initial.
	var chip := PanelContainer.new()
	chip.add_theme_stylebox_override(&"panel", UI.box(Color(rc.r, rc.g, rc.b, 0.9), Color(0, 0, 0, 0), 0, 0.0, 0.0))
	chip.custom_minimum_size = Vector2(52, 52)
	chip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var initial := UI.label(String(p.name).strip_edges().left(1).to_upper(), 28, Color(0.03, 0.05, 0.05))
	initial.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	initial.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	chip.add_child(initial)
	row.add_child(chip)
	var who := VBoxContainer.new()
	who.add_theme_constant_override(&"separation", 0)
	who.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	who.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var top := HBoxContainer.new()
	top.add_theme_constant_override(&"separation", 12)
	var name_l := UI.label(String(p.name), 22, UI.TEXT)
	name_l.clip_text = true
	name_l.custom_minimum_size = Vector2(minf(300.0, 14.0 * String(p.name).length() + 20.0), 0)
	top.add_child(name_l)
	if mine:
		top.add_child(_tag("YOU", UI.DIM))
	if bool(p.owner):
		top.add_child(_tag("LOBBY OWNER", UI.ACCENT))
	who.add_child(top)
	var sub := UI.label("%s   -   %s" % [Config.role_name(role), equipment(role)], 15, UI.DIM)
	sub.clip_text = true
	sub.custom_minimum_size = Vector2(560, 0)
	who.add_child(sub)
	row.add_child(who)
	var state := VBoxContainer.new()
	state.add_theme_constant_override(&"separation", 0)
	state.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	state.custom_minimum_size = Vector2(130, 0)
	var ready_l := UI.label("READY" if bool(p.ready) else "NOT READY", 17, UI.GOOD if bool(p.ready) else UI.DIM, 2)
	ready_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	state.add_child(ready_l)
	var conn := UI.label("CONNECTED" if bool(p.connected) else "NO SIGNAL", 12, UI.FAINT if bool(p.connected) else UI.ACCENT, 2)
	conn.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	state.add_child(conn)
	row.add_child(state)
	return panel


func _tag(text: String, color: Color) -> Control:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override(&"panel", UI.box(Color(0, 0, 0, 0), Color(color.r, color.g, color.b, 0.7), 1, 7.0, 1.0))
	p.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	p.add_child(UI.label(text, 11, color, 2))
	return p


func _open_row() -> Control:
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override(&"panel", UI.box(Color(0, 0, 0, 0), Color(UI.LINE.r, UI.LINE.g, UI.LINE.b, 0.07), 1, 14.0, 9.0))
	panel.custom_minimum_size = Vector2(LEFT_W, 78)
	var l := UI.label("OPEN SLOT", 15, Color(1, 1, 1, 0.2), 4)
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	panel.add_child(l)
	return panel


func _process(delta: float) -> void:
	if _info_left > 0.0:
		_info_left -= delta
		if _info_left <= 0.0 and not _leaving:
			_info.text = ""
	if _countdown > 0.0:
		_countdown -= delta
		var tick := maxi(ceili(_countdown), 0)
		_count_big.text = "%d" % tick
		if tick != _last_tick:
			_last_tick = tick
			AudioManager.play_ui(&"countdown_tick" if tick > 0 else &"countdown_go")
			_count_big.modulate = Color(1.5, 1.2, 1.2)
			create_tween().tween_property(_count_big, "modulate", Color.WHITE, 0.5)


func _input(event: InputEvent) -> void:
	if event.is_action_pressed(&"ui_cancel") and not _leaving:
		get_viewport().set_input_as_handled()
		_leave_btn.grab_focus()
