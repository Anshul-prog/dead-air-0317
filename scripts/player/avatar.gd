class_name Avatar
extends Node3D
## A teammate as seen by other players: interpolated from server snapshots.
## Built from primitives; the armband colour is the equipment role.

var slot := -1
var data: Dictionary = {}
var _target_pos := Vector3.ZERO
var _target_yaw := 0.0
var _pitch := 0.0
var _flags := 0
var _body: Node3D
var _torso: MeshInstance3D
var _head: MeshInstance3D
var _band: MeshInstance3D
var _light: SpotLight3D
var _label: Label3D
var _hit: StaticBody3D
var _have_target := false
var _walk_t := 0.0
var _legs: Array[MeshInstance3D] = []


func setup(p_slot: int, p_data: Dictionary) -> void:
	slot = p_slot
	_body = Node3D.new()
	add_child(_body)
	var suit := StandardMaterial3D.new()
	suit.albedo_color = Color(0.22, 0.26, 0.3)
	suit.roughness = 0.9
	_torso = _part(CapsuleMesh.new(), Vector3(0, 1.15, 0), suit)
	(_torso.mesh as CapsuleMesh).radius = 0.24
	(_torso.mesh as CapsuleMesh).height = 0.8
	_head = _part(SphereMesh.new(), Vector3(0, 1.68, 0), suit)
	(_head.mesh as SphereMesh).radius = 0.14
	(_head.mesh as SphereMesh).height = 0.28
	for s: float in [-1.0, 1.0]:
		var leg := _part(CapsuleMesh.new(), Vector3(0.12 * s, 0.42, 0), suit)
		(leg.mesh as CapsuleMesh).radius = 0.1
		(leg.mesh as CapsuleMesh).height = 0.84
		_legs.append(leg)
		var arm := _part(CapsuleMesh.new(), Vector3(0.32 * s, 1.1, 0), suit)
		(arm.mesh as CapsuleMesh).radius = 0.075
		(arm.mesh as CapsuleMesh).height = 0.7
	var band_mat := StandardMaterial3D.new()
	band_mat.emission_enabled = true
	band_mat.emission_energy_multiplier = 0.7
	_band = _part(BoxMesh.new(), Vector3(0.33, 1.3, 0), band_mat)
	(_band.mesh as BoxMesh).size = Vector3(0.18, 0.1, 0.18)
	_light = SpotLight3D.new()
	_light.spot_range = 18.0
	_light.spot_angle = 28.0
	_light.light_energy = 3.5
	_light.light_color = Color(1.0, 0.94, 0.82)
	_light.shadow_enabled = false
	_light.position = Vector3(0.25, 1.4, 0.2)
	_body.add_child(_light)
	_label = Label3D.new()
	_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_label.no_depth_test = true
	_label.fixed_size = true
	_label.pixel_size = 0.0012
	_label.font_size = 28
	_label.outline_size = 6
	_label.modulate = Color(0.85, 0.9, 0.9, 0.85)
	_label.position = Vector3(0, 2.05, 0)
	add_child(_label)
	# Pick volume so teammates can be targeted for revives.
	_hit = StaticBody3D.new()
	_hit.collision_layer = Config.L_INTERACT
	_hit.collision_mask = 0
	_hit.set_meta(&"avatar_slot", slot)
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(0.8, 1.8, 0.8)
	cs.shape = box
	cs.position.y = 0.9
	_hit.add_child(cs)
	add_child(_hit)
	apply_data(p_data)
	if p_data.has("pos"):
		global_position = p_data.pos
		_target_pos = p_data.pos
		_have_target = true


func _part(mesh: Mesh, pos: Vector3, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.position = pos
	mi.material_override = mat
	_body.add_child(mi)
	return mi


func apply_data(d: Dictionary) -> void:
	data = d
	var col: Color = Config.ROLE_COLORS[clampi(int(d.get("role", 0)), 0, 3)]
	var bm: StandardMaterial3D = _band.material_override
	bm.albedo_color = col
	bm.emission = col
	var st := int(d.get("state", 0))
	var suffix := ""
	match st:
		Config.PState.DOWNED, Config.PState.BEING_REVIVED:
			suffix = "  [DOWN]"
		Config.PState.DISCONNECTED:
			suffix = "  [NO SIGNAL]"
	_label.text = String(d.get("name", "")) + suffix
	_label.modulate = Color(0.95, 0.35, 0.3, 0.95) if suffix == "  [DOWN]" else Color(0.85, 0.9, 0.9, 0.85)
	var gone := st == Config.PState.ELIMINATED or st == Config.PState.SPECTATING
	var hidden := String(d.get("hidden", "")) != ""
	visible = not gone and not hidden
	(_hit.get_child(0) as CollisionShape3D).set_deferred(&"disabled", gone or hidden)


func push(pos: Vector3, yaw: float, pitch: float, flags: int) -> void:
	if not _have_target:
		global_position = pos
	_have_target = true
	_target_pos = pos
	_target_yaw = yaw
	_pitch = pitch
	_flags = flags


func _process(delta: float) -> void:
	if not _have_target:
		return
	var prev := global_position
	var k := 1.0 - exp(-14.0 * delta)
	if global_position.distance_to(_target_pos) > 6.0:
		global_position = _target_pos   # teleport / checkpoint
	else:
		global_position = global_position.lerp(_target_pos, k)
	rotation.y = lerp_angle(rotation.y, _target_yaw, k)
	var st := int(data.get("state", 0))
	var down := st == Config.PState.DOWNED or st == Config.PState.BEING_REVIVED
	var crouch := _flags & Config.MF_CROUCH != 0
	# Pose: lying when down, compressed when crouching.
	var target_rot := -PI * 0.5 if down else 0.0
	_body.rotation.x = lerp_angle(_body.rotation.x, target_rot, k)
	_body.position.y = lerpf(_body.position.y, 0.25 if down else 0.0, k)
	_body.scale.y = lerpf(_body.scale.y, 0.68 if (crouch and not down) else 1.0, k)
	var speed := prev.distance_to(global_position) / maxf(delta, 0.0001)
	_walk_t += delta * speed * 2.2
	for i in 2:
		_legs[i].rotation.x = sin(_walk_t + PI * i) * clampf(speed * 0.14, 0.0, 0.6)
	_light.visible = (_flags & Config.MF_LIGHT != 0) and not down and st != Config.PState.DISCONNECTED
	_light.rotation = Vector3(_pitch, PI, 0)
