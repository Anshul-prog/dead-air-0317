extends "res://scripts/test/scenarios/qa_lib.gd"
## Solid props / solid interactables are enforced by the server.
## Server: --listener-off [--start=<story step>]   (1 bot)
## Bot args: zone=<entrance|admin|research|signal|chamber>  props=<n>  objects=<id,id,...>
##
## For `props` solid props of that zone (SolidProps.generate(), nearest first, one per room
## before repeating a room) and for every listed object (OBJECTS id: generator, locker,
## terminal, pickup / readable stand...):
##   1. walk (BFS over cell centres, opening doors on the way) to a free cell next to it;
##   2. try to walk a straight line into the solid's centre: the server must correct us
##      (teleport) and its position for us must never be inside the solid's footprint;
##   3. walk around it along cell centres: no correction, server position follows.

const RADIUS_PAD := 0.05

## Approximate solid footprints of interactables (local x, local z, local z offset); they
## only guide path planning and the "inside" check - the real colliders come from the
## interactable scripts.
const OBJ_SOLID := {
	"pickup": [0.5, 0.5, 0.0], "readable": [0.5, 0.5, 0.0], "terminal": [0.7, 0.5, 0.0],
	"hide": [0.8, 0.7, 0.0], "generator": [1.6, 1.0, 0.0], "fuse_panel": [1.0, 0.4, 0.0],
	"switch": [0.7, 0.4, 0.0], "sync_panel": [1.0, 0.4, 0.0], "frequency_dial": [0.6, 0.45, -0.075],
	"frequency_console": [0.6, 0.45, -0.075], "decision_console": [1.3, 0.7, 0.0], "transmitter": [2.2, 2.2, 0.0],
}

var solids: Array[Dictionary] = []       # {id, c: Vector2 centre, h: Vector2 half extents}
var results: Array[String] = []
var _door_count: Dictionary = {}


func run() -> void:
	await join(1)
	var zone := arg("zone", "entrance")
	_collect_solids()
	await bot.wait(0.5)
	note("zone %s, start cell %s, %d solids on the map" % [zone, str(_cell_of(bot.pos)), solids.size()])
	var targets: Array[Dictionary] = []
	# Objects first (explicit), then props of the zone.
	for oid: String in arg("objects", "").split(",", false):
		var s := _solid_by_id(oid)
		await check(not s.is_empty(), "unknown object '%s'" % oid)
		targets.append(s)
	targets += _pick_props(zone, int(arg("props", "3")))
	var n_props := 0
	for t: Dictionary in targets:
		await _test_solid(t)
		if String(t.id).begins_with("prop:"):
			n_props += 1
	await check(n_props >= int(arg("props", "3")), "only %d props of zone %s were tested" % [n_props, zone])
	detail = "zone %s: %d solids blocked + walked around: %s" % [zone, results.size(), ", ".join(results)]


# --- solids ---------------------------------------------------------------------------------
func _rect(center: Vector3, yaw: float, sx: float, sz: float, id: String, extra: Dictionary = {}) -> Dictionary:
	var swap := absf(sin(yaw)) > 0.7
	var h := Vector2(sz, sx) * 0.5 if swap else Vector2(sx, sz) * 0.5
	var d := {"id": id, "c": Vector2(center.x, center.z), "h": h}
	d.merge(extra)
	return d


func _collect_solids() -> void:
	for p: Dictionary in SolidProps.generate():
		var c: Vector2i = p.cell
		var room: Dictionary = FacilityMap.ROOMS[SolidProps.ch_at(c.x, c.y)]
		var sz: Vector3 = p.size
		solids.append(_rect(p.pos, float(p.yaw), sz.x, sz.z, "prop:%s@%d,%d" % [p.kind, c.x, c.y],
			{"cell": c, "zone": String(room.zone), "room": String(room.name), "wall": p.wall}))
	for o: Dictionary in FacilityMap.OBJECTS:
		var t := String(o.t)
		if t == "readable" and String(o.get("kind", "")) == "terminal":
			t = "terminal"
		if not OBJ_SOLID.has(t):
			continue
		var f: Array = OBJ_SOLID[t]
		var pl := SolidProps.object_placement(o)
		var yaw := float(pl.yaw)
		var center: Vector3 = (pl.pos as Vector3) + Vector3(0, 0, float(f[2]) - float(pl.stand_back)).rotated(Vector3.UP, yaw)
		solids.append(_rect(center, yaw, float(f[0]), float(f[1]), String(o.id),
			{"cell": Vector2i(int(o.cell[0]), int(o.cell[1])), "zone": "", "room": ""}))


func _solid_by_id(id: String) -> Dictionary:
	for s: Dictionary in solids:
		if String(s.id) == id:
			return s
	return {}


func _inside(s: Dictionary, p: Vector3, pad: float = 0.0) -> bool:
	var c: Vector2 = s.c
	var h: Vector2 = s.h
	return absf(p.x - c.x) < h.x + pad and absf(p.z - c.y) < h.y + pad


## Segment a-b (xz) intersects the rectangle grown by `pad` (Liang-Barsky).
func _seg_hits(s: Dictionary, a: Vector3, b: Vector3, pad: float) -> bool:
	var c: Vector2 = s.c
	var h: Vector2 = (s.h as Vector2) + Vector2(pad, pad)
	var p0 := Vector2(a.x, a.z) - c
	var d := Vector2(b.x - a.x, b.z - a.z)
	var t0 := 0.0
	var t1 := 1.0
	for axis in 2:
		var pa: float = p0[axis]
		var da: float = d[axis]
		var lo := -h[axis]
		var hi := h[axis]
		if absf(da) < 1e-9:
			if pa < lo or pa > hi:
				return false
			continue
		var ta := (lo - pa) / da
		var tb := (hi - pa) / da
		if ta > tb:
			var tmp := ta
			ta = tb
			tb = tmp
		t0 = maxf(t0, ta)
		t1 = minf(t1, tb)
		if t0 > t1:
			return false
	return true


var _edge_cache: Dictionary = {}


func _segment_clear(a: Vector3, b: Vector3) -> bool:
	var key := Vector4(a.x, a.z, b.x, b.z)
	if _edge_cache.has(key):
		return _edge_cache[key]
	var mid := Vector2((a.x + b.x) * 0.5, (a.z + b.z) * 0.5)
	var ok := true
	for s: Dictionary in solids:
		if (s.c as Vector2).distance_to(mid) < 4.0 and _seg_hits(s, a, b, RADIUS_PAD):
			ok = false
			break
	_edge_cache[key] = ok
	return ok


# --- grid / doors / paths -----------------------------------------------------------------------
func _cell_of(p: Vector3) -> Vector2i:
	return Vector2i(floori(p.x / FacilityMap.CELL), floori(p.z / FacilityMap.CELL))


func _cpos(c: Vector2i) -> Vector3:
	return bot.cell(c.x, c.y)


func _door_id(c: Vector2i) -> StringName:
	var ch := SolidProps.ch_at(c.x, c.y)
	if not FacilityMap.DOORS.has(ch):
		return &""
	if _door_count.is_empty():
		for row: String in FacilityMap.GRID:
			for i in row.length():
				_door_count[row[i]] = int(_door_count.get(row[i], 0)) + 1
	if int(_door_count.get(ch, 0)) > 1:
		return StringName("door_%s_%d_%d" % [ch, c.x, c.y])
	return StringName("door_" + ch)


func _door_passable(c: Vector2i) -> bool:
	var id := _door_id(c)
	if id == &"":
		return true
	var st: Dictionary = bot.state_of(id)
	if bool(st.get("open", false)) or not bool(st.get("locked", false)):
		return true
	var def: Dictionary = FacilityMap.DOORS[SolidProps.ch_at(c.x, c.y)]
	if def.get("sealed", false):
		return false
	if def.has("key"):
		return GameState.has_item(StringName(def.key))
	if def.get("power", false):
		return GameState.flag(&"power")
	if def.has("flag"):
		return GameState.flag(StringName(def.flag))
	return false


func _edge_ok(a: Vector2i, b: Vector2i) -> bool:
	if not SolidProps.is_open(b.x, b.y) or not _door_passable(b):
		return false
	return _segment_clear(_cpos(a), _cpos(b))


## BFS over cell centres from `from`: cell -> previous cell.
func _bfs(from: Vector2i) -> Dictionary:
	var prev := {from: from}
	var queue: Array[Vector2i] = [from]
	while not queue.is_empty():
		var c: Vector2i = queue.pop_front()
		for d in SolidProps.N4:
			var n: Vector2i = c + d
			if prev.has(n) or not _edge_ok(c, n):
				continue
			prev[n] = c
			queue.append(n)
	return prev


## The cells after `from` up to `to` ([] if unreachable or already there).
func _extract(prev: Dictionary, from: Vector2i, to: Vector2i) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	if not prev.has(to):
		return out
	var c := to
	while c != from:
		out.push_front(c)
		c = prev[c]
	return out


func _path(from: Vector2i, to: Vector2i) -> Array[Vector2i]:
	return _extract(_bfs(from), from, to)


func _walk_path(path: Array[Vector2i]) -> void:
	for c in path:
		var did := _door_id(c)
		if did != &"" and not is_open(did):
			var t := 0.0
			while not is_open(did) and t < 8.0:
				bot.interact(did)
				await bot.wait_until(func() -> bool: return is_open(did), 0.8)
				t += 0.8
			await check(is_open(did), "door %s did not open (state %s)" % [did, str(bot.state_of(did))])
			await bot.wait(0.25)
		await bot.walk_to(_cpos(c), 4.0)


# --- target choice ---------------------------------------------------------------------------
func _pick_props(zone: String, n: int) -> Array[Dictionary]:
	var start := _cell_of(bot.pos)
	var prev := _bfs(start)
	var cands: Array = []
	for s: Dictionary in solids:
		if not String(s.id).begins_with("prop:"):
			continue
		var z := String(s.zone)
		if z != zone and not (zone == "entrance" and z == "exterior"):
			continue
		if not prev.has(s.cell):
			continue
		var p := _extract(prev, start, s.cell)
		cands.append([p.size(), s])
	cands.sort_custom(func(x: Array, y: Array) -> bool: return int(x[0]) < int(y[0]))
	var out: Array[Dictionary] = []
	var rooms := {}
	for pass_i in 2:
		for e: Array in cands:
			var s: Dictionary = e[1]
			if out.size() >= n or out.has(s):
				continue
			if pass_i == 0 and rooms.has(s.room):
				continue
			rooms[s.room] = true
			out.append(s)
	return out


## A free cell centre next to (or at) the solid to stand on.
func _stand_cell(s: Dictionary) -> Vector2i:
	var c: Vector2i = s.cell
	if not _inside(s, _cpos(c), 0.3) and SolidProps.is_open(c.x, c.y):
		return c
	var best := Vector2i(-999, -999)
	var best_d := 1e9
	for d in SolidProps.N4:
		var n: Vector2i = c + d
		if not SolidProps.is_open(n.x, n.y) or _inside(s, _cpos(n), 0.3):
			continue
		var dist := _cpos(n).distance_to(Vector3((s.c as Vector2).x, 0, (s.c as Vector2).y))
		if dist < best_d:
			best_d = dist
			best = n
	return best


# --- the test --------------------------------------------------------------------------------
func _test_solid(s: Dictionary) -> void:
	var id := String(s.id)
	var stand := _stand_cell(s)
	await check(stand.x > -999, "%s: no free cell next to it" % id)
	var path := _path(_cell_of(bot.pos), stand)
	await check(not path.is_empty() or _cell_of(bot.pos) == stand, "%s: no path from %s to %s" % [id, str(_cell_of(bot.pos)), str(stand)])
	await _walk_path(path)
	await bot.walk_to(_cpos(stand), 4.0)
	await bot.wait(0.4)
	await check(flat(ppos(bot.slot), _cpos(stand)) < 0.3, "%s: server did not follow to the stand cell %s (server %s)" % [id, str(stand), str(ppos(bot.slot))])

	# 1. Straight into the solid's centre: must be corrected, never accepted inside.
	var c2: Vector2 = s.c
	var target := Vector3(c2.x, 0.05, c2.y)
	var before := corrections()
	var entered := false
	var t := 0.0
	while t < 2.5:
		var dt := get_physics_process_delta_time()
		bot.pos = bot.pos.move_toward(target, 3.0 * dt)
		await get_tree().physics_frame
		t += dt
		if _inside(s, ppos(bot.slot)):
			entered = true
	# Stop pushing; adopt whatever the server says.
	await bot.wait_until(func() -> bool: return corrections() > before, 1.5)
	await bot.wait(0.3)
	bot.pos = ppos(bot.slot)
	await bot.wait(0.3)
	var corr := corrections() - before
	var srv := ppos(bot.slot)
	note("%s: %d correction(s), server stopped at %s (solid centre %s, half %s)" % [id, corr, str(srv), str(s.c), str(s.h)])
	await check(corr >= 1, "%s: walking into it was never corrected (server %s)" % [id, str(srv)])
	await check(not entered and not _inside(s, srv), "%s: server accepted a position inside the solid (%s)" % [id, str(srv)])

	# 2. Around it along cell centres: back to the stand cell, then the free neighbours.
	before = corrections()
	await bot.walk_to(_cpos(stand), 3.0)
	var visited: Array[String] = []
	for d in SolidProps.N4:
		var n: Vector2i = stand + d
		if not _edge_ok(stand, n) or _door_id(n) != &"":
			continue
		await bot.walk_to(_cpos(n), 4.0)
		await bot.walk_to(_cpos(stand), 4.0)
		visited.append(str(n))
	await bot.wait(0.5)
	await check(visited.size() >= 1, "%s: no free neighbour to walk around through" % id)
	await check(corrections() == before, "%s: walking around it was corrected %d time(s)" % [id, corrections() - before])
	await check(flat(ppos(bot.slot), _cpos(stand)) < 0.3, "%s: server lost us walking around (server %s)" % [id, str(ppos(bot.slot))])
	results.append("%s(%d corr)" % [id, corr])
