class_name Facility
extends Node3D
## Builds Northline-9 from FacilityMap: collision, navigation and interactables on
## both server and clients, plus meshes / lights when `visual` is true.
## Also answers spatial questions (surface, zone, room) straight from the grid,
## which is how the server decides footstep loudness without trusting clients.

const DOOR_CELL_HEIGHT := 2.4
const WALL_COLLIDER_HEIGHT := 10.0

var visual := false
var cols := 0
var rows := 0
var items: Dictionary = {}          # id -> Interactable
var doors: Array[Door] = []
var nav_region: NavigationRegion3D
var lights: Array[Dictionary] = []  # {node, base, flicker, powered}
## Solid furniture / machinery (SolidProps.generate()); colliders built on both sides,
## meshes by the client-only dressing.
var solid_props: Array = []
var _world_body: StaticBody3D
var _prop_body: StaticBody3D
var _ceil_body: StaticBody3D
var _surfaces: Dictionary = {}      # material key -> SurfaceTool
var _items_root: Node3D


func build(p_visual: bool) -> void:
	visual = p_visual
	rows = FacilityMap.GRID.size()
	cols = FacilityMap.GRID[0].length()
	for r in rows:
		assert(FacilityMap.GRID[r].length() == cols, "FacilityMap row %d has wrong length" % r)
	nav_region = NavigationRegion3D.new()
	nav_region.name = "Nav"
	add_child(nav_region)
	_world_body = StaticBody3D.new()
	_world_body.name = "WorldBody"
	_world_body.collision_layer = Config.L_WORLD
	_world_body.collision_mask = 0
	nav_region.add_child(_world_body)
	_prop_body = StaticBody3D.new()
	_prop_body.name = "PropBody"
	_prop_body.collision_layer = Config.L_PROP
	_prop_body.collision_mask = 0
	nav_region.add_child(_prop_body)
	_ceil_body = StaticBody3D.new()
	_ceil_body.name = "Ceilings"
	_ceil_body.collision_layer = Config.L_CEIL
	_ceil_body.collision_mask = 0
	add_child(_ceil_body)
	# Interactables live under the nav region so the server's navmesh bake also parses
	# their solid bodies (L_WORLD); doors (L_DOOR) and pick volumes (L_INTERACT) are ignored.
	_items_root = Node3D.new()
	_items_root.name = "Items"
	nav_region.add_child(_items_root)
	_build_collision()
	_build_solid_props()
	_build_doors()
	for o: Dictionary in FacilityMap.OBJECTS:
		_spawn_object(o)
	if visual:
		_build_meshes()
		_build_lights()
		var dressing: Script = load("res://scripts/world/facility_dressing.gd") if ResourceLoader.exists("res://scripts/world/facility_dressing.gd") else null
		if dressing != null:
			var d: Node3D = dressing.new()
			d.name = "Dressing"
			add_child(d)
			d.call(&"build", self)


## Server: synchronous navmesh bake from the static colliders.
func bake_navigation() -> void:
	var nm := NavigationMesh.new()
	nm.cell_size = 0.25
	nm.cell_height = 0.25
	# One 0.25 m voxel: door gaps are 1.4 m, and a larger radius (eroded as 2 voxels
	# per side) closed every doorway, cutting the navmesh into isolated rooms.
	nm.agent_radius = 0.25
	nm.agent_height = 2.0
	nm.agent_max_climb = 0.25
	nm.geometry_parsed_geometry_type = NavigationMesh.PARSED_GEOMETRY_STATIC_COLLIDERS
	nm.geometry_collision_mask = Config.L_WORLD | Config.L_PROP
	nm.geometry_source_geometry_mode = NavigationMesh.SOURCE_GEOMETRY_ROOT_NODE_CHILDREN
	nm.filter_baking_aabb = AABB(Vector3(-2, -1.0, -2), Vector3(cols * FacilityMap.CELL + 4, 2.2, rows * FacilityMap.CELL + 4))
	nav_region.navigation_mesh = nm
	nav_region.bake_navigation_mesh(false)


# --- grid queries -------------------------------------------------------------------
func cell_char(cx: int, cz: int) -> String:
	if cx < 0 or cz < 0 or cx >= cols or cz >= rows:
		return "."
	return FacilityMap.GRID[cz][cx]


func is_room(c: String) -> bool:
	return FacilityMap.ROOMS.has(c)


func is_door(c: String) -> bool:
	return c == "+" or FacilityMap.DOORS.has(c)


func is_open_cell(c: String) -> bool:
	return is_room(c) or is_door(c)


func cell_of(pos: Vector3) -> Vector2i:
	return Vector2i(floori(pos.x / FacilityMap.CELL), floori(pos.z / FacilityMap.CELL))


func cell_center(cx: int, cz: int, y: float = 0.0) -> Vector3:
	return Vector3((cx + 0.5) * FacilityMap.CELL, y, (cz + 0.5) * FacilityMap.CELL)


func cell_pos(cell: Array, y: float = 0.0) -> Vector3:
	return cell_center(int(cell[0]), int(cell[1]), y)


func room_def_at(pos: Vector3) -> Dictionary:
	var c := cell_of(pos)
	var ch := cell_char(c.x, c.y)
	if is_room(ch):
		return FacilityMap.ROOMS[ch]
	if is_door(ch):
		# A doorway belongs to the room on its far side for audio purposes.
		for d: Vector2i in [Vector2i(0, 1), Vector2i(1, 0), Vector2i(0, -1), Vector2i(-1, 0)]:
			var n := cell_char(c.x + d.x, c.y + d.y)
			if is_room(n):
				return FacilityMap.ROOMS[n]
	return {}


func surface_at(pos: Vector3) -> StringName:
	var c := cell_of(pos)
	if is_door(cell_char(c.x, c.y)):
		return &"metal"
	return StringName(room_def_at(pos).get("surface", "concrete"))


func zone_at(pos: Vector3) -> StringName:
	return StringName(room_def_at(pos).get("zone", ""))


func room_name_at(pos: Vector3) -> String:
	return String(room_def_at(pos).get("name", ""))


func is_walkable(pos: Vector3) -> bool:
	var c := cell_of(pos)
	return is_open_cell(cell_char(c.x, c.y))


func cell_height(ch: String) -> float:
	if is_door(ch):
		return DOOR_CELL_HEIGHT
	return float(FacilityMap.ROOMS.get(ch, {}).get("height", 3.0))


func spawn_point(checkpoint: String, slot: int) -> Vector3:
	var cells: Array = FacilityMap.CHECKPOINTS.get(checkpoint, FacilityMap.SPAWN_CELLS)
	return cell_pos(cells[clampi(slot, 0, cells.size() - 1)], 0.05)


func patrol_points(route: String) -> Array[Vector3]:
	var out: Array[Vector3] = []
	for cell: Array in FacilityMap.PATROLS.get(route, []):
		out.append(cell_pos(cell))
	return out


func marker(id: String) -> Vector3:
	return cell_pos(FacilityMap.MARKERS.get(id, [1, 1]))


## The closed door (if any) whose cell contains `pos`.
func door_at(pos: Vector3) -> Door:
	for d in doors:
		if absf(d.global_position.x - pos.x) < 1.0 and absf(d.global_position.z - pos.z) < 1.0:
			return d
	return null


# --- world state replication ------------------------------------------------------------
func dump_states() -> Dictionary:
	var out := {}
	for id: StringName in items:
		out[id] = (items[id] as Interactable).state.duplicate(true)
	return out


func load_states(states: Dictionary) -> void:
	for id: Variant in states:
		var it: Interactable = items.get(StringName(id))
		if it != null:
			it.set_state((states[id] as Dictionary).duplicate(true), true)


# --- construction -----------------------------------------------------------------------
func _add_box(body: StaticBody3D, center: Vector3, size: Vector3) -> void:
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	cs.shape = box
	cs.position = center
	body.add_child(cs)


func _build_collision() -> void:
	var cell := FacilityMap.CELL
	for cz in rows:
		# Floors + ceilings: merge runs of identical cells along X.
		var cx := 0
		while cx < cols:
			var ch := cell_char(cx, cz)
			if not is_open_cell(ch):
				cx += 1
				continue
			var start := cx
			while cx < cols and cell_char(cx, cz) == ch:
				cx += 1
			var w := (cx - start) * cell
			var mid := Vector3(start * cell + w * 0.5, 0, (cz + 0.5) * cell)
			_add_box(_world_body, mid + Vector3(0, -0.25, 0), Vector3(w, 0.5, cell))
			var h := cell_height(ch)
			if h > 0.0:
				_add_box(_ceil_body, mid + Vector3(0, h + 0.25, 0), Vector3(w, 0.5, cell))
		# Walls: solid cells that touch an open cell (8-neighbourhood), merged along X.
		cx = 0
		while cx < cols:
			if not _is_boundary_solid(cx, cz):
				cx += 1
				continue
			var start2 := cx
			while cx < cols and _is_boundary_solid(cx, cz):
				cx += 1
			var w2 := (cx - start2) * cell
			_add_box(_world_body, Vector3(start2 * cell + w2 * 0.5, WALL_COLLIDER_HEIGHT * 0.5 - 0.5, (cz + 0.5) * cell),
				Vector3(w2, WALL_COLLIDER_HEIGHT, cell))
	# Outer rim so nothing can leave the map even if the grid touches its border.
	var total_w := cols * cell
	var total_d := rows * cell
	_add_box(_world_body, Vector3(total_w * 0.5, 4.5, -0.5), Vector3(total_w + 2, 10, 1))
	_add_box(_world_body, Vector3(total_w * 0.5, 4.5, total_d + 0.5), Vector3(total_w + 2, 10, 1))
	_add_box(_world_body, Vector3(-0.5, 4.5, total_d * 0.5), Vector3(1, 10, total_d + 2))
	_add_box(_world_body, Vector3(total_w + 0.5, 4.5, total_d * 0.5), Vector3(1, 10, total_d + 2))


## One box per solid prop on the world body: server movement ray, navmesh bake, noise
## occlusion and the client capsule all see the same furniture.
func _build_solid_props() -> void:
	solid_props = SolidProps.generate()
	for p: Dictionary in solid_props:
		var size: Vector3 = p.size
		var h := SolidProps.collider_height(p)
		var cs := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = Vector3(size.x, h, size.z)
		cs.shape = box
		cs.transform = Transform3D(Basis(Vector3.UP, float(p.yaw)), (p.pos as Vector3) + Vector3(0, h * 0.5, 0))
		_prop_body.add_child(cs)


func _is_boundary_solid(cx: int, cz: int) -> bool:
	if is_open_cell(cell_char(cx, cz)):
		return false
	for dz in [-1, 0, 1]:
		for dx in [-1, 0, 1]:
			if (dx != 0 or dz != 0) and is_open_cell(cell_char(cx + dx, cz + dz)):
				return true
	return false


## True if the passage through door cell (cx, cz) runs along the X axis.
func door_along_x(cx: int, cz: int) -> bool:
	return is_open_cell(cell_char(cx - 1, cz)) and is_open_cell(cell_char(cx + 1, cz))


func _build_doors() -> void:
	var cell := FacilityMap.CELL
	var side := (cell - Door.WIDTH) * 0.5
	for cz in rows:
		for cx in cols:
			var ch := cell_char(cx, cz)
			if not is_door(ch):
				continue
			var along_x := door_along_x(cx, cz)
			var center := cell_center(cx, cz)
			# Frame: two solid jambs narrowing the cell to the door width.
			for s: float in [-1.0, 1.0]:
				var off := s * (Door.WIDTH * 0.5 + side * 0.5)
				if along_x:
					_add_box(_world_body, center + Vector3(0, WALL_COLLIDER_HEIGHT * 0.5 - 0.5, off), Vector3(cell, WALL_COLLIDER_HEIGHT, side))
				else:
					_add_box(_world_body, center + Vector3(off, WALL_COLLIDER_HEIGHT * 0.5 - 0.5, 0), Vector3(side, WALL_COLLIDER_HEIGHT, cell))
			if ch == "+":
				continue
			var door := Door.new()
			_items_root.add_child(door)
			door.position = center
			door.rotation.y = PI * 0.5 if along_x else 0.0
			var id := StringName("door_" + ch + ("_%d_%d" % [cx, cz] if _door_char_count(ch) > 1 else ""))
			door.setup(id, FacilityMap.DOORS[ch], self, visual)
			items[id] = door
			doors.append(door)


var _door_counts: Dictionary = {}
func _door_char_count(ch: String) -> int:
	if _door_counts.is_empty():
		for row: String in FacilityMap.GRID:
			for i in row.length():
				var c := row[i]
				if FacilityMap.DOORS.has(c):
					_door_counts[c] = int(_door_counts.get(c, 0)) + 1
	return int(_door_counts.get(ch, 0))


func _spawn_object(o: Dictionary) -> void:
	var node: Interactable
	match String(o.t):
		"pickup":
			node = Pickup.new()
		"readable":
			node = Readable.new()
		"fuse_panel":
			node = FusePanel.new()
		"generator":
			node = FusePanel.Generator.new()
		"hide":
			node = HidingSpot.new()
		_:
			var path := "res://scripts/interaction/%s.gd" % String(o.t)
			if not ResourceLoader.exists(path):
				push_error("Facility: unknown object type '%s'" % o.t)
				return
			node = (load(path) as Script).new()
	_items_root.add_child(node)
	var place := SolidProps.object_placement(o)
	node.position = place.pos
	node.rotation.y = float(place.yaw)
	node.stand_back = float(place.stand_back)
	var id := StringName(o.id)
	assert(not items.has(id), "duplicate object id %s" % id)
	node.setup(id, o, self, visual)
	items[id] = node


# --- visuals (clients only) ------------------------------------------------------------
func _st(key: String) -> SurfaceTool:
	if not _surfaces.has(key):
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		_surfaces[key] = st
	return _surfaces[key]


## Quad a-b-c-d (counter-clockwise seen from the side the normal points to).
func _quad(key: String, a: Vector3, b: Vector3, c: Vector3, d: Vector3, n: Vector3) -> void:
	var st := _st(key)
	st.set_normal(n)
	for v: Vector3 in [a, c, b, a, d, c]:
		st.add_vertex(v)


func _wall(key: String, p0: Vector3, p1: Vector3, y0: float, y1: float, n: Vector3) -> void:
	if y1 - y0 < 0.01:
		return
	_quad(key, Vector3(p0.x, y0, p0.z), Vector3(p1.x, y0, p1.z), Vector3(p1.x, y1, p1.z), Vector3(p0.x, y1, p0.z), n)


func _build_meshes() -> void:
	var cell := FacilityMap.CELL
	for cz in rows:
		for cx in cols:
			var ch := cell_char(cx, cz)
			if not is_open_cell(ch):
				continue
			var door_cell := is_door(ch)
			var zone: String = "door" if door_cell else String(FacilityMap.ROOMS[ch].zone)
			var surf: String = "metal" if door_cell else String(FacilityMap.ROOMS[ch].surface)
			var h := cell_height(ch)
			var wall_h := h if h > 0.0 else 5.0
			var x0 := cx * cell
			var x1 := x0 + cell
			var z0 := cz * cell
			var z1 := z0 + cell
			_quad("floor_" + surf, Vector3(x0, 0, z0), Vector3(x0, 0, z1), Vector3(x1, 0, z1), Vector3(x1, 0, z0), Vector3.UP)
			if h > 0.0:
				_quad("ceiling", Vector3(x0, h, z0), Vector3(x1, h, z0), Vector3(x1, h, z1), Vector3(x0, h, z1), Vector3.DOWN)
			var wkey := "wall_" + zone
			# For each side: full wall against rock, or a header strip above a lower neighbour.
			var sides := [
				[Vector2i(0, -1), Vector3(x1, 0, z0), Vector3(x0, 0, z0), Vector3(0, 0, 1)],
				[Vector2i(0, 1), Vector3(x0, 0, z1), Vector3(x1, 0, z1), Vector3(0, 0, -1)],
				[Vector2i(-1, 0), Vector3(x0, 0, z0), Vector3(x0, 0, z1), Vector3(1, 0, 0)],
				[Vector2i(1, 0), Vector3(x1, 0, z1), Vector3(x1, 0, z0), Vector3(-1, 0, 0)],
			]
			for s: Array in sides:
				var d: Vector2i = s[0]
				var nch := cell_char(cx + d.x, cz + d.y)
				if not is_open_cell(nch):
					_wall(wkey, s[1], s[2], 0.0, wall_h, s[3])
				else:
					var nh := cell_height(nch)
					if nh > 0.0 and nh < wall_h:
						_wall(wkey, s[1], s[2], nh, wall_h, s[3])
			if door_cell:
				_door_frame_mesh(cx, cz)
	for key: String in _surfaces:
		var mi := MeshInstance3D.new()
		mi.name = key
		mi.mesh = (_surfaces[key] as SurfaceTool).commit()
		mi.material_override = FacilityMaterials.get_material(key)
		add_child(mi)
	_surfaces.clear()


func _door_frame_mesh(cx: int, cz: int) -> void:
	var cell := FacilityMap.CELL
	var c := cell_center(cx, cz)
	var half := Door.WIDTH * 0.5
	var along_x := door_along_x(cx, cz)
	var h := DOOR_CELL_HEIGHT
	# Inner faces of the two jambs.
	for s: float in [-1.0, 1.0]:
		if along_x:
			var z := c.z + s * half
			var a := Vector3(c.x - cell * 0.5, 0, z)
			var b := Vector3(c.x + cell * 0.5, 0, z)
			if s > 0.0:
				_wall("wall_door", a, b, 0, h, Vector3(0, 0, -1))
			else:
				_wall("wall_door", b, a, 0, h, Vector3(0, 0, 1))
			# Faces of the jamb that look back into the neighbouring rooms.
			var zo := c.z + s * cell * 0.5
			for e: float in [-1.0, 1.0]:
				var x := c.x + e * cell * 0.5
				var p := Vector3(x, 0, z)
				var q := Vector3(x, 0, zo)
				if (e > 0.0) == (s > 0.0):
					_wall("wall_door", q, p, 0, 6.0, Vector3(e, 0, 0))
				else:
					_wall("wall_door", p, q, 0, 6.0, Vector3(e, 0, 0))
		else:
			var x2 := c.x + s * half
			var a2 := Vector3(x2, 0, c.z - cell * 0.5)
			var b2 := Vector3(x2, 0, c.z + cell * 0.5)
			if s > 0.0:
				_wall("wall_door", b2, a2, 0, h, Vector3(-1, 0, 0))
			else:
				_wall("wall_door", a2, b2, 0, h, Vector3(1, 0, 0))
			var xo := c.x + s * cell * 0.5
			for e2: float in [-1.0, 1.0]:
				var z2 := c.z + e2 * cell * 0.5
				var p2 := Vector3(x2, 0, z2)
				var q2 := Vector3(xo, 0, z2)
				if (e2 > 0.0) == (s > 0.0):
					_wall("wall_door", p2, q2, 0, 6.0, Vector3(0, 0, e2))
				else:
					_wall("wall_door", q2, p2, 0, 6.0, Vector3(0, 0, e2))


func _build_lights() -> void:
	var root := Node3D.new()
	root.name = "Lights"
	add_child(root)
	for ch: String in FacilityMap.ROOMS:
		var room: Dictionary = FacilityMap.ROOMS[ch]
		for key: String in ["light", "powered_light"]:
			if not room.has(key):
				continue
			var cfg: Array = room[key]
			var step: int = maxi(1, int(cfg[3]))
			var min_c := Vector2i(9999, 9999)
			for cz in rows:
				for cx in cols:
					if cell_char(cx, cz) == ch:
						min_c = Vector2i(mini(min_c.x, cx), mini(min_c.y, cz))
			var phase := 1 if key == "powered_light" else 0
			for cz in rows:
				for cx in cols:
					if cell_char(cx, cz) != ch:
						continue
					if (cx - min_c.x + phase) % step != step / 2 or (cz - min_c.y + phase) % step != phase:
						continue
					var h := float(room.height)
					var light := OmniLight3D.new()
					light.light_color = cfg[0]
					light.light_energy = float(cfg[1])
					light.omni_range = float(cfg[2])
					light.omni_attenuation = 1.4
					light.shadow_enabled = false
					light.position = cell_center(cx, cz, (h if h > 0.0 else 4.5) - 0.35)
					root.add_child(light)
					# Visible fixture so lights have a believable source.
					var fx := MeshInstance3D.new()
					var bm := BoxMesh.new()
					bm.size = Vector3(0.5, 0.06, 0.16)
					fx.mesh = bm
					var mat := StandardMaterial3D.new()
					mat.albedo_color = cfg[0]
					mat.emission_enabled = true
					mat.emission = cfg[0]
					mat.emission_energy_multiplier = 2.0
					fx.material_override = mat
					fx.position = Vector3(0, 0.3, 0)
					light.add_child(fx)
					lights.append({"node": light, "base": float(cfg[1]), "flicker": float(cfg[4]),
						"powered": key == "powered_light", "seed": randf() * 100.0})
	set_power_visual(GameState.flag(&"power"))


## Clients: powered fixtures follow the auxiliary power flag.
func set_power_visual(on: bool) -> void:
	for l: Dictionary in lights:
		if l.powered:
			(l.node as OmniLight3D).visible = on


func _process(_delta: float) -> void:
	if not visual:
		return
	var t := Time.get_ticks_msec() / 1000.0
	for l: Dictionary in lights:
		if float(l.flicker) <= 0.0:
			continue
		var n := sin(t * 13.0 + l.seed) * sin(t * 7.3 + l.seed * 2.0) * sin(t * 31.0 + l.seed * 0.5)
		var drop := 1.0 if n < 0.55 - float(l.flicker) * 0.5 else 0.15
		(l.node as OmniLight3D).light_energy = float(l.base) * drop
