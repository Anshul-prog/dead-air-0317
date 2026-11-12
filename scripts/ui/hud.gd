extends CanvasLayer
## Minimal in-game HUD: interaction dot + prompt, objective, notifications,
## subtitles, team status, pings, hold/revive progress, document viewer, journal
## and the pause menu. Deliberately quiet: most elements fade out when idle.

const C_TEXT := Color(0.82, 0.88, 0.87)
const C_DIM := Color(0.55, 0.62, 0.62)
const C_ACCENT := Color(0.86, 0.24, 0.18)
const C_PANEL := Color(0.03, 0.045, 0.05, 0.88)

var game: ClientGame
var _root: Control
var _dot: ColorRect
var _prompt: Label
var _objective: Label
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

	_hold_bar = ProgressBar.new()
	_hold_bar.show_percentage = false
	_hold_bar.custom_minimum_size = Vector2(220, 6)
	_hold_bar.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_hold_bar.position += Vector2(-110, 70)
	_hold_bar.max_value = 1.0
	_hold_bar.visible = false
	_root.add_child(_hold_bar)

	var tl := VBoxContainer.new()
	tl.position = Vector2(36, 30)
	tl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(tl)
	_area = _label(15, C_DIM)
	tl.add_child(_area)
	_objective = _label(19, C_TEXT)
	_objective.custom_minimum_size = Vector2(520, 0)
	_objective.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	tl.add_child(_objective)
	_notes = VBoxContainer.new()
	_notes.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tl.add_child(_notes)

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


func show_objective(text: String) -> void:
	_objective_text = text
	_objective.text = "> " + text
	_objective.modulate.a = 1.0
	AudioManager.play_ui(&"ui_back", -10.0)
	var tw := _objective.create_tween()
	tw.tween_interval(7.0)
	tw.tween_property(_objective, "modulate:a", 0.0, 2.0)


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
	var t := "OBJECTIVE\n  %s\n\nTEAM EQUIPMENT\n" % _objective_text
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
	t += "\nCONTROLS\n  WASD move   Shift sprint   Ctrl crouch   E interact   F torch\n  G throw distraction   H decoy   Q ping   C quick message   V call for help"
	_journal_body.text = t


# --- per-frame -----------------------------------------------------------------------------------
func _process(delta: float) -> void:
	if game == null or game.player == null:
		return
	var my := game.my_data()
	var cam := game.player.camera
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
