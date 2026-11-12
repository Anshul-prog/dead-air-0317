extends Control
## Cheap 3D vista behind the menus: a rainy surface yard at night, a failing
## floodlight, a blinking mast and a slow camera drift. Pure decoration.

var _cam: Camera3D
var _lamp: OmniLight3D
var _lamp_mesh: MeshInstance3D
var _lamp_mat: StandardMaterial3D
var _mast_mat: StandardMaterial3D
var _t := 0.0


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var svc := SubViewportContainer.new()
	svc.stretch = true
	svc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	svc.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(svc)
	var vp := SubViewport.new()
	vp.own_world_3d = true
	vp.handle_input_locally = false
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	svc.add_child(vp)
	_build_scene(vp)


func _mat(c: Color, rough: float = 0.9, metal: float = 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	m.metallic = metal
	return m


func _box(parent: Node, pos: Vector3, size: Vector3, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = mat
	mi.position = pos
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi


func _build_scene(vp: SubViewport) -> void:
	var root := Node3D.new()
	vp.add_child(root)
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.015, 0.025, 0.045)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.3, 0.4, 0.55)
	env.ambient_light_energy = 0.45
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.glow_enabled = true
	env.glow_intensity = 0.9
	env.glow_bloom = 0.1
	env.fog_enabled = true
	env.fog_light_color = Color(0.05, 0.08, 0.12)
	env.fog_density = 0.035
	var we := WorldEnvironment.new()
	we.environment = env
	root.add_child(we)

	# Wet ground with a faint sheen.
	var ground := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(120, 120)
	ground.mesh = pm
	ground.material_override = _mat(Color(0.05, 0.06, 0.07), 0.12, 0.1)
	root.add_child(ground)

	# Facility block with a recessed door, a stripe and a stack.
	var wall := _mat(Color(0.1, 0.12, 0.14), 0.95)
	_box(root, Vector3(0, 4, -34), Vector3(34, 8, 10), wall)
	_box(root, Vector3(-9, 6, -37), Vector3(10, 12, 8), wall)
	_box(root, Vector3(0, 1.4, -28.9), Vector3(3.2, 2.8, 0.4), _mat(Color(0.01, 0.01, 0.015)))
	_box(root, Vector3(0, 3.2, -28.8), Vector3(5.0, 0.4, 0.6), _mat(Color(0.12, 0.13, 0.14), 0.7, 0.4))
	_box(root, Vector3(11, 5.2, -28.9), Vector3(10, 0.25, 0.1), _mat(Color(0.35, 0.04, 0.03)))
	var win := StandardMaterial3D.new()
	win.albedo_color = Color(0.1, 0.5, 0.45)
	win.emission_enabled = true
	win.emission = Color(0.1, 0.5, 0.45)
	win.emission_energy_multiplier = 0.9
	_box(root, Vector3(-7, 2.2, -28.9), Vector3(1.4, 0.5, 0.05), win)

	# Radio mast with a blinking beacon.
	var mast := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.1
	cm.bottom_radius = 0.25
	cm.height = 34.0
	mast.mesh = cm
	mast.material_override = _mat(Color(0.05, 0.05, 0.06), 0.6, 0.5)
	mast.position = Vector3(16, 17, -33)
	root.add_child(mast)
	_mast_mat = StandardMaterial3D.new()
	_mast_mat.emission_enabled = true
	_mast_mat.emission = Color(1.0, 0.1, 0.05)
	_mast_mat.albedo_color = Color(1.0, 0.1, 0.05)
	_box(root, Vector3(16, 34.1, -33), Vector3(0.4, 0.4, 0.4), _mast_mat)

	# Perimeter fence: posts and rails.
	var fence := _mat(Color(0.07, 0.08, 0.09), 0.6, 0.6)
	for i in 31:
		var x := -22.0 + 1.5 * i
		_box(root, Vector3(x, 1.2, -14), Vector3(0.08, 2.4, 0.08), fence)
		for k in 3:
			_box(root, Vector3(x + 0.75, 0.35 + 0.65 * k, -14), Vector3(1.5, 0.03, 0.03), fence)
		_box(root, Vector3(x, 2.5, -13.8), Vector3(0.05, 0.05, 0.6), fence)
	# Floodlight on a pole: the failing light.
	_box(root, Vector3(6, 3.5, -9), Vector3(0.14, 7.0, 0.14), fence)
	_lamp_mat = StandardMaterial3D.new()
	_lamp_mat.emission_enabled = true
	_lamp_mat.albedo_color = Color(1.0, 0.9, 0.7)
	_lamp_mat.emission = Color(1.0, 0.85, 0.6)
	_lamp_mat.emission_energy_multiplier = 4.0
	_lamp_mesh = _box(root, Vector3(6, 6.9, -8.8), Vector3(0.7, 0.12, 0.35), _lamp_mat)
	_lamp = OmniLight3D.new()
	_lamp.position = Vector3(6, 6.4, -8.8)
	_lamp.light_color = Color(1.0, 0.82, 0.6)
	_lamp.light_energy = 3.0
	_lamp.omni_range = 22.0
	root.add_child(_lamp)
	# Cold fill so the building edge reads.
	var fill := OmniLight3D.new()
	fill.position = Vector3(-6, 5, -22)
	fill.light_color = Color(0.3, 0.5, 0.8)
	fill.light_energy = 1.6
	fill.omni_range = 30.0
	root.add_child(fill)

	# Rain around the camera.
	var rain := GPUParticles3D.new()
	rain.amount = 1400
	rain.lifetime = 0.8
	rain.position = Vector3(0, 9, -10)
	rain.visibility_aabb = AABB(Vector3(-30, -14, -30), Vector3(60, 28, 60))
	var rm := ParticleProcessMaterial.new()
	rm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	rm.emission_box_extents = Vector3(22, 0.1, 18)
	rm.direction = Vector3(0.12, -1, 0)
	rm.spread = 2.0
	rm.initial_velocity_min = 18.0
	rm.initial_velocity_max = 22.0
	rm.gravity = Vector3.ZERO
	rain.process_material = rm
	var streak := BoxMesh.new()
	streak.size = Vector3(0.006, 0.45, 0.006)
	var smat := StandardMaterial3D.new()
	smat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	smat.albedo_color = Color(0.6, 0.72, 0.9, 0.35)
	smat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	streak.material = smat
	rain.draw_pass_1 = streak
	root.add_child(rain)

	_cam = Camera3D.new()
	_cam.fov = 58.0
	_cam.position = Vector3(0, 1.7, 2)
	root.add_child(_cam)
	_cam.make_current()


func _process(delta: float) -> void:
	_t += delta
	if _cam == null:
		return
	_cam.position = Vector3(sin(_t * 0.05) * 3.5, 1.7 + sin(_t * 0.11) * 0.08, 2.0 + cos(_t * 0.04) * 1.2)
	_cam.rotation = Vector3(deg_to_rad(-1.0), deg_to_rad(sin(_t * 0.045) * 7.0 - 10.0), 0.0)
	# Failing light: mostly steady, with bursts of stutter and dropouts.
	var n := sin(_t * 17.0) * sin(_t * 5.3) * sin(_t * 41.0 + 1.3)
	var burst := sin(_t * 0.37) > 0.82
	var on := not (burst and n > 0.0) and fmod(_t, 13.0) > 0.6
	var e := 1.0 if on else 0.08
	_lamp.light_energy = 3.0 * e
	_lamp_mat.emission_energy_multiplier = 4.0 * e
	_mast_mat.emission_energy_multiplier = 3.0 if fmod(_t, 2.0) < 0.25 else 0.0
