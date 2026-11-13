class_name EndingScreen
extends Control
## Full-screen ending sequence: fade to black, staged text cards, rolling credits, return to menu.
## Added under the HUD CanvasLayer by Hud.show_ending(). Presentation only.

const UI := preload("res://scripts/ui/ui_kit.gd")
const CARDS := {
	"broadcast": [
		["03:17", "The transmitter takes the whole of the building's power and gives it back to the sky."],
		["PROJECT HUSH", "Every reel, every log, every name on the evacuation order goes out on the open carrier. Anyone with a receiver can hear what Northline-9 did."],
		["THE RECORD", "Somewhere a technician stops mid-sentence and reaches for a pen. The data is out. It cannot be taken back."],
		["THE LAST SECONDS", "Under the final minute of the signal there is a second voice, patient and close. Nobody in the room spoke."],
		["STATIC", "Was it the recording? Was it the echo of the array? Or did something ride the carrier out past the fence?"],
		["", "The log says only: transmission complete."],
	],
	"silence": [
		["03:17", "The array shudders and lets go. The carrier collapses to a hiss, then to nothing."],
		["THE VOICES", "The whispering in the walls thins out, one voice at a time, until there is only the sound of rain finding the roof."],
		["THE LISTENER", "Down the corridor something tall stops walking. It turns its face toward the quiet, and the quiet takes it."],
		["MARA", "Her last recording was on the master reel. It went into the fire with the rest. She is not a voice anymore, only a name."],
		["MORNING", "The yard is grey. The gate is open. Nothing follows you out."],
		["", "Some things are better left unheard."],
	],
}
const CREDITS := [
	["DEAD AIR: 03:17", 40],
	["", 12],
	["Made with Godot Engine", 22],
	["", 8],
	["All audio and visuals procedurally generated for this project", 20],
	["", 14],
	["Thank you for listening.", 22],
]

var _game: Node
var _ending := "broadcast"
var _black: ColorRect
var _title: Label
var _body: Label
var _credits: VBoxContainer
var _button: Button
var _done := false
var _credit_scroll := false
var _credit_speed := 55.0


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_black = ColorRect.new()
	_black.color = Color(0.0, 0.0, 0.0, 0.0)
	_black.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_black.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_black)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)
	var col := VBoxContainer.new()
	col.custom_minimum_size = Vector2(760, 0)
	col.add_theme_constant_override("separation", 22)
	center.add_child(col)
	_title = UI.label("", 22, UI.ACCENT, 6)
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(_title)
	_body = UI.wrapped("", 26, UI.TEXT, 760.0)
	_body.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(_body)
	_title.modulate.a = 0.0
	_body.modulate.a = 0.0
	_credits = VBoxContainer.new()
	_credits.add_theme_constant_override("separation", 6)
	_credits.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_credits.visible = false
	add_child(_credits)
	for c: Array in CREDITS:
		var l := UI.label(String(c[0]), int(c[1]), UI.TEXT if int(c[1]) < 30 else UI.ACCENT, 2)
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		l.custom_minimum_size = Vector2(900, 0)
		_credits.add_child(l)
	_button = UI.button("Return to menu", _leave, true, 22)
	_button.visible = false
	_button.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_button.position = Vector2(-120, -110)
	add_child(_button)


func setup(game: Node, ending: String) -> void:
	_game = game
	_ending = ending if CARDS.has(ending) else "broadcast"
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if game != null and game.get("player") != null:
		game.player.set("input_enabled", false)
	AudioManager.play_music(&"ending_" + StringName(_ending))
	if not is_inside_tree():
		await ready
	_run()


## Test hook: show a single card of an ending without any game.
func debug_show_card(ending: String, index: int) -> void:
	if not is_inside_tree():
		await ready
	_ending = ending
	_black.color.a = 1.0
	var c: Array = CARDS[ending][index]
	_title.text = c[0]
	_body.text = c[1]
	_title.modulate.a = 1.0
	_body.modulate.a = 1.0


func _run() -> void:
	var tw := create_tween()
	tw.tween_property(_black, "color:a", 1.0, 3.0)
	await tw.finished
	await get_tree().create_timer(1.0).timeout
	for c: Array in CARDS[_ending]:
		_title.text = String(c[0])
		_body.text = String(c[1])
		var t := create_tween().set_parallel(true)
		t.tween_property(_title, "modulate:a", 1.0, 1.4)
		t.tween_property(_body, "modulate:a", 1.0, 1.8)
		await t.finished
		await get_tree().create_timer(2.0 + float(_body.text.length()) * 0.045).timeout
		var o := create_tween().set_parallel(true)
		o.tween_property(_title, "modulate:a", 0.0, 1.2)
		o.tween_property(_body, "modulate:a", 0.0, 1.2)
		await o.finished
		await get_tree().create_timer(0.6).timeout
	_credits.visible = true
	_credits.size = Vector2(900, 0)
	_credits.position = Vector2((size.x - 900.0) * 0.5, size.y + 20.0)
	_credit_scroll = true
	_button.visible = true


func _process(delta: float) -> void:
	if not _credit_scroll:
		return
	_credits.position.y -= _credit_speed * delta
	if _credits.position.y + _credits.size.y < -20.0:
		_credit_scroll = false
		await get_tree().create_timer(1.5).timeout
		_leave()


func _leave() -> void:
	if _done:
		return
	_done = true
	_credit_scroll = false
	if _game != null and _game.get("app") != null:
		(_game.get("app") as Object).call(&"leave")
