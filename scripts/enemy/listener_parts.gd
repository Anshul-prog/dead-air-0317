class_name ListenerParts
extends RefCounted
## Mesh and material helpers for ListenerVisual. All geometry is procedural:
## profiles of (y, radius_x, radius_z, z_offset) are lathed into smooth, indexed meshes.

static var _noise: NoiseTexture3D
static var _shader: Shader


static func _get_noise() -> NoiseTexture3D:
	if _noise == null:
		var n := FastNoiseLite.new()
		n.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
		n.frequency = 0.04
		n.fractal_octaves = 3
		n.seed = 317
		_noise = NoiseTexture3D.new()
		_noise.noise = n
		_noise.width = 48
		_noise.height = 48
		_noise.depth = 48
		_noise.seamless = true
	return _noise


static func skin_material(thin := 0.0, dark := false, ribs := 0.0, eye := 0.0, tint := 1.0) -> ShaderMaterial:
	if _shader == null:
		_shader = load("res://assets/shaders/listener_skin.gdshader") as Shader
	var m := ShaderMaterial.new()
	m.shader = _shader
	m.set_shader_parameter("noise_tex", _get_noise())
	m.set_shader_parameter("thin", thin)
	m.set_shader_parameter("dark", 1.0 if dark else 0.0)
	m.set_shader_parameter("ribs", ribs)
	m.set_shader_parameter("eye_dent", eye)
	m.set_shader_parameter("tint", tint)
	return m


## Smooth lathe around the Y axis. `profile` items are Vector4(y, rx, rz, z_offset).
## `down` mirrors the result so it hangs along -Y.
static func lathe(profile: Array, sides := 10, down := false) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var sgn := -1.0 if down else 1.0
	var rings := profile.size()
	for i in rings:
		var p: Vector4 = profile[i]
		for j in sides:
			var a := TAU * float(j) / float(sides)
			st.add_vertex(Vector3(sin(a) * p.y, p.x * sgn, cos(a) * p.z + p.w))
	for i in rings - 1:
		for j in sides:
			var a0 := i * sides + j
			var b0 := i * sides + (j + 1) % sides
			var c0 := (i + 1) * sides + j
			var d0 := (i + 1) * sides + (j + 1) % sides
			if down:
				st.add_index(a0); st.add_index(b0); st.add_index(c0)
				st.add_index(b0); st.add_index(d0); st.add_index(c0)
			else:
				st.add_index(a0); st.add_index(c0); st.add_index(b0)
				st.add_index(b0); st.add_index(c0); st.add_index(d0)
	st.generate_normals()
	return st.commit()


## Tapered limb along +Y from 0 to `length`, with hemispherical ends overlapping the joints.
## xs / zs stretch the cross-section; `bulge` swells the middle; `ribs` adds ridges.
static func limb_profile(length: float, r0: float, r1: float, xs := 1.0, zs := 1.0, bulge := 0.0,
		steps := 6, ribs := 0, rib_h := 0.0, zoff := 0.0) -> Array:
	var prof: Array = []
	for k in 4:                                           # start cap
		var th := PI * 0.5 * (1.0 - float(k) / 4.0)
		prof.append(Vector4(-r0 * sin(th), r0 * cos(th) * xs + 0.0005, r0 * cos(th) * zs + 0.0005, zoff))
	var total := steps + 1
	for k in total:
		var t := float(k) / float(steps)
		var r := lerpf(r0, r1, t) + bulge * sin(t * PI)
		if ribs > 0:
			# ridges: narrow bumps at evenly spaced positions
			var f := fposmod(t * float(ribs) + 0.5, 1.0) - 0.5
			r += rib_h * exp(-f * f * 60.0)
		prof.append(Vector4(t * length, r * xs, r * zs, zoff))
	for k in 1 + 3:                                       # end cap
		var th2 := PI * 0.5 * float(k + 1) / 4.0
		prof.append(Vector4(length + r1 * sin(th2), r1 * cos(th2) * xs + 0.0005, r1 * cos(th2) * zs + 0.0005, zoff))
	return prof


static func limb_mesh(length: float, r0: float, r1: float, xs := 1.0, zs := 1.0, bulge := 0.0,
		steps := 6, sides := 8, down := false, ribs := 0, rib_h := 0.0, zoff := 0.0) -> ArrayMesh:
	return lathe(limb_profile(length, r0, r1, xs, zs, bulge, steps, ribs, rib_h, zoff), sides, down)


static func add_mesh(parent: Node3D, mesh: Mesh, mat: Material, pos := Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	parent.add_child(mi)
	return mi


## A mesh instance whose +Y axis runs from a to b (used for collarbones etc.).
static func add_between(parent: Node3D, a: Vector3, b: Vector3, r0: float, r1: float, mat: Material, xs := 1.0, zs := 1.0) -> MeshInstance3D:
	var d := b - a
	var mi := add_mesh(parent, limb_mesh(d.length(), r0, r1, xs, zs, 0.0, 3, 6), mat, a)
	mi.basis = Basis(Quaternion(Vector3.UP, d.normalized()))
	return mi


## Smooth (cubic) subdivision of a profile so shader displacement has vertices to move.
static func subdivide(profile: Array, k: int) -> Array:
	var out: Array = []
	var n := profile.size()
	for i in n - 1:
		var a: Vector4 = profile[maxi(i - 1, 0)]
		var b: Vector4 = profile[i]
		var c: Vector4 = profile[i + 1]
		var d: Vector4 = profile[mini(i + 2, n - 1)]
		for j in k:
			var q := b.cubic_interpolate(c, a, d, float(j) / float(k))
			q.y = maxf(q.y, 0.001)
			q.z = maxf(q.z, 0.001)
			out.append(q)
	out.append(profile[n - 1])
	return out


static func skull_mesh() -> ArrayMesh:
	# y, rx, rz, z_offset. Long, narrow, gaunt: flat face, cranium swept back, narrow jaw.
	var p: Array = [
		Vector4(-0.040, 0.002, 0.002, 0.014),
		Vector4(-0.030, 0.012, 0.016, 0.014),
		Vector4(0.000, 0.024, 0.032, 0.012),
		Vector4(0.040, 0.034, 0.046, 0.008),
		Vector4(0.090, 0.042, 0.058, 0.002),
		Vector4(0.150, 0.048, 0.068, -0.008),
		Vector4(0.220, 0.054, 0.078, -0.022),
		Vector4(0.300, 0.055, 0.082, -0.040),
		Vector4(0.370, 0.050, 0.078, -0.058),
		Vector4(0.430, 0.038, 0.062, -0.074),
		Vector4(0.470, 0.018, 0.036, -0.084),
		Vector4(0.490, 0.002, 0.005, -0.088),
	]
	return lathe(subdivide(p, 3), 20, false)


static func ear_mesh() -> ArrayMesh:
	# Hollow flared funnel opening along +Y. rx is the (later vertical) long axis.
	var outer: Array = [
		Vector4(-0.01, 0.002, 0.002, 0.0),
		Vector4(0.0, 0.02, 0.014, 0.0),
		Vector4(0.03, 0.034, 0.022, 0.0),
		Vector4(0.06, 0.056, 0.034, 0.0),
		Vector4(0.088, 0.088, 0.048, 0.0),
		Vector4(0.1, 0.095, 0.05, 0.0),
		Vector4(0.098, 0.082, 0.042, 0.0),
		Vector4(0.08, 0.066, 0.034, 0.0),
		Vector4(0.05, 0.04, 0.02, 0.0),
		Vector4(0.025, 0.018, 0.01, 0.0),
		Vector4(0.02, 0.002, 0.001, 0.0),
	]
	return lathe(outer, 12, false)
