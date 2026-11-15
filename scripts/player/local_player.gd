class_name LocalPlayer
extends CharacterBody3D
## The locally controlled first-person character. Movement is predicted here and
## streamed to the server, which validates it (speed, walls) and derives all
## gameplay noise from it. Everything that changes the world is a request.

signal prompt_changed(text: String)

const ACCEL := 22.0
const DECEL := 16.0
const REACH := 2.9

var game: Node = null
var state: int = Config.PState.NORMAL
var hidden := false
var input_enabled := true
var crouching := false
var flashlight_on := true
var flicker := 0.0                 # 0..1 electromagnetic disturbance near The Listener
var noise_level := 0.0             # 0..1, for the HUD noise indicator
var focus: Interactable = null
var focus_avatar_slot := -1
var reviving_slot := -1

var head: Node3D
var camera: Camera3D
var light: SpotLight3D
var _shape: CollisionShape3D
var _capsule: CapsuleShape3D
var _yaw := 0.0
var _pitch := 0.0
var _bob_t := 0.0
var _step_accum := 0.0
var _send_accum := 0.0
var _eye := 1.62
var _light_basis := Basis.IDENTITY
var _was_on_floor := true
var _air_peak := 0.0
var _floor_time := 1.0
var _land_dip := 0.0


func _ready() -> void:
	collision_layer = Config.L_PLAYER
	collision_mask = Config.L_WORLD | Config.L_DOOR | Config.L_CEIL | Config.L_PROP
	floor_snap_length = 0.3
	_capsule = CapsuleShape3D.new()
	_capsule.radius = 0.34
	_capsule.height = Config.stand_height
	_shape = CollisionShape3D.new()
	_shape.shape = _capsule
	_shape.position.y = Config.stand_height * 0.5
	add_child(_shape)
	head = Node3D.new()
	head.position.y = Config.eye_height
	add_child(head)
	camera = Camera3D.new()
	camera.fov = float(Settings.get_value("fov"))
	camera.near = 0.05
	camera.far = 120.0
	camera.current = true
	head.add_child(camera)
	light = SpotLight3D.new()
	light.spot_range = 22.0
	light.spot_angle = 30.0
	light.spot_angle_attenuation = 0.8
	light.light_energy = 5.0
	light.light_color = Color(1.0, 0.94, 0.82)
	light.shadow_enabled = true
	light.light_volumetric_fog_energy = 1.4
	light.position = Vector3(0.22, -0.18, -0.1)
	light.top_level = true
	camera.add_child(light)
	Settings.changed.connect(func(key: String) -> void:
		if key == "fov":
			camera.fov = float(Settings.get_value("fov")))


func set_look(yaw: float, pitch: float = 0.0) -> void:
	_yaw = yaw
	_pitch = pitch
	rotation.y = _yaw
	head.rotation.x = _pitch


func _unhandled_input(event: InputEvent) -> void:
	if not input_enabled:
		return
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		var sens := float(Settings.get_value("mouse_sensitivity")) * 0.01
		_yaw = wrapf(_yaw - event.relative.x * sens, -PI, PI)
		_pitch = clampf(_pitch - event.relative.y * sens, -1.45, 1.45)
		rotation.y = _yaw
		head.rotation.x = _pitch
	if not Net.is_online():
		return   # connection closing / closed: requests would only raise RPC errors
	if event.is_action_pressed(&"flashlight"):
		flashlight_on = not flashlight_on
		AudioManager.play_ui(&"flashlight_click", -6.0)
	elif event.is_action_pressed(&"interact"):
		_interact_pressed()
	elif event.is_action_released(&"interact"):
		_stop_revive()
	elif event.is_action_pressed(&"throw"):
		if _alive() and not hidden and int(game.my_data().get("distractions", 0)) > 0:
			Net.c_throw.rpc_id(1, -camera.global_transform.basis.z)
	elif event.is_action_pressed(&"decoy"):
		if _alive() and int(game.my_data().get("decoys", 0)) > 0:
			Net.c_decoy.rpc_id(1)
	elif event.is_action_pressed(&"call_help"):
		if state == Config.PState.DOWNED or state == Config.PState.BEING_REVIVED:
			Net.c_call_help.rpc_id(1)
	elif event.is_action_pressed(&"ping"):
		var hit := _ray(40.0, Config.L_WORLD | Config.L_DOOR | Config.L_PROP)
		if not hit.is_empty():
			Net.c_ping.rpc_id(1, hit.position, 0)


func _alive() -> bool:
	return state == Config.PState.NORMAL or state == Config.PState.INJURED


func _ray(length: float, mask: int) -> Dictionary:
	var from := camera.global_position
	var to := from - camera.global_transform.basis.z * length
	var q := PhysicsRayQueryParameters3D.create(from, to, mask)
	q.exclude = [get_rid()]
	return get_world_3d().direct_space_state.intersect_ray(q)


func _interact_pressed() -> void:
	if not _alive():
		return
	if hidden:
		var spot := String(game.my_data().get("hidden", ""))
		if spot != "":
			Net.c_interact.rpc_id(1, StringName(spot), 0)
		return
	if focus_avatar_slot >= 0:
		reviving_slot = focus_avatar_slot
		Net.c_revive.rpc_id(1, reviving_slot, true)
	elif focus != null:
		Net.c_interact.rpc_id(1, focus.id, game.interact_arg(focus))


func _stop_revive() -> void:
	if reviving_slot >= 0:
		Net.c_revive.rpc_id(1, reviving_slot, false)
		reviving_slot = -1


func _update_focus() -> void:
	var new_focus: Interactable = null
	var new_slot := -1
	var text := ""
	if hidden:
		text = "Leave hiding place"
	elif _alive() and input_enabled:
		var hit := _ray(REACH, Config.L_WORLD | Config.L_DOOR | Config.L_INTERACT | Config.L_PROP)
		if not hit.is_empty():
			var col: Object = hit.collider
			if col.has_meta(&"interactable"):
				new_focus = col.get_meta(&"interactable")
				text = new_focus.prompt(game.my_data())
				if text == "":
					new_focus = null
			elif col.has_meta(&"avatar_slot"):
				var slot: int = col.get_meta(&"avatar_slot")
				var st := int(game.players.get(slot, {}).get("state", 0))
				if st == Config.PState.DOWNED or st == Config.PState.BEING_REVIVED:
					new_slot = slot
					text = "Hold to revive %s" % String(game.players[slot].get("name", "teammate"))
	if reviving_slot >= 0 and new_slot != reviving_slot:
		_stop_revive()
	if focus != new_focus:
		if is_instance_valid(focus):
			focus.set_highlight(false)
		if new_focus != null:
			new_focus.set_highlight(true)
	focus = new_focus
	focus_avatar_slot = new_slot
	prompt_changed.emit(text)


func _physics_process(delta: float) -> void:
	_update_focus()
	var want_crouch := Input.is_action_pressed(&"crouch") and input_enabled
	var down := state == Config.PState.DOWNED or state == Config.PState.BEING_REVIVED
	crouching = want_crouch and not down
	var target_h := Config.crouch_height if (crouching or down) else Config.stand_height
	_capsule.height = move_toward(_capsule.height, target_h, delta * 4.0)
	_shape.position.y = _capsule.height * 0.5
	var target_eye := Config.eye_height
	if down:
		target_eye = 0.45
	elif crouching:
		target_eye = Config.crouch_eye_height
	_eye = lerpf(_eye, target_eye, clampf(delta * 9.0, 0.0, 1.0))

	var wish := Vector3.ZERO
	var speed := Config.walk_speed
	if input_enabled and not hidden and state < Config.PState.ELIMINATED:
		var iv := Input.get_vector(&"move_left", &"move_right", &"move_forward", &"move_back")
		wish = (global_transform.basis * Vector3(iv.x, 0, iv.y))
		wish.y = 0.0
		if wish.length() > 1.0:
			wish = wish.normalized()
		if down:
			speed = Config.downed_speed * 0.92
		elif crouching:
			speed = Config.crouch_speed
		elif Input.is_action_pressed(&"sprint") and iv.y < 0.0:
			# Kept a touch under the server's hard limit so prediction never trips validation.
			speed = (Config.injured_sprint_speed if state == Config.PState.INJURED else Config.sprint_speed) * 0.97
	var hv := Vector3(velocity.x, 0, velocity.z)
	var target_v := wish * speed
	var grounded := is_on_floor()
	var accel := (ACCEL if wish != Vector3.ZERO else DECEL) * (1.0 if grounded else Config.air_control)
	hv = hv.move_toward(target_v, accel * delta)
	velocity.x = hv.x
	velocity.z = hv.z
	if grounded:
		_floor_time += delta
		velocity.y = -0.5
		if input_enabled and not hidden and not down and not crouching and state < Config.PState.ELIMINATED 				and _floor_time >= Config.jump_cooldown and Input.is_action_just_pressed(&"jump"):
			velocity.y = Config.jump_velocity
			_floor_time = 0.0
	else:
		velocity.y -= Config.gravity * delta
	var before := global_position
	if not hidden and state < Config.PState.ELIMINATED:
		move_and_slide()
	var moved := Vector2(global_position.x - before.x, global_position.z - before.z).length()
	# Jump bookkeeping: remember the apex, and on touchdown play a landing that is as
	# loud as the server will judge it (and nudge the camera).
	var on_floor_now := is_on_floor()
	if not on_floor_now:
		_air_peak = maxf(_air_peak, global_position.y)
		moved = 0.0
	elif not _was_on_floor:
		if _air_peak > 0.3:
			var land_surface: StringName = game.facility.surface_at(global_position)
			AudioManager.footstep(land_surface, global_position, 1.0, true)
			AudioManager.footstep(land_surface, global_position, 0.8, true)
			_land_dip = 0.09
			_step_accum = 0.0
		_air_peak = 0.0
		_floor_time = 0.0
	_was_on_floor = on_floor_now
	_land_dip = move_toward(_land_dip, 0.0, delta * 0.45)
	var flat_speed := hv.length()

	# Local footsteps mirror the server's stride model so what you hear is what it hears.
	_step_accum += moved
	var gait: StringName = &"walk"
	var step_len := Config.step_len_walk
	if crouching or down:
		gait = &"crouch"
		step_len = Config.step_len_crouch
	elif flat_speed > Config.walk_speed * 1.12:
		gait = &"sprint"
		step_len = Config.step_len_sprint
	var surface: StringName = game.facility.surface_at(global_position)
	var radius := float(Config.noise_radius[gait]) * float(Config.surface_noise_mult.get(surface, 1.0))
	var target_noise := clampf(radius / 20.0, 0.0, 1.0) if flat_speed > 0.3 else 0.0
	if _land_dip > 0.05:
		target_noise = maxf(target_noise, float(Config.noise_radius[&"land"]) * float(Config.surface_noise_mult.get(surface, 1.0)) / 20.0)
	noise_level = lerpf(noise_level, target_noise, clampf(delta * 6.0, 0.0, 1.0))
	if _step_accum >= step_len:
		_step_accum = 0.0
		AudioManager.footstep(surface, global_position, clampf(radius / 16.0, 0.15, 1.0), true)

	# Head bob: subtle, scaled by speed, optional.
	var bob := Vector3.ZERO
	if bool(Settings.get_value("camera_shake")) and flat_speed > 0.4 and is_on_floor():
		_bob_t += delta * (6.0 + flat_speed * 1.3)
		var amp := 0.018 + 0.006 * flat_speed
		bob = Vector3(cos(_bob_t * 0.5) * amp * 0.6, sin(_bob_t) * amp, 0)
	head.position = Vector3(0, _eye - _land_dip, 0) + bob
	camera.rotation.z = lerpf(camera.rotation.z, 0.35 if down else 0.0, clampf(delta * 4.0, 0.0, 1.0))

	_update_light(delta)

	_send_accum += delta
	if _send_accum >= 1.0 / Config.move_send_hz:
		_send_accum = 0.0
		var flags := (Config.MF_CROUCH if crouching else 0) | (Config.MF_LIGHT if flashlight_on else 0)
		Net.send_move(global_position, _yaw, _pitch, flags)


func _update_light(delta: float) -> void:
	# The beam trails the view slightly, like a hand-held torch.
	var target := camera.global_transform
	_light_basis = _light_basis.slerp(target.basis.orthonormalized(), clampf(delta * 14.0, 0.0, 1.0)).orthonormalized()
	light.global_transform = Transform3D(_light_basis, target * Vector3(0.22, -0.18, -0.1))
	var energy := 5.0
	if flicker > 0.05:
		var t := Time.get_ticks_msec() / 1000.0
		var n := sin(t * 47.0) * sin(t * 13.0 + 1.3) * sin(t * 71.0)
		energy *= 1.0 - flicker * (0.35 + 0.65 * float(n > 0.25))
	light.light_energy = energy
	light.visible = flashlight_on and state < Config.PState.ELIMINATED


## Server moved us (correction, checkpoint, hiding).
func server_teleport(pos: Vector3) -> void:
	global_position = pos
	velocity = Vector3.ZERO
	_step_accum = 0.0
