class_name FacilityMaterials
extends RefCounted
## Procedural, texture-file-free materials for the facility shell (clients only).
## Keys: "floor_<surface>", "wall_<zone>", "ceiling". Everything is world-triplanar
## so generated geometry needs no UVs.

static var _cache: Dictionary = {}
static var _noise_cache: Dictionary = {}

const WALL_TINT := {
	"exterior": Color(0.22, 0.24, 0.27),
	"entrance": Color(0.36, 0.37, 0.33),
	"admin": Color(0.27, 0.33, 0.31),
	"research": Color(0.24, 0.29, 0.33),
	"signal": Color(0.22, 0.26, 0.27),
	"chamber": Color(0.17, 0.19, 0.21),
	"door": Color(0.2, 0.21, 0.21),
}
const FLOOR_TINT := {
	"concrete": Color(0.3, 0.3, 0.29),
	"metal": Color(0.25, 0.27, 0.29),
	"grate": Color(0.17, 0.18, 0.18),
	"gravel": Color(0.2, 0.19, 0.17),
	"rubber": Color(0.13, 0.16, 0.16),
}


static func _noise_tex(seed_v: int, freq: float, as_normal: bool) -> NoiseTexture2D:
	var key := "%d_%f_%s" % [seed_v, freq, as_normal]
	if _noise_cache.has(key):
		return _noise_cache[key]
	var n := FastNoiseLite.new()
	n.seed = seed_v
	n.frequency = freq
	n.fractal_octaves = 4
	var t := NoiseTexture2D.new()
	t.width = 512
	t.height = 512
	t.seamless = true
	t.noise = n
	t.as_normal_map = as_normal
	t.bump_strength = 6.0
	t.generate_mipmaps = true
	_noise_cache[key] = t
	return t


static func get_material(key: String) -> StandardMaterial3D:
	if _cache.has(key):
		return _cache[key]
	var m := StandardMaterial3D.new()
	m.uv1_triplanar = true
	m.uv1_world_triplanar = true
	m.uv1_scale = Vector3(0.22, 0.22, 0.22)
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.albedo_texture = _noise_tex(11, 0.012, false)
	m.normal_enabled = true
	m.normal_texture = _noise_tex(23, 0.03, true)
	m.normal_scale = 0.6
	m.roughness = 0.85
	if key.begins_with("floor_"):
		var surf := key.trim_prefix("floor_")
		m.albedo_color = (FLOOR_TINT.get(surf, Color(0.3, 0.3, 0.3)) as Color) * 2.0
		match surf:
			"metal":
				m.metallic = 0.75
				m.roughness = 0.45
			"grate":
				m.metallic = 0.85
				m.roughness = 0.5
				m.uv1_scale = Vector3(1.5, 1.5, 1.5)
				m.normal_scale = 1.6
			"gravel":
				m.uv1_scale = Vector3(1.2, 1.2, 1.2)
				m.normal_scale = 1.8
				m.roughness = 1.0
			"rubber":
				m.roughness = 0.95
				m.normal_scale = 0.2
	elif key.begins_with("wall_"):
		m.albedo_color = (WALL_TINT.get(key.trim_prefix("wall_"), Color(0.3, 0.3, 0.3)) as Color) * 2.0
		if key == "wall_door":
			m.metallic = 0.6
			m.roughness = 0.55
	else:
		m.albedo_color = Color(0.3, 0.3, 0.3)
	_cache[key] = m
	return m
