extends RefCounted
## Shared look and feel for every menu screen: colours, typography, control
## factories and UI sounds. Screens use it through
##     const UI := preload("res://scripts/ui/ui_kit.gd")
## Layout assumes the project's 1920x1080 canvas (stretch mode canvas_items), so
## the same numbers hold at 1280x720 and 1920x1080.

const TEXT := Color(0.82, 0.88, 0.87)
const DIM := Color(0.5, 0.58, 0.58)
const FAINT := Color(0.5, 0.58, 0.58, 0.72)
const ACCENT := Color(0.86, 0.24, 0.18)
const GOOD := Color(0.45, 0.82, 0.6)
const BG := Color(0.012, 0.018, 0.022)
const PANEL := Color(0.028, 0.045, 0.05, 0.92)
const PANEL_HI := Color(0.07, 0.11, 0.115, 0.95)
const LINE := Color(0.82, 0.88, 0.87, 0.12)

const MARGIN_X := 120.0
const TOP_Y := 84.0

static var _fonts: Dictionary = {}
static var _grabber: ImageTexture
static var _grabber_hi: ImageTexture


# --- typography --------------------------------------------------------------------
## Engine default font with extra letter spacing (no external font files).
static func spaced_font(spacing: int) -> Font:
	if not _fonts.has(spacing):
		var fv := FontVariation.new()
		fv.base_font = ThemeDB.fallback_font
		fv.spacing_glyph = spacing
		_fonts[spacing] = fv
	return _fonts[spacing]


static func label(text: String, size: int = 20, color: Color = TEXT, spacing: int = 0) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override(&"font_size", size)
	l.add_theme_color_override(&"font_color", color)
	if spacing != 0:
		l.add_theme_font_override(&"font", spaced_font(spacing))
	return l


## Small spaced upper-case section caption.
static func caption(text: String, color: Color = DIM) -> Label:
	return label(text.to_upper(), 14, color, 3)


static func wrapped(text: String, size: int, color: Color, width: float) -> Label:
	var l := label(text, size, color)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size = Vector2(width, 0)
	return l


# --- boxes ---------------------------------------------------------------------------
static func box(bg: Color, border: Color = Color(0, 0, 0, 0), border_w: int = 0, pad_x: float = 16.0, pad_y: float = 8.0) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(border_w)
	sb.set_corner_radius_all(2)
	sb.content_margin_left = pad_x
	sb.content_margin_right = pad_x
	sb.content_margin_top = pad_y
	sb.content_margin_bottom = pad_y
	return sb


static func _left_bar(bg: Color, bar: Color) -> StyleBoxFlat:
	var sb := box(bg, bar, 0, 18.0, 6.0)
	sb.border_width_left = 3
	return sb


static func panel(pad: float = 20.0) -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override(&"panel", box(PANEL, LINE, 1, pad, pad))
	return p


static func rule(width: float = 0.0) -> ColorRect:
	var r := ColorRect.new()
	r.color = LINE
	r.custom_minimum_size = Vector2(width, 1)
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return r


static func spacer(h: float) -> Control:
	var c := Control.new()
	c.custom_minimum_size = Vector2(0, h)
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return c


# --- sounds ----------------------------------------------------------------------------
static func sfx_hover() -> void:
	AudioManager.play_ui(&"ui_hover", -12.0)


static func sfx_click() -> void:
	AudioManager.play_ui(&"ui_click")


static func sfx_back() -> void:
	AudioManager.play_ui(&"ui_back")


## Hover / focus / click sounds for any button-like control.
static func wire(b: BaseButton, cb: Callable = Callable(), back: bool = false) -> void:
	b.mouse_entered.connect(func() -> void:
		if not b.disabled:
			sfx_hover())
	b.focus_entered.connect(func() -> void:
		# Keyboard navigation only; mouse hover already made its sound.
		if not b.is_hovered():
			sfx_hover())
	b.pressed.connect(func() -> void:
		if back:
			sfx_back()
		else:
			sfx_click()
		if cb.is_valid():
			cb.call())


# --- buttons -----------------------------------------------------------------------------
static func _button_colors(b: Button, normal: Color) -> void:
	b.add_theme_color_override(&"font_color", normal)
	b.add_theme_color_override(&"font_hover_color", Color.WHITE)
	b.add_theme_color_override(&"font_focus_color", Color.WHITE)
	b.add_theme_color_override(&"font_pressed_color", ACCENT)
	b.add_theme_color_override(&"font_hover_pressed_color", ACCENT)
	b.add_theme_color_override(&"font_disabled_color", Color(DIM.r, DIM.g, DIM.b, 0.35))


## Borderless list entry (main menu style): a red bar marks hover / keyboard focus.
static func menu_button(text: String, cb: Callable = Callable(), size: int = 28, back: bool = false) -> Button:
	var b := Button.new()
	b.text = text
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.focus_mode = Control.FOCUS_ALL
	b.add_theme_font_size_override(&"font_size", size)
	_button_colors(b, DIM)
	var idle := _left_bar(Color(0, 0, 0, 0), Color(0, 0, 0, 0))
	var hot := _left_bar(Color(0.82, 0.88, 0.87, 0.05), ACCENT)
	b.add_theme_stylebox_override(&"normal", idle)
	b.add_theme_stylebox_override(&"disabled", idle)
	b.add_theme_stylebox_override(&"hover", hot)
	b.add_theme_stylebox_override(&"pressed", hot)
	b.add_theme_stylebox_override(&"focus", hot)
	wire(b, cb, back)
	return b


## Boxed button for forms and action rows. `primary` gives it the accent outline.
static func button(text: String, cb: Callable = Callable(), primary: bool = false, size: int = 20) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_ALL
	b.add_theme_font_size_override(&"font_size", size)
	_button_colors(b, TEXT if primary else DIM)
	var edge := Color(ACCENT.r, ACCENT.g, ACCENT.b, 0.75) if primary else LINE
	b.add_theme_stylebox_override(&"normal", box(PANEL, edge, 1))
	b.add_theme_stylebox_override(&"disabled", box(Color(PANEL.r, PANEL.g, PANEL.b, 0.5), Color(LINE.r, LINE.g, LINE.b, 0.06), 1))
	b.add_theme_stylebox_override(&"hover", box(PANEL_HI, ACCENT, 1))
	b.add_theme_stylebox_override(&"pressed", box(PANEL_HI, ACCENT, 1))
	var focus := box(Color(0, 0, 0, 0), ACCENT, 2)
	b.add_theme_stylebox_override(&"focus", focus)
	wire(b, cb)
	return b


## One button that cycles through `options`: click / Enter / Right = next,
## Left or right-click = previous. Calls on_change(index).
static func cycler(options: Array, index: int, on_change: Callable) -> Button:
	var b := button("", Callable(), false, 18)
	b.set_meta(&"i", clampi(index, 0, options.size() - 1))
	var show := func() -> void:
		b.text = "<    %s    >" % String(options[int(b.get_meta(&"i"))])
	var step := func(d: int) -> void:
		var i := posmod(int(b.get_meta(&"i")) + d, options.size())
		b.set_meta(&"i", i)
		show.call()
		on_change.call(i)
	b.pressed.connect(func() -> void: step.call(1))
	b.gui_input.connect(func(ev: InputEvent) -> void:
		if ev.is_action_pressed(&"ui_right"):
			sfx_click()
			step.call(1)
			b.accept_event()
		elif ev.is_action_pressed(&"ui_left"):
			sfx_click()
			step.call(-1)
			b.accept_event()
		elif ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_RIGHT:
			sfx_click()
			step.call(-1)
			b.accept_event())
	show.call()
	return b


# --- inputs ------------------------------------------------------------------------------
static func field(placeholder: String = "", width: float = 360.0, size: int = 20) -> LineEdit:
	var f := LineEdit.new()
	f.placeholder_text = placeholder
	f.custom_minimum_size = Vector2(width, 0)
	f.add_theme_font_size_override(&"font_size", size)
	f.add_theme_color_override(&"font_color", TEXT)
	f.add_theme_color_override(&"font_placeholder_color", Color(DIM.r, DIM.g, DIM.b, 0.5))
	f.add_theme_color_override(&"caret_color", ACCENT)
	f.add_theme_color_override(&"selection_color", Color(ACCENT.r, ACCENT.g, ACCENT.b, 0.45))
	f.add_theme_color_override(&"font_uneditable_color", FAINT)
	f.add_theme_stylebox_override(&"normal", box(PANEL, LINE, 1, 14.0, 9.0))
	f.add_theme_stylebox_override(&"read_only", box(Color(PANEL.r, PANEL.g, PANEL.b, 0.5), Color(LINE.r, LINE.g, LINE.b, 0.06), 1, 14.0, 9.0))
	f.add_theme_stylebox_override(&"focus", box(Color(0, 0, 0, 0), ACCENT, 1, 14.0, 9.0))
	f.context_menu_enabled = false
	f.caret_blink = true
	return f


static func _grab_tex(color: Color) -> ImageTexture:
	var img := Image.create(10, 22, false, Image.FORMAT_RGBA8)
	img.fill(color)
	return ImageTexture.create_from_image(img)


static func slider(min_v: float, max_v: float, step_v: float, value: float, width: float = 320.0) -> HSlider:
	if _grabber == null:
		_grabber = _grab_tex(TEXT)
		_grabber_hi = _grab_tex(Color.WHITE)
	var s := HSlider.new()
	s.min_value = min_v
	s.max_value = max_v
	s.step = step_v
	s.value = value
	s.custom_minimum_size = Vector2(width, 28)
	s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	s.focus_mode = Control.FOCUS_ALL
	var track := box(Color(0.82, 0.88, 0.87, 0.14), Color(0, 0, 0, 0), 0, 0.0, 2.0)
	var fill := box(Color(ACCENT.r, ACCENT.g, ACCENT.b, 0.85), Color(0, 0, 0, 0), 0, 0.0, 2.0)
	var fill_hi := box(ACCENT, Color(0, 0, 0, 0), 0, 0.0, 2.0)
	s.add_theme_stylebox_override(&"slider", track)
	s.add_theme_stylebox_override(&"grabber_area", fill)
	s.add_theme_stylebox_override(&"grabber_area_highlight", fill_hi)
	s.add_theme_icon_override(&"grabber", _grabber)
	s.add_theme_icon_override(&"grabber_highlight", _grabber_hi)
	s.add_theme_icon_override(&"grabber_disabled", _grabber)
	s.mouse_entered.connect(sfx_hover)
	return s


# --- screen chrome -------------------------------------------------------------------------
## Dark gradient on the left so text stays readable while a 3D backdrop shows on the right.
static func scrim(strength: float = 0.9, reach: float = 0.55) -> TextureRect:
	var g := Gradient.new()
	g.set_color(0, Color(BG.r, BG.g, BG.b, strength))
	g.set_color(1, Color(BG.r, BG.g, BG.b, 0.0))
	g.add_point(0.42 , Color(BG.r, BG.g, BG.b, strength * 0.82))
	var gt := GradientTexture2D.new()
	gt.gradient = g
	gt.width = 256
	gt.height = 4
	gt.fill_from = Vector2(0, 0)
	gt.fill_to = Vector2(1, 0)
	var t := TextureRect.new()
	t.texture = gt
	t.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	t.stretch_mode = TextureRect.STRETCH_SCALE
	t.anchor_right = reach
	t.anchor_bottom = 1.0
	t.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return t


## Standard sub-screen frame: full-rect root, left scrim, brand line, title, rule.
## Returns the VBox to fill. `dim_all` darkens the whole view (used over gameplay).
static func screen_column(root: Control, title: String, width: float = 680.0, dim_all: bool = false) -> VBoxContainer:
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_STOP
	if dim_all:
		var d := ColorRect.new()
		d.color = Color(BG.r, BG.g, BG.b, 0.82)
		d.set_anchors_preset(Control.PRESET_FULL_RECT)
		d.mouse_filter = Control.MOUSE_FILTER_IGNORE
		root.add_child(d)
	root.add_child(scrim())
	var col := VBoxContainer.new()
	col.position = Vector2(MARGIN_X, TOP_Y)
	col.custom_minimum_size = Vector2(width, 0)
	col.add_theme_constant_override(&"separation", 10)
	root.add_child(col)
	var brand := HBoxContainer.new()
	brand.add_theme_constant_override(&"separation", 14)
	brand.add_child(caption("Dead Air"))
	brand.add_child(caption("03:17", ACCENT))
	col.add_child(brand)
	col.add_child(label(title.to_upper(), 44, TEXT, 6))
	col.add_child(rule(width))
	col.add_child(spacer(6))
	root.modulate.a = 0.0
	root.create_tween().tween_property(root, "modulate:a", 1.0, 0.25)
	return col


static func app_of(node: Node) -> Node:
	return node.get_tree().get_first_node_in_group(&"app")
