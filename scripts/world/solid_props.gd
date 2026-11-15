class_name SolidProps
extends RefCounted
## Pure data: every SOLID floor-standing prop of Northline-9 (furniture, machinery,
## shelving, yard barriers...). Derived only from FacilityMap and cell coordinates
## (no randomness, no rendering classes), so the server and every client build the
## identical list. Facility turns each entry into a collider on the world body (server
## movement ray, navmesh, noise occlusion and the client capsule all agree); the
## client-only dressing renders a mesh for each entry.
##
## Entry: {kind, pos: Vector3 (footprint centre on the floor), yaw (local +Z faces into
## the room), size: Vector3 (x along the wall, y visual height, z depth from the wall),
## cell: Vector2i, wall: Vector2i (direction from the cell towards its wall)}.
##
## Placement rules (keep every cell centre and every centre-to-centre line free; the
## test bots walk those lines): only room cells with a solid 4-neighbour, hugging that
## wall, at most MAX_DEPTH deep and MAX_LEN long; never on or next to (8-neighbourhood)
## a door cell; never on an OBJECTS / spawn / checkpoint / patrol / marker cell; never
## in 1-cell-wide corridors (the cell must belong to a 2x2 block of its room).

const MAX_DEPTH := 0.6
const MAX_LEN := 1.8
## Colliders are at least this tall whatever the visual height (nobody hops onto furniture).
const MIN_COLLIDER_H := 1.6
## Pickups / readables without an explicit offset sit on a stand this far from the
## cell centre, towards the nearest wall.
const STAND_SHIFT := 0.62
## ...but never so far that an open 8-neighbour cell centre loses reach of it: the server
## accepts an interaction up to Config.interact_range + 0.6 = 3.2 m (2D, eye to item);
## keep a margin. The stand's collider stays flush with the wall (STAND_FACE).
const STAND_REACH := 3.1
const STAND_MIN_SHIFT := 0.3
## Distance from the wall to the room-side face of a stand's collider.
const STAND_FACE := 0.63

const KINDS := [
	["server", "server"], ["processing", "server"], ["archive", "archive"], ["laborator", "lab"],
	["gallery", "chamber"], ["observation", "observation"], ["relay", "relay"],
	["monitoring", "control"], ["control", "control"], ["chamber", "chamber"],
	["generator", "generator"], ["electrical", "electrical"], ["security", "security"],
	["lift", "lift"], ["office", "office"], ["reception", "reception"], ["storage", "storage"],
	["corridor", "corridor"], ["passage", "corridor"], ["concourse", "corridor"],
]

## x = length along the wall, y = visual height, z = depth from the wall.
const SIZES := {
	"desk": Vector3(1.5, 1.2, 0.6), "cabinet": Vector3(1.3, 1.4, 0.58), "shelf": Vector3(1.8, 2.0, 0.5),
	"crate": Vector3(1.5, 1.0, 0.6), "rack": Vector3(1.7, 2.1, 0.6), "console": Vector3(1.76, 1.4, 0.6),
	"bench": Vector3(1.8, 1.2, 0.6), "counter": Vector3(1.8, 1.2, 0.6), "locker": Vector3(1.3, 1.9, 0.5),
	"barrel": Vector3(1.4, 0.9, 0.6), "elec": Vector3(1.1, 2.0, 0.55), "transformer": Vector3(1.2, 1.9, 0.6),
	"genunit": Vector3(1.8, 2.6, 0.6), "pillar": Vector3(0.5, 3.0, 0.46), "jersey": Vector3(1.8, 0.8, 0.6),
	"fence": Vector3(1.8, 2.25, 0.45), "reels": Vector3(1.8, 2.0, 0.55), "gate": Vector3(1.8, 3.3, 0.55),
	"barrier": Vector3(1.8, 2.6, 0.45), "mast": Vector3(1.0, 8.0, 0.6),
}

## Solid props per room kind (picked by a cell hash). Rooms not listed get none.
const LISTS := {
	"office": ["desk", "desk", "cabinet", "shelf"],
	"storage": ["shelf", "shelf", "crate", "crate", "cabinet"],
	"electrical": ["elec", "elec", "transformer"],
	"generator": ["genunit", "elec", "barrel", "crate"],
	"reception": ["counter", "bench", "cabinet"],
	"security": ["locker", "console"],
	"lab": ["bench", "bench", "elec"],
	"archive": ["reels", "reels", "shelf", "reels", "cabinet"],
	"server": ["rack", "rack", "rack", "rack"],
	"observation": ["console", "bench"],
	"control": ["console", "console", "rack"],
	"relay": ["transformer", "elec", "elec", "pillar", "barrel"],
	"chamber": ["pillar", "pillar"],
	"yard": ["barrel", "crate", "jersey", "jersey", "fence", "fence"],
	"generic": ["cabinet", "crate"],
}
const EMPTY_P := {"yard": 0.3, "chamber": 0.45}
const EMPTY_P_DEFAULT := 0.32

const N4: Array[Vector2i] = [Vector2i(0, -1), Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0)]   # N, E, S, W

static var _cache: Array = []


# --- public -----------------------------------------------------------------------------
## The whole map's solid props (cached; callers must not mutate the entries).
static func generate() -> Array:
	if _cache.is_empty():
		_cache = _build()
	return _cache


## Collider height of a prop.
static func collider_height(p: Dictionary) -> float:
	return maxf((p.size as Vector3).y, MIN_COLLIDER_H)


## Where an OBJECTS entry stands: {pos: Vector3, yaw: float}. Used by Facility (both
## sides) and by the collision test, so both agree.
##   - explicit "off" / "rot" are honoured as before;
##   - pickups / readables without "off" move STAND_SHIFT towards the first solid
##     4-neighbour (N, E, S, W) and face the room, leaving the cell centre free (less if
##     a neighbouring cell centre would lose reach; "stand_back" then moves the stand
##     towards the wall, local -Z, so its face stays clear of the cell centre);
##   - hiding spots without "rot" face a walkable side, so leaving (1 m along +Z)
##     puts the player in the room instead of back inside the locker.
static func object_placement(o: Dictionary) -> Dictionary:
	var c := Vector2i(int((o.cell as Array)[0]), int((o.cell as Array)[1]))
	var pos := cell_center(c.x, c.y)
	var yaw := deg_to_rad(float(o.get("rot", 0.0)))
	var stand_back := 0.0
	var t := String(o.t)
	if o.has("off"):
		var off: Array = o.off
		pos += Vector3(float(off[0]), 0, float(off[1]))
	elif t == "pickup" or t == "readable":
		for d in N4:
			if not is_open(c.x + d.x, c.y + d.y):
				var dv := Vector3(d.x, 0, d.y)
				var s := STAND_SHIFT
				while s > STAND_MIN_SHIFT and not _all_in_reach(c, pos + dv * s):
					s -= 0.01
				pos += dv * s
				# Collider pushed back so its room face stays STAND_FACE from the wall.
				stand_back = maxf(0.0, (FacilityMap.CELL * 0.5 - s) - (STAND_FACE - 0.25))
				if not o.has("rot"):
					yaw = atan2(-float(d.x), -float(d.y))
				break
	if t == "hide" and not o.has("rot"):
		for a: float in [0.0, PI, PI * 0.5, -PI * 0.5]:
			var out := pos + Vector3(sin(a), 0, cos(a)) * 1.0
			if is_open_at(out):
				yaw = a
				break
	return {"pos": pos, "yaw": yaw, "stand_back": stand_back}


static func _all_in_reach(c: Vector2i, p: Vector3) -> bool:
	for dz in [-1, 0, 1]:
		for dx in [-1, 0, 1]:
			if is_open(c.x + dx, c.y + dz):
				var q := cell_center(c.x + dx, c.y + dz)
				if Vector2(q.x - p.x, q.z - p.z).length() > STAND_REACH:
					return false
	return true


static func kind_of(room: Dictionary) -> String:
	if float(room.height) <= 0.0:
		return "yard"
	var n := String(room.name).to_lower()
	for pair: Array in KINDS:
		if n.contains(String(pair[0])):
			return String(pair[1])
	return "generic"


## Deterministic per-cell hash in [0, 1].
static func rr(cx: int, cz: int, salt: int) -> float:
	var h: int = (cx * 73856093) ^ (cz * 19349663) ^ (salt * 83492791)
	h = (h ^ (h >> 13)) * 1274126177
	h = h ^ (h >> 16)
	return float(h & 0xffff) / 65535.0


# --- grid -----------------------------------------------------------------------------------
static func ch_at(cx: int, cz: int) -> String:
	if cz < 0 or cz >= FacilityMap.GRID.size() or cx < 0 or cx >= FacilityMap.GRID[cz].length():
		return "."
	return FacilityMap.GRID[cz][cx]


static func is_room_ch(c: String) -> bool:
	return FacilityMap.ROOMS.has(c)


static func is_door_ch(c: String) -> bool:
	return c == "+" or FacilityMap.DOORS.has(c)


static func is_open(cx: int, cz: int) -> bool:
	var c := ch_at(cx, cz)
	return is_room_ch(c) or is_door_ch(c)


static func is_open_at(p: Vector3) -> bool:
	return is_open(floori(p.x / FacilityMap.CELL), floori(p.z / FacilityMap.CELL))


static func cell_center(cx: int, cz: int) -> Vector3:
	return Vector3((cx + 0.5) * FacilityMap.CELL, 0.0, (cz + 0.5) * FacilityMap.CELL)


# --- generation ------------------------------------------------------------------------------
static func _excluded() -> Dictionary:
	var ex := {}
	for o: Dictionary in FacilityMap.OBJECTS:
		ex[Vector2i(int(o.cell[0]), int(o.cell[1]))] = true
	for k: String in FacilityMap.CHECKPOINTS:
		for c: Array in (FacilityMap.CHECKPOINTS[k] as Array):
			ex[Vector2i(int(c[0]), int(c[1]))] = true
	for c: Array in FacilityMap.SPAWN_CELLS:
		ex[Vector2i(int(c[0]), int(c[1]))] = true
	for k: String in FacilityMap.PATROLS:
		for c: Array in (FacilityMap.PATROLS[k] as Array):
			ex[Vector2i(int(c[0]), int(c[1]))] = true
	for k: String in FacilityMap.MARKERS:
		var m: Array = FacilityMap.MARKERS[k]
		ex[Vector2i(int(m[0]), int(m[1]))] = true
	for cz in FacilityMap.GRID.size():
		for cx in FacilityMap.GRID[cz].length():
			if is_door_ch(ch_at(cx, cz)):
				for dz in [-1, 0, 1]:
					for dx in [-1, 0, 1]:
						ex[Vector2i(cx + dx, cz + dz)] = true
	return ex


## The cell belongs to a 2x2 block of its own room (i.e. it is not in a 1-wide corridor).
static func _wide(cx: int, cz: int, ch: String) -> bool:
	for q: Vector2i in [Vector2i(-1, -1), Vector2i(0, -1), Vector2i(-1, 0), Vector2i(0, 0)]:
		var ok := true
		for dz in 2:
			for dx in 2:
				if ch_at(cx + q.x + dx, cz + q.y + dz) != ch:
					ok = false
		if ok:
			return true
	return false


static func _eligible(c: Vector2i, wall: Vector2i, ex: Dictionary) -> bool:
	var ch := ch_at(c.x, c.y)
	if not is_room_ch(ch) or ex.has(c) or not _wide(c.x, c.y, ch):
		return false
	# Against a real wall, with the room continuing on the opposite side.
	return not is_open(c.x + wall.x, c.y + wall.y) and ch_at(c.x - wall.x, c.y - wall.y) == ch


static func _make(kind: String, c: Vector2i, wall: Vector2i, room: Dictionary) -> Dictionary:
	var size: Vector3 = SIZES[kind]
	if kind == "pillar":
		size.y = float(room.height) if float(room.height) > 0.0 else 3.0
	elif kind == "mast":
		size.y = float(room.height) - 0.35
	size.x = minf(size.x, MAX_LEN)
	size.z = minf(size.z, MAX_DEPTH)
	var w := Vector3(wall.x, 0, wall.y)
	var pos := cell_center(c.x, c.y) + w * (FacilityMap.CELL * 0.5 - size.z * 0.5)
	return {"kind": kind, "pos": pos, "yaw": atan2(-float(wall.x), -float(wall.y)), "size": size,
		"cell": c, "wall": wall}


static func _build() -> Array:
	var out: Array = []
	var ex := _excluded()
	# Room bounds.
	var lo := {}
	var hi := {}
	for cz in FacilityMap.GRID.size():
		for cx in FacilityMap.GRID[cz].length():
			var ch := ch_at(cx, cz)
			if not is_room_ch(ch):
				continue
			lo[ch] = Vector2i(mini((lo.get(ch, Vector2i(9999, 9999)) as Vector2i).x, cx), mini((lo.get(ch, Vector2i(9999, 9999)) as Vector2i).y, cz))
			hi[ch] = Vector2i(maxi((hi.get(ch, Vector2i(-1, -1)) as Vector2i).x, cx), maxi((hi.get(ch, Vector2i(-1, -1)) as Vector2i).y, cz))
	# Set pieces at fixed spots: yard gate + boom barrier, the transmitter mast.
	var special := {}   # Vector2i -> [kind, wall]
	for ch: String in lo:
		if kind_of(FacilityMap.ROOMS[ch]) != "yard":
			continue
		var l: Vector2i = lo[ch]
		var h: Vector2i = hi[ch]
		var gx := (l.x + h.x) / 2
		for dx in [-1, 0, 1]:
			special[Vector2i(gx + dx, l.y)] = ["gate", Vector2i(0, -1)]
		special[Vector2i(h.x - 1, h.y)] = ["barrier", Vector2i(0, 1)]
	for o: Dictionary in FacilityMap.OBJECTS:
		if String(o.t) != "transmitter":
			continue
		var tc := Vector2i(int(o.cell[0]), int(o.cell[1]))
		var tch := ch_at(tc.x, tc.y)
		if not hi.has(tch):
			continue
		var row: int = (hi[tch] as Vector2i).y
		for dx in [0, -1, 1, -2, 2, -3, 3]:
			var mc := Vector2i(tc.x + dx, row)
			if ch_at(mc.x, mc.y) == tch and _eligible(mc, Vector2i(0, 1), ex):
				special[mc] = ["mast", Vector2i(0, 1)]
				break
	for cz in FacilityMap.GRID.size():
		for cx in FacilityMap.GRID[cz].length():
			var ch := ch_at(cx, cz)
			if not is_room_ch(ch):
				continue
			var c := Vector2i(cx, cz)
			var room: Dictionary = FacilityMap.ROOMS[ch]
			if special.has(c):
				var sp: Array = special[c]
				if _eligible(c, sp[1], ex):
					out.append(_make(String(sp[0]), c, sp[1], room))
				continue
			var kind := kind_of(room)
			if not LISTS.has(kind):
				continue
			var walls: Array[Vector2i] = []
			for d in [Vector2i(0, -1), Vector2i(0, 1), Vector2i(-1, 0), Vector2i(1, 0)]:
				if _eligible(c, d, ex):
					walls.append(d)
			if walls.is_empty():
				continue
			if rr(cx, cz, 5) < float(EMPTY_P.get(kind, EMPTY_P_DEFAULT)):
				continue
			var list: Array = LISTS[kind]
			var pick := String(list[int(rr(cx, cz, 7) * list.size()) % list.size()])
			var wall: Vector2i = walls[int(rr(cx, cz, 3) * walls.size()) % walls.size()]
			out.append(_make(pick, c, wall, room))
	return out
