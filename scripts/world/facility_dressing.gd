extends Node3D
## Client-only set dressing for Northline-9. Everything here is derived from
## FacilityMap data at build time (no hard-coded coordinates), is deterministic,
## has NO colliders, and all repeated props go through MultiMesh batches.
## Also owns the outdoor-only moon light + rain and the indoor dust motes.

const KINDS := [
	["server", "server"], ["processing", "server"], ["archive", "archive"], ["laborator", "lab"],
	["gallery", "chamber"], ["observation", "observation"], ["relay", "relay"],
	["monitoring", "control"], ["control", "control"], ["chamber", "chamber"],
	["generator", "generator"], ["electrical", "electrical"], ["security", "security"],
	["lift", "lift"], ["office", "office"], ["reception", "reception"], ["storage", "storage"],
	["corridor", "corridor"], ["passage", "corridor"], ["concourse", "corridor"],
]
const WALL_PROPS := {
	"corridor": ["conduit", "vent", "panel", "cabletray", "sign", "bulletin", "stripe", "pipebundle", "none", "none"],
	"office": ["desk", "desk", "cabinet", "bulletin", "shelf", "drawing", "coat", "none"],
	"storage": ["shelf", "shelf", "crate", "crate", "cabinet", "none"],
	"electrical": ["elec", "elec", "transformer", "conduit", "panel", "sign", "pipebundle"],
	"generator": ["genunit", "elec", "pipebundle", "barrel", "crate", "sign", "conduit"],
	"reception": ["counter", "bench", "bulletin", "cabinet", "coat", "drawing", "sign", "vent", "none"],
	"security": ["locker", "console", "panel", "sign", "stripe", "coat", "bulletin"],
	"lift": ["liftpanel", "stripe", "panel", "vent", "sign"],
	"lab": ["foam", "foam", "bench", "bench", "elec", "sign", "panel"],
	"archive": ["reels", "reels", "shelf", "reels", "cabinet", "bulletin", "none"],
	"server": ["rack", "rack", "rack", "rack", "panel", "conduit", "vent"],
	"observation": ["glass", "glass", "console", "panel", "bench", "foam", "sign"],
	"control": ["console", "console", "rack", "panel", "bulletin", "sign", "vent"],
	"relay": ["transformer", "elec", "elec", "pipebundle", "pillar", "barrel", "conduit", "sign"],
	"chamber": ["pillar", "pillar", "panel", "cabletray", "vent", "stripe", "sign"],
	"yard": ["barrel", "crate", "jersey", "jersey", "fence", "fence", "fence", "none"],
	"generic": ["conduit", "vent", "panel", "cabinet", "crate", "sign", "none"],
}
const SHALLOW := ["conduit", "vent", "panel", "cabletray", "sign", "bulletin", "stripe", "pipebundle", "foam", "liftpanel", "fence", "coat", "drawing", "glass"]
const SIGN_TEXT := {
	"electrical": ["HIGH VOLTAGE", "DANGER 480V", "LOCK OUT"], "generator": ["DANGER 480V", "NO NAKED FLAME", "EAR PROTECTION"],
	"lab": ["QUIET", "TEST IN PROGRESS", "NO ENTRY"], "server": ["NO FOOD OR DRINK", "RESTRICTED"],
	"security": ["AUTHORISED ONLY", "SIGN IN"], "corridor": ["EXIT", "NO ENTRY", "WATCH STEP"],
	"generic": ["CAUTION", "AUTHORISED ONLY", "EXIT"],
}

const C_METAL := Color(0.17, 0.19, 0.2)
const C_DARK := Color(0.06, 0.07, 0.08)
const C_GREY := Color(0.3, 0.32, 0.32)
const C_GREEN := Color(0.18, 0.27, 0.21)
const C_TEAL := Color(0.15, 0.28, 0.29)
const C_BLUE := Color(0.18, 0.23, 0.33)
const C_RED := Color(0.36, 0.05, 0.04)
const C_AMBER := Color(0.62, 0.4, 0.1)
const C_WOOD := Color(0.27, 0.2, 0.13)
const C_CARD := Color(0.35, 0.29, 0.2)
const C_PAPER := Color(0.6, 0.58, 0.5)
const C_FOAM := Color(0.1, 0.11, 0.12)
const LED_COLS := [Color(0.1, 1.0, 0.3), Color(0.1, 0.55, 1.0), Color(1.0, 0.65, 0.1), Color(1.0, 0.12, 0.08), Color(0.1, 1.0, 0.3), Color(0.1, 0.55, 1.0)]

var _f: Facility
var _q := 1
var _blocked: Dictionary = {}
var _slots: Dictionary = {}
var _batches: Dictionary = {}
var _cx := 0
var _cz := 0
var _h := 3.0
var _zone := ""
var _kind := ""
# Wall frame: origin on the wall surface, +x along the wall, +z into the room.
var _wp := Vector3.ZERO
var _wt := Vector3.RIGHT
var _wn := Vector3.BACK
var _wb := Basis.IDENTITY
var _moon: DirectionalLight3D
var _rain: GPUParticles3D
var _dust: GPUParticles3D
var _outdoor := false
var _stencil_counter: Dictionary = {}
var _sparks: Array[Dictionary] = []
var _drips: Array[Dictionary] = []
var _cam_p := Vector3.ZERO
var _t := 0.0
var _reserved: Dictionary = {}
var _beacons: Array[MeshInstance3D] = []
var _sky: MeshInstance3D


func _ready() -> void:
	set_process(false)


func build(facility: Facility) -> void:
	_f = facility
	_q = int(Settings.get_value("quality"))
	_compute_blocked()
	var rooms: Dictionary = {}   # char -> Array[Vector2i]
	for cz in _f.rows:
		for cx in _f.cols:
			var ch := _f.cell_char(cx, cz)
			if _f.is_room(ch):
				if not rooms.has(ch):
					rooms[ch] = []
				(rooms[ch] as Array).append(Vector2i(cx, cz))
	for ch: String in rooms:
		_dress_room(ch, rooms[ch])
	_fixtures()
	_specials()
	_flush()
	_make_sites()
	_make_weather()
	set_process(true)


# --- placement bookkeeping -----------------------------------------------------------
func _block(c: Variant) -> void:
	_blocked[Vector2i(int((c as Array)[0]), int((c as Array)[1]))] = true


func _compute_blocked() -> void:
	for o: Dictionary in FacilityMap.OBJECTS:
		_block(o.cell)
	for k: String in FacilityMap.CHECKPOINTS:
		for c: Variant in (FacilityMap.CHECKPOINTS[k] as Array):
			_block(c)
	for c: Variant in FacilityMap.SPAWN_CELLS:
		_block(c)
	for k: String in FacilityMap.PATROLS:
		for c: Variant in (FacilityMap.PATROLS[k] as Array):
			_block(c)
	for k: String in FacilityMap.MARKERS:
		_block(FacilityMap.MARKERS[k])
	for cz in _f.rows:
		for cx in _f.cols:
			if _f.is_door(_f.cell_char(cx, cz)):
				for d: Vector2i in [Vector2i(0, 0), Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
					_blocked[Vector2i(cx + d.x, cz + d.y)] = true


func _rr(salt: int) -> float:
	var h: int = (_cx * 73856093) ^ (_cz * 19349663) ^ (salt * 83492791)
	h = (h ^ (h >> 13)) * 1274126177
	h = h ^ (h >> 16)
	return float(h & 0xffff) / 65535.0


func _kind_of(room: Dictionary) -> String:
	if float(room.height) <= 0.0:
		return "yard"
	var n := String(room.name).to_lower()
	for pair: Array in KINDS:
		if n.contains(String(pair[0])):
			return String(pair[1])
	return "generic"


func _zone_col(zone: String) -> Color:
	match zone:
		"entrance": return C_GREEN
		"admin": return C_TEAL
		"research": return C_BLUE
		"signal": return C_GREY
		"chamber": return Color(0.12, 0.14, 0.17)
	return C_METAL


func _vary(c: Color, r: float) -> Color:
	return c * (0.78 + 0.44 * r)


# --- batches ----------------------------------------------------------------------------
func _batch(key: String) -> Dictionary:
	if _batches.has(key):
		return _batches[key]
	var mesh: Mesh
	var mat: Material
	match key:
		"cyl", "pud":
			var cm := CylinderMesh.new()
			cm.top_radius = 0.5
			cm.bottom_radius = 0.5
			cm.height = 1.0
			cm.radial_segments = 12 if key == "pud" else 8
			cm.rings = 1
			mesh = cm
		_:
			var bm := BoxMesh.new()
			bm.size = Vector3.ONE
			mesh = bm
	match key:
		"led", "scr":
			var sm := ShaderMaterial.new()
			sm.shader = load("res://assets/shaders/emissive_instance.gdshader") as Shader
			sm.set_shader_parameter("energy", 2.2 if key == "led" else 1.0)
			mat = sm
		"glass":
			var gm := StandardMaterial3D.new()
			gm.albedo_color = Color(0.45, 0.65, 0.75, 0.13)
			gm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			gm.roughness = 0.03
			gm.metallic = 0.3
			gm.cull_mode = BaseMaterial3D.CULL_DISABLED
			mat = gm
		"pud":
			var pm := StandardMaterial3D.new()
			pm.albedo_color = Color(0.02, 0.03, 0.045, 0.5)
			pm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			pm.roughness = 0.04
			pm.metallic = 0.2
			pm.specular_mode = BaseMaterial3D.SPECULAR_SCHLICK_GGX
			mat = pm
		_:
			var st := StandardMaterial3D.new()
			st.vertex_color_use_as_albedo = true
			st.roughness = 0.82
			if key == "boxm" or key == "cyl":
				st.metallic = 0.45
				st.roughness = 0.5
			mat = st
	var b := {"mesh": mesh, "mat": mat, "xf": [], "col": []}
	_batches[key] = b
	return b


func _add(key: String, xf: Transform3D, col: Color) -> void:
	var b: Dictionary = _batch(key)
	(b.xf as Array).append(xf)
	(b.col as Array).append(col)


func _flush() -> void:
	for key: String in _batches:
		var b: Dictionary = _batches[key]
		var xs: Array = b.xf
		if xs.is_empty():
			continue
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = true
		mm.mesh = b.mesh
		mm.instance_count = xs.size()
		for i in xs.size():
			mm.set_instance_transform(i, xs[i])
			mm.set_instance_color(i, (b.col as Array)[i])
		var mi := MultiMeshInstance3D.new()
		mi.name = "Batch_" + key
		mi.multimesh = mm
		mi.material_override = b.mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)
	_batches.clear()


# --- world / wall-frame helpers -----------------------------------------------------------
func _box(key: String, center: Vector3, basis: Basis, size: Vector3, col: Color) -> void:
	_add(key, Transform3D(basis.scaled_local(size), center), col)


func _setw(cc: Vector3, dirw: Vector3) -> void:
	_wn = -dirw
	_wt = Vector3.UP.cross(_wn)
	_wp = cc + dirw * (FacilityMap.CELL * 0.5)
	_wb = Basis(_wt, Vector3.UP, _wn)


func _wpos(lx: float, ly: float, lz: float) -> Vector3:
	return _wp + _wt * lx + Vector3.UP * ly + _wn * lz


func _wbox(key: String, lx: float, ly: float, lz: float, sx: float, sy: float, sz: float, col: Color) -> void:
	_add(key, Transform3D(_wb.scaled_local(Vector3(sx, sy, sz)), _wpos(lx, ly, lz)), col)


func _wcylh(lx: float, ly: float, lz: float, length: float, dia: float, col: Color) -> void:
	var b := Basis(_wn, _wt, Vector3.UP)
	_add("cyl", Transform3D(b.scaled_local(Vector3(dia, length, dia)), _wpos(lx, ly, lz)), col)


func _wcylv(lx: float, ly: float, lz: float, height: float, dia: float, col: Color) -> void:
	_add("cyl", Transform3D(_wb.scaled_local(Vector3(dia, height, dia)), _wpos(lx, ly, lz)), col)


func _wlabel(text: String, lx: float, ly: float, lz: float, font_px: int, col: Color, wrap_w: float = 0.0) -> void:
	var l := Label3D.new()
	l.text = text
	l.font_size = font_px
	l.pixel_size = 0.0035
	l.modulate = col
	l.outline_size = 0
	l.shaded = true
	l.double_sided = false
	if wrap_w > 0.0:
		l.width = wrap_w / l.pixel_size
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.transform = Transform3D(_wb, _wpos(lx, ly, lz))
	add_child(l)


func _led(lx: float, ly: float, lz: float, col: Color, s: float = 0.04) -> void:
	_wbox("led", lx, ly, lz, s, s * 0.6, 0.01, col)


# --- room dressing -------------------------------------------------------------------------
func _dress_room(ch: String, cells: Array) -> void:
	var room: Dictionary = FacilityMap.ROOMS[ch]
	_kind = _kind_of(room)
	_zone = String(room.zone)
	_h = float(room.height)
	var lo := Vector2i(9999, 9999)
	var hi := Vector2i(-1, -1)
	for c: Vector2i in cells:
		lo = Vector2i(mini(lo.x, c.x), mini(lo.y, c.y))
		hi = Vector2i(maxi(hi.x, c.x), maxi(hi.y, c.y))
	var along_x := (hi.x - lo.x) >= (hi.y - lo.y)
	var list: Array = WALL_PROPS.get(_kind, WALL_PROPS["generic"])
	var empty_p := 0.4 if _kind == "corridor" else 0.22
	_stencil_counter[ch] = 0
	if _kind == "yard":
		_reserve_yard(lo, hi)
	for c: Vector2i in cells:
		_cx = c.x
		_cz = c.y
		var cc := _f.cell_center(c.x, c.y)
		if _h > 0.0:
			_ceiling(cc, along_x, lo, hi)
		if _blocked.has(c) or _reserved.has(c):
			continue
		var walls: Array[Vector3] = []
		for d: Vector2i in [Vector2i(0, -1), Vector2i(0, 1), Vector2i(-1, 0), Vector2i(1, 0)]:
			if not _f.is_open_cell(_f.cell_char(c.x + d.x, c.y + d.y)):
				walls.append(Vector3(d.x, 0, d.y))
		_floor_bits(cc, walls.is_empty())
		if walls.is_empty():
			continue
		var narrow := (walls.size() >= 2 and (walls[0] + walls[1]).length() < 0.01) or walls.size() >= 3
		var side: Vector3 = walls[int(_rr(3) * walls.size()) % walls.size()]
		if _kind == "chamber" and _h >= 8.0:
			for w: Vector3 in walls:
				_setw(cc, w)
				_catwalk()
		_setw(cc, side)
		# Room-name stencil: first eligible wall cell, then every 7th.
		var n: int = int(_stencil_counter[ch])
		_stencil_counter[ch] = n + 1
		if n % 7 == 0 and _h >= 2.4:
			_wlabel(String(room.name).to_upper(), 0.0, minf(_h - 0.6, 2.35), 0.02, 40, Color(0.62, 0.64, 0.6, 0.85), 1.7)
			_wbox("box", 0.0, minf(_h - 0.6, 2.35) - 0.24, 0.012, 1.8, 0.02, 0.01, Color(0.5, 0.1, 0.07))
			continue
		if _rr(5) < empty_p:
			continue
		var pick: String = String(list[int(_rr(7) * list.size()) % list.size()])
		if narrow and not SHALLOW.has(pick):
			pick = "conduit" if _rr(9) < 0.5 else "panel"
		_wall_prop(pick)


func _floor_bits(cc: Vector3, open_cell: bool) -> void:
	var p := 0.07
	match _kind:
		"yard": p = 0.28
		"electrical", "generator", "relay": p = 0.14
		"corridor": p = 0.05
	if _rr(21) < p:
		var d := 0.7 + 0.9 * _rr(22)
		var pos := cc + Vector3((_rr(23) - 0.5) * 1.0, 0.007, (_rr(24) - 0.5) * 1.0)
		_add("pud", Transform3D(Basis.from_scale(Vector3(d, 0.005, d * (0.6 + 0.3 * _rr(25)))).rotated(Vector3.UP, _rr(26) * 3.0), pos), Color.WHITE)
		if _h > 0.0 and _drips.size() < 7 and _rr(27) < 0.3:
			_drips.append({"x": pos.x, "z": pos.z, "top": _h - 0.2, "y": _h - 0.2, "v": 0.0, "wait": _rr(28) * 3.0})


func _ceiling(cc: Vector3, along_x: bool, lo: Vector2i, hi: Vector2i) -> void:
	if _f.is_door(_f.cell_char(_cx, _cz)):
		return
	var big := _h >= 4.0
	var y := _h - (0.35 if big else 0.2)
	var axis := Vector3.RIGHT if along_x else Vector3.BACK
	var perp := Vector3.BACK if along_x else Vector3.RIGHT
	var ab := Basis(perp, axis, Vector3.UP) if along_x else Basis(perp, axis, Vector3.UP)
	# Pipe run along the long axis, tray on the other side, brackets each cell.
	var perp_idx: int = _cz if along_x else _cx
	var width_cells: int = (hi.y - lo.y + 1) if along_x else (hi.x - lo.x + 1)
	if width_cells <= 2 or perp_idx % 2 == 0:
		var sgn := 1.0 if _rr(31) < 0.5 else -1.0
		var pcol := _vary(_zone_col(_zone), _rr(32))
		if _rr(33) < 0.18:
			pcol = C_RED
		_add("cyl", Transform3D(ab.scaled_local(Vector3(0.14, 2.0, 0.14)), cc + Vector3(0, y, 0) + perp * 0.6 * sgn), pcol)
		_add("cyl", Transform3D(ab.scaled_local(Vector3(0.06, 2.0, 0.06)), cc + Vector3(0, y + 0.12, 0) + perp * 0.38 * sgn), C_DARK)
		_box("boxm", cc + Vector3(0, y - 0.1, 0) + perp * 0.6 * sgn, Basis(axis, Vector3.UP, perp), Vector3(0.05, 0.04, 0.3), C_DARK)
		if width_cells >= 2:
			_box("boxm", cc + Vector3(0, _h - 0.1, 0) - perp * 0.55 * sgn, Basis(axis, Vector3.UP, perp), Vector3(2.0, 0.05, 0.32), C_METAL)
			_add("cyl", Transform3D(ab.scaled_local(Vector3(0.03, 2.0, 0.03)), cc + Vector3(0, _h - 0.07, 0) - perp * 0.62 * sgn), Color(0.02, 0.02, 0.02))
			_add("cyl", Transform3D(ab.scaled_local(Vector3(0.03, 2.0, 0.03)), cc + Vector3(0, _h - 0.07, 0) - perp * 0.5 * sgn), C_RED * 0.8)
	# Structural ribs in larger rooms.
	if (width_cells >= 3 or big) and ((_cx if along_x else _cz) % 3 == 0):
		var th := 0.8 if big else 0.28
		_box("boxm", cc + Vector3(0, _h - th * 0.5, 0), Basis(perp, Vector3.UP, axis), Vector3(2.0, th, 0.25 if not big else 0.5), C_METAL * 0.8)
	# A few dangling cables.
	var wp := 0.12 if _kind in ["electrical", "generator", "server", "relay"] else 0.05
	if _rr(41) < wp:
		var o := Vector3((_rr(42) - 0.5) * 1.2, 0, (_rr(43) - 0.5) * 1.2)
		_add("cyl", Transform3D(Basis.from_scale(Vector3(0.025, 0.7, 0.025)), cc + o + Vector3(0, _h - 0.35, 0)), Color(0.02, 0.02, 0.02))
		if _sparks.size() < 6 and _rr(46) < 0.6:
			_sparks.append({"p": cc + o + Vector3(0.2, _h - 0.95, 0), "t": 1.0 + _rr(47) * 6.0})
		var tilt := Basis(Vector3.BACK, 0.7 + _rr(44)).scaled_local(Vector3(0.025, 0.45, 0.025))
		_add("cyl", Transform3D(tilt, cc + o + Vector3(0.12, _h - 0.88, 0)), Color(0.03, 0.03, 0.03))
		if _rr(45) < 0.4:
			_add("led", Transform3D(Basis.from_scale(Vector3(0.03, 0.03, 0.03)), cc + o + Vector3(0.28, _h - 1.0, 0)), C_AMBER * 1.6)


# --- wall props ----------------------------------------------------------------------------
func _wall_prop(pick: String) -> void:
	var r := _rr(51)
	var zc := _zone_col(_zone)
	match pick:
		"conduit":
			_wcylh(0.0, 2.1, 0.06, 2.0, 0.07, _vary(zc, r))
			_wcylh(0.0, 1.9, 0.05, 2.0, 0.04, C_DARK)
			_wbox("boxm", -0.6, 2.1, 0.045, 0.05, 0.12, 0.09, C_DARK)
			_wbox("boxm", 0.6, 2.1, 0.045, 0.05, 0.12, 0.09, C_DARK)
			if r > 0.5:
				_wcylv(0.75, 1.0, 0.05, 2.0, 0.05, C_DARK)
		"vent":
			_wbox("boxm", 0.0, 2.0, 0.04, 0.7, 0.4, 0.08, C_METAL)
			for i in 4:
				_wbox("box", 0.0, 1.88 + 0.08 * i, 0.085, 0.6, 0.02, 0.02, C_DARK)
		"panel":
			_wbox("boxm", 0.0, 1.4, 0.035, 0.9, 1.1, 0.07, _vary(C_METAL, r))
			_wbox("box", 0.0, 1.55, 0.075, 0.7, 0.55, 0.01, C_DARK)
			_led(0.3, 1.0, 0.075, LED_COLS[int(r * 5.0)])
			_led(0.2, 1.0, 0.075, LED_COLS[int(r * 3.0)])
			_wbox("box", -0.2, 0.95, 0.08, 0.3, 0.1, 0.02, C_AMBER * 0.6)
		"cabletray":
			_wbox("boxm", 0.0, 2.3, 0.15, 1.9, 0.04, 0.3, C_METAL)
			_wbox("boxm", 0.0, 2.34, 0.0, 1.9, 0.08, 0.02, C_METAL)
			_wbox("boxm", 0.0, 2.34, 0.3, 1.9, 0.08, 0.02, C_METAL)
			_wcylh(0.0, 2.34, 0.08, 1.9, 0.035, Color(0.02, 0.02, 0.02))
			_wcylh(0.0, 2.34, 0.16, 1.9, 0.035, C_RED * 0.7)
			_wcylh(0.0, 2.34, 0.23, 1.9, 0.035, Color(0.03, 0.03, 0.04))
		"sign":
			var texts: Array = SIGN_TEXT.get(_kind, SIGN_TEXT["generic"])
			var t: String = String(texts[int(r * texts.size()) % texts.size()])
			if t == "EXIT":
				_wbox("led", 0.0, 2.15, 0.03, 0.5, 0.2, 0.01, Color(0.1, 0.8, 0.3) * 0.3)
				_wlabel("EXIT", 0.0, 2.15, 0.04, 56, Color(0.02, 0.1, 0.03))
			else:
				var danger := t.begins_with("DANGER") or t.begins_with("HIGH") or t == "NO ENTRY"
				_wbox("box", 0.0, 1.65, 0.02, 0.62, 0.34, 0.02, C_RED if danger else C_AMBER)
				_wlabel(t, 0.0, 1.65, 0.035, 34, Color(0.92, 0.9, 0.85) if danger else Color(0.05, 0.04, 0.03), 0.58)
		"bulletin":
			_wbox("box", 0.0, 1.5, 0.02, 1.2, 0.8, 0.03, C_WOOD * 1.3)
			for i in 6:
				var rx := _rr(60 + i)
				_wbox("box", -0.45 + 0.18 * i, 1.5 + (_rr(70 + i) - 0.5) * 0.4, 0.04, 0.14, 0.2, 0.005, _vary(C_PAPER, rx))
		"stripe":
			for i in 10:
				_wbox("box", -0.9 + 0.2 * i, 0.4, 0.012, 0.1, 0.22, 0.01, C_AMBER if i % 2 == 0 else C_DARK)
		"pipebundle":
			for i in 3:
				_wcylv(-0.15 + 0.15 * i, _h * 0.5, 0.1, _h, 0.09 + 0.02 * i, _vary(zc, _rr(80 + i)) if i != 1 else C_RED * 0.8)
			_wbox("boxm", 0.0, 1.0, 0.1, 0.5, 0.05, 0.12, C_DARK)
			_wbox("boxm", 0.0, 2.0, 0.1, 0.5, 0.05, 0.12, C_DARK)
		"desk":
			_wbox("box", 0.0, 0.75, 0.4, 1.5, 0.05, 0.72, _vary(C_WOOD, r))
			_wbox("box", -0.7, 0.37, 0.4, 0.05, 0.75, 0.68, C_METAL)
			_wbox("box", 0.7, 0.37, 0.4, 0.05, 0.75, 0.68, C_METAL)
			_wbox("box", 0.0, 0.45, 0.06, 1.4, 0.5, 0.03, C_METAL)
			_wbox("box", 0.15, 1.05, 0.22, 0.44, 0.3, 0.05, C_DARK)
			_wbox("scr", 0.15, 1.05, 0.25, 0.38, 0.24, 0.005, Color(0.15, 0.45, 0.5) * (0.5 + r * 0.5))
			_wbox("box", 0.15, 0.85, 0.22, 0.06, 0.2, 0.06, C_DARK)
			_wbox("box", -0.35, 0.79, 0.45, 0.3, 0.03, 0.22, _vary(C_PAPER, r))
			if r > 0.5:
				_wcylv(-0.62, 0.84, 0.3, 0.1, 0.075, Color(0.55, 0.5, 0.45))
				_wbox("box", -0.62, 0.895, 0.3, 0.06, 0.005, 0.06, Color(0.03, 0.02, 0.015))
			if r > 0.4:
				_wbox("box", -0.1 + r * 0.3, 0.5, 0.95, 0.45, 0.05, 0.45, C_DARK)
				_wbox("box", -0.1 + r * 0.3, 0.8, 1.15, 0.45, 0.5, 0.05, C_DARK)
		"cabinet":
			for i in 2:
				_wbox("boxm", -0.35 + 0.65 * i, 0.7, 0.28, 0.6, 1.4, 0.55, _vary(C_GREY * 0.8, _rr(90 + i)))
				for k in 3:
					_wbox("box", -0.35 + 0.65 * i, 0.3 + 0.45 * k, 0.56, 0.5, 0.015, 0.01, C_DARK)
					_wbox("box", -0.35 + 0.65 * i, 0.38 + 0.45 * k, 0.57, 0.14, 0.02, 0.02, C_METAL * 1.6)
		"shelf":
			for sx in [-0.9, 0.9]:
				for sz in [0.05, 0.47]:
					_wbox("boxm", sx, 1.0, sz, 0.04, 2.0, 0.04, C_METAL)
			for k in 4:
				var sy := 0.1 + 0.6 * k
				_wbox("boxm", 0.0, sy, 0.26, 1.84, 0.03, 0.46, C_METAL * 0.9)
				if k < 3:
					var cnt := 2 + int(_rr(100 + k) * 3.0)
					for i in cnt:
						var w := 0.3 + 0.25 * _rr(110 + k * 5 + i)
						var hh := 0.2 + 0.25 * _rr(120 + k * 5 + i)
						var ccol := C_CARD if _kind != "archive" else (Color(0.12, 0.13, 0.14) if i % 2 == 0 else Color(0.28, 0.25, 0.2))
						_wbox("box", -0.7 + 0.5 * i, sy + 0.015 + hh * 0.5, 0.26, w, hh, 0.36, _vary(ccol, _rr(130 + k * 5 + i)))
		"crate":
			_wbox("box", 0.0, 0.3, 0.42, 0.74, 0.6, 0.74, _vary(C_CARD, r))
			_wbox("box", 0.78, 0.25, 0.36, 0.62, 0.5, 0.62, _vary(C_WOOD * 1.4, 1.0 - r))
			_wbox("box", 0.1, 0.8, 0.42, 0.52, 0.4, 0.52, _vary(C_CARD * 0.9, r * 0.5))
			_wbox("box", 0.0, 0.15, 0.8, 0.76, 0.06, 0.02, C_DARK)
			_wbox("box", 0.0, 0.45, 0.8, 0.76, 0.06, 0.02, C_DARK)
		"rack":
			for i in 2:
				var lx := -0.45 + 0.9 * i
				_wbox("boxm", lx, 1.05, 0.47, 0.76, 2.1, 0.92, _vary(C_DARK * 1.6, _rr(140 + i)))
				_wbox("box", lx, 1.05, 0.935, 0.7, 2.0, 0.01, C_DARK * 0.6)
				for k in 12:
					var lc: Color = LED_COLS[int(_rr(150 + i * 20 + k) * 6.0) % 6]
					_led(lx - 0.22, 0.3 + 0.14 * k, 0.94, lc, 0.035)
					if _rr(180 + i * 20 + k) < 0.5:
						_led(lx - 0.15, 0.3 + 0.14 * k, 0.94, LED_COLS[int(_rr(210 + k) * 6.0) % 6], 0.03)
					_wbox("box", lx + 0.1, 0.3 + 0.14 * k, 0.94, 0.3, 0.05, 0.005, C_DARK * 0.4)
		"foam":
			for ix in 3:
				for iy in 3:
					var alt := (ix + iy) % 2
					_wbox("box", -0.62 + 0.62 * ix, 0.75 + 0.62 * iy, 0.04, 0.58, 0.58, 0.08, C_FOAM * (1.0 + 0.5 * alt))
					for k in 3:
						_wbox("box", -0.62 + 0.62 * ix, 0.55 + 0.62 * iy + 0.19 * k, 0.1, 0.58, 0.07, 0.06, C_FOAM * (0.7 + 0.5 * alt))
		"console":
			_wbox("boxm", 0.0, 0.4, 0.35, 1.7, 0.8, 0.7, _vary(C_METAL, r))
			_wbox("box", 0.0, 0.82, 0.35, 1.76, 0.05, 0.76, C_DARK)
			_wbox("boxm", 0.0, 1.1, 0.14, 1.7, 0.55, 0.22, C_METAL * 0.8)
			for i in 3:
				_wbox("scr", -0.55 + 0.55 * i, 1.12, 0.255, 0.46, 0.34, 0.005, Color(0.1, 0.5, 0.42) * (0.4 + 0.6 * _rr(160 + i)))
			for i in 8:
				_led(-0.7 + 0.2 * i, 0.86, 0.5 + 0.1 * (i % 2), LED_COLS[int(_rr(170 + i) * 6.0) % 6], 0.035)
		"bench":
			_wbox("box", 0.0, 0.9, 0.38, 1.8, 0.05, 0.72, C_DARK * 1.5)
			_wbox("boxm", 0.0, 0.44, 0.34, 1.7, 0.85, 0.6, _vary(C_GREY * 0.7, r))
			_wbox("boxm", -0.4, 1.05, 0.38, 0.5, 0.25, 0.4, C_METAL)
			_led(-0.2, 1.06, 0.6, LED_COLS[int(r * 5.0)], 0.04)
			_wbox("box", 0.4, 1.0, 0.4, 0.3, 0.14, 0.3, C_AMBER * 0.5)
		"counter":
			_wbox("boxm", 0.0, 0.52, 0.5, 1.8, 1.04, 0.6, _vary(C_GREEN * 0.9, r))
			_wbox("box", 0.0, 1.06, 0.5, 1.95, 0.05, 0.75, C_DARK * 1.6)
			_wbox("box", 0.4, 1.15, 0.45, 0.3, 0.1, 0.2, C_PAPER * 0.7)
			_wbox("led", -0.5, 1.12, 0.3, 0.05, 0.05, 0.05, C_AMBER * 0.9)
		"locker":
			for i in 3:
				_wbox("boxm", -0.42 + 0.42 * i, 0.95, 0.24, 0.4, 1.9, 0.46, _vary(C_GREEN * 0.9, _rr(190 + i)))
				_wbox("box", -0.42 + 0.42 * i, 1.65, 0.48, 0.28, 0.1, 0.01, C_DARK)
				_wbox("box", -0.34 + 0.42 * i, 1.0, 0.49, 0.03, 0.15, 0.02, C_METAL * 1.8)
		"barrel":
			for i in 2:
				_wcylv(-0.3 + 0.7 * i, 0.45, 0.4 + 0.1 * i, 0.9, 0.56, _vary(C_RED if i == 0 else C_BLUE, _rr(200 + i)))
				_wcylv(-0.3 + 0.7 * i, 0.6, 0.4 + 0.1 * i, 0.04, 0.6, C_DARK)
		"elec":
			_wbox("boxm", 0.0, 1.0, 0.25, 0.95, 2.0, 0.5, _vary(C_GREY * 0.6, r))
			_wbox("box", 0.0, 1.35, 0.505, 0.8, 0.5, 0.01, C_DARK)
			_wbox("box", 0.0, 0.6, 0.505, 0.8, 0.5, 0.01, C_DARK)
			_wbox("box", 0.0, 1.8, 0.51, 0.3, 0.2, 0.01, C_AMBER)
			_wlabel("DANGER", 0.0, 1.8, 0.52, 22, Color(0.05, 0.04, 0.03))
			for i in 4:
				_led(-0.3 + 0.2 * i, 1.55, 0.515, LED_COLS[int(_rr(220 + i) * 6.0) % 6], 0.035)
			_wcylv(0.5, 2.0, 0.08, 1.0, 0.06, C_DARK)
		"transformer":
			_wbox("boxm", 0.0, 0.75, 0.38, 0.95, 1.5, 0.72, _vary(C_GREY * 0.55, r))
			for i in 3:
				_wcylv(-0.3 + 0.3 * i, 1.7, 0.38, 0.35, 0.1, C_METAL * 1.4)
			for i in 6:
				_wbox("boxm", 0.5, 0.35 + 0.18 * i, 0.38, 0.08, 0.1, 0.6, C_METAL)
			_led(-0.3, 1.2, 0.76, C_AMBER * 1.4, 0.05)
		"genunit":
			_wbox("boxm", 0.0, 0.7, 0.5, 1.9, 1.4, 0.95, _vary(C_GREEN * 0.55, r))
			_wbox("box", 0.0, 1.4, 0.5, 1.9, 0.06, 0.95, C_DARK)
			_wcylv(0.6, 2.0, 0.5, 1.2, 0.18, C_DARK * 1.4)
			_wbox("box", -0.4, 0.8, 0.98, 0.7, 0.4, 0.01, C_AMBER * 0.7)
			_wlabel("GEN-1", -0.4, 0.8, 1.0, 36, Color(0.05, 0.04, 0.03))
			_led(0.4, 0.8, 0.98, Color(1.0, 0.15, 0.08), 0.06)
			_wbox("box", 0.0, 0.1, 0.5, 2.0, 0.2, 1.05, C_DARK)
		"pillar":
			_wbox("boxm", 0.0, _h * 0.5, 0.22, 0.48, _h, 0.44, _vary(C_METAL, r))
			for i in 5:
				_wbox("box", 0.0, 0.4 + 0.2 * i if i < 5 else 0.0, 0.445, 0.48, 0.1, 0.01, C_AMBER if i % 2 == 0 else C_DARK)
			_wbox("led", 0.0, 2.4, 0.45, 0.06, 0.4, 0.01, Color(1.0, 0.1, 0.05) * 0.8)
		"liftpanel":
			_wbox("boxm", 0.0, 1.3, 0.025, 0.3, 0.5, 0.05, C_METAL)
			for i in 4:
				_led(0.0, 1.15 + 0.1 * i, 0.055, LED_COLS[int(_rr(230 + i) * 6.0) % 6], 0.05)
			_wcylh(0.0, 0.95, 0.1, 1.8, 0.04, C_METAL * 1.5)
			_wbox("boxm", -0.8, 0.95, 0.05, 0.04, 0.04, 0.1, C_METAL)
			_wbox("boxm", 0.8, 0.95, 0.05, 0.04, 0.04, 0.1, C_METAL)
		"jersey":
			_wbox("box", 0.0, 0.15, 0.4, 1.9, 0.3, 0.7, _vary(C_GREY * 0.7, r))
			_wbox("box", 0.0, 0.55, 0.4, 1.9, 0.5, 0.4, _vary(C_GREY * 0.7, r))
			_wbox("box", 0.0, 0.7, 0.2, 1.9, 0.12, 0.02, C_RED)
		"fence":
			_fence(r)
		"coat":
			_wbox("boxm", 0.0, 1.8, 0.03, 0.7, 0.04, 0.05, C_METAL)
			for i in 3:
				_wbox("boxm", -0.25 + 0.25 * i, 1.77, 0.07, 0.03, 0.03, 0.08, C_METAL * 1.4)
			_wbox("box", -0.25, 1.15, 0.1, 0.34, 1.2, 0.09, Color(0.15, 0.13, 0.1) * (0.8 + r * 0.5))
			_wbox("box", -0.25, 1.72, 0.1, 0.2, 0.08, 0.1, Color(0.1, 0.09, 0.07))
			_wbox("box", 0.0, 1.55, 0.09, 0.09, 0.3, 0.07, C_RED * 0.6)
		"drawing":
			_wbox("box", 0.0, 1.45, 0.012, 0.34, 0.44, 0.004, C_PAPER)
			_wbox("box", -0.08, 1.58, 0.017, 0.07, 0.07, 0.003, Color(0.8, 0.62, 0.1))
			_wbox("box", 0.04, 1.35, 0.017, 0.14, 0.11, 0.003, Color(0.5, 0.15, 0.12))
			_wbox("box", 0.04, 1.44, 0.017, 0.16, 0.02, 0.003, Color(0.5, 0.15, 0.12))
			_wbox("box", -0.09, 1.36, 0.017, 0.02, 0.14, 0.003, Color(0.05, 0.05, 0.08))
			_wbox("box", 0.0, 1.69, 0.02, 0.03, 0.03, 0.01, C_RED)
		"reels":
			for sx in [-0.9, 0.9]:
				_wbox("boxm", sx, 1.0, 0.3, 0.04, 2.0, 0.5, C_METAL)
			for k in 4:
				var sy := 0.12 + 0.55 * k
				_wbox("boxm", 0.0, sy, 0.28, 1.84, 0.03, 0.46, C_METAL * 0.9)
				if k < 3:
					for i in 5:
						if _rr(240 + k * 7 + i) < 0.15:
							continue
						var rb := Basis(_wt, _wn, -Vector3.UP)
						var rp := _wpos(-0.7 + 0.35 * i, sy + 0.17, 0.3)
						_add("cyl", Transform3D(rb.scaled_local(Vector3(0.3, 0.035, 0.3)), rp), C_DARK * 1.3)
						_add("cyl", Transform3D(rb.scaled_local(Vector3(0.1, 0.04, 0.1)), rp), C_METAL * 1.6)
						_wbox("box", -0.7 + 0.35 * i, sy + 0.03, 0.5, 0.2, 0.04, 0.005, _vary(C_PAPER * 0.8, _rr(250 + i + k)))
		"glass":
			for fy in [0.95, 2.05]:
				_wbox("boxm", 0.0, fy, 0.05, 1.9, 0.08, 0.1, C_METAL)
			for fx in [-0.95, 0.0, 0.95]:
				_wbox("boxm", fx, 1.5, 0.05, 0.07, 1.1, 0.1, C_METAL)
			_wbox("glass", 0.0, 1.5, 0.05, 1.86, 1.06, 0.01, Color.WHITE)
			_wbox("boxm", 0.0, 0.9, 0.12, 2.0, 0.04, 0.22, C_DARK * 1.5)


func _fence(r: float) -> void:
	var gate := r > 0.7
	for i in 9:
		_wbox("boxm", -0.9 + 0.225 * i, 1.1, 0.35, 0.025, 2.2, 0.025, C_DARK * 1.5)
	_wbox("boxm", 0.0, 2.2, 0.35, 2.0, 0.05, 0.05, C_DARK * 1.5)
	_wbox("boxm", 0.0, 1.1, 0.35, 2.0, 0.03, 0.03, C_DARK * 1.5)
	_wbox("boxm", 0.0, 0.15, 0.35, 2.0, 0.03, 0.03, C_DARK * 1.5)
	if gate:
		_wbox("boxm", 0.0, 1.1, 0.34, 0.06, 2.2, 0.06, C_METAL)
		_wcylh(0.0, 1.0, 0.4, 0.5, 0.04, C_METAL * 1.3)



# --- catwalks, mast, yard set pieces ------------------------------------------------------------
func _catwalk() -> void:
	# High service gantry along the wall of the tall chamber rooms (visual only, overhead).
	var gy := 4.6
	_wbox("boxm", 0.0, gy, 0.55, 2.0, 0.05, 1.1, C_METAL * 0.8)
	_wbox("box", 0.0, gy - 0.03, 0.55, 1.9, 0.02, 1.0, C_DARK)
	_wbox("boxm", 0.0, gy + 1.0, 1.08, 2.0, 0.04, 0.04, C_METAL * 1.3)
	_wbox("boxm", 0.0, gy + 0.5, 1.08, 2.0, 0.03, 0.03, C_METAL)
	_wbox("boxm", 0.95, gy + 0.5, 1.08, 0.04, 1.0, 0.04, C_METAL * 1.2)
	_wbox("boxm", 0.0, gy + 0.08, 1.08, 2.0, 0.12, 0.02, C_AMBER * 0.4)
	_wbox("boxm", 0.0, gy - 0.45, 0.04, 0.06, 0.9, 0.06, C_DARK)
	if _rr(61) < 0.25:
		_wbox("boxm", 0.0, gy - 0.65, 0.55, 0.05, 0.05, 1.0, C_DARK)


func _reserve_yard(lo: Vector2i, hi: Vector2i) -> void:
	var gx := (lo.x + hi.x) / 2
	for dx in [-1, 0, 1]:
		_reserved[Vector2i(gx + dx, lo.y)] = true
	_reserved[Vector2i(hi.x, lo.y)] = true
	_reserved[Vector2i(hi.x - 1, hi.y)] = true


func _specials() -> void:
	var rooms: Dictionary = {}
	for cz in _f.rows:
		for cx in _f.cols:
			var ch := _f.cell_char(cx, cz)
			if _f.is_room(ch):
				if not rooms.has(ch):
					rooms[ch] = []
				(rooms[ch] as Array).append(Vector2i(cx, cz))
	for ch: String in rooms:
		var room: Dictionary = FacilityMap.ROOMS[ch]
		var kind := _kind_of(room)
		var cells: Array = rooms[ch]
		var lo := Vector2i(9999, 9999)
		var hi := Vector2i(-1, -1)
		for c: Vector2i in cells:
			lo = Vector2i(mini(lo.x, c.x), mini(lo.y, c.y))
			hi = Vector2i(maxi(hi.x, c.x), maxi(hi.y, c.y))
		_h = float(room.height)
		_zone = String(room.zone)
		if kind == "yard":
			_yard_set(lo, hi)
		elif kind == "chamber" and _h >= 8.0:
			_chamber_lights(cells)
	_mast()


func _yard_set(lo: Vector2i, hi: Vector2i) -> void:
	# Gate across the north wall, in the middle of the yard.
	var gx := (lo.x + hi.x) / 2
	_setw(_f.cell_center(gx, lo.y), Vector3(0, 0, -1))
	var gc := C_DARK * 1.6
	for sx in [-2.7, 2.7]:
		_wbox("boxm", sx, 1.6, 0.4, 0.45, 3.2, 0.45, C_GREY * 0.5)
		_wbox("boxm", sx, 3.25, 0.4, 0.6, 0.1, 0.6, C_METAL)
	_wbox("boxm", 0.0, 3.1, 0.4, 5.4, 0.12, 0.12, C_METAL * 0.8)
	_wbox("boxm", 0.0, 2.35, 0.4, 5.0, 0.05, 0.05, gc)
	_wbox("boxm", 0.0, 1.1, 0.4, 5.0, 0.05, 0.05, gc)
	_wbox("boxm", 0.0, 0.15, 0.4, 5.0, 0.05, 0.05, gc)
	for i in 21:
		_wbox("boxm", -2.5 + 0.25 * i, 1.25, 0.4, 0.03, 2.2, 0.03, gc)
	_wbox("boxm", 0.0, 1.25, 0.38, 0.05, 2.6, 0.05, C_METAL)
	_wcylh(0.0, 1.1, 0.46, 0.6, 0.05, C_METAL * 1.3)
	_wbox("box", 0.0, 3.1, 0.47, 3.2, 0.5, 0.02, C_DARK)
	_wlabel("NORTHLINE-9", 0.0, 3.2, 0.49, 64, Color(0.7, 0.72, 0.68))
	_wlabel("RELAY STATION - AUTHORISED VEHICLES ONLY", 0.0, 2.95, 0.49, 26, Color(0.8, 0.2, 0.14))
	_wbox("led", -2.7, 3.45, 0.4, 0.12, 0.06, 0.12, Color(1.0, 0.1, 0.06))
	_wbox("led", 2.7, 3.45, 0.4, 0.12, 0.06, 0.12, Color(1.0, 0.1, 0.06))
	# Guard booth in the north-east corner.
	var bc := _f.cell_center(hi.x, lo.y) + Vector3(0.2, 0, -0.2)
	_box("boxm", bc + Vector3(0, 0.5, 0), Basis.IDENTITY, Vector3(1.6, 1.0, 1.6), C_GREY * 0.55)
	_box("boxm", bc + Vector3(0, 2.45, 0), Basis.IDENTITY, Vector3(1.95, 0.1, 1.95), C_METAL * 0.8)
	_box("box", bc + Vector3(0, 1.75, 0), Basis.IDENTITY, Vector3(1.5, 1.3, 1.5), C_DARK)
	for sx in [-0.76, 0.76]:
		for sz in [-0.76, 0.76]:
			_box("boxm", bc + Vector3(sx, 1.75, sz), Basis.IDENTITY, Vector3(0.08, 1.4, 0.08), C_METAL)
	_box("scr", bc + Vector3(0, 1.75, 0.79), Basis.IDENTITY, Vector3(1.3, 0.55, 0.01), C_AMBER * 0.45)
	_box("scr", bc + Vector3(-0.79, 1.75, 0), Basis.IDENTITY, Vector3(0.01, 0.55, 1.3), C_AMBER * 0.3)
	_box("box", bc + Vector3(0, 1.75, 0.8), Basis.IDENTITY, Vector3(0.05, 0.55, 0.02), C_DARK)
	_add("cyl", Transform3D(Basis.from_scale(Vector3(0.04, 1.4, 0.04)), bc + Vector3(0.6, 3.2, -0.6)), C_DARK)
	# Boom barrier on the south wall.
	var cc := _f.cell_center(hi.x - 1, hi.y)
	_setw(cc, Vector3(0, 0, 1))
	_wbox("boxm", 0.6, 0.55, 0.35, 0.28, 1.1, 0.28, C_GREY * 0.6)
	var ang := deg_to_rad(52.0)
	var dir := _wt * cos(ang) + Vector3.UP * sin(ang)
	var pivot := _wpos(0.6, 1.0, 0.35)
	var ab := _wb * Basis(Vector3.BACK, ang)
	for i in 6:
		_add("box", Transform3D(ab.scaled_local(Vector3(0.46, 0.09, 0.09)), pivot + dir * (0.23 + 0.46 * i)), C_RED if i % 2 == 0 else C_PAPER * 0.8)


func _mast() -> void:
	var tcell := Vector2i(-1, -1)
	for o: Dictionary in FacilityMap.OBJECTS:
		if String(o.t) == "transmitter":
			tcell = Vector2i(int((o.cell as Array)[0]), int((o.cell as Array)[1]))
	if tcell.x < 0:
		return
	var ch := _f.cell_char(tcell.x, tcell.y)
	if not FacilityMap.ROOMS.has(ch):
		return
	var h := float(FacilityMap.ROOMS[ch].height)
	var hi_row := -1
	for cz in _f.rows:
		for cx in _f.cols:
			if _f.cell_char(cx, cz) == ch:
				hi_row = maxi(hi_row, cz)
	var best := -1
	for dx in [0, -1, 1, -2, 2, -3, 3]:
		var cx: int = tcell.x + dx
		if _f.cell_char(cx, hi_row) == ch and not _blocked.has(Vector2i(cx, hi_row)) and not _f.is_open_cell(_f.cell_char(cx, hi_row + 1)):
			best = cx
			break
	if best < 0:
		return
	var cc := _f.cell_center(best, hi_row)
	var m := cc + Vector3(0, 0, 0.42)
	var top := h - 0.35
	var mc := C_METAL * 0.9
	for sx in [-0.45, 0.45]:
		for sz in [-0.4, 0.4]:
			_add("cyl", Transform3D(Basis.from_scale(Vector3(0.09, top, 0.09)), m + Vector3(sx, top * 0.5, sz)), mc)
	var lv := 0
	var y := 0.6
	while y < top - 0.3:
		_box("boxm", m + Vector3(0, y, -0.4), Basis.IDENTITY, Vector3(0.95, 0.04, 0.04), mc)
		_box("boxm", m + Vector3(0, y, 0.4), Basis.IDENTITY, Vector3(0.95, 0.04, 0.04), mc)
		for sx in [-0.45, 0.45]:
			_box("boxm", m + Vector3(sx, y, 0), Basis.IDENTITY, Vector3(0.04, 0.04, 0.85), mc)
		var da := atan2(0.9, 0.9) * (1.0 if lv % 2 == 0 else -1.0)
		_box("boxm", m + Vector3(0, y + 0.45, -0.4), Basis(Vector3.BACK, da), Vector3(1.27, 0.035, 0.035), mc * 0.9)
		if lv % 3 == 2:
			_box("led", m + Vector3(0.45, y, -0.43), Basis.IDENTITY, Vector3(0.07, 0.07, 0.04), Color(1.0, 0.1, 0.05))
		y += 0.9
		lv += 1
	_box("boxm", m + Vector3(0, top, 0), Basis.IDENTITY, Vector3(1.2, 0.08, 1.0), C_METAL)
	# Ceiling cable run from the mast to the transmitter.
	var tc := _f.cell_center(tcell.x, tcell.y)
	var run := tc.z - m.z
	for k in 3:
		_add("cyl", Transform3D(Basis(Vector3.RIGHT, Vector3.BACK, Vector3.DOWN).scaled_local(Vector3(0.07, absf(run), 0.07)),
			Vector3(m.x + (k - 1) * 0.16, h - 0.3, (m.z + tc.z) * 0.5)), Color(0.025, 0.025, 0.03) if k != 1 else C_RED * 0.6)
	var bm := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.14
	sm.height = 0.28
	sm.radial_segments = 8
	sm.rings = 4
	bm.mesh = sm
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(1.0, 0.08, 0.04)
	bm.material_override = mat
	bm.position = m + Vector3(0, top + 0.2, 0)
	bm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(bm)
	_beacons.append(bm)


func _chamber_lights(cells: Array) -> void:
	# A few cheap shadowless uplights so the huge rooms stay readable.
	for c: Vector2i in cells:
		if (c.x + 2 * c.y) % 9 != 0:
			continue
		var l := OmniLight3D.new()
		l.light_color = Color(0.45, 0.6, 0.85)
		l.light_energy = 0.45
		l.omni_range = 9.0
		l.omni_attenuation = 1.3
		l.shadow_enabled = false
		l.position = _f.cell_center(c.x, c.y, 3.4)
		add_child(l)


func _make_sites() -> void:
	for s: Dictionary in _sparks:
		var n := Node3D.new()
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.albedo_color = Color(1.0, 0.8, 0.45)
		for i in 3:
			var mi := MeshInstance3D.new()
			var bx := BoxMesh.new()
			bx.size = Vector3(0.015, 0.015, 0.1 + 0.05 * i)
			mi.mesh = bx
			mi.material_override = mat
			mi.rotation = Vector3(i * 1.1, i * 2.3, i * 0.7)
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			n.add_child(mi)
		n.position = s.p
		n.visible = false
		add_child(n)
		s["node"] = n
	var dm := StandardMaterial3D.new()
	dm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	dm.albedo_color = Color(0.5, 0.65, 0.75, 0.6)
	dm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	for s: Dictionary in _drips:
		var mi := MeshInstance3D.new()
		var bx := CapsuleMesh.new()
		bx.radius = 0.008
		bx.height = 0.05
		bx.radial_segments = 4
		bx.rings = 1
		mi.mesh = bx
		mi.material_override = dm
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.visible = false
		add_child(mi)
		s["node"] = mi
	# Sky dome that only shows while the camera is in the open yard.
	var shader := load("res://assets/shaders/sky.gdshader") as Shader
	if shader != null:
		var sm := ShaderMaterial.new()
		sm.shader = shader
		var nz := FastNoiseLite.new()
		nz.frequency = 0.02
		var nt := NoiseTexture2D.new()
		nt.noise = nz
		nt.width = 256
		nt.height = 256
		nt.seamless = true
		sm.set_shader_parameter("noise_tex", nt)
		var sph := SphereMesh.new()
		sph.radius = 80.0
		sph.height = 160.0
		sph.radial_segments = 24
		sph.rings = 12
		_sky = MeshInstance3D.new()
		_sky.mesh = sph
		_sky.material_override = sm
		_sky.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_sky.visible = false
		add_child(_sky)


# --- fixtures at every light -----------------------------------------------------------------
func _fixtures() -> void:
	for l: Dictionary in _f.lights:
		var node: Node3D = l.node
		var p := node.position
		var c := _f.cell_of(p)
		var ch := _f.cell_char(c.x, c.y)
		var h := float(FacilityMap.ROOMS.get(ch, {}).get("height", 3.0))
		if h <= 0.0:
			# Outdoor floodlight on a long cable and shade.
			_add("cyl", Transform3D(Basis.from_scale(Vector3(0.03, 3.5, 0.03)), Vector3(p.x, p.y + 0.3 + 1.7, p.z)), C_DARK)
			_add("boxm", Transform3D(Basis.from_scale(Vector3(0.85, 0.06, 0.55)), Vector3(p.x, p.y + 0.38, p.z)), C_DARK * 1.4)
			continue
		var top := h
		_add("boxm", Transform3D(Basis.from_scale(Vector3(0.72, 0.03, 0.24)), Vector3(p.x, top - 0.015, p.z)), C_METAL)
		for s in [-1.0, 1.0]:
			_add("boxm", Transform3D(Basis.from_scale(Vector3(0.03, 0.12, 0.22)), Vector3(p.x + s * 0.27, top - 0.07, p.z)), C_METAL)
		_add("box", Transform3D(Basis.from_scale(Vector3(0.5, 0.01, 0.01)), Vector3(p.x, top - 0.12, p.z - 0.1)), C_DARK)
		_add("box", Transform3D(Basis.from_scale(Vector3(0.5, 0.01, 0.01)), Vector3(p.x, top - 0.12, p.z + 0.1)), C_DARK)


# --- weather: moon, rain, dust -----------------------------------------------------------------
func _make_weather() -> void:
	_moon = DirectionalLight3D.new()
	_moon.name = "Moon"
	_moon.light_color = Color(0.5, 0.6, 0.85)
	_moon.light_energy = 0.42
	_moon.shadow_enabled = false
	_moon.rotation_degrees = Vector3(-58, 28, 0)
	_moon.visible = false
	add_child(_moon)

	_rain = GPUParticles3D.new()
	_rain.name = "Rain"
	_rain.amount = 900 if _q == 0 else 1800
	_rain.lifetime = 0.55
	_rain.local_coords = false
	_rain.visibility_aabb = AABB(Vector3(-14, -12, -14), Vector3(28, 24, 28))
	_rain.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var rm := ParticleProcessMaterial.new()
	rm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	rm.emission_box_extents = Vector3(12, 0.1, 12)
	rm.direction = Vector3(0.12, -1, 0.05)
	rm.spread = 2.0
	rm.initial_velocity_min = 20.0
	rm.initial_velocity_max = 24.0
	rm.gravity = Vector3.ZERO
	_rain.process_material = rm
	var rmesh := BoxMesh.new()
	rmesh.size = Vector3(0.005, 0.32, 0.005)
	var rmat := StandardMaterial3D.new()
	rmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	rmat.albedo_color = Color(0.62, 0.74, 0.92, 0.2)
	rmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	rmesh.material = rmat
	_rain.draw_pass_1 = rmesh
	_rain.emitting = false
	add_child(_rain)

	_dust = GPUParticles3D.new()
	_dust.name = "Dust"
	_dust.amount = 50 if _q == 0 else 130
	_dust.lifetime = 7.0
	_dust.preprocess = 7.0
	_dust.local_coords = false
	_dust.visibility_aabb = AABB(Vector3(-6, -3, -6), Vector3(12, 6, 12))
	_dust.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var dm := ParticleProcessMaterial.new()
	dm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	dm.emission_box_extents = Vector3(5, 1.5, 5)
	dm.direction = Vector3(0.2, 0.1, 0.0)
	dm.spread = 180.0
	dm.initial_velocity_min = 0.02
	dm.initial_velocity_max = 0.09
	dm.gravity = Vector3(0, -0.005, 0)
	dm.turbulence_enabled = true
	dm.turbulence_noise_strength = 0.15
	dm.turbulence_noise_scale = 2.5
	var grad := Gradient.new()
	grad.offsets = PackedFloat32Array([0.0, 0.2, 0.8, 1.0])
	grad.colors = PackedColorArray([Color(1, 1, 1, 0), Color(1, 1, 1, 1), Color(1, 1, 1, 1), Color(1, 1, 1, 0)])
	var gt := GradientTexture1D.new()
	gt.gradient = grad
	dm.color_ramp = gt
	_dust.process_material = dm
	var dmesh := SphereMesh.new()
	dmesh.radius = 0.005
	dmesh.height = 0.01
	dmesh.radial_segments = 4
	dmesh.rings = 2
	var dmat := StandardMaterial3D.new()
	dmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	dmat.vertex_color_use_as_albedo = true
	dmat.albedo_color = Color(0.75, 0.82, 0.9, 0.35)
	dmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	dmesh.material = dmat
	_dust.draw_pass_1 = dmesh
	_dust.emitting = true
	add_child(_dust)


func _is_outdoor(p: Vector3) -> bool:
	var c := _f.cell_of(p)
	var ch := _f.cell_char(c.x, c.y)
	return _f.is_room(ch) and float(FacilityMap.ROOMS[ch].height) <= 0.0


func _process(delta: float) -> void:
	var cam := get_viewport().get_camera_3d()
	if cam == null or _f == null:
		return
	var p := cam.global_position
	_t += delta
	var out := _is_outdoor(p)
	if out != _outdoor or _moon.visible != out:
		_outdoor = out
		_moon.visible = out
		_rain.emitting = out
		_dust.emitting = not out
		if _sky != null:
			_sky.visible = out
	_rain.global_position = p + Vector3(0, 8.0, 0)
	_dust.global_position = p
	if _sky != null and _outdoor:
		_sky.global_position = p
	for b in _beacons:
		b.visible = fmod(_t, 1.6) < 0.25
	for s: Dictionary in _sparks:
		var n: Node3D = s.node
		if (s.p as Vector3).distance_squared_to(p) > 256.0:
			n.visible = false
			continue
		s.t = float(s.t) - delta
		if float(s.t) <= 0.0:
			if n.visible:
				n.visible = false
				s.t = 2.0 + randf() * 9.0
			else:
				n.visible = true
				n.rotation = Vector3(randf() * 6.0, randf() * 6.0, randf() * 6.0)
				s.t = 0.06 + randf() * 0.1
	for s: Dictionary in _drips:
		var n: Node3D = s.node
		if Vector2(float(s.x) - p.x, float(s.z) - p.z).length_squared() > 225.0:
			n.visible = false
			continue
		if float(s.wait) > 0.0:
			s.wait = float(s.wait) - delta
			n.visible = false
			continue
		s.v = float(s.v) + 9.8 * delta
		s.y = float(s.y) - float(s.v) * delta
		if float(s.y) <= 0.02:
			s.y = s.top
			s.v = 0.0
			s.wait = 1.2 + randf() * 3.5
			n.visible = false
		else:
			n.visible = true
			n.position = Vector3(float(s.x), float(s.y), float(s.z))
