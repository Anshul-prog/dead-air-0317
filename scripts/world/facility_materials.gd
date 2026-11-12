class_name FacilityMaterials
extends RefCounted
## Procedural, texture-file-free materials for the facility shell (clients only).
## Keys: "floor_<surface>", "wall_<zone>", "ceiling". Everything is world-triplanar
## (assets/shaders/shell.gdshader) so generated geometry needs no UVs.

static var _cache: Dictionary = {}
static var _shader: Shader

# base = upper wall paint, low = darker lower band, stripe = accent line above the band.
const WALL := {
	"exterior": {"base": Color(0.2, 0.23, 0.27), "low": Color(0.14, 0.15, 0.18), "stripe": Color(0.5, 0.08, 0.06), "amt": 0.0},
	"entrance": {"base": Color(0.27, 0.33, 0.29), "low": Color(0.17, 0.22, 0.20), "stripe": Color(0.55, 0.07, 0.05), "amt": 0.6},
	"admin": {"base": Color(0.2, 0.32, 0.32), "low": Color(0.12, 0.20, 0.21), "stripe": Color(0.6, 0.42, 0.14), "amt": 0.0},
	"research": {"base": Color(0.21, 0.27, 0.36), "low": Color(0.12, 0.15, 0.22), "stripe": Color(0.5, 0.07, 0.05), "amt": 0.5},
	"signal": {"base": Color(0.28, 0.3, 0.31), "low": Color(0.15, 0.17, 0.18), "stripe": Color(0.65, 0.08, 0.06), "amt": 1.0},
	"chamber": {"base": Color(0.14, 0.16, 0.2), "low": Color(0.09, 0.11, 0.14), "stripe": Color(0.7, 0.07, 0.05), "amt": 1.0},
}
const FLOOR := {
	"concrete": {"kind": 0, "base": Color(0.3, 0.3, 0.3)},
	"metal": {"kind": 2, "base": Color(0.24, 0.27, 0.29)},
	"grate": {"kind": 3, "base": Color(0.3, 0.32, 0.32)},
	"gravel": {"kind": 4, "base": Color(0.24, 0.23, 0.21)},
	"rubber": {"kind": 5, "base": Color(0.14, 0.18, 0.18)},
}


static func get_material(key: String) -> Material:
	if _cache.has(key):
		return _cache[key]
	if _shader == null:
		_shader = load("res://assets/shaders/shell.gdshader") as Shader
	var m := ShaderMaterial.new()
	m.shader = _shader
	m.set_shader_parameter("seed", float(key.hash() % 97) * 0.13)
	if key.begins_with("floor_"):
		var f: Dictionary = FLOOR.get(key.trim_prefix("floor_"), FLOOR["concrete"])
		m.set_shader_parameter("kind", int(f.kind))
		m.set_shader_parameter("base_color", f.base)
	elif key == "wall_door":
		m.set_shader_parameter("kind", 2)
		m.set_shader_parameter("base_color", Color(0.2, 0.22, 0.22))
	elif key.begins_with("wall_"):
		var w: Dictionary = WALL.get(key.trim_prefix("wall_"), WALL["exterior"])
		m.set_shader_parameter("kind", 1)
		m.set_shader_parameter("base_color", w.base)
		m.set_shader_parameter("low_color", w.low)
		m.set_shader_parameter("stripe_color", w.stripe)
		m.set_shader_parameter("stripe_amount", float(w.amt))
	elif key == "ceiling":
		m.set_shader_parameter("kind", 6)
		m.set_shader_parameter("base_color", Color(0.19, 0.2, 0.2))
	else:
		m.set_shader_parameter("kind", 0)
		m.set_shader_parameter("base_color", Color(0.28, 0.28, 0.28))
	_cache[key] = m
	return m
