extends CanvasLayer
## Minimal in-game HUD: interaction dot + prompt, objective, notifications,
## subtitles, team status, pings, hold/revive progress, document viewer, journal
## and the pause menu. Deliberately quiet: most elements fade out when idle, except
## the objective panel (top-left), which is always visible during normal play.

const UI := preload("res://scripts/ui/ui_kit.gd")
const C_TEXT := Color(0.82, 0.88, 0.87)
const C_DIM := Color(0.55, 0.62, 0.62)
const C_ACCENT := Color(0.86, 0.24, 0.18)
const C_PANEL := Color(0.03, 0.045, 0.05, 0.88)

var game: ClientGame
var _root: Control
var _dot: ColorRect
var _prompt: Label
var _tl: VBoxContainer
var _obj_panel: PanelContainer
var _obj_content: VBoxContainer
var _obj_chapter: Label
var _obj_title: Label
var _obj_tasks: VBoxContainer
var _obj_opt: VBoxContainer
var _obj_trans: Label
var _obj_hold := 0.0
var _obj_primed := false
var _prev_title := ""
var _prev_idx := -1
var _prev_tasks: Array = []
var _prev_found: Array = []
var _hint: Label
var _guide: Label
var _hint_id := ""
var _hint_left := 0.0
var _hint_gap := 2.0
var _play_time := 0.0
var _prompt_raw := ""
var _looked := false
var _ending_open := false
var _area: Label
var _notes: VBoxContainer
var _subtitle: Label
var _team: VBoxContainer
var _status: Label
var _noise_bar: ColorRect
var _hold_bar: ProgressBar
var _hold_time := 0.0
var _hold_left := 0.0
var _fade: ColorRect
var _vignette: ColorRect
var _doc: PanelContainer
var _doc_title: Label
var _doc_body: Label
var _journal: PanelContainer
var _journal_body: Label
var _pause: PanelContainer
var _center_msg: Label
var _chat: VBoxContainer
var _debug: Label
var _autosave: Label
var _pings: Array[Dictionary] = []
var _ping_layer: Control
var _subtitle_queue: Array = []
var _subtitle_left := 0.0
var _objective_text := ""
var _quick: PanelContainer
var _settings_screen: Node = null

## Onboarding hints: shown once per application session; an action that was performed
## once is never hinted again.
static var _hints_done: Dictionary = {}
static var _actions_done: Dictionary = {}
const HINT_ORDER: Array[String] = ["interact", "throw", "move", "sprint", "crouch", "jump", "flashlight", "journal"]
const HINT_TEXT: Dictionary = {
	"move": "W A S D  -  move",
	"sprint": "Shift  -  sprint   (LOUD: The Listener hears it from far away)",
	"crouch": "Ctrl  -  crouch   (quiet)",
	"jump": "Space  -  jump   (the landing is loud)",
	"interact": "E  -  interact",
	"flashlight": "F  -  flashlight",
	"throw": "G  -  throw a distraction to pull The Listener away from you",
	"journal": "Hold Tab  -  journal: objective, equipment, records",
}
const HINT_ACTION: Dictionary = {
	"move": "move_forward", "sprint": "sprint", "crouch": "crouch", "jump": "jump",
	"interact": "interact", "flashlight": "flashlight", "throw": "throw", "journal": "journal",
}
const HINT_AFTER: Dictionary = {"move": 3.0, "sprint": 11.0, "crouch": 19.0, "jump": 27.0, "flashlight": 36.0, "journal": 50.0}


func setup(p_game: ClientGame) -> void:
	game = p_game
	layer = 5
	process_mode = Node.PROCESS_MODE_ALWAYS
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)

	_vignette = ColorRect.new()
	_vignette.set_anchors_preset(Control.PRESET_FULL_RECT)
	_vignette.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_vignette.color = Color(0.5, 0.0, 0.0, 0.0)
	_root.add_child(_vignette)

	_ping_layer = Control.new()
	_ping_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	_ping_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_ping_layer)

	_dot = ColorRect.new()
	_dot.color = Color(1, 1, 1, 0.45)
	_dot.size = Vector2(4, 4)
	_dot.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_dot)

	_prompt = _label(20, C_TEXT)
	_prompt.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_prompt.position += Vector2(-300, 34)
	_prompt.custom_minimum_size = Vector2(600, 0)
	_prompt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_root.add_child(_prompt)

	_guide = _label(15, C_DIM)
	_guide.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_guide.position += Vector2(-300, 84)
	_guide.custom_minimum_size = Vector2(600, 0)
	_guide.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_guide.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_root.add_child(_guide)

	_hold_bar = ProgressBar.new()
	_hold_bar.show_percentage = false
	_hold_bar.custom_minimum_size = Vector2(220, 6)
	_hold_bar.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_hold_bar.position += Vector2(-110, 70)
	_hold_bar.max_value = 1.0
	_hold_bar.visible = false
	_root.add_child(_hold_bar)

	_tl = VBoxContainer.new()
	_tl.position = Vector2(36, 30)
	_tl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_tl)
	_area = _label(15, C_DIM)
	_tl.add_child(_area)
	_build_objective_panel()
	_notes = VBoxContainer.new()
	_notes.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tl.add_child(_notes)

	_team = VBoxContainer.new()
	_team.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	_team.position += Vector2(-300, 30)
	_team.custom_minimum_size = Vector2(264, 0)
	_team.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_team)

	_status = _label(17, C_DIM)
	_status.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	_status.position += Vector2(-320, -64)
	_status.custom_minimum_size = Vector2(284, 0)
	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_root.add_child(_status)

	# Noise indicator: a thin bar that grows with how far your movement carries.
	var nb_back := ColorRect.new()
	nb_back.color = Color(1, 1, 1, 0.08)
	nb_back.size = Vector2(160, 3)
	nb_back.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	nb_back.position += Vector2(-80, -40)
	nb_back.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(nb_back)
	_noise_bar = ColorRect.new()
	_noise_bar.color = C_TEXT
	_noise_bar.size = Vector2(0, 3)
	_noise_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	nb_back.add_child(_noise_bar)

	_hint = _label(16, Color(0.86, 0.9, 0.88))
	_hint.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	_hint.position += Vector2(-450, -84)
	_hint.custom_minimum_size = Vector2(900, 0)
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hint.modulate.a = 0.0
	_root.add_child(_hint)

	_subtitle = _label(22, Color(0.95, 0.95, 0.9))
	_subtitle.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	_subtitle.position += Vector2(-500, -150)
	_subtitle.custom_minimum_size = Vector2(1000, 0)
	_subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_subtitle.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_root.add_child(_subtitle)

	_chat = VBoxContainer.new()
	_chat.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	_chat.position += Vector2(36, -220)
	_chat.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_chat)

	_autosave = _label(14, C_DIM)
	_autosave.text = "o  PROGRESS SAVED"
	_autosave.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	_autosave.position += Vector2(36, -50)
	_autosave.modulate.a = 0.0
	_root.add_child(_autosave)

	_center_msg = _label(40, C_ACCENT)
	_center_msg.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_center_msg.position += Vector2(-500, -140)
	_center_msg.custom_minimum_size = Vector2(1000, 0)
	_center_msg.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_center_msg.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART

	_debug = _label(14, Color(0.4, 1.0, 0.6))
	_debug.position = Vector2(36, 300)
	_debug.visible = false
	_root.add_child(_debug)

	_doc = _panel(Vector2(760, 620))
	var dv := _panel_box(_doc)
	_doc_title = _label(22, C_TEXT)
	dv.add_child(_doc_title)
	_doc_body = _label(18, Color(0.78, 0.8, 0.76))
	_doc_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_doc_body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	dv.add_child(_doc_body)
	var hint := _label(14, C_DIM)
	hint.text = "[ E ] / [ Esc ]  Close"
	dv.add_child(hint)

	_journal = _panel(Vector2(760, 620))
	var jv := _panel_box(_journal)
	var jt := _label(22, C_TEXT)
	jt.text = "FIELD JOURNAL"
	jv.add_child(jt)
	_journal_body = _label(17, Color(0.78, 0.8, 0.76))
	_journal_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_journal_body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	jv.add_child(_journal_body)

	_quick = _panel(Vector2(320, 300))
	var qv := _panel_box(_quick)
	for i in Lore.QUICK_MESSAGES.size():
		var ql := _label(17, C_TEXT)
		ql.text = "[%d]  %s" % [i + 1, Lore.QUICK_MESSAGES[i]]
		qv.add_child(ql)

	_pause = _panel(Vector2(420, 430))
	var pv := _panel_box(_pause)
	var pt := _label(26, C_TEXT)
	pt.text = "PAUSED" if game.solo else "MENU"
	pv.add_child(pt)
	if not game.solo:
		var warn := _label(14, C_DIM)
		warn.text = "The match keeps running while this is open."
		pv.add_child(warn)
	_button(pv, "Resume", _toggle_pause)
	_button(pv, "Settings", _open_settings)
	_button(pv, "Restart from checkpoint", func() -> void:
		Net.c_request_restart.rpc_id(1)
		_toggle_pause())
	_button(pv, "Main menu", func() -> void:
		get_tree().paused = false
		game.app.call(&"leave"))
	_button(pv, "Quit to desktop", func() -> void:
		game.app.call(&"_hard_close")
		get_tree().quit())

	_root.add_child(_center_msg)
	GameState.changed.connect(_refresh_objective)
	Settings.changed.connect(func(key: String) -> void:
		if key == "hud_scale" or key == "hud_opacity":
			_apply_hud_settings())
	_apply_hud_settings()
	_refresh_objective()
	_fade = ColorRect.new()
	_fade.set_anchors_preset(Control.PRESET_FULL_RECT)
	_fade.color = Color(0, 0, 0, 1)
	_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_fade)


# --- small builders -----------------------------------------------------------------------
func _label(size: int, color: Color) -> Label:
	var l := Label.new()
	l.add_theme_font_size_override(&"font_size", size)
	l.add_theme_color_override(&"font_color", color)
	l.add_theme_color_override(&"font_outline_color", Color(0, 0, 0, 0.8))
	l.add_theme_constant_override(&"outline_size", 4)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


func _panel(size: Vector2) -> PanelContainer:
	var p := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = C_PANEL
	sb.border_color = Color(0.3, 0.38, 0.38, 0.6)
	sb.set_border_width_all(1)
	sb.set_content_margin_all(28)
	p.add_theme_stylebox_override(&"panel", sb)
	p.custom_minimum_size = size
	p.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	p.position -= size * 0.5
	p.visible = false
	_root.add_child(p)
	return p


func _panel_box(p: PanelContainer) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.add_theme_constant_override(&"separation", 14)
	p.add_child(v)
	return v


func _button(parent: Control, text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.flat = true
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.add_theme_font_size_override(&"font_size", 20)
	b.add_theme_color_override(&"font_color", C_DIM)
	b.add_theme_color_override(&"font_hover_color", Color.WHITE)
	b.pressed.connect(func() -> void:
		AudioManager.play_ui(&"ui_click")
		cb.call())
	b.mouse_entered.connect(func() -> void: AudioManager.play_ui(&"ui_hover", -12.0))
	parent.add_child(b)
	return b


# --- API used by ClientGame -------------------------------------------------------------------
func set_prompt(text: String) -> void:
	_prompt_raw = text
	if text != "":
		_looked = true
	_prompt.text = ("[ E ]  " + text) if text != "" else ""
	_dot.color.a = 0.9 if text != "" else 0.45


func notify(text: String) -> void:
	var l := _label(16, C_DIM)
	l.text = text
	_notes.add_child(l)
	if _notes.get_child_count() > 5:
		_notes.get_child(0).queue_free()
	var tw := l.create_tween()
	tw.tween_interval(4.5)
	tw.tween_property(l, "modulate:a", 0.0, 1.0)
	tw.tween_callback(l.queue_free)


## The objective panel is driven by GameState.changed; kept for ClientGame.
func show_objective(text: String) -> void:
	_objective_text = text
	_refresh_objective()


func show_area(text: String) -> void:
	_area.text = text.to_upper()
	_area.modulate.a = 1.0
	var tw := _area.create_tween()
	tw.tween_interval(4.0)
	tw.tween_property(_area, "modulate:a", 0.0, 2.0)


func subtitle(speaker: String, text: String, seconds: float) -> void:
	_subtitle_queue.append([speaker, text, seconds])


func play_tape(title: String, lines: Array) -> void:
	notify("Playing: " + title)
	for l: Array in lines:
		_subtitle_queue.append(l)


func show_document(title: String, body: String) -> void:
	_doc_title.text = title
	_doc_body.text = body
	_doc.visible = true
	game.player.input_enabled = false


func set_hold(time: float) -> void:
	_hold_time = time
	_hold_left = time
	_hold_bar.visible = time > 0.0


func autosave() -> void:
	_autosave.modulate.a = 1.0
	var tw := _autosave.create_tween()
	tw.tween_interval(2.0)
	tw.tween_property(_autosave, "modulate:a", 0.0, 1.5)


func fade_from_black(seconds: float) -> void:
	_fade.color.a = 1.0
	_center_msg.text = ""
	var tw := _fade.create_tween()
	tw.tween_property(_fade, "color:a", 0.0, seconds)


func on_player_state_changed(_slot: int, _old: int, _new: int) -> void:
	pass


func on_self_downed() -> void:
	_center_msg.text = "YOU ARE DOWN"
	var tw := _center_msg.create_tween()
	tw.tween_interval(3.0)
	tw.tween_callback(func() -> void: _center_msg.text = "")


func on_attacked() -> void:
	_vignette.color.a = 0.75
	var tw := _vignette.create_tween()
	tw.tween_property(_vignette, "color:a", 0.0, 1.8)


func show_fail() -> void:
	_center_msg.text = "DEAD AIR"
	var tw := _fade.create_tween()
	tw.tween_property(_fade, "color:a", 1.0, 2.5)


func show_ending(ending: String) -> void:
	var path := "res://scripts/ui/ending_screen.gd"
	if ResourceLoader.exists(path):
		var scr: Node = (load(path) as Script).new()
		_ending_open = true
		add_child(scr)
		scr.call(&"setup", game, ending)
	else:
		_center_msg.text = "TRANSMISSION ENDS"


func add_ping(pos: Vector3, slot: int, kind: int) -> void:
	var l := _label(15, C_ACCENT if kind == 3 else Config.ROLE_COLORS[clampi(int(game.players.get(slot, {}).get("role", 0)), 0, 3)])
	_ping_layer.add_child(l)
	_pings.append({"pos": pos + Vector3.UP * 0.3, "label": l, "life": 12.0 if kind == 3 else 8.0,
		"name": String(game.players.get(slot, {}).get("name", "")), "kind": kind})


func chat(who: String, text: String) -> void:
	var l := _label(17, C_TEXT)
	l.text = "%s: %s" % [who, text]
	_chat.add_child(l)
	if _chat.get_child_count() > 6:
		_chat.get_child(0).queue_free()
	var tw := l.create_tween()
	tw.tween_interval(6.0)
	tw.tween_property(l, "modulate:a", 0.0, 1.0)
	tw.tween_callback(l.queue_free)


func set_debug(on: bool) -> void:
	_debug.visible = on



# --- objective panel -------------------------------------------------------------------------
func _build_objective_panel() -> void:
	_obj_panel = PanelContainer.new()
	var sb := UI.box(Color(UI.PANEL.r, UI.PANEL.g, UI.PANEL.b, 0.8), UI.ACCENT, 0, 16.0, 12.0)
	sb.border_width_left = 3
	_obj_panel.add_theme_stylebox_override(&"panel", sb)
	_obj_panel.custom_minimum_size = Vector2(490, 0)
	_obj_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tl.add_child(_obj_panel)
	_obj_content = VBoxContainer.new()
	_obj_content.add_theme_constant_override(&"separation", 3)
	_obj_content.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_obj_panel.add_child(_obj_content)
	_obj_chapter = UI.label("", 15, C_DIM, 2)
	_obj_content.add_child(_obj_chapter)
	_obj_content.add_child(UI.label("CURRENT OBJECTIVE", 14, UI.ACCENT, 2))
	_obj_title = UI.wrapped("", 25, C_TEXT, 458.0)
	_obj_content.add_child(_obj_title)
	_obj_content.add_child(UI.spacer(2))
	_obj_tasks = VBoxContainer.new()
	_obj_tasks.add_theme_constant_override(&"separation", 2)
	_obj_content.add_child(_obj_tasks)
	_obj_opt = VBoxContainer.new()
	_obj_opt.add_theme_constant_override(&"separation", 1)
	_obj_content.add_child(_obj_opt)
	_obj_trans = UI.wrapped("", 22, C_TEXT, 458.0)
	_obj_trans.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_obj_trans.visible = false
	_obj_panel.add_child(_obj_trans)


func _apply_hud_settings() -> void:
	var sc := clampf(float(Settings.get_value("hud_scale")), 0.8, 1.3)
	var op := clampf(float(Settings.get_value("hud_opacity")), 0.4, 1.0)
	_tl.scale = Vector2(sc, sc)
	_tl.modulate.a = op
	_hint.self_modulate.a = op
	_guide.self_modulate.a = op


func _task_row(text: String, done: bool, current: bool, optional: bool, flash: bool) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 6)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var bar := ColorRect.new()
	bar.custom_minimum_size = Vector2(2, 0)
	bar.color = UI.ACCENT if current else Color(0, 0, 0, 0)
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(bar)
	var col := Color(0.96, 0.98, 0.97)
	if done:
		col = Color(UI.GOOD.r, UI.GOOD.g, UI.GOOD.b, 0.45 if optional else 0.62)
	elif optional:
		col = Color(C_DIM.r, C_DIM.g, C_DIM.b, 0.8)
	elif not current:
		col = Color(C_DIM.r, C_DIM.g, C_DIM.b, 0.95)
	var l := _label(17 if optional else 20, col)
	l.text = "%s  %s" % ["[x]" if done else "[ ]", text]
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size = Vector2(440, 0)
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(l)
	if flash:
		l.modulate = Color(2.2, 2.2, 2.0)
		var tw := l.create_tween()
		tw.tween_property(l, "modulate", Color.WHITE, 1.4)
	return row


func _clear(box: Control) -> void:
	for c in box.get_children():
		box.remove_child(c)
		c.queue_free()


## Rebuilds the panel from the replicated team state (objective step, server-evaluated
## task booleans, found collectibles). Every player sees the same thing.
func _refresh_objective() -> void:
	if _obj_panel == null:
		return
	var id := String(GameState.data.get("objective", ""))
	var idx := StoryData.index_of(id)
	var title := StoryData.objective_for(id)
	var chapter := StoryData.chapter_for(id)
	var defs: Array = StoryData.tasks_for(id)
	var bools: Array = GameState.data.get("tasks", [])
	var found: Array = GameState.data.get("found", [])
	var opts: Array = StoryData.optional_for(chapter)
	var flash_tasks: Array[int] = []
	var flash_opts: Array[int] = []
	var tick := false
	if _obj_primed and title != "":
		if _prev_title != "" and title != _prev_title and idx > _prev_idx:
			_obj_hold = 2.6
			_obj_trans.text = "%s COMPLETE - NEXT OBJECTIVE" % _prev_title.to_upper()
			AudioManager.play_ui(&"ui_back", -8.0)
		elif title == _prev_title:
			for i in defs.size():
				if i < bools.size() and bool(bools[i]) and not (i < _prev_tasks.size() and bool(_prev_tasks[i])):
					flash_tasks.append(i)
					tick = true
		for i in opts.size():
			var fid := String(opts[i][1][1])
			if found.has(fid) and not _prev_found.has(fid):
				flash_opts.append(i)
				tick = true
	if tick:
		AudioManager.play_ui(&"ui_hover", -9.0)
	_prev_title = title
	_prev_idx = idx
	_prev_tasks = bools.duplicate()
	_prev_found = found.duplicate()
	_obj_primed = true
	_obj_chapter.text = chapter
	_obj_title.text = title
	_clear(_obj_tasks)
	var cur := -1
	for i in defs.size():
		if not (i < bools.size() and bool(bools[i])):
			cur = i
			break
	for i in defs.size():
		var done: bool = i < bools.size() and bool(bools[i])
		_obj_tasks.add_child(_task_row(String(defs[i][0]), done, i == cur, false, flash_tasks.has(i)))
	if defs.is_empty() and id != "":
		_obj_tasks.add_child(_task_row(StoryData.text_for(StringName(id)), false, true, false, false))
	_clear(_obj_opt)
	if not opts.is_empty():
		_obj_opt.add_child(UI.spacer(4))
		_obj_opt.add_child(UI.label("OPTIONAL", 14, C_DIM, 2))
		for i in opts.size():
			_obj_opt.add_child(_task_row(String(opts[i][0]), found.has(String(opts[i][1][1])), false, true, flash_opts.has(i)))


## Text version for the journal.
func _objective_block(indent: String) -> String:
	var id := String(GameState.data.get("objective", ""))
	var bools: Array = GameState.data.get("tasks", [])
	var found: Array = GameState.data.get("found", [])
	var chapter := StoryData.chapter_for(id)
	var t := "%s\n\nCURRENT OBJECTIVE\n%s%s\n" % [chapter, indent, StoryData.objective_for(id)]
	var defs: Array = StoryData.tasks_for(id)
	for i in defs.size():
		t += "%s%s  %s\n" % [indent, "[x]" if (i < bools.size() and bool(bools[i])) else "[ ]", String(defs[i][0])]
	var opts: Array = StoryData.optional_for(chapter)
	if not opts.is_empty():
		t += "\nOPTIONAL\n"
		for o: Array in opts:
			t += "%s%s  %s\n" % [indent, "[x]" if found.has(String(o[1][1])) else "[ ]", String(o[0])]
	return t


# --- onboarding hints and puzzle guidance ---------------------------------------------------------
func _guide_for(p: String) -> String:
	if p == "":
		return ""
	if p.begins_with("Transmitter (missing"):
		return "Arming needs the activation key and reel 0317, both carried by the team."
	if p.begins_with("Hold to arm the Transmitter"):
		return "Arming is a long hold and noisy. Make sure the way back is clear first."
	if p.contains("BROADCAST") or p.contains("SILENCE") or p.contains("CONFIRM") or p.contains("transmitter not armed") or p.contains("second team member"):
		return "A final choice that cannot be undone. A second player must confirm the same one - talk first."
	if p.begins_with("Hold to arm") or p.contains("ARMED"):
		return "Two panels, two people. Arm yours, then the partner must arm the other before the window closes."
	if p.begins_with("Turn "):
		return "E steps the dial. The right carrier is written down somewhere in this facility - find it first."
	if p.begins_with("Throw ") and p.contains("lock carrier"):
		return "Set the dials, then throw the lock lever to commit the carrier."
	if p.begins_with("Distribution Panel") or p.begins_with("Install Fuse"):
		return "Fuses are consumed on install. Bring them here and hold E to seat each one."
	if p.contains("Generator"):
		return "The generator needs a working circuit first. Starting it is very loud."
	return ""


func _hint_eligible(id: String) -> bool:
	if _hints_done.has(id) or _actions_done.has(HINT_ACTION[id]):
		return false
	if id == "jump" and not InputMap.has_action(&"jump"):
		return false
	match id:
		"interact":
			return _looked
		"throw":
			var my := game.my_data()
			return int(my.get("distractions", 0)) > 0 \
				and StoryData.index_of(GameState.data.get("objective", "")) >= StoryData.index_of("fuses")
		"sprint", "crouch", "jump", "flashlight", "journal":
			return _actions_done.has("move_forward") and _play_time >= float(HINT_AFTER[id])
	return _play_time >= float(HINT_AFTER[id])


func _tick_hints(delta: float, overlay: bool) -> void:
	for id: String in HINT_ACTION:
		var a: String = HINT_ACTION[id]
		if InputMap.has_action(a) and Input.is_action_just_pressed(a) and game.player.input_enabled:
			_actions_done[a] = true
	if HINT_ACTION.has(_hint_id) and _actions_done.has(HINT_ACTION[_hint_id]):
		_hint_left = minf(_hint_left, 0.6)
	if overlay:
		_hint.modulate.a = 0.0
		return
	if _hint_left > 0.0:
		_hint_left -= delta
		_hint.modulate.a = clampf(minf(_hint_left / 0.6, (6.5 - _hint_left) / 0.4), 0.0, 1.0)
		if _hint_left <= 0.0:
			_hint_id = ""
			_hint_gap = 2.5
		return
	_hint.modulate.a = 0.0
	_play_time += delta
	_hint_gap -= delta
	if _hint_gap > 0.0:
		return
	for id: String in HINT_ORDER:
		if _hint_eligible(id):
			_hints_done[id] = true
			_hint_id = id
			_hint.text = String(HINT_TEXT[id])
			_hint_left = 6.5
			return


# --- input ---------------------------------------------------------------------------------------
func _input(event: InputEvent) -> void:
	if _settings_screen != null:
		return
	if _doc.visible:
		if event.is_action_pressed(&"interact") or event.is_action_pressed(&"pause"):
			_doc.visible = false
			game.player.input_enabled = true
			get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed(&"pause"):
		_toggle_pause()
		get_viewport().set_input_as_handled()
	elif _pause.visible:
		return
	elif event.is_action_pressed(&"journal"):
		_refresh_journal()
		_journal.visible = true
	elif event.is_action_released(&"journal"):
		_journal.visible = false
	elif event.is_action_pressed(&"quick_msg"):
		_quick.visible = true
	elif event.is_action_released(&"quick_msg"):
		_quick.visible = false
	elif _quick.visible and event is InputEventKey and event.pressed and not event.echo:
		var idx: int = event.physical_keycode - KEY_1
		if idx >= 0 and idx < Lore.QUICK_MESSAGES.size():
			Net.c_quick_msg.rpc_id(1, idx)
			_quick.visible = false
			get_viewport().set_input_as_handled()


func _toggle_pause() -> void:
	_pause.visible = not _pause.visible
	game.player.input_enabled = not _pause.visible
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if _pause.visible else Input.MOUSE_MODE_CAPTURED


func _open_settings() -> void:
	var path := "res://scripts/ui/settings_menu.gd"
	if not ResourceLoader.exists(path):
		notify("Settings are available from the main menu.")
		return
	_settings_screen = (load(path) as Script).new()
	add_child(_settings_screen)
	_pause.visible = false
	_settings_screen.tree_exited.connect(func() -> void:
		_settings_screen = null
		_pause.visible = true)


func _refresh_journal() -> void:
	var t := _objective_block("  ") + "\nTEAM EQUIPMENT\n"
	var any := false
	for id: String in GameState.data.items:
		var n := int(GameState.data.items[id])
		if n > 0:
			any = true
			var info: Dictionary = Lore.ITEMS.get(id, {})
			t += "  %s%s\n      %s\n" % [Lore.item_name(id), (" x%d" % n) if n > 1 else "", String(info.get("desc", ""))]
	if not any:
		t += "  (nothing yet)\n"
	t += "\nRECOVERED RECORDS\n"
	var found: Array = GameState.data.found
	if found.is_empty():
		t += "  (none)\n"
	for id: String in found:
		var title := String(Lore.DOCS.get(id, Lore.TAPES.get(id, {})).get("title", id))
		t += "  - %s\n" % title
	t += "\nCONTROLS\n  WASD move   Shift sprint   Ctrl crouch   Space jump   E interact   F torch\n  G throw distraction   H decoy   Q ping   C quick message   V call for help"
	_journal_body.text = t


# --- per-frame -----------------------------------------------------------------------------------
func _process(delta: float) -> void:
	if game == null or game.player == null:
		return
	var my := game.my_data()
	var cam := game.player.camera
	# Objective panel: always visible in normal play; hidden under documents, menus, ending.
	var overlay := _doc.visible or _pause.visible or _settings_screen != null or _ending_open
	_obj_panel.visible = not overlay and String(GameState.data.get("objective", "")) != ""
	if _obj_hold > 0.0:
		_obj_hold -= delta
	_obj_content.visible = _obj_hold <= 0.0
	_obj_trans.visible = _obj_hold > 0.0
	_guide.text = _guide_for(_prompt_raw)
	_guide.visible = not overlay and _guide.text != ""
	_tick_hints(delta, overlay)
	# Subtitles
	if _subtitle_left > 0.0:
		_subtitle_left -= delta
		if _subtitle_left <= 0.0:
			_subtitle.text = ""
	elif not _subtitle_queue.is_empty():
		var s: Array = _subtitle_queue.pop_front()
		_subtitle_left = float(s[2])
		_subtitle.text = ("%s:  %s" % [s[0], s[1]]) if bool(Settings.get_value("subtitles")) else ""
	# Hold progress
	if _hold_bar.visible:
		_hold_left -= delta
		_hold_bar.value = 1.0 - _hold_left / maxf(_hold_time, 0.01)
		if _hold_left <= 0.0:
			_hold_bar.visible = false
	# Status line: distractions (only when relevant) and own condition.
	var parts: PackedStringArray = []
	var st := int(my.get("state", 0))
	if st == Config.PState.INJURED:
		parts.append("INJURED")
	elif st == Config.PState.DOWNED or st == Config.PState.BEING_REVIVED:
		parts.append("DOWN  %ds   [V] call for help" % int(float(my.get("bleed", 0.0))))
		if st == Config.PState.BEING_REVIVED:
			parts.append("being revived %d%%" % int(float(my.get("revive", 0.0)) * 100.0))
	elif st >= Config.PState.ELIMINATED:
		parts.append("SPECTATING")
	if int(my.get("decoys", 0)) > 0:
		parts.append("[H] decoy x%d" % int(my.decoys))
	if int(my.get("distractions", 0)) > 0:
		parts.append("[G] throw x%d" % int(my.distractions))
	_status.text = "\n".join(parts)
	_noise_bar.size.x = 160.0 * game.player.noise_level
	_noise_bar.color = C_ACCENT if game.player.noise_level > 0.6 else C_TEXT
	# Team list
	var slots := game.players.keys()
	slots.sort()
	var row := 0
	for slot: int in slots:
		if slot == game.my_slot:
			continue
		var d: Dictionary = game.players[slot]
		var l: Label
		if row < _team.get_child_count():
			l = _team.get_child(row)
		else:
			l = _label(16, C_DIM)
			l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
			_team.add_child(l)
		row += 1
		var pst := int(d.get("state", 0))
		var tag := ""
		var col := C_DIM
		match pst:
			Config.PState.INJURED:
				tag = "injured"
			Config.PState.DOWNED:
				tag = "DOWN %ds" % int(float(d.get("bleed", 0.0)))
				col = C_ACCENT
			Config.PState.BEING_REVIVED:
				tag = "reviving %d%%" % int(float(d.get("revive", 0.0)) * 100.0)
				col = C_ACCENT
			Config.PState.ELIMINATED, Config.PState.SPECTATING:
				tag = "lost"
			Config.PState.DISCONNECTED:
				tag = "no signal"
		var av: Avatar = game.avatars.get(slot)
		var dist := "%dm" % int(av.global_position.distance_to(game.player.global_position)) if av != null else ""
		l.text = "%s  %s  %s" % [String(d.get("name", "")), tag, dist]
		l.add_theme_color_override(&"font_color", col)
	while _team.get_child_count() > row:
		var extra := _team.get_child(_team.get_child_count() - 1)
		_team.remove_child(extra)
		extra.queue_free()
	# Pings projected into screen space
	for p: Dictionary in _pings.duplicate():
		p.life -= delta
		var l2: Label = p.label
		if p.life <= 0.0:
			l2.queue_free()
			_pings.erase(p)
			continue
		var behind := cam.is_position_behind(p.pos)
		l2.visible = not behind
		if not behind:
			var sp := cam.unproject_position(p.pos)
			var d2 := int(cam.global_position.distance_to(p.pos))
			l2.text = "%s %s  %dm" % ["!" if p.kind == 3 else "v", p.name, d2]
			l2.position = sp - Vector2(l2.size.x * 0.5, 30)
	if _debug.visible:
		var t := "FPS %d\nzone %s  surface %s\nnoise events %d" % [Engine.get_frames_per_second(),
			game.facility.zone_at(game.player.global_position), game.facility.surface_at(game.player.global_position),
			NoiseManager.events.size()]
		if game.listener_debug.size() >= 4:
			t += "\nLISTENER %s  speed %.1f" % [ListenerAI.State.keys()[int(game.listener_debug[2])], float(game.listener_debug[3])]
			if game.listener_debug.size() >= 6:
				t += "\n  target %s  alert %.2f" % [game.listener_debug[4], float(game.listener_debug[5])]
		_debug.text = t
