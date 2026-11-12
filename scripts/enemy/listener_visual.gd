class_name ListenerVisual
extends Node3D
## Client-side body of The Listener: a tall, thin, eyeless figure assembled from
## primitives and animated procedurally from the replicated position / AI state.
## Purely presentation - all decisions happen in ListenerAI on the server.

var ai_state := 0
var speed := 0.0
var _target_pos := Vector3.ZERO
var _target_yaw := 0.0
var _have := false
var _t := 0.0
var _stride := 0.0
var _step_side := 0
var _root: Node3D
var _spine: Node3D
var _neck: Node3D
var _head: Node3D
var _arms: Array[Node3D] = []
var _forearms: Array[Node3D] = []
var _legs: Array[Node3D] = []
var _shins: Array[Node3D] = []
var _skin: StandardMaterial3D
var _vocal_timer := 6.0
var _prev_state := 0


func _ready() -> void:
	_skin = StandardMaterial3D.new()
	_skin.albedo_color = Color(0.62, 0.6, 0.56)
	_skin.roughness = 0.55
	_skin.rim_enabled = true
	_skin.rim = 0.5
	_skin.rim_tint = 0.3
	_skin.subsurf_scatter_enabled = true
	_skin.subsurf_scatter_strength = 0.3
	var n := FastNoiseLite.new()
	n.frequency = 0.05
	var tex := NoiseTexture2D.new()
	tex.noise = n
	tex.width = 256
	tex.height = 256
	_skin.albedo_texture = tex
	_root = Node3D.new()
	add_child(_root)
	# Pelvis at 1.25 m: legs are far too long for the torso.
	_spine = Node3D.new()
	_spine.position = Vector3(0, 1.3, 0)
	_root.add_child(_spine)
	_limb(_spine, Vector3(0, 0.38, 0), 0.13, 0.85)          # torso, narrow
	_limb(_spine, Vector3(0, 0.02, 0), 0.15, 0.3)           # pelvis
	for i in 4:                                              # exposed ribs / vertebrae ridge
		var rib := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(0.3 - i * 0.03, 0.03, 0.2)
		rib.mesh = bm
		rib.material_override = _skin
		rib.position = Vector3(0, 0.25 + i * 0.13, 0.02)
		_spine.add_child(rib)
	_neck = Node3D.new()
	_neck.position = Vector3(0, 0.82, 0.02)
	_spine.add_child(_neck)
	_limb(_neck, Vector3(0, 0.14, 0), 0.05, 0.34)
	_head = Node3D.new()
	_head.position = Vector3(0, 0.34, 0)
	_neck.add_child(_head)
	# Head: elongated, smooth, no eyes - only shallow pits where ears would be.
	var skull := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.13
	sm.height = 0.36
	skull.mesh = sm
	skull.material_override = _skin
	skull.position = Vector3(0, 0.1, 0.02)
	_head.add_child(skull)
	var dark := StandardMaterial3D.new()
	dark.albedo_color = Color(0.03, 0.02, 0.02)
	dark.roughness = 1.0
	for s: float in [-1.0, 1.0]:
		var ear := MeshInstance3D.new()
		var em := SphereMesh.new()
		em.radius = 0.055
		em.height = 0.11
		ear.mesh = em
		ear.material_override = dark
		ear.position = Vector3(0.115 * s, 0.1, 0.0)
		ear.scale = Vector3(0.5, 1.4, 1.0)
		_head.add_child(ear)
	var mouth := MeshInstance3D.new()
	var mm := BoxMesh.new()
	mm.size = Vector3(0.09, 0.14, 0.03)
	mouth.mesh = mm
	mouth.material_override = dark
	mouth.position = Vector3(0, 0.0, 0.125)
	_head.add_child(mouth)
	for s: float in [-1.0, 1.0]:
		var shoulder := Node3D.new()
		shoulder.position = Vector3(0.2 * s, 0.74, 0)
		_spine.add_child(shoulder)
		_limb(shoulder, Vector3(0, -0.36, 0), 0.04, 0.76)
		var elbow := Node3D.new()
		elbow.position = Vector3(0, -0.72, 0)
		shoulder.add_child(elbow)
		_limb(elbow, Vector3(0, -0.42, 0), 0.032, 0.88)   # forearms reach past the knees
		for f in 3:
			var finger := _limb(elbow, Vector3((f - 1) * 0.03, -0.95, 0.01), 0.011, 0.26)
			finger.rotation.z = (f - 1) * 0.12
		_arms.append(shoulder)
		_forearms.append(elbow)
		var hip := Node3D.new()
		hip.position = Vector3(0.1 * s, 1.28, 0)
		_root.add_child(hip)
		_limb(hip, Vector3(0, -0.34, 0), 0.055, 0.72)
		var knee := Node3D.new()
		knee.position = Vector3(0, -0.66, 0)
		hip.add_child(knee)
		_limb(knee, Vector3(0, -0.31, 0), 0.04, 0.66)
		_legs.append(hip)
		_shins.append(knee)
	# Faint cold glow so the silhouette reads at the edge of the flashlight.
	var glow := OmniLight3D.new()
	glow.light_color = Color(0.5, 0.65, 0.7)
	glow.light_energy = 0.12
	glow.omni_range = 3.0
	glow.position = Vector3(0, 1.8, 0.3)
	add_child(glow)
	visible = false


func _limb(parent: Node3D, pos: Vector3, radius: float, height: float) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var cm := CapsuleMesh.new()
	cm.radius = radius
	cm.height = height
	cm.radial_segments = 10
	cm.rings = 4
	mi.mesh = cm
	mi.material_override = _skin
	mi.position = pos
	parent.add_child(mi)
	return mi


func push(pos: Vector3, yaw: float, state: int, p_speed: float) -> void:
	if not _have or not visible:
		global_position = pos
		rotation.y = yaw
		AudioManager.start_loop_3d(&"listener_breath", &"listener_breath_loop", pos, -4.0, 22.0)
	_have = true
	visible = true
	_target_pos = pos
	_target_yaw = yaw
	ai_state = state
	speed = p_speed
	if state != _prev_state:
		if state == ListenerAI.State.LISTEN:
			AudioManager.play_3d(&"listener_alert", pos + Vector3.UP * 1.8, -2.0)
		elif state == ListenerAI.State.HUNT:
			AudioManager.play_variant_3d(&"listener_vocal", 4, pos + Vector3.UP * 1.8, 2.0)
			AudioManager.start_loop_3d(&"listener_hunt", &"listener_hunt_loop", pos, -3.0, 30.0)
		if _prev_state == ListenerAI.State.HUNT:
			AudioManager.stop_loop(&"listener_hunt", 1.0)
		_prev_state = state


func hide_now() -> void:
	if visible:
		AudioManager.stop_loop(&"listener_breath", 1.0)
		AudioManager.stop_loop(&"listener_hunt", 1.0)
	visible = false
	_have = false


func _process(delta: float) -> void:
	if not visible:
		return
	_t += delta
	var k := 1.0 - exp(-12.0 * delta)
	var before := global_position
	global_position = global_position.lerp(_target_pos, k)
	rotation.y = lerp_angle(rotation.y, _target_yaw, k)
	var v := before.distance_to(global_position) / maxf(delta, 0.0001)
	AudioManager.move_loop(&"listener_breath", global_position + Vector3.UP * 1.8)
	AudioManager.move_loop(&"listener_hunt", global_position + Vector3.UP * 1.5)

	# Gait: long, slightly out-of-phase strides; footfalls trigger wet steps.
	_stride += delta * v * 1.25
	var swing := clampf(v * 0.22, 0.0, 0.85)
	for i in 2:
		var ph := _stride + PI * i + (0.35 if i == 1 else 0.0)
		_legs[i].rotation.x = sin(ph) * swing
		_shins[i].rotation.x = maxf(0.0, -cos(ph)) * swing * 1.3
		_arms[i].rotation.x = -sin(ph) * swing * 0.5 + 0.12
		_arms[i].rotation.z = (0.1 if i == 0 else -0.1) + sin(_t * 0.7 + i) * 0.03
		_forearms[i].rotation.x = -0.2 - absf(sin(ph)) * swing * 0.4
	var side := int(floor(_stride / PI)) % 2
	if side != _step_side and v > 0.3:
		_step_side = side
		AudioManager.play_variant_3d(&"listener_step", 4, global_position, -3.0 + minf(v, 5.0))

	# Posture by state: hunched and swaying when idle, craned when listening, low when hunting.
	var lean := 0.22
	var head_tilt := sin(_t * 0.45) * 0.25
	var head_turn := sin(_t * 0.3) * 0.5
	match ai_state:
		ListenerAI.State.LISTEN:
			lean = 0.05
			head_tilt = 0.55 * signf(sin(_t * 0.2) + 0.01)   # ear turned to the sound
			head_turn = sin(_t * 11.0) * 0.04                 # tiny tremor, otherwise frozen
		ListenerAI.State.SEARCH:
			head_turn = sin(_t * 1.6) * 1.1
			head_tilt = sin(_t * 2.3) * 0.35
		ListenerAI.State.HUNT:
			lean = 0.55
			head_turn = sin(_t * 9.0) * 0.12
		ListenerAI.State.ATTACK:
			lean = 0.75
			for i in 2:
				_arms[i].rotation.x = -1.9 + sin(_t * 30.0) * 0.1
				_forearms[i].rotation.x = -0.3
	_spine.rotation.x = lerpf(_spine.rotation.x, lean + sin(_t * 1.1) * 0.03, k)
	_spine.rotation.z = sin(_t * 0.8) * 0.04
	_neck.rotation.x = lerpf(_neck.rotation.x, -lean * 0.6, k)
	_head.rotation.z = lerpf(_head.rotation.z, head_tilt, k * 0.6)
	_head.rotation.y = lerpf(_head.rotation.y, head_turn, k * 0.6)
	_root.position.y = -absf(sin(_stride)) * 0.04 * swing

	_vocal_timer -= delta
	if _vocal_timer <= 0.0:
		_vocal_timer = randf_range(9.0, 22.0)
		if ai_state != ListenerAI.State.LISTEN:
			AudioManager.play_variant_3d(&"listener_vocal", 4, global_position + Vector3.UP * 1.8, -8.0)
