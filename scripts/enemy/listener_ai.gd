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
##
## What it may "know" besides that: the facility itself (rooms, doorways, dead ends and
## where the hiding spots are - it lives here), and its own memory of noises it actually
## perceived (positions, times). A hidden player who stays silent is never touched, even
## when it stands right in front of their locker.

enum State { DORMANT, PATROL, LISTEN, INVESTIGATE, SEARCH, HUNT, ATTACK, RETURN }
enum Pattern { SPIRAL, SWEEP, CAMP }

@export var speed_patrol := 1.5
@export var speed_investigate := 2.7
@export var speed_search := 1.9
@export var speed_hunt := 5.0
@export var speed_return := 1.8
@export var hearing_mult := 1.0
@export var touch_range := 1.25
@export var alert_decay := 0.035       # per second
@export var hunt_threshold := 0.6
@export var interest_half_life := 6.0  # seconds for a heard noise to lose half its pull
## Seconds it stands in LISTEN at every investigation point before searching (0 = off).
## Per-noise lingering comes from a world noise's extra {"linger": s} (staged encounters).
@export var linger_time := 0.0
## Repeated-noise escalation: alertness gain is multiplied by 1 + escalation * (n - 1)
## for the n noises perceived within `escalation_window` seconds (capped).
@export var escalation := 0.45
@export var escalation_window := 8.0
@export var escalation_cap := 2.0
## A noise this close (m) to the one it is searching around sends it straight to HUNT.
@export var repeat_radius := 5.0
## Search size: points = search_points + alertness * 4, radius = search_radius + alertness * 4.
@export var search_points := 3
@export var search_radius := 5.0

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
var target_category: StringName = &""
var route_name := ""
var route: Array[Vector3] = []
var route_idx := 0
var _state_time := 0.0
var _timer := 0.0
var _search_points: Array[Vector3] = []
var _search_dwell: Array[float] = []
var _search_dwell_next := 0.0
var _door_wait := 0.0
var _stuck_time := 0.0
var _last_pos := Vector3.ZERO
var _after_listen: int = State.INVESTIGATE
var _victim: PlayerRecord = null
var _attack_done := false
var disabled := false
## FacilityMap marker it restarts from after a team wipe (the story moves it per zone).
var lair_marker := "listener_lair"

# --- memory (only things it perceived itself) ---
var _heard: Array[Dictionary] = []          # recent perceived noises {pos, time, category, slot}
var _memory: Array[Vector3] = []            # last investigated spots (max 2), revisited once
var _distraction_misses: Array[float] = []  # times a distraction / decoy search found nothing
var _target_linger := 0.0
var _pattern: int = Pattern.SPIRAL
var _hides: Array[Interactable] = []
var search_note := ""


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
	for it: Interactable in facility.items.values():
		if it is HidingSpot:
			_hides.append(it)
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


## Stand still in LISTEN for `seconds` where it is (staged encounters: in a doorway,
## behind glass). It still reacts to any new noise.
func linger(seconds: float) -> void:
	if state == State.DORMANT or state == State.ATTACK or state == State.HUNT:
		return
	_after_listen = State.SEARCH if state == State.INVESTIGATE or state == State.SEARCH else State.RETURN
	_enter(State.LISTEN)
	_timer = seconds


func save() -> Dictionary:
	return {"route": route_name, "active": state != State.DORMANT}


func load_save(d: Dictionary) -> void:
	alertness = 0.0
	target_score = 0.0
	_victim = null
	_heard.clear()
	_memory.clear()
	_distraction_misses.clear()
	_target_linger = 0.0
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
	if int(ev.slot) == -2 and (ev.pos as Vector3).distance_to(global_position) < 3.0:
		return   # its own noise (a door it pushed open right in front of itself)
	var p := NoiseManager.perceived(ev, global_position, hearing_mult * (1.0 + alertness * 0.25))
	if p <= 0.0:
		return
	var t := now()
	var cat: StringName = ev.category
	# Short memory of what it actually heard (used for escalation and throw origins).
	_heard.append({"pos": ev.pos, "time": t, "category": cat, "slot": int(ev.slot)})
	while not _heard.is_empty() and t - float(_heard[0].time) > 40.0:
		_heard.pop_front()
	var weight := 1.0
	match cat:
		&"distraction", &"decoy":
			weight = 1.25
		&"sprint", &"generator", &"machine":
			weight = 1.15
		&"crouch", &"pickup":
			weight = 0.7
	var score := p * weight
	# Escalation: several noises in a short window raise alertness much faster.
	# Footsteps count half: a walking player is one source, not a dozen.
	var recent := 0.0
	for h: Dictionary in _heard:
		if t - float(h.time) <= escalation_window:
			recent += 0.5 if h.category in [&"walk", &"sprint", &"crouch"] else 1.0
	var esc := clampf(1.0 + escalation * (recent - 1.0), 1.0, escalation_cap)
	alertness = clampf(alertness + (p * 0.22 + (0.08 if cat == &"sprint" else 0.0)) * esc, 0.0, 1.0)
	# A second noise from (roughly) where it is already searching: it commits at once.
	var repeat := (state == State.SEARCH or (state == State.LISTEN and _after_listen == State.SEARCH)) \
		and _flat(ev.pos, target_pos) < repeat_radius
	# Compare against what it is already chasing, discounted by age.
	var current := target_score * pow(0.5, (t - target_time) / interest_half_life)
	var busy := state == State.INVESTIGATE or state == State.HUNT
	if busy and score < current * 0.7:
		return
	var heard_pos: Vector3 = ev.pos
	# Distraction intelligence: twice fooled by an impact in ~40 s, it goes for where the
	# thrower was last heard instead (only positions of noises it really perceived).
	if cat == &"distraction" or cat == &"decoy":
		var misses := 0
		for mt: float in _distraction_misses:
			if t - mt <= 40.0:
				misses += 1
		if misses >= 2:
			var origin := _origin_guess(ev, t)
			if origin != Vector3.INF:
				heard_pos = origin
				_distraction_misses.clear()
				search_note = "ignored impact, went for the thrower's last sound"
	# Faint sounds are located less precisely.
	var blur := (1.0 - p) * 2.5
	var guess: Vector3 = heard_pos + Vector3(randf_range(-blur, blur), 0, randf_range(-blur, blur))
	target_pos = _snap(guess)
	target_score = score
	target_time = t
	target_slot = int(ev.slot)
	target_category = cat
	var extra: Dictionary = ev.get("extra", {})
	_target_linger = float(extra.get("linger", 0.0))
	if repeat:
		alertness = maxf(alertness, hunt_threshold)
		_enter(State.HUNT)
		return
	var next: int = State.HUNT if alertness >= hunt_threshold else State.INVESTIGATE
	if state == State.HUNT:
		_enter(State.HUNT)      # already committed: just retarget
	elif state == State.INVESTIGATE and next == State.INVESTIGATE:
		agent.target_position = target_pos
	elif state == State.LISTEN:
		# Already frozen and listening: a further sound refines the target and can only
		# shorten the pause (it never restarts it - repeated noise makes it faster, not slower).
		if _after_listen != State.SEARCH or next == State.HUNT:
			_after_listen = next
		_timer = minf(_timer, lerpf(1.3, 0.4, alertness))
	else:
		_after_listen = next
		_enter(State.LISTEN)


## Most recent perceived non-impact noise (footfall, door, pickup...) heard shortly before
## the impact and well away from it: where the throw most likely came from.
func _origin_guess(ev: Dictionary, t: float) -> Vector3:
	var best := Vector3.INF
	var best_t := -1.0
	for h: Dictionary in _heard:
		var c: StringName = h.category
		if c == &"distraction" or c == &"decoy" or c == &"drop" or c == &"machine" or c == &"generator":
			continue
		if t - float(h.time) > 12.0 or _flat(h.pos, ev.pos) < 4.0:
			continue
		# Prefer the impact's own source; any perceived footfall otherwise.
		var bonus := 100.0 if int(h.slot) == int(ev.slot) else 0.0
		if float(h.time) + bonus > best_t:
			best_t = float(h.time) + bonus
			best = h.pos
	return best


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
			_timer = lerpf(1.3, 0.4, alertness)
		State.INVESTIGATE, State.HUNT:
			agent.target_position = target_pos
		State.SEARCH:
			_build_search()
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


## Builds the search plan around the LAST HEARD position: nearest hiding spots first (it
## walks up and listens), then one of three patterns (spiral / room sweep / doorway camp),
## a dead end when agitated, and finally one earlier investigated spot it never resolved.
## Longer and wider when alertness is high. Visited back to front (pop_back).
func _build_search() -> void:
	var plan: Array = []   # [pos, dwell]
	var center := target_pos
	var a := alertness
	var room := facility.room_name_at(center)
	# 1. Hiding spots near the sound (it knows where the lockers are).
	var hides: Array = []
	for h: Interactable in _hides:
		var d := _flat(h.global_position, center)
		if d < 6.0:
			hides.append([d, h])
	hides.sort_custom(func(x: Array, y: Array) -> bool: return x[0] < y[0])
	var n_hide := 1 if a < 0.45 else 2
	for i in mini(n_hide, hides.size()):
		var spot: Interactable = hides[i][1]
		var front := spot.global_position + spot.global_transform.basis.z * 1.05
		plan.append([_snap(front), randf_range(2.2, 3.4)])
	# 2. Pattern (never the same one twice in a row).
	var choices: Array[int] = [Pattern.SPIRAL, Pattern.SWEEP, Pattern.CAMP]
	choices.erase(_pattern)
	_pattern = choices[randi() % choices.size()]
	var count := search_points + int(a * 4.0)
	var radius := search_radius + a * 4.0
	match _pattern:
		Pattern.SPIRAL:
			var ang := randf() * TAU
			for i in count:
				var r := lerpf(1.5, radius, float(i + 1) / float(count))
				ang += 2.4
				plan.append([_local_point(center, ang, r, room), randf_range(0.8, 1.8)])
		Pattern.SWEEP:
			var cells := _room_cells(center, int(ceil(radius / FacilityMap.CELL)))
			cells.shuffle()
			for i in mini(count, cells.size()):
				plan.append([_snap(cells[i]), randf_range(0.9, 2.0)])
			for i in range(cells.size(), count):
				plan.append([_local_point(center, randf() * TAU, randf_range(2.0, radius), room), 1.2])
		Pattern.CAMP:
			var door := _nearest_doorway(center, 5)
			for i in maxi(1, count - 2):
				plan.append([_local_point(center, randf() * TAU, randf_range(1.5, radius * 0.7), room), randf_range(0.8, 1.6)])
			if door != Vector3.INF:
				plan.append([_snap(door), randf_range(4.0, 6.5) + a * 2.0])
	# 3. Dead ends (corridor stubs) when agitated.
	if a >= 0.4:
		var de := _dead_end_near(center, 3)
		if de != Vector3.INF:
			plan.append([_snap(de), randf_range(1.5, 2.5)])
	# 4. Revisit one remembered spot once (and remember this one).
	for i in _memory.size():
		var mem := _memory[i]
		var md := _flat(mem, center)
		if md > 6.0 and md < 18.0:
			plan.append([mem, randf_range(1.5, 2.5)])
			_memory.remove_at(i)
			break
	_memory.append(center)
	while _memory.size() > 2:
		_memory.pop_front()
	_search_points.clear()
	_search_dwell.clear()
	for i in range(plan.size() - 1, -1, -1):
		_search_points.append(plan[i][0])
		_search_dwell.append(float(plan[i][1]))
	_search_dwell_next = 1.0
	search_note = Pattern.keys()[_pattern]


## A point at (angle, r) from c, pulled back toward c until it lies in the same room as c
## (or a doorway), so searches do not spill through walls into the next room.
func _local_point(c: Vector3, ang: float, r: float, room: String) -> Vector3:
	var p := c
	for i in 4:
		p = c + Vector3(cos(ang) * r, 0, sin(ang) * r)
		if facility.is_walkable(p) and (room == "" or facility.room_name_at(p) == room):
			break
		r *= 0.6
	return _snap(p)


func _room_cells(c: Vector3, rad: int) -> Array[Vector3]:
	var out: Array[Vector3] = []
	var cc := facility.cell_of(c)
	var ch := facility.cell_char(cc.x, cc.y)
	if not facility.is_room(ch):
		return out
	for dz in range(-rad, rad + 1):
		for dx in range(-rad, rad + 1):
			if (dx != 0 or dz != 0) and facility.cell_char(cc.x + dx, cc.y + dz) == ch:
				out.append(facility.cell_center(cc.x + dx, cc.y + dz))
	return out


func _nearest_doorway(c: Vector3, rad: int) -> Vector3:
	var cc := facility.cell_of(c)
	var best := Vector3.INF
	for dz in range(-rad, rad + 1):
		for dx in range(-rad, rad + 1):
			if facility.is_door(facility.cell_char(cc.x + dx, cc.y + dz)):
				var p := facility.cell_center(cc.x + dx, cc.y + dz)
				if best == Vector3.INF or _flat(p, c) < _flat(best, c):
					best = p
	return best


func _dead_end_near(c: Vector3, rad: int) -> Vector3:
	var cc := facility.cell_of(c)
	var best := Vector3.INF
	for dz in range(-rad, rad + 1):
		for dx in range(-rad, rad + 1):
			var x := cc.x + dx
			var z := cc.y + dz
			if not facility.is_room(facility.cell_char(x, z)):
				continue
			var open := 0
			for d: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				if facility.is_open_cell(facility.cell_char(x + d.x, z + d.y)):
					open += 1
			if open == 1:
				var p := facility.cell_center(x, z)
				if best == Vector3.INF or _flat(p, c) < _flat(best, c):
					best = p
	return best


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
				var hold := maxf(_target_linger, linger_time)
				_target_linger = 0.0
				if hold > 0.0:
					# Staged / tuned linger: stand at the spot, listening, then search.
					_after_listen = State.SEARCH
					_enter(State.LISTEN)
					_timer = hold
				else:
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
						if target_category == &"distraction" or target_category == &"decoy":
							_distraction_misses.append(now())
						_enter(State.RETURN)
					else:
						agent.target_position = _search_points.pop_back()
						_search_dwell_next = _search_dwell.pop_back() if not _search_dwell.is_empty() else 1.5
			elif _move(speed_search * (1.0 + alertness * 0.5), delta):
				_timer = _search_dwell_next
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
					_distraction_misses.clear()
				_timer = 2.6
			elif _timer <= 0.0:
				target_pos = global_position
				target_score = 0.0
				target_category = &""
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


func _flat(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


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
		if _flat(global_position, agent.target_position) > 2.0:
			_settle()   # "finished" far from the goal: no path from here - get back on the mesh
		return true
	var next := agent.get_next_path_position()
	var dir := next - global_position
	dir.y = 0.0
	if dir.length_squared() < 0.0004:
		# The path's next point is where it already stands (unreachable target):
		# never wait here forever.
		_stuck_time += delta
		if _stuck_time > 1.0:
			_settle()
			return true
		return false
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


## It can drift a hair off the navmesh polygon at a path corner, after which the agent
## plans nothing from there. Settle back onto the mesh: a few cm, never more than 0.6 m
## (this is not a teleport; anything farther is left alone).
func _settle() -> void:
	var on_mesh := _snap(global_position)
	if _flat(on_mesh, global_position) < 0.6:
		global_position = Vector3(on_mesh.x, 0.0, on_mesh.z)
	_last_pos = global_position


func debug_info() -> Dictionary:
	return {"state": State.keys()[state], "target": target_pos, "alert": alertness, "pos": global_position,
		"search": search_note}
