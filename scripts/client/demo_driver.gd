extends Node
## Promo / QA aid, enabled with the client flag `--demo`: the real client plays the first
## zones by itself. It steers the real LocalPlayer (yaw / pitch + the real "move_forward"
## action) and presses E through the real input pipeline (InputEventAction), so movement,
## collision, the interaction ray, prompts, the server's validation and the HUD all behave
## exactly as for a human. It is a scripted route, not an AI: it follows fixed waypoints.
##
##   godot --path . --write-movie out.avi --fixed-fps 30 --resolution 1280x720 -- --autosolo --demo

const CELL := 2.0

var game: ClientGame
var app: Node
var _yaw := 0.0
var _t := 0.0


func begin(p_game: ClientGame, p_app: Node) -> void:
	game = p_game
	app = p_app
	# Keep game time == wall time even when Movie Maker could render faster: the solo
	# server runs on a real clock and would reject movement that is "too fast".
	Engine.max_fps = 30
	_run()


func _process(delta: float) -> void:
	_t += delta


func _c(cx: int, cz: int) -> Vector3:
	return Vector3((cx + 0.5) * CELL, 0.05, (cz + 0.5) * CELL)


func _p() -> LocalPlayer:
	return game.player


func _frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame


func _secs(s: float) -> void:
	await get_tree().create_timer(s).timeout


func _look(yaw: float, pitch: float = 0.0) -> void:
	_yaw = yaw
	_p().set_look(yaw, pitch)


## Walks to `target` along a straight line at walking speed (no sprint: it is loud).
func _walk(target: Vector3, stop: float = 0.3) -> void:
	var p := _p()
	var last := p.global_position
	var stuck := 0.0
	var bob := 0.0
	while true:
		var d := target - p.global_position
		d.y = 0.0
		if d.length() < stop:
			break
		var want := atan2(-d.x, -d.z)
		var dt := get_physics_process_delta_time()
		_yaw = lerp_angle(_yaw, want, clampf(5.0 * dt, 0.0, 1.0))
		bob += dt
		p.set_look(_yaw, sin(bob * 0.9) * 0.035 - 0.02)
		Input.action_press(&"move_forward")
		await get_tree().physics_frame
		if p.global_position.distance_to(last) < 0.004:
			stuck += dt
			if stuck > 2.5:
				break          # never hang the run on an unexpected snag
		else:
			stuck = 0.0
			last = p.global_position
	Input.action_release(&"move_forward")


func _aim_at(world: Vector3) -> void:
	var p := _p()
	var eye := p.camera.global_position
	var d := world - eye
	var flat := Vector2(d.x, d.z).length()
	var target_yaw := atan2(-d.x, -d.z)
	var target_pitch := atan2(d.y, flat)
	var from_yaw := _yaw
	for i in 18:                       # ease the turn so the camera reads as a person looking
		var k := float(i + 1) / 18.0
		k = k * k * (3.0 - 2.0 * k)
		_yaw = lerp_angle(from_yaw, target_yaw, k)
		p.set_look(_yaw, lerpf(0.0, target_pitch, k))
		await get_tree().physics_frame


## Looks at an interactable and presses E (the focus ray, prompt and server rules all apply).
func _use(id: StringName, aim_height: float = 1.0) -> void:
	var it: Interactable = game.facility.items.get(id)
	if it == null:
		return
	await _aim_at(it.global_position + Vector3.UP * aim_height)
	await _secs(0.7)                   # the viewer sees the prompt
	_press_interact()
	await _secs(0.9)


func _press_interact() -> void:
	var ev := InputEventAction.new()
	ev.action = &"interact"
	ev.pressed = true
	Input.parse_input_event(ev)
	var up := InputEventAction.new()
	up.action = &"interact"
	up.pressed = false
	Input.parse_input_event(up)


## Slow look around: turns by `degrees` over `secs`, then back.
func _sweep(degrees: float, secs: float) -> void:
	var p := _p()
	var base := _yaw
	var t0 := _t
	while _t - t0 < secs:
		var k := (_t - t0) / secs
		var off := sin(k * TAU) * deg_to_rad(degrees)
		p.set_look(base + off, -0.03)
		await get_tree().physics_frame
	_yaw = base
	p.set_look(_yaw, 0.0)


func _run() -> void:
	DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_NO_FOCUS, true)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE   # never capture the real user's mouse
	await _secs(1.0)
	var p := _p()
	_yaw = p.rotation.y
	await _secs(2.5)                  # fade in, rain, wind: let the yard breathe
	# --- yard -> reception ---------------------------------------------------------------
	await _sweep(35.0, 3.0)
	await _walk(_c(4, 4))
	await _walk(_c(4, 5))
	await _use(&"door_1")
	await _walk(_c(4, 7))
	await _sweep(40.0, 3.2)
	# --- reception office: the access card -----------------------------------------------
	await _walk(_c(2, 10))
	await _use(&"door_a")
	await _walk(_c(2, 12))
	await _use(&"card", 0.95)
	await _secs(1.2)
	# --- security checkpoint, then the lift down -----------------------------------------
	await _walk(_c(2, 10))
	await _walk(_c(6, 9))
	await _use(&"door_2")
	await _walk(_c(9, 9))
	await _use(&"door_3")
	await _walk(_c(12, 9))
	await _use(&"door_4")
	await _walk(_c(14, 9))
	await _sweep(30.0, 2.5)
	# --- administration: first fuse --------------------------------------------------------
	await _walk(_c(16, 9))
	await _use(&"door_5")
	await _walk(_c(16, 7))
	await _walk(_c(15, 4))
	await _use(&"fuse_b", 0.95)
	await _secs(1.5)
	await _sweep(35.0, 3.0)
	await _finish()


func _finish() -> void:
	print("DEMO_DONE after %.1f s of game time" % _t)
	await _secs(0.5)
	app.call(&"_hard_close")
	await _secs(0.4)
	get_tree().quit()
