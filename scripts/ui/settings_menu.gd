extends Control
## Settings: audio, video, game and a read-only controls list. Every change is
## applied live and saved through Settings.set_value. Used from the main menu
## (child of the menu Control) and from the in-game pause menu (child of the HUD
## CanvasLayer; the match keeps running). "Back" frees the screen - both callers
## wait for that.

const UI := preload("res://scripts/ui/ui_kit.gd")
const WIDTH := 720.0
const TABS: Array[String] = ["Audio", "Video", "Game", "Controls"]
const DISPLAY_MODES: Array[String] = ["Windowed", "Borderless", "Exclusive fullscreen"]
const CONTROLS: Array = [
	["Move", "W A S D"], ["Look", "Mouse"], ["Sprint (loud)", "Shift"], ["Crouch (quiet)", "Ctrl"],
	["Interact / hold to use, revive", "E"], ["Flashlight", "F"], ["Throw distraction", "G"],
	["Deploy noise decoy", "H"], ["Ping location", "Q"], ["Quick messages (hold, then 1-8)", "C"],
	["Text chat", "T"], ["Journal (hold)", "Tab"], ["Call for help when downed", "V"],
	["Pause / menu", "Esc"],
]

var menu: Node = null
var _tab_buttons: Array[Button] = []
var _pages: Array[Control] = []
var _tab := 0
var _back: Button


func _ready() -> void:
	var in_game := get_parent() is CanvasLayer
	process_mode = Node.PROCESS_MODE_ALWAYS
	var col := UI.screen_column(self, "Settings", WIDTH, in_game)
	if in_game:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override(&"separation", 8)
	col.add_child(bar)
	for i in TABS.size():
		var idx := i
		var b := UI.button(TABS[i].to_upper(), func() -> void: _show_tab(idx), false, 17)
		b.custom_minimum_size = Vector2(150, 0)
		b.add_theme_font_override(&"font", UI.spaced_font(2))
		bar.add_child(b)
		_tab_buttons.append(b)
	col.add_child(UI.spacer(6))
	var holder := Control.new()
	holder.custom_minimum_size = Vector2(WIDTH, 560)
	col.add_child(holder)
	for build: Callable in [_build_audio, _build_video, _build_game, _build_controls]:
		var page := VBoxContainer.new()
		page.add_theme_constant_override(&"separation", 12)
		page.custom_minimum_size = Vector2(WIDTH, 0)
		holder.add_child(page)
		_pages.append(page)
		build.call(page)
	col.add_child(UI.rule(WIDTH))
	var foot := HBoxContainer.new()
	foot.add_theme_constant_override(&"separation", 30)
	col.add_child(foot)
	_back = UI.menu_button("Back", _close, 26, true)
	foot.add_child(_back)
	var hint := UI.label("Changes are saved automatically.", 15, UI.FAINT)
	hint.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	foot.add_child(hint)
	# Developer aid for layout screenshots: --settings-tab=0..3
	_show_tab(clampi(int(Config.cmd_args().get("settings-tab", 0)), 0, TABS.size() - 1))
	_tab_buttons[_tab].grab_focus.call_deferred()


# --- pages -----------------------------------------------------------------------------
func _build_audio(page: VBoxContainer) -> void:
	_slider_row(page, "Master volume", "master_volume", 0.0, 1.0, 0.01, _pct)
	_slider_row(page, "Music", "music_volume", 0.0, 1.0, 0.01, _pct)
	_slider_row(page, "Sound effects", "sfx_volume", 0.0, 1.0, 0.01, _pct, true)
	_slider_row(page, "Dialogue", "dialogue_volume", 0.0, 1.0, 0.01, _pct)
	_slider_row(page, "Ambience", "ambience_volume", 0.0, 1.0, 0.01, _pct)
	page.add_child(UI.spacer(4))
	page.add_child(UI.wrapped("Sound is how you survive - and how it finds you. Headphones recommended.", 15, UI.FAINT, WIDTH))


func _build_video(page: VBoxContainer) -> void:
	var res_names: Array = []
	for r: Vector2i in Settings.RESOLUTIONS:
		res_names.append("%d x %d" % [r.x, r.y])
	_cycle_row(page, "Resolution", "resolution", res_names)
	_cycle_row(page, "Display mode", "display_mode", DISPLAY_MODES)
	_toggle_row(page, "VSync", "vsync")
	_cycle_row(page, "Graphics quality", "quality", Settings.QUALITY_NAMES)
	_slider_row(page, "Field of view", "fov", 60.0, 110.0, 1.0, func(v: float) -> String: return "%d" % int(v))
	page.add_child(UI.spacer(4))
	page.add_child(UI.wrapped("In fullscreen modes the resolution sets the 3D render scale; the window always fills the display.", 15, UI.FAINT, WIDTH))


func _build_game(page: VBoxContainer) -> void:
	_slider_row(page, "Mouse sensitivity", "mouse_sensitivity", 0.05, 1.0, 0.01, func(v: float) -> String: return "%.2f" % v)
	_toggle_row(page, "Subtitles", "subtitles")
	_slider_row(page, "HUD scale", "hud_scale", 0.8, 1.3, 0.05, func(v: float) -> String: return "%d%%" % roundi(v * 100.0))
	_slider_row(page, "HUD opacity", "hud_opacity", 0.4, 1.0, 0.05, func(v: float) -> String: return "%d%%" % roundi(v * 100.0))
	_toggle_row(page, "Camera shake", "camera_shake")
	_toggle_row(page, "Reduce intense effects", "reduce_intense_effects")


func _build_controls(page: VBoxContainer) -> void:
	page.add_theme_constant_override(&"separation", 5)
	for c: Array in CONTROLS:
		var row := HBoxContainer.new()
		var name_l := UI.label(String(c[0]), 18, UI.DIM)
		name_l.custom_minimum_size = Vector2(420, 0)
		row.add_child(name_l)
		row.add_child(UI.label(String(c[1]), 18, UI.TEXT, 1))
		page.add_child(row)
	page.add_child(UI.spacer(6))
	page.add_child(UI.wrapped("Walking, sprinting, doors and thrown objects all make noise. Crouch and rubber flooring are quiet; metal grating is not.", 15, UI.FAINT, WIDTH))


# --- rows --------------------------------------------------------------------------------
func _pct(v: float) -> String:
	return "%d%%" % roundi(v * 100.0)


func _row(page: VBoxContainer, text: String) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 16)
	var l := UI.label(text, 20, UI.TEXT)
	l.custom_minimum_size = Vector2(270, 44)
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(l)
	page.add_child(row)
	return row


func _slider_row(page: VBoxContainer, text: String, key: String, lo: float, hi: float, step: float, fmt: Callable, preview: bool = false) -> void:
	var row := _row(page, text)
	var s := UI.slider(lo, hi, step, clampf(float(Settings.get_value(key)), lo, hi), 340.0)
	row.add_child(s)
	var v := UI.label(fmt.call(s.value), 18, UI.DIM)
	v.custom_minimum_size = Vector2(70, 0)
	v.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(v)
	s.value_changed.connect(func(val: float) -> void:
		v.text = fmt.call(val)
		# Apply while dragging, write the file once when the drag ends.
		Settings.set_value(key, val, false))
	s.drag_ended.connect(func(_changed: bool) -> void:
		Settings.save_settings()
		if preview:
			UI.sfx_click())
	s.focus_exited.connect(Settings.save_settings)


func _cycle_row(page: VBoxContainer, text: String, key: String, options: Array) -> void:
	var row := _row(page, text)
	var c := UI.cycler(options, int(Settings.get_value(key)), func(i: int) -> void: Settings.set_value(key, i))
	c.custom_minimum_size = Vector2(340, 0)
	row.add_child(c)


func _toggle_row(page: VBoxContainer, text: String, key: String) -> void:
	var row := _row(page, text)
	var c := UI.cycler(["Off", "On"], 1 if bool(Settings.get_value(key)) else 0, func(i: int) -> void: Settings.set_value(key, i == 1))
	c.custom_minimum_size = Vector2(340, 0)
	row.add_child(c)


# --- tabs / closing ----------------------------------------------------------------------
func _show_tab(idx: int) -> void:
	_tab = idx
	for i in _pages.size():
		_pages[i].visible = i == idx
		var b := _tab_buttons[i]
		b.add_theme_color_override(&"font_color", UI.TEXT if i == idx else UI.DIM)
		b.add_theme_stylebox_override(&"normal", UI.box(UI.PANEL_HI if i == idx else UI.PANEL, UI.ACCENT if i == idx else UI.LINE, 1))


func _input(event: InputEvent) -> void:
	if event.is_action_pressed(&"ui_cancel") or event.is_action_pressed(&"pause"):
		get_viewport().set_input_as_handled()
		UI.sfx_back()
		_close()
	elif event is InputEventKey and event.pressed and not event.echo and event.ctrl_pressed and event.keycode == KEY_TAB:
		get_viewport().set_input_as_handled()
		_show_tab(posmod(_tab + (-1 if event.shift_pressed else 1), TABS.size()))
		_tab_buttons[_tab].grab_focus()


func _close() -> void:
	Settings.save_settings()
	queue_free()
