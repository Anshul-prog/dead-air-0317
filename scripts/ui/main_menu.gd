extends Control
## Main menu (functional first version): Play Online, Solo Practice, Join With
## Code, Settings, Credits, Quit. Online entries talk to the lobby backend
## through BackendClient; solo launches a private local dedicated server.

const C_TEXT := Color(0.82, 0.88, 0.87)
const C_DIM := Color(0.5, 0.58, 0.58)
const C_ACCENT := Color(0.86, 0.24, 0.18)

var app: Node
var backend: BackendClient
var _menu: VBoxContainer
var _status: Label
var _sub: Control = null
var _clock: Label
var _t := 0.0


func _ready() -> void:
	app = get_tree().get_first_node_in_group(&"app")
	set_anchors_preset(Control.PRESET_FULL_RECT)
	backend = BackendClient.new()
	add_child(backend)
	var bg := ColorRect.new()
	bg.color = Color(0.012, 0.018, 0.022)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var scene_path := "res://scripts/ui/menu_backdrop.gd"
	if ResourceLoader.exists(scene_path):
		add_child((load(scene_path) as Script).new())
	var col := VBoxContainer.new()
	col.position = Vector2(120, 150)
	col.add_theme_constant_override(&"separation", 6)
	add_child(col)
	var title := Label.new()
	title.text = "DEAD AIR"
	title.add_theme_font_size_override(&"font_size", 96)
	title.add_theme_color_override(&"font_color", C_TEXT)
	col.add_child(title)
	_clock = Label.new()
	_clock.text = "03:17"
	_clock.add_theme_font_size_override(&"font_size", 54)
	_clock.add_theme_color_override(&"font_color", C_ACCENT)
	col.add_child(_clock)
	var tag := Label.new()
	tag.text = "Some things don't see you. They hear you."
	tag.add_theme_font_size_override(&"font_size", 18)
	tag.add_theme_color_override(&"font_color", C_DIM)
	col.add_child(tag)
	var gap := Control.new()
	gap.custom_minimum_size = Vector2(0, 50)
	col.add_child(gap)
	_menu = VBoxContainer.new()
	_menu.add_theme_constant_override(&"separation", 4)
	col.add_child(_menu)
	_item("Play Online", func() -> void: _open("res://scripts/ui/online_menu.gd"))
	_item("Solo Practice", func() -> void:
		_set_status("")
		app.call(&"start_solo", false))
	if app.call(&"has_solo_save"):
		_item("Continue Solo", func() -> void: app.call(&"start_solo", true))
	_item("Join With Code", func() -> void: _open("res://scripts/ui/online_menu.gd", true))
	if not (app.get(&"last_join") as Dictionary).is_empty():
		_item("Rejoin Last Session", _rejoin)
	_item("Settings", func() -> void: _open("res://scripts/ui/settings_menu.gd"))
	_item("Credits", func() -> void: _open("res://scripts/ui/credits.gd"))
	_item("Quit", func() -> void: get_tree().quit())
	_status = Label.new()
	_status.add_theme_font_size_override(&"font_size", 17)
	_status.add_theme_color_override(&"font_color", C_ACCENT)
	_status.custom_minimum_size = Vector2(700, 0)
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(_status)
	var ver := Label.new()
	ver.text = "v%s" % ProjectSettings.get_setting("application/config/version", "0")
	ver.add_theme_color_override(&"font_color", Color(1, 1, 1, 0.25))
	ver.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	ver.position += Vector2(-90, -40)
	add_child(ver)
	app.connect(&"status", _set_status)
	app.connect(&"failed", _set_status)
	AudioManager.set_ambience(&"menu")
	AudioManager.play_music(&"music_menu_loop")


func _exit_tree() -> void:
	AudioManager.stop_music(1.0)


func _item(text: String, cb: Callable) -> void:
	var b := Button.new()
	b.text = text
	b.flat = true
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.add_theme_font_size_override(&"font_size", 28)
	b.add_theme_color_override(&"font_color", C_DIM)
	b.add_theme_color_override(&"font_hover_color", Color.WHITE)
	b.add_theme_color_override(&"font_focus_color", Color.WHITE)
	b.pressed.connect(func() -> void:
		AudioManager.play_ui(&"ui_click")
		cb.call())
	b.mouse_entered.connect(func() -> void: AudioManager.play_ui(&"ui_hover", -12.0))
	_menu.add_child(b)


func _set_status(text: String) -> void:
	if is_instance_valid(_status):
		_status.text = text


func _open(path: String, arg: Variant = null) -> void:
	if _sub != null:
		_sub.queue_free()
		_sub = null
	if not ResourceLoader.exists(path):
		_set_status("This screen is not available in this build.")
		return
	_sub = (load(path) as Script).new()
	if arg != null:
		_sub.set(&"join_mode", arg)
	_sub.set(&"menu", self)
	add_child(_sub)
	_menu.visible = false
	_sub.tree_exited.connect(func() -> void:
		_sub = null
		if is_instance_valid(_menu):
			_menu.visible = true)


func _rejoin() -> void:
	var lj: Dictionary = app.get(&"last_join")
	var code := String(lj.get("code", ""))
	if code == "":
		app.call(&"join", String(lj.host), int(lj.port), "", "")
		return
	_set_status("Requesting a new session ticket...")
	var res: Dictionary = await backend.join_lobby(code)
	if not res.ok:
		_set_status(String(res.error))
		return
	app.call(&"join", String(res.data.host), int(res.data.port), String(res.data.ticket), String(res.data.code))


func _process(delta: float) -> void:
	_t += delta
	# The clock twitches: it is always 03:17.
	_clock.modulate.a = 0.75 + 0.25 * sin(_t * 1.7) * (0.3 if fmod(_t, 7.0) > 6.8 else 1.0)
