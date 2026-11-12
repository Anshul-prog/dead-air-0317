class_name ListenerAI
extends Node3D
## THE LISTENER - server-authoritative, blind, sound-driven AI.
##
## Fairness contract (enforced by construction):
##   * The only inputs are NoiseManager events and physical contact (a player
##     within arm's reach with no wall between). It never reads player positions
##     to choose where to go.
##   * It walks the navmesh; it never teleports.
##   * Interest decays, and a newer / louder noise replaces the current target, so
##     it does not lock onto whoever it noticed first.

enum State { DORMANT, PATROL, LISTEN, INVESTIGATE, SEARCH, HUNT, ATTACK, RETURN }

@export var speed_patrol := 1.5
@export var speed_investigate := 2.5
@export var speed_search := 1.9
@export var speed_hunt := 5.0
@export var speed_return := 1.8
@export var hearing_mult := 1.0
@export var touch_range := 1.25
@export var alert_decay := 0.035       # per second
@export var hunt_threshold := 0.6
@export var interest_half_life := 6.0  # seconds for a heard noise to lose half its pull

var state: int = State.DORMANT
var m: ServerMatch
var facility: Facility
var agent: NavigationAgent3D
var yaw := 0.0
var current_speed := 0.0
var alertness := 0.0
var target_pos := Vector3.ZERO
var target_score := 0.0
var target_time := -100.0
var target_slot := -1
var route_name := ""
var route: Array[Vector3] = []
var route_idx := 0
var _state_time := 0.0
var _timer := 0.0
var _search_points: Array[Vector3] = []
var _door_wait := 0.0
var _stuck_time := 0.0
var _last_pos := Vector3.ZERO
var _after_listen: int = State.INVESTIGATE
var _victim: PlayerRecord = null
var _attack_done := false
var disabled := false
## FacilityMap marker it restarts from after a team wipe (the story moves it per zone).
var lair_marker := "listener_lair"


func setup(p_match: ServerMatch, p_facility: Facility) -> void:
	m = p_match
	facility = p_facility
	agent = NavigationAgent3D.new()
	agent.path_desired_distance = 0.6
	agent.target_desired_distance = 0.9
	agent.radius = 0.4
	agent.height = 2.0
	add_child(agent)
	global_position = facility.marker("listener_spawn")
	NoiseManager.noise_emitted.connect(_on_noise)


func now() -> float:
	return Time.get_ticks_msec() / 1000.0


# --- control from the story ---------------------------------------------------------
func set_route(p_route: String) -> void:
	route_name = p_route
	route = facility.patrol_points(p_route)
	route_idx = 0
	if state == State.DORMANT and not route.is_empty() and not disabled:
		global_position = _snap(facility.marker("listener_spawn"))
		_last_pos = global_position
		_enter(State.PATROL)


func go_dormant() -> void:
	_enter(State.DORMANT)


func save() -> Dictionary:
	return {"route": route_name, "active": state != State.DORMANT}


func load_save(d: Dictionary) -> void:
	alertness = 0.0
	target_score = 0.0
	_victim = null
	state = State.DORMANT
	current_speed = 0.0
	if bool(d.get("active", false)):
		set_route(String(d.get("route", "")))
		# After a team wipe it restarts from its lair, away from the checkpoint.
		global_position = _snap(facility.marker(lair_marker))
		_last_pos = global_position
	else:
		route_name = String(d.get("route", ""))


# --- hearing ----------------------------------------------------------------------------
func _on_noise(ev: Dictionary) -> void:
	if state == State.DORMANT or state == State.ATTACK:
		return
	if int(ev.slot) == -2:
		return   # its own noise
	var p := NoiseManager.perceived(ev, global_position, hearing_mult * (1.0 + alertness * 0.25))
	if p <= 0.0:
		return
	var weight := 1.0
	match ev.category:
		&"distraction", &"decoy":
			weight = 1.25
		&"sprint", &"generator", &"machine":
			weight = 1.15
		&"crouch", &"pickup":
			weight = 0.7
	var score := p * weight
	alertness = clampf(alertness + p * 0.22 + (0.08 if ev.category == &"sprint" else 0.0), 0.0, 1.0)
	# Compare against what it is already chasing, discounted by age.
	var current := target_score * pow(0.5, (now() - target_time) / interest_half_life)
	var busy := state == State.INVESTIGATE or state == State.HUNT
	if busy and score < current * 0.7:
		return
	# Faint sounds are located less precisely.
	var blur := (1.0 - p) * 2.5
	var guess: Vector3 = ev.pos + Vector3(randf_range(-blur, blur), 0, randf_range(-blur, blur))
	target_pos = _snap(guess)
	target_score = score
	target_time = now()
	target_slot = int(ev.slot)
	var next: int = State.HUNT if alertness >= hunt_threshold else State.INVESTIGATE
	if state == State.HUNT:
		_enter(State.HUNT)      # already committed: just retarget
	elif state == State.INVESTIGATE and next == State.INVESTIGATE:
		agent.target_position = target_pos
	else:
		_after_listen = next
		_enter(State.LISTEN)


# --- state machine -------------------------------------------------------------------------
func _enter(s: int) -> void:
	state = s
	_state_time = 0.0
	_stuck_time = 0.0
	match s:
		State.DORMANT:
			current_speed = 0.0
		State.PATROL:
			if route.is_empty():
				return
			agent.target_position = _snap(route[route_idx])
		State.LISTEN:
			# Freeze and turn toward the sound. Shorter when already agitated.
			_timer = lerpf(1.5, 0.45, alertness)
		State.INVESTIGATE, State.HUNT:
			agent.target_position = target_pos
		State.SEARCH:
			_search_points.clear()
			var count := 3 + int(alertness * 3.0)
			for i in count:
				var ang := randf() * TAU
				var r := randf_range(2.0, 6.5)
				_search_points.append(_snap(target_pos + Vector3(cos(ang) * r, 0, sin(ang) * r)))
			_timer = randf_range(1.0, 2.0)
		State.ATTACK:
			_timer = 0.55
			_attack_done = false
		State.RETURN:
			if route.is_empty():
				_enter(State.PATROL)
				return
			var best := 0
			for i in route.size():
				if route[i].distance_squared_to(global_position) < route[best].distance_squared_to(global_position):
					best = i
			route_idx = best
			agent.target_position = _snap(route[route_idx])


func _physics_process(delta: float) -> void:
	if state == State.DORMANT or m == null:
		return
	_state_time += delta
	alertness = maxf(0.0, alertness - alert_decay * delta)
	if state != State.ATTACK and _check_touch():
		return
	match state:
		State.PATROL:
			if route.is_empty():
				return
			if _timer > 0.0:
				# Stop-and-listen pause at a patrol point, head sweeping slowly.
				_timer -= delta
				current_speed = move_toward(current_speed, 0.0, delta * 6.0)
				yaw += sin(_state_time * 0.9) * delta * 0.8
				if _timer <= 0.0:
					route_idx = (route_idx + 1) % route.size()
					agent.target_position = _snap(route[route_idx])
			elif _move(speed_patrol, delta):
				_timer = randf_range(2.0, 4.5)
				_state_time = 0.0
		State.LISTEN:
			current_speed = move_toward(current_speed, 0.0, delta * 10.0)
			_face(target_pos, delta * 5.0)
			_timer -= delta
			if _timer <= 0.0:
				_enter(_after_listen)
		State.INVESTIGATE:
			if alertness >= hunt_threshold + 0.1:
				_enter(State.HUNT)
			elif _move(lerpf(speed_investigate, speed_investigate * 1.3, alertness), delta):
				_enter(State.SEARCH)
		State.HUNT:
			if _move(speed_hunt, delta):
				_enter(State.SEARCH)
		State.SEARCH:
			if _timer > 0.0:
				_timer -= delta
				current_speed = move_toward(current_speed, 0.0, delta * 6.0)
				yaw += delta * (1.4 if int(_state_time) % 2 == 0 else -1.1)
				if _timer <= 0.0:
					if _search_points.is_empty():
						_enter(State.RETURN)
					else:
						agent.target_position = _search_points.pop_back()
			elif _move(speed_search * (1.0 + alertness * 0.5), delta):
				_timer = randf_range(1.0, 2.4)
		State.ATTACK:
			current_speed = 0.0
			_timer -= delta
			if _victim != null:
				_face(_victim.pos, delta * 12.0)
			if _timer <= 0.0 and not _attack_done:
				_attack_done = true
				# The lunge lands only if the player is still within reach.
				if _victim != null and _victim.alive() and _flat_dist(_victim.pos) < touch_range + 0.9:
					m.down_player(_victim)
				_timer = 2.6
			elif _timer <= 0.0:
				target_pos = global_position
				target_score = 0.0
				_victim = null
				alertness = minf(alertness, 0.45)
				_enter(State.SEARCH)
		State.RETURN:
			if _move(speed_return, delta):
				_timer = randf_range(1.5, 3.0)
				_enter(State.PATROL)
				_timer = 2.0


## Physical contact: the one non-audio sense. Requires arm's reach and no wall.
func _check_touch() -> bool:
	for rec in m.session.all_records():
		if not rec.alive():
			continue
		if rec.hidden_in != &"" and now() - rec.last_noise_time > 4.0:
			continue   # silent in a locker: it walks straight past
		if _flat_dist(rec.pos) > touch_range:
			continue
		var q := PhysicsRayQueryParameters3D.create(global_position + Vector3.UP * 1.2, rec.pos + Vector3.UP * 0.9, Config.L_WORLD | Config.L_DOOR)
		if not get_world_3d().direct_space_state.intersect_ray(q).is_empty():
			continue
		_victim = rec
		m.event_all(&"listener_attack", {"slot": rec.slot, "pos": global_position})
		_enter(State.ATTACK)
		return true
	return false


func _flat_dist(p: Vector3) -> float:
	return Vector2(p.x - global_position.x, p.z - global_position.z).length()


func _snap(p: Vector3) -> Vector3:
	var map := get_world_3d().navigation_map
	if NavigationServer3D.map_get_iteration_id(map) == 0:
		return p
	return NavigationServer3D.map_get_closest_point(map, Vector3(p.x, 0.2, p.z))


func _face(point: Vector3, rate: float) -> void:
	var d := point - global_position
	if Vector2(d.x, d.z).length_squared() < 0.01:
		return
	yaw = lerp_angle(yaw, atan2(d.x, d.z), clampf(rate, 0.0, 1.0))


## Walks the current nav path. Returns true when the destination is reached or
## turned out to be unreachable (locked door / stuck), so callers can move on.
func _move(speed: float, delta: float) -> bool:
	if _door_wait > 0.0:
		_door_wait -= delta
		current_speed = move_toward(current_speed, 0.0, delta * 10.0)
		return false
	if agent.is_navigation_finished():
		return true
	var next := agent.get_next_path_position()
	var dir := next - global_position
	dir.y = 0.0
	if dir.length_squared() < 0.0004:
		# The path's next point is where it already stands (unreachable target):
		# never wait here forever.
		_stuck_time += delta
		return _stuck_time > 1.0
	dir = dir.normalized()
	# Doors: push through unlocked ones, give up at locked ones.
	var door := facility.door_at(global_position + dir * 1.1)
	if door != null and not bool(door.state.open):
		if door.force_open(m):
			_door_wait = 0.9
			return false
		return true
	current_speed = move_toward(current_speed, speed, delta * (9.0 if state == State.HUNT else 4.0))
	global_position += dir * current_speed * delta
	global_position.y = 0.0
	yaw = lerp_angle(yaw, atan2(dir.x, dir.z), clampf(delta * 7.0, 0.0, 1.0))
	# Stuck detection (should not happen on a baked navmesh, but never soft-lock).
	_stuck_time += delta
	if _stuck_time > 1.5:
		if global_position.distance_to(_last_pos) < 0.25:
			return true
		_last_pos = global_position
		_stuck_time = 0.0
	return false


func debug_info() -> Dictionary:
	return {"state": State.keys()[state], "target": target_pos, "alert": alertness, "pos": global_position}
