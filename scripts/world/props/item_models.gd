class_name ItemModels
extends RefCounted
## Procedural 3D models for every collectible / interactable (no assets). Each builder
## returns a Node3D whose origin sits at the base of the object, front facing +Z. Only
## call build() on clients with a renderer (Interactable.add_model guards that).
## Meshes and materials are cached in static vars; materials that change at runtime
## (lamps, transmitter core / rings) come from glow_unique() and are never shared.

static var _mats: Dictionary = {}
static var _meshes: Dictionary = {}

# name -> [albedo, metallic, roughness, (alpha)]
static var _pal: Dictionary = {
	"steel": [Color(0.66, 0.68, 0.70), 0.7, 0.34],
	"dsteel": [Color(0.30, 0.32, 0.34), 0.6, 0.45],
	"iron": [Color(0.17, 0.17, 0.18), 0.5, 0.55],
	"zinc": [Color(0.60, 0.64, 0.66), 0.7, 0.38],
	"brass": [Color(0.82, 0.62, 0.24), 0.75, 0.3],
	"copper": [Color(0.74, 0.40, 0.22), 0.75, 0.32],
	"black": [Color(0.04, 0.04, 0.05), 0.1, 0.5],
	"rubber": [Color(0.035, 0.035, 0.04), 0.0, 0.92],
	"pgrey": [Color(0.36, 0.37, 0.39), 0.1, 0.5],
	"plgrey": [Color(0.50, 0.51, 0.50), 0.1, 0.5],
	"reelmetal": [Color(0.30, 0.32, 0.35), 0.5, 0.4],
	"pwhite": [Color(0.86, 0.87, 0.84), 0.05, 0.42],
	"pred": [Color(0.75, 0.08, 0.06), 0.05, 0.4],
	"pyellow": [Color(0.92, 0.74, 0.1), 0.05, 0.42],
	"pblue": [Color(0.12, 0.28, 0.6), 0.05, 0.42],
	"pgreen": [Color(0.12, 0.5, 0.25), 0.05, 0.42],
	"paper": [Color(0.88, 0.85, 0.74), 0.0, 0.95],
	"paper2": [Color(0.80, 0.78, 0.68), 0.0, 0.95],
	"manila": [Color(0.74, 0.58, 0.32), 0.0, 0.9],
	"ink": [Color(0.12, 0.12, 0.14), 0.0, 0.8],
	"ceramic": [Color(0.66, 0.62, 0.52), 0.0, 0.25],
	"glass": [Color(0.55, 0.75, 0.8), 0.0, 0.05, 0.35],
	"smoke": [Color(0.08, 0.1, 0.11), 0.0, 0.08, 0.7],
	"wood": [Color(0.34, 0.23, 0.14), 0.0, 0.8],
	"olive": [Color(0.24, 0.29, 0.2), 0.4, 0.55],
	"panel": [Color(0.27, 0.31, 0.29), 0.45, 0.5],
	"panel2": [Color(0.20, 0.23, 0.22), 0.45, 0.55],
	"locker": [Color(0.28, 0.37, 0.40), 0.45, 0.5],
	"lockerd": [Color(0.20, 0.27, 0.30), 0.45, 0.55],
	"cream": [Color(0.80, 0.75, 0.60), 0.0, 0.5],
	"tabletop": [Color(0.17, 0.18, 0.17), 0.1, 0.75],
	"rust": [Color(0.42, 0.22, 0.12), 0.1, 0.9],
	"caution": [Color(0.9, 0.7, 0.05), 0.0, 0.5],
	"warn": [Color(0.85, 0.12, 0.08), 0.0, 0.5],
	"gen": [Color(0.30, 0.36, 0.24), 0.4, 0.55],
}


static func P(n: String) -> StandardMaterial3D:
	if _mats.has(n):
		return _mats[n]
	var d: Array = _pal[n]
	var m := StandardMaterial3D.new()
	m.albedo_color = d[0]
	m.metallic = d[1]
	m.roughness = d[2]
	if d.size() > 3:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		var c: Color = d[0]
		c.a = d[3]
		m.albedo_color = c
	_mats[n] = m
	return m


## Shared emissive material (static decoration: LEDs, screens).
static func glow(c: Color, e: float = 1.5) -> StandardMaterial3D:
	var key := "g%s%s" % [c.to_html(false), e]
	if _mats.has(key):
		return _mats[key]
	var m := glow_unique(c, e)
	_mats[key] = m
	return m


## Emissive material owned by one instance (its colour / energy changes at runtime).
static func glow_unique(c: Color, e: float = 1.5) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c.darkened(0.55)
	m.roughness = 0.4
	m.emission_enabled = true
	m.emission = c
	m.emission_energy_multiplier = e
	return m


# --- primitive helpers --------------------------------------------------------------
static func mi(p: Node, mesh: Mesh, m: Material, pos: Vector3 = Vector3.ZERO, rot: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var n := MeshInstance3D.new()
	n.mesh = mesh
	n.material_override = m
	n.position = pos
	n.rotation_degrees = rot
	p.add_child(n)
	return n


static func box(p: Node, size: Vector3, m: Material, pos: Vector3 = Vector3.ZERO, rot: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var key := "b%s" % size
	var mesh: Mesh = _meshes.get(key)
	if mesh == null:
		var bm := BoxMesh.new()
		bm.size = size
		mesh = bm
		_meshes[key] = mesh
	return mi(p, mesh, m, pos, rot)


static func cyl(p: Node, r: float, h: float, m: Material, pos: Vector3 = Vector3.ZERO, rot: Vector3 = Vector3.ZERO, seg: int = 16, r_top: float = -1.0) -> MeshInstance3D:
	var key := "c%s|%s|%s|%s" % [r, h, seg, r_top]
	var mesh: Mesh = _meshes.get(key)
	if mesh == null:
		var cm := CylinderMesh.new()
		cm.bottom_radius = r
		cm.top_radius = r if r_top < 0.0 else r_top
		cm.height = h
		cm.radial_segments = seg
		cm.rings = 1
		mesh = cm
		_meshes[key] = mesh
	return mi(p, mesh, m, pos, rot)


static func sphere(p: Node, r: float, m: Material, pos: Vector3 = Vector3.ZERO, scl: Vector3 = Vector3.ONE, seg: int = 14) -> MeshInstance3D:
	var key := "s%s|%s" % [r, seg]
	var mesh: Mesh = _meshes.get(key)
	if mesh == null:
		var sm := SphereMesh.new()
		sm.radius = r
		sm.height = r * 2.0
		sm.radial_segments = seg
		sm.rings = maxi(4, seg / 2)
		mesh = sm
		_meshes[key] = mesh
	var n := mi(p, mesh, m, pos)
	n.scale = scl
	return n


static func torus(p: Node, outer: float, inner: float, m: Material, pos: Vector3 = Vector3.ZERO, rot: Vector3 = Vector3.ZERO, seg: int = 20, rings: int = 8) -> MeshInstance3D:
	var key := "t%s|%s|%s|%s" % [outer, inner, seg, rings]
	var mesh: Mesh = _meshes.get(key)
	if mesh == null:
		var tm := TorusMesh.new()
		tm.outer_radius = outer
		tm.inner_radius = inner
		tm.rings = seg
		tm.ring_segments = rings
		mesh = tm
		_meshes[key] = mesh
	return mi(p, mesh, m, pos, rot)


## Surface of revolution. profile = (radius, y) points, traversed so the outward normal is
## (dy, -dr) (bottom axis -> out -> up -> top axis). flat=true gives faceted prisms (hex).
static func lathe_mesh(profile: PackedVector2Array, seg: int, flat: bool, phase: float, key: String) -> ArrayMesh:
	var ck := "l%s" % key
	if _meshes.has(ck):
		return _meshes[ck]
	var n := profile.size()
	var norms: Array[Vector2] = []
	for i in n - 1:
		var d := profile[i + 1] - profile[i]
		var nn := Vector2(d.y, -d.x)
		norms.append(nn.normalized() if nn.length() > 0.00001 else Vector2(1, 0))
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for s in seg:
		var a0 := phase + TAU * float(s) / seg
		var a1 := phase + TAU * float(s + 1) / seg
		var am := (a0 + a1) * 0.5
		for i in n - 1:
			var p0 := profile[i]
			var p1 := profile[i + 1]
			var n0 := norms[i]
			var n1 := norms[i]
			if i > 0 and norms[i - 1].dot(norms[i]) > 0.7:
				n0 = (norms[i - 1] + norms[i]).normalized()
			if i < n - 2 and norms[i + 1].dot(norms[i]) > 0.7:
				n1 = (norms[i + 1] + norms[i]).normalized()
			var v_tl := _lv(p1, n1, a1, am, flat)
			var v_tr := _lv(p1, n1, a0, am, flat)
			var v_br := _lv(p0, n0, a0, am, flat)
			var v_bl := _lv(p0, n0, a1, am, flat)
			for v: Array in [v_tl, v_tr, v_br, v_tl, v_br, v_bl]:
				st.set_normal(v[1])
				st.set_uv(Vector2(float(s) / seg, 0.0))
				st.add_vertex(v[0])
	var mesh := st.commit()
	_meshes[ck] = mesh
	return mesh


static func _lv(p: Vector2, nrm: Vector2, a: float, am: float, flat: bool) -> Array:
	var na := am if flat else a
	return [Vector3(p.x * cos(a), p.y, p.x * sin(a)), Vector3(nrm.x * cos(na), nrm.y, nrm.x * sin(na)).normalized()]


static func lathe(p: Node, profile: PackedVector2Array, m: Material, key: String, pos: Vector3 = Vector3.ZERO, rot: Vector3 = Vector3.ZERO, seg: int = 16, flat: bool = false, phase: float = 0.0) -> MeshInstance3D:
	return mi(p, lathe_mesh(profile, seg, flat, phase, "%s|%s|%s|%s" % [key, seg, flat, phase]), m, pos, rot)


static func label(p: Node, text: String, pos: Vector3, px: int, col: Color, pixel: float = 0.002, rot: Vector3 = Vector3.ZERO) -> Label3D:
	var l := Label3D.new()
	l.text = text
	l.font_size = px
	l.pixel_size = pixel
	l.modulate = col
	l.outline_size = 0
	l.position = pos
	l.rotation_degrees = rot
	p.add_child(l)
	return l


static func holder(p: Node, nm: String, pos: Vector3 = Vector3.ZERO, rot: Vector3 = Vector3.ZERO) -> Node3D:
	var h := Node3D.new()
	h.name = nm
	h.position = pos
	h.rotation_degrees = rot
	p.add_child(h)
	return h


## Pseudo text: rows of small glowing bars (screen / paper lines).
static func text_bars(p: Node, m: Material, origin: Vector3, width: float, rows: int, row_h: float, bar_h: float, seed_v: int = 1) -> void:
	for i in rows:
		var f := 0.35 + 0.65 * absf(sin(float(i * 7 + seed_v) * 1.7))
		var w := width * f
		box(p, Vector3(w, bar_h, 0.002), m, origin + Vector3(-width * 0.5 + w * 0.5, -i * row_h, 0.0))


# --- entry point --------------------------------------------------------------------
static func build(kind: String) -> Node3D:
	var r := Node3D.new()
	r.name = "Model_" + kind
	match kind:
		"stand": _stand(r)
		"bolts": _bolts(r)
		"bolt": _bolt(r, Vector3.ZERO, Vector3.ZERO, 0.075, true)
		"fuse": _fuse(r)
		"access_card": _card(r)
		"research_key": _research_key(r)
		"transmitter_key": _tx_key(r)
		"master_recording": _reel(r)
		"medkit": _medkit(r)
		"decoy": _decoy(r)
		"doc": _doc(r)
		"tape": _tape(r)
		"terminal": _terminal(r)
		"fuse_panel": _fuse_panel(r)
		"generator": _generator(r)
		"locker": _locker(r)
		"switch": _switch(r)
		"sync_panel": _sync_panel(r)
		"dial": _dial(r)
		"freq_console": _freq_console(r)
		"decision_console": _decision_console(r, true)
		"decision_console_silence": _decision_console(r, false)
		"transmitter": _transmitter(r)
	# Small things are drawn up to ~1.5x real size so they read at 1-3 m.
	var sc: float = float({"bolts": 1.5, "fuse": 1.5, "access_card": 1.6, "research_key": 1.5, "transmitter_key": 1.45,
		"medkit": 1.15, "decoy": 1.2, "tape": 1.15, "doc": 1.1, "master_recording": 1.1}.get(kind, 1.0))
	r.scale = Vector3.ONE * sc
	return r


# --- stand ---------------------------------------------------------------------------
static func _stand(r: Node3D) -> void:
	var top := P("tabletop")
	box(r, Vector3(0.52, 0.04, 0.52), top, Vector3(0, 0.78, 0))
	box(r, Vector3(0.54, 0.012, 0.54), P("dsteel"), Vector3(0, 0.754, 0))
	box(r, Vector3(0.44, 0.15, 0.44), P("panel2"), Vector3(0, 0.67, 0))
	box(r, Vector3(0.36, 0.1, 0.012), P("panel"), Vector3(0, 0.67, 0.226))
	box(r, Vector3(0.12, 0.016, 0.02), P("steel"), Vector3(0, 0.67, 0.24))
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			box(r, Vector3(0.05, 0.6, 0.05), P("iron"), Vector3(0.21 * sx, 0.3, 0.21 * sz))
	box(r, Vector3(0.44, 0.025, 0.44), P("dsteel"), Vector3(0, 0.2, 0))


# --- distraction bolts / nuts ----------------------------------------------------------
## One bolt along +Y starting at the underside of the head. center shifts it to its middle.
static func _bolt(p: Node, pos: Vector3, rot: Vector3, shank: float, center: bool = false) -> Node3D:
	var h := holder(p, "Bolt", pos, rot)
	var hr := 0.028
	var hh := 0.02
	var sr := 0.0135
	var g := holder(h, "G", Vector3(0, -(hh + shank) * 0.5 if center else 0.0, 0))
	var head := PackedVector2Array([Vector2(0, 0), Vector2(hr, 0), Vector2(hr, hh * 0.7), Vector2(hr * 0.8, hh), Vector2(0, hh)])
	lathe(g, head, P("zinc"), "bolthead", Vector3.ZERO, Vector3.ZERO, 6, true)
	box(g, Vector3(0.002, 0.002, 0.002), P("zinc"))
	# Plain shank under the head, then a visibly threaded section (stacked ridges) and a chamfered tip.
	var prof := PackedVector2Array([Vector2(0, hh - 0.002), Vector2(sr, hh - 0.002), Vector2(sr, hh + shank * 0.4)])
	var teeth := 6
	var tl := shank * 0.6 - 0.008
	var pitch := tl / teeth
	for k in teeth:
		var y := hh + shank * 0.4 + k * pitch
		prof.append(Vector2(sr * 0.82, y + 0.001))
		prof.append(Vector2(sr * 1.05, y + pitch * 0.75))
		prof.append(Vector2(sr * 1.05, y + pitch * 0.9))
	var top := hh + shank
	prof.append(Vector2(sr * 0.82, top - 0.008))
	prof.append(Vector2(sr * 0.6, top))
	prof.append(Vector2(0, top))
	lathe(g, prof, P("zinc"), "boltshaft%s" % shank, Vector3.ZERO, Vector3.ZERO, 10)
	return h


static func _nut(p: Node, pos: Vector3, rot: Vector3) -> void:
	var prof := PackedVector2Array([Vector2(0.013, 0), Vector2(0.03, 0), Vector2(0.03, 0.018), Vector2(0.0245, 0.022), Vector2(0.013, 0.022), Vector2(0.013, 0)])
	lathe(p, prof, P("dsteel"), "nut", pos, rot, 6, true)


static func _washer(p: Node, pos: Vector3, rot: Vector3) -> void:
	var prof := PackedVector2Array([Vector2(0.016, 0), Vector2(0.036, 0), Vector2(0.036, 0.005), Vector2(0.016, 0.005), Vector2(0.016, 0)])
	lathe(p, prof, P("steel"), "washer", pos, rot, 14)


static func _bolts(r: Node3D) -> void:
	_bolt(r, Vector3(-0.06, 0.026, 0.05), Vector3(0, 15, 90), 0.11)
	_bolt(r, Vector3(0.02, 0.026, -0.05), Vector3(0, -35, 90), 0.095)
	_bolt(r, Vector3(-0.02, 0.066, 0.0), Vector3(4, 80, 90), 0.12)
	_nut(r, Vector3(0.09, 0.0, 0.07), Vector3(0, 12, 0))
	_nut(r, Vector3(0.115, 0.03, -0.04), Vector3(0, 30, 90))
	_washer(r, Vector3(-0.1, 0.012, -0.07), Vector3(24, 20, 6))


# --- fuse -----------------------------------------------------------------------------
static func _fuse_body(p: Node, len: float, rad: float) -> void:
	# Built along +Y, centred.
	cyl(p, rad, len * 0.62, P("ceramic"), Vector3.ZERO, Vector3.ZERO, 16)
	for s in [-1.0, 1.0]:
		cyl(p, rad * 1.1, len * 0.19, P("brass"), Vector3(0, s * len * 0.405, 0), Vector3.ZERO, 16)
		cyl(p, rad * 1.18, len * 0.03, P("brass"), Vector3(0, s * len * 0.315, 0), Vector3.ZERO, 16)
		cyl(p, rad * 0.5, len * 0.01, P("steel"), Vector3(0, s * len * 0.502, 0), Vector3.ZERO, 8)
	cyl(p, rad * 1.015, len * 0.1, P("pred"), Vector3(0, 0, 0), Vector3.ZERO, 16)
	cyl(p, rad * 1.02, len * 0.012, P("black"), Vector3(0, len * 0.09, 0), Vector3.ZERO, 16)
	cyl(p, rad * 1.02, len * 0.012, P("black"), Vector3(0, -len * 0.09, 0), Vector3.ZERO, 16)


static func _fuse(r: Node3D) -> void:
	var h := holder(r, "F", Vector3(0, 0.03, 0.0), Vector3(0, 12, 90))
	_fuse_body(h, 0.15, 0.03)
	# A small fold of paper rating tag lying beside it.
	box(r, Vector3(0.06, 0.003, 0.04), P("paper"), Vector3(-0.09, 0.0015, 0.08), Vector3(0, 25, 0))


# --- access card ----------------------------------------------------------------------
static func _card(r: Node3D) -> void:
	var h := holder(r, "C", Vector3(0, 0.01, 0.0), Vector3(0, 8, 0))
	box(h, Vector3(0.14, 0.006, 0.088), P("pyellow"), Vector3(0, 0, 0))
	box(h, Vector3(0.14, 0.0065, 0.016), P("black"), Vector3(0, 0, -0.026))          # magnetic stripe
	box(h, Vector3(0.04, 0.0068, 0.045), P("plgrey"), Vector3(-0.038, 0, 0.018))      # photo square
	for i in 5:
		box(h, Vector3(0.05, 0.0072, 0.003), P("rust"), Vector3(-0.038 + (i - 2) * 0.004, 0, 0.018 + (i - 2) * 0.007), Vector3(0, 30 + i * 22, 0))
	for i in 3:
		box(h, Vector3(0.045 - i * 0.008, 0.0066, 0.004), P("ink"), Vector3(0.036, 0, 0.0 + i * 0.012))
	box(h, Vector3(0.14, 0.0066, 0.008), P("black"), Vector3(0, 0, 0.04))              # hazard band
	for i in 6:
		box(h, Vector3(0.012, 0.0068, 0.008), P("caution"), Vector3(-0.055 + i * 0.022, 0, 0.04))
	# lanyard hole + clip + strap
	cyl(h, 0.005, 0.0075, P("black"), Vector3(0.056, 0, -0.005), Vector3.ZERO, 10)
	torus(h, 0.016, 0.011, P("steel"), Vector3(0.078, 0.004, -0.005), Vector3(90, 0, 0), 14, 6)
	box(h, Vector3(0.005, 0.003, 0.1), P("pblue"), Vector3(0.11, 0.0, 0.05), Vector3(0, -12, 0))


# --- keys -----------------------------------------------------------------------------
static func _research_key(r: Node3D) -> void:
	var h := holder(r, "K", Vector3(0, 0.014, 0.0), Vector3(0, -15, 0))
	var br := P("brass")
	torus(h, 0.04, 0.019, br, Vector3(-0.09, 0, 0), Vector3.ZERO, 20, 8)          # bow
	box(h, Vector3(0.1, 0.012, 0.016), br, Vector3(-0.015, 0, 0))                  # shaft
	box(h, Vector3(0.012, 0.016, 0.026), br, Vector3(-0.05, 0, 0))                 # collar
	var heights := [0.02, 0.012, 0.024, 0.016]
	for i in 4:
		box(h, Vector3(0.01, 0.012, heights[i]), br, Vector3(-0.0 + i * 0.016 - 0.02, 0, 0.008 + heights[i] * 0.5))
	box(h, Vector3(0.012, 0.012, 0.01), br, Vector3(0.04, 0, 0.0))
	# paper tag on a loop of string
	torus(h, 0.022, 0.017, P("paper2"), Vector3(-0.115, 0.0, 0.02), Vector3(0, 0, 0), 10, 4)
	var tag := holder(h, "Tag", Vector3(-0.15, -0.006, 0.07), Vector3(0, 25, 0))
	box(tag, Vector3(0.1, 0.003, 0.06), P("manila"))
	box(tag, Vector3(0.1, 0.0032, 0.01), P("pred"), Vector3(0, 0, -0.02))
	text_bars(tag, P("ink"), Vector3(0, 0.003, 0.0), 0.07, 2, 0.012, 0.005)
	for b in tag.get_children():
		if b is MeshInstance3D and (b as MeshInstance3D).mesh is BoxMesh and ((b as MeshInstance3D).mesh as BoxMesh).size.z < 0.003:
			(b as Node3D).rotation_degrees.x = -90


static func _tx_key(r: Node3D) -> void:
	# Lying on its side: red-capped barrel along X, T-handle crossbar along Z on the cap end.
	var h := holder(r, "K", Vector3(0, 0.03, 0.0), Vector3(0, 14, 0))
	cyl(h, 0.02, 0.1, P("steel"), Vector3(0.03, 0, 0), Vector3(0, 0, 90), 14)
	cyl(h, 0.032, 0.05, P("pred"), Vector3(-0.045, 0, 0), Vector3(0, 0, 90), 16)
	cyl(h, 0.034, 0.012, P("rubber"), Vector3(-0.072, 0, 0), Vector3(0, 0, 90), 16)
	cyl(h, 0.012, 0.15, P("pred"), Vector3(-0.085, 0, 0), Vector3(90, 0, 0), 12)  # T crossbar
	for s in [-1.0, 1.0]:
		sphere(h, 0.016, P("pred"), Vector3(-0.085, 0, s * 0.075))
	# yellow / black safety collar
	cyl(h, 0.028, 0.014, P("pyellow"), Vector3(-0.012, 0, 0), Vector3(0, 0, 90), 14)
	cyl(h, 0.0285, 0.004, P("black"), Vector3(-0.012, 0, 0), Vector3(0, 0, 90), 14)
	# second stage: narrower pin with notches, then the tip
	cyl(h, 0.011, 0.04, P("steel"), Vector3(0.1, 0, 0), Vector3(0, 0, 90), 10)
	box(h, Vector3(0.012, 0.012, 0.012), P("steel"), Vector3(0.095, 0, 0.012))
	box(h, Vector3(0.012, 0.012, 0.012), P("steel"), Vector3(0.11, 0, -0.012))
	torus(h, 0.03, 0.021, P("dsteel"), Vector3(0.015, 0, 0), Vector3(0, 0, 90), 14, 6)   # arming collar ring
	label(h, "ARM", Vector3(-0.045, 0.033, 0), 40, Color(1, 0.95, 0.9), 0.0007, Vector3(-90, 0, 0))


# --- master reel -----------------------------------------------------------------------
static func _reel(r: Node3D) -> void:
	# Cradle + upright reel (axis towards the viewer).
	box(r, Vector3(0.2, 0.025, 0.14), P("dsteel"), Vector3(0, 0.0125, 0.0))
	box(r, Vector3(0.03, 0.05, 0.1), P("dsteel"), Vector3(-0.07, 0.04, 0.0), Vector3(0, 0, -20))
	box(r, Vector3(0.03, 0.05, 0.1), P("dsteel"), Vector3(0.07, 0.04, 0.0), Vector3(0, 0, 20))
	var h := holder(r, "Reel", Vector3(0, 0.145, 0.0), Vector3(90, 0, 0))   # local Y now points to +Z
	var rim := PackedVector2Array([Vector2(0.092, 0), Vector2(0.12, 0), Vector2(0.12, 0.006), Vector2(0.115, 0.006), Vector2(0.115, 0.0035), Vector2(0.092, 0.0035), Vector2(0.092, 0)])
	var m := P("reelmetal")
	for z in [-0.028, 0.022]:
		lathe(h, rim, m, "reelrim", Vector3(0, z, 0), Vector3.ZERO, 28)
		var hub := PackedVector2Array([Vector2(0.028, 0), Vector2(0.06, 0), Vector2(0.06, 0.004), Vector2(0.028, 0.004), Vector2(0.028, 0)])
		lathe(h, hub, m, "reelhub", Vector3(0, z, 0), Vector3.ZERO, 20)
		for i in 3:
			var a := float(i) * 120.0 + (0.0 if z < 0 else 60.0)
			var sp := holder(h, "Sp", Vector3(0, z + 0.002, 0), Vector3(0, a, 0))
			box(sp, Vector3(0.07, 0.004, 0.026), m, Vector3(0.062, 0, 0))
	cyl(h, 0.088, 0.05, P("wood"), Vector3(0, -0.003, 0), Vector3.ZERO, 28, 0.088)
	cyl(h, 0.04, 0.062, P("steel"), Vector3(0, -0.003, 0), Vector3.ZERO, 14)
	cyl(h, 0.016, 0.066, P("black"), Vector3(0, -0.003, 0), Vector3.ZERO, 10)
	# paper label on the front flange, handwriting
	var lab := holder(r, "Lab", Vector3(0.0, 0.145, 0.034))
	cyl(lab, 0.034, 0.003, P("paper"), Vector3.ZERO, Vector3(90, 0, 0), 20)
	label(lab, "0317", Vector3(0, 0.004, 0.003), 56, Color(0.7, 0.05, 0.05), 0.0006)
	torus(r, 0.092, 0.087, P("manila"), Vector3(0, 0.145, 0.019), Vector3(90, 0, 0), 28, 5)


# --- medkit / decoy ---------------------------------------------------------------------
static func _medkit(r: Node3D) -> void:
	var h := holder(r, "M", Vector3(0, 0, 0), Vector3(0, -10, 0))
	box(h, Vector3(0.26, 0.1, 0.17), P("pwhite"), Vector3(0, 0.05, 0))
	box(h, Vector3(0.264, 0.012, 0.172), P("pgrey"), Vector3(0, 0.055, 0))     # seam
	box(h, Vector3(0.275, 0.018, 0.18), P("pwhite"), Vector3(0, 0.101, 0))     # lid
	# red cross on top and on the front
	box(h, Vector3(0.1, 0.002, 0.03), P("pred"), Vector3(0, 0.111, 0))
	box(h, Vector3(0.03, 0.002, 0.1), P("pred"), Vector3(0, 0.111, 0))
	box(h, Vector3(0.09, 0.03, 0.002), P("pred"), Vector3(0, 0.03, 0.086))
	box(h, Vector3(0.03, 0.09, 0.002), P("pred"), Vector3(0, 0.03, 0.086))
	for s in [-1.0, 1.0]:
		box(h, Vector3(0.026, 0.045, 0.012), P("steel"), Vector3(0.1 * s, 0.07, 0.089))
		box(h, Vector3(0.012, 0.04, 0.012), P("steel"), Vector3(0.13 * s, 0.12, 0.0))
	box(h, Vector3(0.14, 0.016, 0.014), P("black"), Vector3(0, 0.133, 0.0))
	box(h, Vector3(0.012, 0.03, 0.014), P("black"), Vector3(-0.07, 0.12, 0.0))
	box(h, Vector3(0.012, 0.03, 0.014), P("black"), Vector3(0.07, 0.12, 0.0))


static func _decoy(r: Node3D) -> void:
	var h := holder(r, "D", Vector3(0, 0, 0), Vector3(0, 10, 0))
	box(h, Vector3(0.2, 0.09, 0.12), P("olive"), Vector3(0, 0.045, 0))
	box(h, Vector3(0.205, 0.012, 0.125), P("dsteel"), Vector3(0, 0.093, 0))
	for i in 6:   # speaker grille
		box(h, Vector3(0.095, 0.007, 0.003), P("black"), Vector3(-0.045, 0.03 + i * 0.01, 0.0615))
	box(h, Vector3(0.105, 0.07, 0.002), P("iron"), Vector3(-0.045, 0.05, 0.0605))
	for i in 2:
		cyl(h, 0.014, 0.014, P("black"), Vector3(0.05 + i * 0.035, 0.07, 0.066), Vector3(90, 0, 0), 12)
		box(h, Vector3(0.003, 0.012, 0.004), P("pwhite"), Vector3(0.05 + i * 0.035, 0.076, 0.074))
	sphere(h, 0.008, glow(Color(0.2, 1.0, 0.4), 2.0), Vector3(0.085, 0.032, 0.062))
	# telescoping antenna with ball tip, on a swivel
	cyl(h, 0.01, 0.02, P("black"), Vector3(0.08, 0.108, -0.03), Vector3.ZERO, 8)
	var ant := holder(h, "Ant", Vector3(0.08, 0.118, -0.03), Vector3(0, 0, -12))
	cyl(ant, 0.0045, 0.12, P("steel"), Vector3(0, 0.06, 0), Vector3.ZERO, 8)
	cyl(ant, 0.0032, 0.1, P("steel"), Vector3(0, 0.17, 0), Vector3.ZERO, 8)
	cyl(ant, 0.0022, 0.08, P("steel"), Vector3(0, 0.26, 0), Vector3.ZERO, 8)
	sphere(ant, 0.007, P("pred"), Vector3(0, 0.305, 0))
	box(h, Vector3(0.1, 0.012, 0.014), P("black"), Vector3(-0.02, 0.105, 0.0))     # carry strap
	for s in [-1.0, 1.0]:
		box(h, Vector3(0.012, 0.012, 0.012), P("black"), Vector3(-0.02 + 0.05 * s, 0.1, 0.0))


# --- readables --------------------------------------------------------------------------
static func _doc(r: Node3D) -> void:
	var h := holder(r, "Doc", Vector3(0, 0, 0), Vector3(0, -8, 0))
	box(h, Vector3(0.25, 0.004, 0.33), P("manila"), Vector3(0, 0.002, 0))
	box(h, Vector3(0.09, 0.004, 0.02), P("manila"), Vector3(-0.06, 0.002, -0.17))      # folder tab
	var yaws := [-7.0, 3.0, 9.0]
	for i in 3:
		var s := holder(h, "S%d" % i, Vector3(0.0 + i * 0.006, 0.006 + i * 0.0035, 0.01), Vector3(0, yaws[i], 0))
		box(s, Vector3(0.21, 0.0025, 0.29), P("paper") if i != 1 else P("paper2"))
		if i == 2:
			text_bars(s, P("ink"), Vector3(0, 0.002, -0.1), 0.15, 9, 0.02, 0.005, 3)
			for b in s.get_children():
				if b is MeshInstance3D and ((b as MeshInstance3D).mesh as BoxMesh).size.z < 0.003:
					(b as Node3D).rotation_degrees.x = -90
					(b as Node3D).position.y = 0.0022
			box(s, Vector3(0.12, 0.003, 0.03), P("warn"), Vector3(0.02, 0.0025, 0.1), Vector3(0, -8, 0))
	box(h, Vector3(0.02, 0.01, 0.06), P("steel"), Vector3(-0.1, 0.02, -0.12), Vector3(0, 0, 0))       # paper clip block
	torus(h, 0.012, 0.009, P("steel"), Vector3(-0.1, 0.027, -0.12), Vector3(90, 0, 0), 8, 4)


static func _tape(r: Node3D) -> void:
	var h := holder(r, "Rec", Vector3(-0.065, 0, 0.0), Vector3(0, -6, 0))
	box(h, Vector3(0.28, 0.07, 0.17), P("pgrey"), Vector3(0, 0.035, 0))
	box(h, Vector3(0.286, 0.012, 0.176), P("iron"), Vector3(0, 0.07, 0))
	# cassette window with the visible cassette + hubs
	box(h, Vector3(0.115, 0.004, 0.075), P("smoke"), Vector3(0.04, 0.077, -0.025))
	box(h, Vector3(0.1, 0.003, 0.062), P("cream"), Vector3(0.04, 0.0735, -0.025))
	for s in [-1.0, 1.0]:
		cyl(h, 0.014, 0.004, P("pwhite"), Vector3(0.04 + s * 0.026, 0.0765, -0.025), Vector3.ZERO, 12)
		cyl(h, 0.006, 0.005, P("black"), Vector3(0.04 + s * 0.026, 0.0775, -0.025), Vector3.ZERO, 8)
	# speaker grille
	box(h, Vector3(0.085, 0.003, 0.1), P("black"), Vector3(-0.085, 0.077, -0.01))
	for i in 7:
		box(h, Vector3(0.075, 0.004, 0.004), P("plgrey"), Vector3(-0.085, 0.0775, -0.04 + i * 0.0125))
	# transport keys along the front edge
	for i in 5:
		var col := P("pred") if i == 1 else P("plgrey")
		box(h, Vector3(0.036, 0.022, 0.028), col, Vector3(-0.07 + i * 0.045, 0.082, 0.07))
	box(h, Vector3(0.24, 0.006, 0.01), P("black"), Vector3(0, 0.077, 0.052))
	# VU meter + tuning knob
	box(h, Vector3(0.05, 0.003, 0.03), P("paper"), Vector3(0.1, 0.077, 0.015))
	box(h, Vector3(0.002, 0.004, 0.02), P("pred"), Vector3(0.105, 0.0785, 0.015), Vector3(0, 25, 0))
	# carry strap
	for s in [-1.0, 1.0]:
		box(h, Vector3(0.012, 0.05, 0.012), P("rubber"), Vector3(0.12 * s, 0.1, -0.085))
	box(h, Vector3(0.26, 0.012, 0.012), P("rubber"), Vector3(0, 0.126, -0.085))
	# loose cassette beside it
	var c := holder(r, "Cas", Vector3(0.18, 0.0, 0.03), Vector3(0, 18, 0))
	box(c, Vector3(0.105, 0.016, 0.068), P("pwhite"), Vector3(0, 0.008, 0))
	box(c, Vector3(0.09, 0.0175, 0.034), P("paper"), Vector3(0, 0.0088, -0.008))
	box(c, Vector3(0.05, 0.018, 0.016), P("smoke"), Vector3(0, 0.009, 0.0))
	for s in [-1.0, 1.0]:
		cyl(c, 0.008, 0.0185, P("black"), Vector3(0.03 * s, 0.0092, 0.0), Vector3.ZERO, 10)
	box(c, Vector3(0.05, 0.0178, 0.004), P("pred"), Vector3(-0.01, 0.0089, -0.022))


static func _terminal(r: Node3D) -> void:
	# Desk pedestal (0.7 x 0.72 x 0.5) with a CRT and a keyboard on it.
	box(r, Vector3(0.7, 0.7, 0.5), P("panel2"), Vector3(0, 0.35, 0))
	box(r, Vector3(0.74, 0.04, 0.54), P("dsteel"), Vector3(0, 0.72, 0))
	for i in 3:
		box(r, Vector3(0.6, 0.15, 0.01), P("panel"), Vector3(0, 0.12 + i * 0.2, 0.256))
		box(r, Vector3(0.14, 0.016, 0.016), P("steel"), Vector3(0, 0.12 + i * 0.2, 0.266))
	# CRT: chunky bezel, tapered tube housing, glowing text screen
	box(r, Vector3(0.52, 0.42, 0.1), P("cream"), Vector3(0, 1.0, 0.08))
	var tube := PackedVector2Array([Vector2(0, 0), Vector2(0.25, 0), Vector2(0.25, 0.08), Vector2(0.14, 0.26), Vector2(0, 0.26)])
	var th := holder(r, "Tube", Vector3(0, 1.0, 0.03), Vector3(-90, 0, 0))
	th.scale = Vector3(1.35, 1, 1.1)
	lathe(th, tube, P("cream"), "crt", Vector3.ZERO, Vector3.ZERO, 4, true, PI * 0.25)
	box(r, Vector3(0.43, 0.33, 0.012), P("black"), Vector3(0, 1.0, 0.134))
	box(r, Vector3(0.4, 0.3, 0.006), glow(Color(0.05, 0.42, 0.22), 1.2), Vector3(0, 1.0, 0.14))
	text_bars(r, glow(Color(0.5, 1.0, 0.65), 1.8), Vector3(0, 1.115, 0.145), 0.3, 8, 0.03, 0.009, 5)
	box(r, Vector3(0.025, 0.012, 0.004), glow(Color(0.7, 1.0, 0.8), 2.5), Vector3(-0.08, 1.115 - 8 * 0.03, 0.146))
	cyl(r, 0.01, 0.012, glow(Color(0.2, 1.0, 0.3), 2.0), Vector3(0.2, 0.83, 0.142), Vector3(90, 0, 0), 8)
	box(r, Vector3(0.1, 0.012, 0.01), P("pgrey"), Vector3(-0.1, 0.83, 0.136))
	# keyboard
	var kb := holder(r, "KB", Vector3(0, 0.745, 0.17), Vector3(8, 0, 0))
	box(kb, Vector3(0.42, 0.022, 0.15), P("cream"), Vector3(0, 0.011, 0))
	for row in 4:
		var wd := 0.38 if row < 3 else 0.2
		box(kb, Vector3(wd, 0.012, 0.022), P("pgrey"), Vector3(0, 0.026, -0.05 + row * 0.03))
		if row < 3:
			for k in 6:
				box(kb, Vector3(0.002, 0.013, 0.022), P("cream"), Vector3(-0.3 * 0.5 + k * 0.06, 0.027, -0.05 + row * 0.03))
	# cable
	cyl(r, 0.008, 0.3, P("rubber"), Vector3(0.0, 0.76, -0.12), Vector3(0, 0, 90), 6)


# --- fuse panel / generator -----------------------------------------------------------------
static func _fuse_panel(r: Node3D) -> void:
	var g := P("panel")
	# enclosure, open front frame, dark inner back plate
	box(r, Vector3(1.0, 1.3, 0.2), P("panel2"), Vector3(0, 1.3, 0))
	for s in [-1.0, 1.0]:
		box(r, Vector3(0.06, 1.3, 0.06), g, Vector3(0.47 * s, 1.3, 0.12))
	box(r, Vector3(1.0, 0.06, 0.06), g, Vector3(0, 1.92, 0.12))
	box(r, Vector3(1.0, 0.06, 0.06), g, Vector3(0, 0.68, 0.12))
	box(r, Vector3(0.88, 1.18, 0.02), P("iron"), Vector3(0, 1.3, 0.1))
	# rail + two fuse bays (porcelain base, clips, label)
	for i in 2:
		var x := -0.22 + 0.44 * i
		box(r, Vector3(0.3, 0.46, 0.05), P("ceramic"), Vector3(x, 1.5, 0.13))
		for sy in [-1.0, 1.0]:
			box(r, Vector3(0.1, 0.07, 0.05), P("copper"), Vector3(x, 1.5 + 0.2 * sy, 0.17))
			box(r, Vector3(0.012, 0.06, 0.06), P("copper"), Vector3(x - 0.05, 1.5 + 0.2 * sy, 0.19))
			box(r, Vector3(0.012, 0.06, 0.06), P("copper"), Vector3(x + 0.05, 1.5 + 0.2 * sy, 0.19))
		box(r, Vector3(0.1, 0.045, 0.004), P("paper"), Vector3(x, 1.71, 0.16))
		label(r, "F%d" % (i + 1), Vector3(x, 1.71, 0.163), 48, Color(0.1, 0.1, 0.1), 0.0013)
		var f := holder(r, "Fuse%d" % i, Vector3(x, 1.5, 0.215), Vector3(0, 0, 0))
		_fuse_body(f, 0.34, 0.03)
		sphere(f, 0.012, glow(Color(1.0, 0.55, 0.12), 2.0), Vector3(0, 0.0, 0.035))
	# breaker row under a hinged cover flap + latch
	box(r, Vector3(0.8, 0.3, 0.02), g, Vector3(0, 0.95, 0.15))
	box(r, Vector3(0.8, 0.012, 0.03), P("dsteel"), Vector3(0, 1.1, 0.155))
	cyl(r, 0.018, 0.04, P("steel"), Vector3(0.3, 0.95, 0.18), Vector3(90, 0, 0), 10)
	box(r, Vector3(0.05, 0.012, 0.004), P("caution"), Vector3(-0.3, 0.95, 0.162))
	for i in 4:
		box(r, Vector3(0.05, 0.08, 0.03), P("black"), Vector3(-0.27 + i * 0.065, 0.82, 0.14))
		box(r, Vector3(0.02, 0.03, 0.02), P("pwhite"), Vector3(-0.27 + i * 0.065, 0.835, 0.16))
	box(r, Vector3(0.32, 0.1, 0.004), P("caution"), Vector3(0.0, 0.76, 0.131))
	label(r, "HV", Vector3(0.0, 0.76, 0.134), 30, Color(0.05, 0.05, 0.05), 0.0014)
	# conduit up into the ceiling + side feed
	cyl(r, 0.035, 1.2, P("zinc"), Vector3(-0.3, 2.55, -0.03), Vector3.ZERO, 10)
	cyl(r, 0.045, 0.05, P("dsteel"), Vector3(-0.3, 1.96, -0.03), Vector3.ZERO, 10)
	# floor-standing housing under the panel with vents
	box(r, Vector3(1.0, 0.65, 0.35), P("panel2"), Vector3(0, 0.325, -0.025))
	for i in 6:
		box(r, Vector3(0.5, 0.012, 0.01), P("black"), Vector3(0, 0.12 + i * 0.065, 0.155))
	box(r, Vector3(1.04, 0.03, 0.39), P("dsteel"), Vector3(0, 0.66, -0.025))
	box(r, Vector3(0.08, 0.14, 0.01), P("caution"), Vector3(0.38, 0.35, 0.155))


static func _generator(r: Node3D) -> void:
	var o := P("gen")
	box(r, Vector3(1.6, 0.1, 1.0), P("iron"), Vector3(0, 0.05, 0))                 # skid
	box(r, Vector3(1.6, 0.9, 1.0), o, Vector3(0, 0.55, 0)).scale = Vector3(1, 1, 1)
	box(r, Vector3(1.66, 0.05, 1.06), P("dsteel"), Vector3(0, 1.02, 0))
	# fuel tank on top (horizontal cylinder) with cap + gauge
	cyl(r, 0.2, 1.1, P("pred"), Vector3(-0.15, 1.24, -0.12), Vector3(0, 0, 90), 18)
	cyl(r, 0.06, 0.05, P("black"), Vector3(-0.5, 1.46, -0.12), Vector3.ZERO, 10)
	cyl(r, 0.04, 0.03, P("steel"), Vector3(-0.5, 1.5, -0.12), Vector3.ZERO, 10)
	# exhaust: muffler drum + stack with elbow
	cyl(r, 0.12, 0.36, P("dsteel"), Vector3(0.55, 1.2, -0.25), Vector3.ZERO, 14)
	cyl(r, 0.045, 0.5, P("iron"), Vector3(0.55, 1.62, -0.25), Vector3.ZERO, 10)
	cyl(r, 0.05, 0.05, P("rust"), Vector3(0.55, 1.88, -0.25), Vector3.ZERO, 10)
	# alternator drum + vents on the front-left, grille slats
	cyl(r, 0.3, 0.2, P("dsteel"), Vector3(-0.55, 0.62, 0.55), Vector3(90, 0, 0), 18)
	for i in 8:
		box(r, Vector3(0.52, 0.025, 0.02), P("black"), Vector3(-0.35, 0.28 + i * 0.07, 0.505))
	# control box with gauges, status plate and the start lever
	box(r, Vector3(0.52, 0.62, 0.14), P("dsteel"), Vector3(0.1, 1.3 - 0.0, 0.56)).position.y = 0.7
	box(r, Vector3(0.46, 0.55, 0.012), P("iron"), Vector3(0.1, 0.7, 0.636))
	for i in 2:
		cyl(r, 0.055, 0.02, P("pwhite"), Vector3(-0.03 + i * 0.26, 0.9, 0.65), Vector3(90, 0, 0), 16)
		box(r, Vector3(0.004, 0.045, 0.004), P("pred"), Vector3(-0.03 + i * 0.26, 0.9, 0.662), Vector3(0, 0, 25 + i * 40))
	box(r, Vector3(0.1, 0.34, 0.016), P("black"), Vector3(0.1, 0.62, 0.65))          # lever slot
	cyl(r, 0.05, 0.03, P("steel"), Vector3(0.1, 0.62, 0.665), Vector3(90, 0, 0), 12)
	var lv := holder(r, "Lever", Vector3(0.1, 0.62, 0.68), Vector3(-30, 0, 0))
	lv = holder(lv, "Arm", Vector3.ZERO, Vector3(40, 0, 0))   # script poses: off ~10 deg, on ~100 deg
	cyl(lv, 0.014, 0.34, P("steel"), Vector3(0, 0.15, 0), Vector3.ZERO, 8)
	sphere(lv, 0.04, P("pred"), Vector3(0, 0.33, 0))
	box(r, Vector3(0.2, 0.05, 0.004), P("caution"), Vector3(0.1, 0.43, 0.644))
	label(r, "START", Vector3(0.1, 0.43, 0.647), 28, Color(0.05, 0.05, 0.05), 0.0012)
	# frame rails + feet + hand-wheel on the side
	for s in [-1.0, 1.0]:
		cyl(r, 0.02, 0.9, P("steel"), Vector3(0.85 * s, 0.55, 0.45), Vector3.ZERO, 8)
	cyl(r, 0.1, 0.07, P("rubber"), Vector3(-0.7, 0.1, 0.48), Vector3(0, 0, 90), 12)
	cyl(r, 0.1, 0.07, P("rubber"), Vector3(0.7, 0.1, 0.48), Vector3(0, 0, 90), 12)


# --- locker -------------------------------------------------------------------------------
static func _locker(r: Node3D) -> void:
	var b := P("locker")
	box(r, Vector3(0.8, 2.0, 0.7), P("lockerd"), Vector3(0, 1.0, 0))
	box(r, Vector3(0.78, 1.94, 0.025), b, Vector3(0, 1.0, 0.36))                    # door slab
	box(r, Vector3(0.7, 1.82, 0.012), P("lockerd"), Vector3(0, 1.0, 0.376))          # raised panel
	box(r, Vector3(0.82, 0.05, 0.72), P("iron"), Vector3(0, 0.025, 0))
	box(r, Vector3(0.82, 0.05, 0.72), P("dsteel"), Vector3(0, 2.0, 0))
	for i in 5:
		box(r, Vector3(0.56, 0.028, 0.014), P("black"), Vector3(0, 1.82 - i * 0.06, 0.384))
	for i in 3:
		box(r, Vector3(0.56, 0.028, 0.014), P("black"), Vector3(0, 0.3 - i * 0.06 + 0.06, 0.384))
	box(r, Vector3(0.025, 0.2, 0.03), P("steel"), Vector3(0.28, 1.05, 0.4))          # handle
	box(r, Vector3(0.06, 0.08, 0.015), P("dsteel"), Vector3(0.28, 1.05, 0.388))
	cyl(r, 0.02, 0.03, P("brass"), Vector3(0.28, 0.9, 0.395), Vector3(90, 0, 0), 10)
	box(r, Vector3(0.1, 0.05, 0.004), P("paper"), Vector3(0.0, 1.62, 0.384))
	for i in 3:
		cyl(r, 0.012, 0.1, P("steel"), Vector3(-0.38, 0.5 + i * 0.5, 0.36), Vector3.ZERO, 8)
	box(r, Vector3(0.78, 0.01, 0.01), P("rust"), Vector3(0, 0.13, 0.383))


# --- wall consoles --------------------------------------------------------------------------
static func _switch(r: Node3D) -> void:
	var g := P("panel")
	box(r, Vector3(0.7, 0.9, 0.18), P("panel2"), Vector3(0, 1.25, 0))
	box(r, Vector3(0.74, 0.04, 0.2), g, Vector3(0, 1.72, 0))
	for s in [-1.0, 1.0]:
		box(r, Vector3(0.05, 0.86, 0.04), g, Vector3(0.325 * s, 1.25, 0.1))
	box(r, Vector3(0.6, 0.78, 0.02), P("iron"), Vector3(0, 1.25, 0.095))
	box(r, Vector3(0.14, 0.62, 0.025), P("black"), Vector3(0, 1.25, 0.11))             # guide slot
	box(r, Vector3(0.3, 0.12, 0.05), P("ceramic"), Vector3(0, 0.98, 0.12))              # base block
	cyl(r, 0.045, 0.05, P("brass"), Vector3(0, 1.07, 0.15), Vector3(90, 0, 0), 14)
	var lv := holder(r, "Lever", Vector3(0, 1.07, 0.18), Vector3(-35, 0, 0))
	lv = holder(lv, "Arm", Vector3.ZERO, Vector3(35, 0, 0))   # off = upright, on = thrown forward
	cyl(lv, 0.016, 0.42, P("steel"), Vector3(0, 0.18, 0), Vector3.ZERO, 8)
	cyl(lv, 0.035, 0.12, P("pyellow"), Vector3(0, 0.4, 0), Vector3.ZERO, 12)
	box(r, Vector3(0.3, 0.05, 0.004), P("caution"), Vector3(0, 1.6, 0.108))
	label(r, "MAIN", Vector3(0, 1.6, 0.111), 28, Color(0.05, 0.05, 0.05), 0.0012)
	# lamp (lit only when on) in a bezel
	torus(r, 0.07, 0.05, P("dsteel"), Vector3(0.22, 1.5, 0.11), Vector3(90, 0, 0), 14, 6)
	var lamp := sphere(r, 0.05, glow_unique(Color(0.2, 1.0, 0.4), 2.2), Vector3(0.22, 1.5, 0.11), Vector3(1, 1, 0.6))
	lamp.name = "Lamp"
	# floor cabinet + conduit
	box(r, Vector3(0.7, 0.8, 0.3), P("panel2"), Vector3(0, 0.4, -0.05))
	for i in 4:
		box(r, Vector3(0.4, 0.012, 0.01), P("black"), Vector3(0, 0.15 + i * 0.06, 0.1))
	cyl(r, 0.03, 0.9, P("zinc"), Vector3(-0.25, 0.8, 0.02), Vector3.ZERO, 8)
	cyl(r, 0.03, 0.8, P("zinc"), Vector3(0.28, 2.15, -0.02), Vector3.ZERO, 8)


static func _sync_panel(r: Node3D) -> void:
	var g := P("panel")
	box(r, Vector3(1.0, 1.2, 0.2), P("panel2"), Vector3(0, 1.3, 0))
	for s in [-1.0, 1.0]:
		box(r, Vector3(0.05, 1.16, 0.04), g, Vector3(0.475 * s, 1.3, 0.11))
	box(r, Vector3(1.0, 0.05, 0.04), g, Vector3(0, 1.875, 0.11))
	box(r, Vector3(1.0, 0.05, 0.04), g, Vector3(0, 0.725, 0.11))
	box(r, Vector3(0.9, 1.1, 0.02), P("iron"), Vector3(0, 1.3, 0.1))
	# vertical slot track the handle slides in, and its end stops
	box(r, Vector3(0.1, 0.62, 0.02), P("black"), Vector3(0, 1.3, 0.112))
	box(r, Vector3(0.2, 0.04, 0.04), P("steel"), Vector3(0, 0.98, 0.12))
	box(r, Vector3(0.2, 0.04, 0.04), P("steel"), Vector3(0, 1.62, 0.12))
	# sliding grab bar handle (y animated by the script)
	var hd := holder(r, "Handle", Vector3(0, 1.15, 0.16))
	cyl(hd, 0.022, 0.5, P("pyellow"), Vector3.ZERO, Vector3(0, 0, 90), 12)
	for s in [-1.0, 1.0]:
		cyl(hd, 0.03, 0.02, P("steel"), Vector3(0.25 * s, 0, 0), Vector3(0, 0, 90), 12)
		box(hd, Vector3(0.04, 0.04, 0.06), P("steel"), Vector3(0.0 + 0.1 * s, 0, -0.03))
	# status lamp in a bezel at the top
	torus(r, 0.13, 0.095, P("dsteel"), Vector3(0, 1.65, 0.11), Vector3(90, 0, 0), 18, 6)
	var lamp := sphere(r, 0.1, glow_unique(Color(0.9, 0.15, 0.1), 1.6), Vector3(0, 1.65, 0.11), Vector3(1, 1, 0.55))
	lamp.name = "Lamp"
	# sockets + cables linking to the partner panel, sync label
	for s in [-1.0, 1.0]:
		cyl(r, 0.035, 0.03, P("black"), Vector3(0.35 * s, 1.0, 0.115), Vector3(90, 0, 0), 12)
		cyl(r, 0.012, 0.35, P("rubber"), Vector3(0.35 * s, 0.8, 0.13), Vector3.ZERO, 6)
	box(r, Vector3(0.36, 0.08, 0.004), P("caution"), Vector3(0, 1.88 - 0.15, 0.113)).position.y = 1.4
	label(r, "SYNC", Vector3(0, 1.4, 0.116), 34, Color(0.05, 0.05, 0.05), 0.0012)
	box(r, Vector3(1.0, 0.7, 0.3), P("panel2"), Vector3(0, 0.35, -0.05))
	for i in 4:
		box(r, Vector3(0.5, 0.012, 0.01), P("black"), Vector3(0, 0.15 + i * 0.07, 0.1))


static func _dial(r: Node3D) -> void:
	box(r, Vector3(0.6, 0.7, 0.2), P("panel2"), Vector3(0, 1.2, 0))
	box(r, Vector3(0.56, 0.66, 0.02), P("iron"), Vector3(0, 1.2, 0.1))
	box(r, Vector3(0.5, 0.3, 0.014), P("black"), Vector3(0, 1.38, 0.112))               # display backing
	box(r, Vector3(0.52, 0.02, 0.02), P("steel"), Vector3(0, 1.545, 0.12))
	box(r, Vector3(0.52, 0.02, 0.02), P("steel"), Vector3(0, 1.225, 0.12))
	# printed scale ring with the ten digits around the knob
	var cy := 1.05
	for i in 10:
		var a := deg_to_rad(36.0 * i)
		box(r, Vector3(0.008, 0.026, 0.004), P("pwhite"), Vector3(sin(a) * 0.12, cy + cos(a) * 0.12, 0.112), Vector3(0, 0, -36.0 * i))
		label(r, str(i), Vector3(sin(a) * 0.155, cy + cos(a) * 0.155, 0.113), 26, Color(0.92, 0.92, 0.85), 0.0012)
	cyl(r, 0.1, 0.03, P("dsteel"), Vector3(0, cy, 0.125), Vector3(90, 0, 0), 24)
	# knurled knob (turns) with a pointer
	var kn := holder(r, "Knob", Vector3(0, cy, 0.145))
	cyl(kn, 0.07, 0.06, P("plgrey"), Vector3.ZERO, Vector3(90, 0, 0), 20)
	for i in 10:
		var a2 := deg_to_rad(36.0 * i)
		cyl(kn, 0.008, 0.06, P("plgrey"), Vector3(sin(a2) * 0.071, cos(a2) * 0.071, 0.0), Vector3(90, 0, 0), 5)
	cyl(kn, 0.05, 0.012, P("black"), Vector3(0, 0, 0.034), Vector3(90, 0, 0), 20)
	box(kn, Vector3(0.016, 0.1, 0.012), P("pred"), Vector3(0, 0.03, 0.04))
	# pedestal vents + conduit
	box(r, Vector3(0.6, 0.85, 0.4), P("panel2"), Vector3(0, 0.425, -0.1))
	for i in 5:
		box(r, Vector3(0.36, 0.012, 0.01), P("black"), Vector3(0, 0.2 + i * 0.06, 0.1))
	box(r, Vector3(0.04, 0.14, 0.006), P("caution"), Vector3(0.22, 0.6, 0.102))


static func _freq_console(r: Node3D) -> void:
	box(r, Vector3(0.6, 0.9, 0.2), P("panel2"), Vector3(0, 1.2, 0))
	box(r, Vector3(0.56, 0.86, 0.02), P("iron"), Vector3(0, 1.2, 0.1))
	box(r, Vector3(0.1, 0.55, 0.02), P("black"), Vector3(0, 1.2, 0.112))
	box(r, Vector3(0.26, 0.06, 0.04), P("steel"), Vector3(0, 0.9, 0.12))
	box(r, Vector3(0.18, 0.04, 0.04), P("steel"), Vector3(0, 1.5, 0.12))
	cyl(r, 0.05, 0.05, P("brass"), Vector3(0, 0.98, 0.14), Vector3(90, 0, 0), 14)
	var lv := holder(r, "Lever", Vector3(0, 0.98, 0.17), Vector3(-35, 0, 0))
	lv = holder(lv, "Arm", Vector3.ZERO, Vector3(35, 0, 0))
	cyl(lv, 0.017, 0.46, P("steel"), Vector3(0, 0.2, 0), Vector3.ZERO, 8)
	sphere(lv, 0.045, P("pred"), Vector3(0, 0.45, 0))
	torus(r, 0.1, 0.065, P("dsteel"), Vector3(0, 1.58, 0.11), Vector3(90, 0, 0), 16, 6)
	var lamp := sphere(r, 0.07, glow_unique(Color(0.9, 0.15, 0.1), 1.6), Vector3(0, 1.58, 0.11), Vector3(1, 1, 0.55))
	lamp.name = "Lamp"
	for i in 3:
		box(r, Vector3(0.1, 0.05, 0.01), P("black"), Vector3(-0.16 + i * 0.16, 0.75, 0.108))
		sphere(r, 0.008, glow(Color(0.3, 0.9, 0.9), 1.2), Vector3(-0.16 + i * 0.16, 0.75, 0.118))
	label(r, "CARRIER LOCK", Vector3(0, 0.82, 0.114), 30, Color(0.85, 0.85, 0.8), 0.0011)
	box(r, Vector3(0.6, 0.85, 0.4), P("panel2"), Vector3(0, 0.425, -0.1))
	for i in 5:
		box(r, Vector3(0.36, 0.012, 0.01), P("black"), Vector3(0, 0.2 + i * 0.06, 0.1))


static func _decision_console(r: Node3D, broadcast: bool) -> void:
	var col := Color(0.3, 0.75, 1.0) if broadcast else Color(0.95, 0.2, 0.12)
	box(r, Vector3(1.3, 1.0, 0.7), P("panel2"), Vector3(0, 0.5, 0))
	box(r, Vector3(1.34, 0.05, 0.74), P("dsteel"), Vector3(0, 1.02, 0.0))
	for i in 5:
		box(r, Vector3(0.8, 0.014, 0.01), P("black"), Vector3(0, 0.15 + i * 0.07, 0.355))
	# rear screen panel: bezel + glowing coloured face (the script adds the text label in front)
	box(r, Vector3(1.2, 0.6, 0.06), P("iron"), Vector3(0, 1.33, -0.27))
	box(r, Vector3(1.1, 0.5, 0.04), glow(col, 0.9), Vector3(0, 1.33, -0.215))
	# angled control deck with toggles and key switch
	var deck := holder(r, "Deck", Vector3(0, 1.05, 0.12), Vector3(-12, 0, 0))
	box(deck, Vector3(1.2, 0.04, 0.4), P("pgrey"), Vector3(0, 0.02, 0))
	for i in 5:
		box(deck, Vector3(0.02, 0.05, 0.02), P("steel"), Vector3(-0.5 + i * 0.065, 0.065, 0.12))
		sphere(deck, 0.01, P("black"), Vector3(-0.5 + i * 0.065, 0.09, 0.12))
	cyl(deck, 0.03, 0.03, P("brass"), Vector3(0.5, 0.055, 0.1), Vector3.ZERO, 12)
	box(deck, Vector3(0.008, 0.012, 0.03), P("black"), Vector3(0.5, 0.075, 0.1))
	for i in 3:
		sphere(deck, 0.012, glow(Color(0.9, 0.8, 0.3), 1.0), Vector3(0.38, 0.045, 0.13 - i * 0.05))
	# the big commit button: dome (lamp) inside a hinged guard cage
	cyl(deck, 0.14, 0.03, P("pyellow"), Vector3(0, 0.055, 0.0), Vector3.ZERO, 20)
	var dome := sphere(deck, 0.1, glow_unique(col, 0.3), Vector3(0, 0.075, 0.0), Vector3(1, 0.55, 1), 18)
	dome.name = "Lamp"
	for i in 4:
		var a := deg_to_rad(45 + 90 * i)
		cyl(deck, 0.006, 0.17, P("steel"), Vector3(sin(a) * 0.14, 0.14, cos(a) * 0.14), Vector3(0, 0, 0), 6)
	torus(deck, 0.145, 0.13, P("steel"), Vector3(0, 0.225, 0), Vector3.ZERO, 18, 5)


# --- transmitter -----------------------------------------------------------------------------
static func _transmitter(r: Node3D) -> void:
	var st := P("dsteel")
	# stepped plinth with corner bolts
	box(r, Vector3(2.2, 0.3, 2.2), P("iron"), Vector3(0, 0.15, 0))
	box(r, Vector3(1.9, 0.2, 1.9), st, Vector3(0, 0.4, 0))
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			cyl(r, 0.06, 0.05, P("steel"), Vector3(0.95 * sx, 0.33, 0.95 * sz), Vector3.ZERO, 6)
	# machine body with a front panel: key slot, reel slot, status lights
	box(r, Vector3(0.9, 1.1, 0.9), P("panel2"), Vector3(0, 1.05, 0))
	box(r, Vector3(0.7, 0.7, 0.03), P("iron"), Vector3(0, 1.05, 0.455))
	cyl(r, 0.18, 0.04, P("dsteel"), Vector3(-0.0, 1.2, 0.47), Vector3(90, 0, 0), 20)             # reel slot
	cyl(r, 0.06, 0.05, P("steel"), Vector3(0, 1.2, 0.48), Vector3(90, 0, 0), 10)
	cyl(r, 0.045, 0.06, P("black"), Vector3(-0.22, 0.86, 0.48), Vector3(90, 0, 0), 12)           # key switch
	box(r, Vector3(0.008, 0.05, 0.01), P("brass"), Vector3(-0.22, 0.86, 0.51))
	for i in 3:
		sphere(r, 0.02, glow(Color(0.9, 0.3, 0.2) if i == 0 else Color(0.3, 0.9, 0.4), 1.5), Vector3(0.05 + i * 0.08, 0.86, 0.47))
	box(r, Vector3(0.94, 0.05, 0.94), st, Vector3(0, 1.62, 0))
	for i in 5:
		box(r, Vector3(0.5, 0.012, 0.01), P("black"), Vector3(0, 0.55 + i * 0.05, 0.46))
	# glowing core: sphere in a cage of hoops
	var core := sphere(r, 0.22, glow_unique(Color(0.5, 0.6, 0.7), 0.4), Vector3(0, 1.88, 0), Vector3.ONE, 16)
	core.name = "Core"
	for i in 3:
		torus(r, 0.3, 0.285, P("steel"), Vector3(0, 1.88, 0), Vector3(0, 60 * i, 90), 18, 5)
	cyl(r, 0.16, 0.12, st, Vector3(0, 1.69, 0), Vector3.ZERO, 12)
	# lattice mast: central tube + ribs + 4 slim struts
	cyl(r, 0.1, 6.0, P("steel"), Vector3(0, 4.9, 0), Vector3.ZERO, 12)
	for i in 8:
		cyl(r, 0.15, 0.06, st, Vector3(0, 2.4 + i * 0.75, 0), Vector3.ZERO, 12)
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			cyl(r, 0.02, 3.2, P("zinc"), Vector3(0.2 * sx, 3.4, 0.2 * sz), Vector3.ZERO, 6, 0.012)
	cyl(r, 0.018, 0.5, P("pred"), Vector3(0, 8.1, 0), Vector3.ZERO, 6)
	sphere(r, 0.05, glow(Color(1.0, 0.1, 0.1), 3.0), Vector3(0, 8.4, 0))
	# emitter rings; each carries four nodes so its spin is visible
	for i in 3:
		var rad := 1.3 - i * 0.3
		var rg := torus(r, rad, rad - 0.07, glow_unique(Color(0.35, 0.4, 0.45), 0.2), Vector3(0, 3.6 + i * 1.6, 0), Vector3.ZERO, 28, 8)
		rg.name = "Ring%d" % i
		for k in 4:
			var a := deg_to_rad(90 * k)
			box(rg, Vector3(0.2, 0.2, 0.2), P("steel"), Vector3(sin(a) * (rad - 0.035), 0, cos(a) * (rad - 0.035)), Vector3(0, rad_to_deg(a), 0))
			box(rg, Vector3(0.04, 0.04, 0.5), P("steel"), Vector3(sin(a) * (rad * 0.5), 0, cos(a) * (rad * 0.5)), Vector3(0, rad_to_deg(a) + 180.0, 0))
