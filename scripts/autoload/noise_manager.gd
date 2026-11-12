extends Node
## Central sound-simulation system. Every gameplay-relevant sound is registered
## here as a noise event. On the dedicated server this is the ONLY channel through
## which The Listener learns anything about the players. Events are created by
## server code from validated actions - clients cannot submit loudness/positions.
## On clients the manager only mirrors events (for audio playback and debug view).

signal noise_emitted(ev: Dictionary)

const HISTORY_SECONDS := 20.0

var events: Array[Dictionary] = []
var _next_id := 1
## Physics space used for occlusion rays (set by the server match / client game).
var space_owner: Node3D = null


func clear() -> void:
	events.clear()


## Register a noise. `category` selects the base radius from Config.noise_radius,
## `loudness` scales it (1.0 = nominal), `source_slot` is the player slot (-1 = world).
## Returns the stored event dictionary.
func emit_noise(position: Vector3, loudness: float, category: StringName, source_slot: int = -1,
		surface: StringName = &"", extra: Dictionary = {}) -> Dictionary:
	var base: float = float(Config.noise_radius.get(category, 6.0))
	var surf_mult := 1.0
	if surface != &"":
		surf_mult = float(Config.surface_noise_mult.get(surface, 1.0))
	var ev := {
		"id": _next_id,
		"pos": position,
		"loudness": loudness,
		"category": category,
		"radius": base * clampf(loudness, 0.0, 3.0) * surf_mult,
		"time": Time.get_ticks_msec() / 1000.0,
		"slot": source_slot,
		"surface": surface,
		"extra": extra,
	}
	_next_id += 1
	events.append(ev)
	_prune()
	noise_emitted.emit(ev)
	return ev


## Mirror an event received from the server (clients only).
func mirror(ev: Dictionary) -> void:
	ev["time"] = Time.get_ticks_msec() / 1000.0
	events.append(ev)
	_prune()
	noise_emitted.emit(ev)


## Occlusion multiplier (0..1] between a noise position and an ear position.
## Cheap: steps a ray through up to 3 blockers; walls and closed doors muffle.
func attenuation(from: Vector3, to: Vector3) -> float:
	if space_owner == null or not is_instance_valid(space_owner) or not space_owner.is_inside_tree():
		return 1.0
	var space := space_owner.get_world_3d().direct_space_state
	var a := from + Vector3.UP * 1.0
	var b := to + Vector3.UP * 1.4
	var mult := 1.0
	var origin := a
	# Rays that start inside a shape do not hit it, so stepping the origin just
	# past each hit walks through blockers one at a time (thick walls count more).
	for i in 3:
		var q := PhysicsRayQueryParameters3D.create(origin, b, Config.L_WORLD | Config.L_DOOR)
		var hit := space.intersect_ray(q)
		if hit.is_empty():
			break
		var col: CollisionObject3D = hit.collider
		if col.collision_layer & Config.L_DOOR:
			mult *= Config.occlusion_door_mult
		else:
			mult *= Config.occlusion_wall_mult
		origin = hit.position + (b - a).normalized() * 0.35
		if origin.distance_squared_to(b) < 0.25:
			break
	return mult


## How strongly an ear at `ear_pos` perceives `ev`: 0 = inaudible, 1 = point blank.
func perceived(ev: Dictionary, ear_pos: Vector3, hearing_mult: float = 1.0) -> float:
	var radius: float = ev.radius * hearing_mult
	if radius <= 0.01:
		return 0.0
	var dist: float = (ev.pos as Vector3).distance_to(ear_pos)
	if dist > radius:
		return 0.0
	var eff: float = radius * attenuation(ev.pos, ear_pos)
	if dist > eff:
		return 0.0
	return clampf(1.0 - dist / eff, 0.02, 1.0)


func recent(max_age: float) -> Array[Dictionary]:
	var now := Time.get_ticks_msec() / 1000.0
	var out: Array[Dictionary] = []
	for ev in events:
		if now - float(ev.time) <= max_age:
			out.append(ev)
	return out


func _prune() -> void:
	var now := Time.get_ticks_msec() / 1000.0
	while not events.is_empty() and now - float(events[0].time) > HISTORY_SECONDS:
		events.pop_front()
