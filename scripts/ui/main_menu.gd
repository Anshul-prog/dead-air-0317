extends Control
## Main menu: Play Online, Solo Practice, (Continue Solo), Join With Code,
## (Rejoin Last Session), Settings, Credits, Quit. Content stays in the left
## ~40% of the screen so the optional 3D backdrop (menu_backdrop.gd) shows.
## Sub-screens (online_menu.gd, settings_menu.gd, credits.gd) are added as
## children; when they free themselves the list comes back.
##
## Developer aid: `-- --open=online|join|settings|credits` opens a sub-screen at
## start (used for layout screenshots).

const UI := preload("res://scripts/ui/ui_kit.gd")
const SCREENS := {
	"online": "res://scripts/ui/online_menu.gd",
	"join": "res://scripts/ui/online_menu.gd",
	"settings": "res://scripts/ui/settings_menu.gd",
	"credits": "res://scripts/ui/credits.gd",
}

var app: Node
var backend: BackendClient
var _col: VBoxContainer
var _menu: VBoxContainer
var _items: Array[Button] = []
var _cancel: Button
var _status: Label
var _hint: Label
var _sub: Control = null
var _clock: Label
var _scan: ColorRect
var _busy := false
var _busy_text := ""
var _last_focus: Control = null
var _t := 0.0
var _glitch_at := 5.0
var _glitch_left := 0.0


func _ready() -> void:
	app = get_tree().get_first_node_in_group(&"app")
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	backend = BackendClient.new()
	add_child(backend)
	var bg := ColorRect.new()
	bg.color = UI.BG
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var scene_path := "res://scripts/ui/menu_backdrop.gd"
	if ResourceLoader.exists(scene_path):
		add_child((load(scene_path) as Script).new())
	add_child(UI.scrim(0.88, 0.5))
	# A thin scanning line drifting down the screen, like a failing monitor.
	_scan = ColorRect.new()
	_scan.color = Color(0.82, 0.88, 0.87, 0.045)
	_scan.anchor_right = 1.0
	_scan.offset_bottom = 2.0
	_scan.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_scan)

	_col = VBoxContainer.new()
	_col.position = Vector2(UI.MARGIN_X, 120)
	_col.add_theme_constant_override(&"separation", 0)
	add_child(_col)
	_col.add_child(UI.caption("Northline-9 relay station"))
	_col.add_child(UI.label("DEAD AIR", 100, UI.TEXT, 12))
	_clock = UI.label("03:17", 56, UI.ACCENT, 8)
	_col.add_child(_clock)
	_col.add_child(UI.spacer(6))
	_col.add_child(UI.label("Some things don't see you. They hear you.", 18, UI.DIM, 1))
	_col.add_child(UI.spacer(44))
	_menu = VBoxContainer.new()
	_menu.add_theme_constant_override(&"separation", 2)
	_col.add_child(_menu)
	_item("Play Online", func() -> void: _open(SCREENS.online))
	_item("Solo Practice", func() -> void:
		_begin_busy("Starting local server")
		app.call(&"start_solo", false))
	if app.call(&"has_solo_save"):
		_item("Continue Solo", func() -> void:
			_begin_busy("Starting local server")
			app.call(&"start_solo", true))
	_item("Join With Code", func() -> void: _open(SCREENS.join, true))
	if not (app.get(&"last_join") as Dictionary).is_empty():
		_item("Rejoin Last Session", _rejoin)
	_item("Settings", func() -> void: _open(SCREENS.settings))
	_item("Credits", func() -> void: _open(SCREENS.credits))
	_item("Quit", func() -> void: get_tree().quit())
	_cancel = UI.menu_button("Cancel", _cancel_connect, 22, true)
	_cancel.visible = false
	_menu.add_child(_cancel)
	_col.add_child(UI.spacer(14))
	_status = UI.wrapped("", 17, UI.ACCENT, 640.0)
	_col.add_child(_status)

	_hint = UI.label("UP / DOWN  select     ENTER  confirm     ESC  back", 13, UI.FAINT, 2)
	_hint.anchor_top = 1.0
	_hint.anchor_bottom = 1.0
	_hint.offset_top = -62
	_hint.offset_bottom = -40
	_hint.offset_left = UI.MARGIN_X
	add_child(_hint)
	var ver := UI.label("v%s" % ProjectSettings.get_setting("application/config/version", "0"), 14, Color(1, 1, 1, 0.25), 2)
	ver.anchor_left = 1.0
	ver.anchor_right = 1.0
	ver.anchor_top = 1.0
	ver.anchor_bottom = 1.0
	ver.offset_left = -200
	ver.offset_right = -60
	ver.offset_top = -62
	ver.offset_bottom = -40
	ver.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	add_child(ver)

	# Fade in from black.
	var fade := ColorRect.new()
	fade.color = Color(0, 0, 0, 1)
	fade.set_anchors_preset(Control.PRESET_FULL_RECT)
	fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(fade)
	var tw := create_tween()
	tw.tween_property(fade, "color:a", 0.0, 1.2).set_trans(Tween.TRANS_SINE)
	tw.tween_callback(fade.queue_free)

	app.connect(&"status", _on_status)
	app.connect(&"failed", _on_failed)
	AudioManager.set_ambience(&"menu")
	AudioManager.play_music(&"music_menu_loop")
	_items[0].grab_focus.call_deferred()
	var want := String(Config.cmd_args().get("open", ""))
	if SCREENS.has(want):
		_open.call_deferred(SCREENS[want], true if want == "join" else null)


func _exit_tree() -> void:
	AudioManager.stop_music(1.0)


func _item(text: String, cb: Callable) -> void:
	var b := UI.menu_button(text, Callable(), 28)
	b.custom_minimum_size = Vector2(420, 0)
	b.pressed.connect(func() -> void:
		if _busy or _sub != null:
			return
		_last_focus = b
		cb.call())
	_menu.add_child(b)
	_items.append(b)


# --- status / busy ---------------------------------------------------------------------
func _set_status(text: String, error: bool = true) -> void:
	if is_instance_valid(_status):
		_status.add_theme_color_override(&"font_color", UI.ACCENT if error else UI.TEXT)
		_status.text = text


## Blocks the list while the app connects (solo server start, rejoin).
func _begin_busy(text: String) -> void:
	_busy = true
	_busy_text = text
	_t = 0.0
	for b in _items:
		b.disabled = true
	_cancel.visible = true
	_cancel.grab_focus()
	_set_status(text, false)


func _end_busy() -> void:
	_busy = false
	for b in _items:
		b.disabled = false
	_cancel.visible = false
	if _sub == null:
		(_last_focus if is_instance_valid(_last_focus) else _items[0]).grab_focus()


func _cancel_connect() -> void:
	app.call(&"_hard_close")
	_end_busy()
	_set_status("")


func _on_status(text: String) -> void:
	if _sub != null:
		return   # the open sub-screen shows connection progress itself
	if _busy:
		_busy_text = text.trim_suffix("...")
	else:
		_set_status(text, false)


func _on_failed(reason: String) -> void:
	if _busy:
		_end_busy()
	_set_status(reason)


# --- sub-screens -------------------------------------------------------------------------
func _open(path: String, arg: Variant = null) -> void:
	if _sub != null:
		_sub.queue_free()
		_sub = null
	if not ResourceLoader.exists(path):
		_set_status("This screen is not available in this build.")
		return
	_set_status("")
	_sub = (load(path) as Script).new()
	if arg != null:
		_sub.set(&"join_mode", arg)
	_sub.set(&"menu", self)
	add_child(_sub)
	_col.visible = false
	_hint.visible = false
	_sub.tree_exited.connect(func() -> void:
		_sub = null
		if is_instance_valid(_col) and is_inside_tree():
			_col.visible = true
			_hint.visible = true
			(_last_focus if is_instance_valid(_last_focus) else _items[0]).grab_focus.call_deferred())


func _rejoin() -> void:
	var lj: Dictionary = app.get(&"last_join")
	var code := String(lj.get("code", ""))
	if code == "":
		_begin_busy("Reconnecting")
		app.call(&"join", String(lj.host), int(lj.port), "", "")
		return
	_begin_busy("Requesting a new session ticket")
	var res: Dictionary = await backend.join_lobby(code)
	if not _busy:
		return   # cancelled while waiting
	if not res.ok:
		_end_busy()
		_set_status(String(res.error))
		return
	app.call(&"join", String(res.data.host), int(res.data.port), String(res.data.ticket), String(res.data.code))


# --- motion --------------------------------------------------------------------------------
func _process(delta: float) -> void:
	_t += delta
	if _busy:
		_status.text = _busy_text + ".".repeat(1 + int(_t * 2.5) % 3)
	# The clock twitches: it is always 03:17.
	var a := 0.8 + 0.2 * sin(_t * 1.7)
	_glitch_at -= delta
	if _glitch_at <= 0.0:
		_glitch_at = randf_range(4.0, 9.0)
		_glitch_left = randf_range(0.08, 0.22)
	if _glitch_left > 0.0:
		_glitch_left -= delta
		a = 0.15 if int(_glitch_left * 40.0) % 2 == 0 else 0.6
		_clock.position.x = 3.0
	else:
		_clock.position.x = 0.0
	_clock.modulate.a = a
	var h := size.y + 40.0
	_scan.position.y = fposmod(_t * 55.0, h) - 20.0
