class_name ListenerVisual
extends Node3D
## Client-side body of The Listener: a ~2.5 m, unnaturally thin, eyeless figure built from
## procedural lathe meshes (see ListenerParts) and animated entirely in code from the
## replicated position / AI state. Purely presentation - all decisions happen in ListenerAI.
## Local +Z is the front of the body.

const S := ListenerAI.State

const HIP_H := 1.16
const THIGH := 0.56
const SHIN := 0.68
const ANKLE := 0.05
const SPINE_LEN: Array[float] = [0.17, 0.19, 0.19, 0.17]
const NECK_LEN := 0.14
const UPPER_ARM := 0.55
const FORE_ARM := 0.66
const PALM := 0.11
const ARM_SCALE: Array[float] = [1.0, 1.07]            # one arm is longer
const FINGER_LEN: Array[float] = [0.15, 0.11, 0.085]
const FINGER_VAR: Array[float] = [0.75, 1.25, 1.0, 0.65]
const SPINE_REST := [Vector3(0.04, 0.0, 0.02), Vector3(0.1, 0.03, 0.04), Vector3(0.1, 0.025, -0.06), Vector3(0.12, -0.03, -0.03)]
const LEAN_W: Array[float] = [0.22, 0.3, 0.28, 0.2]
const TWIST_W: Array[float] = [0.1, 0.3, 0.3, 0.3]

var ai_state := 0
var speed := 0.0

var _target_pos := Vector3.ZERO
var _target_yaw := 0.0
var _have := false
var _t := 0.0
var _v := 0.0                      # smoothed travel speed measured from the replicated motion
var _mv := 0.0                     # 0 = standing, 1 = fully in gait
var _ph := 0.0                     # gait phase in cycles
var _prev_u: Array[float] = [0.0, 0.0]
var _prev_state := 0

var _root: Node3D
var _hips: Node3D
var _spine: Array[Node3D] = []
var _neck: Array[Node3D] = []
var _head: Node3D
var _mouth: MeshInstance3D
var _lips: Array[MeshInstance3D] = []
var _shoulders: Array[Node3D] = []
var _elbows: Array[Node3D] = []
var _wrists: Array[Node3D] = []
var _fingers: Array = []           # [hand][finger][segment] -> Node3D
var _hip_j: Array[Node3D] = []
var _knee_j: Array[Node3D] = []
var _ankle_j: Array[Node3D] = []

# Smoothed pose parameters and state targets.
var _P := {}
var _tgt := {}
const RATES := {"jaw": 9.0, "splay": 10.0, "tremor": 8.0, "arm_fwd": 6.0, "lean": 5.0, "hpitch": 6.0, "swing": 5.0, "crouch": 4.0}

# Head / body look targets driven by the director.
var _hy := 0.0
var _hr := 0.0
var _hp := 0.0
var _hy_t := 0.0
var _hr_t := 0.0
var _hp_t := 0.0
var _h_rate := 2.0
var _twist := 0.0
var _twist_t := 0.0
var _bend := 0.0
var _body_yaw := 0.0
var _body_yaw_t := 0.0
var _dir_timer := 1.0
var _turn_timer := 6.0
var _turn_hold := 0.0
var _wall_timer := 5.0
var _wall_t := -1.0
var _wall_side := 0
var _wall_scraped := 0
var _freeze := 0.0
var _next_freeze := 5.0
var _osc := 1.0
var _twitch_timer := 1.5
var _listen_t := 0.0
var _ear_side := 1.0
var _attack_t := 0.0
var _joint_cd := 0.0
var _search_on := false
var _imp := {"jolt": 0.0, "sh0": 0.0, "sh1": 0.0, "nk_y": 0.0, "nk_r": 0.0, "nk_p": 0.0, "fg0": 0.0, "fg1": 0.0, "lunge": 0.0}
var _vocal_timer := 6.0


func _ready() -> void:
	var skin := ListenerParts.skin_material(0.0)
	var thin := ListenerParts.skin_material(1.0)
	var dark := ListenerParts.skin_material(0.0, true)
	_root = Node3D.new()
	add_child(_root)
	_hips = Node3D.new()
	_hips.position = Vector3(0, HIP_H, 0)
	_root.add_child(_hips)
	ListenerParts.add_mesh(_hips, ListenerParts.limb_mesh(0.07, 0.065, 0.062, 1.55, 0.95, 0.0, 3, 10), skin, Vector3(0, -0.04, 0))

	_build_spine(skin)
	_build_head(skin, thin, dark)
	for i in 2:
		_build_arm(i, skin, thin)
		_build_leg(i, skin)

	# Faint cold self light so the silhouette reads at the edge of the flashlight.
	var glow := OmniLight3D.new()
	glow.light_color = Color(0.5, 0.65, 0.75)
	glow.light_energy = 0.18
	glow.omni_range = 3.5
	glow.shadow_enabled = false
	glow.position = Vector3(0, 1.9, 0.35)
	add_child(glow)
	_tgt = _targets(S.PATROL)
	_P = _tgt.duplicate()
	visible = false


func _build_spine(skin: Material) -> void:
	var rib := ListenerParts.skin_material(0.0, false, 1.0)
	var specs := [
		[0.052, 0.056, 1.15, 0.9, 0.0],
		[0.056, 0.074, 1.2, 0.82, 0.0],
		[0.074, 0.084, 1.2, 0.72, 0.0],        # slightly sunken chest
		[0.084, 0.06, 1.25, 0.74, 0.0],
	]
	var parent: Node3D = _hips
	var knob := SphereMesh.new()
	knob.radius = 0.011
	knob.height = 0.026
	knob.radial_segments = 8
	knob.rings = 4
	for i in 4:
		var seg := Node3D.new()
		seg.position = Vector3(0, 0.04 if i == 0 else SPINE_LEN[i - 1], 0)
		parent.add_child(seg)
		var sp: Array = specs[i]
		var m := ListenerParts.limb_mesh(SPINE_LEN[i], sp[0], sp[1], sp[2], sp[3], sp[4], 26, 14)
		ListenerParts.add_mesh(seg, m, skin if i == 0 else rib)
		var back_z: float = -float(sp[1]) * float(sp[3]) - 0.002
		for k in 2:                                   # vertebra ridge down the back
			var kn := ListenerParts.add_mesh(seg, knob, skin, Vector3(0, SPINE_LEN[i] * (0.28 + 0.46 * k), back_z))
			kn.scale = Vector3(1.0, 1.0, 1.3)
		_spine.append(seg)
		parent = seg
	# Collarbones and shoulder blades read from the chest.
	var top: Node3D = _spine[3]
	ListenerParts.add_between(top, Vector3(0.012, 0.15, 0.058), Vector3(0.15, 0.135, 0.015), 0.013, 0.009, skin)
	ListenerParts.add_between(top, Vector3(-0.012, 0.15, 0.058), Vector3(-0.15, 0.08, 0.015), 0.013, 0.009, skin)
	for s: float in [-1.0, 1.0]:
		var blade := ListenerParts.add_mesh(top, ListenerParts.limb_mesh(0.09, 0.012, 0.01, 2.4, 0.5, 0.0, 3, 8), skin, Vector3(0.07 * s, 0.03, -0.065))
		blade.rotation.z = -0.35 * s
	# Neck: three long segments.
	var np: Node3D = top
	for i in 3:
		var nj := Node3D.new()
		nj.position = Vector3(0, SPINE_LEN[3] if i == 0 else NECK_LEN, 0.012 if i == 0 else 0.0)
		np.add_child(nj)
		var rr := 0.036 - i * 0.003
		ListenerParts.add_mesh(nj, ListenerParts.limb_mesh(NECK_LEN, rr, rr - 0.003, 0.95, 1.0, 0.003, 4, 8), skin)
		_neck.append(nj)
		np = nj


func _build_head(skin: Material, thin: Material, dark: Material) -> void:
	_head = Node3D.new()
	_head.position = Vector3(0, NECK_LEN, 0)
	_neck[2].add_child(_head)
	var face := ListenerParts.skin_material(0.0, false, 0.0, 1.0)
	ListenerParts.add_mesh(_head, ListenerParts.skull_mesh(), face)
	# Ears: recessed vertical slits set far back on the skull, no raised rim.
	for s: float in [-1.0, 1.0]:
		var hole := SphereMesh.new()
		hole.radius = 0.02
		hole.height = 0.13
		hole.radial_segments = 10
		hole.rings = 6
		var e := ListenerParts.add_mesh(_head, hole, dark, Vector3(0.0505 * s, 0.205, -0.034))
		e.scale = Vector3(0.38, 1.0, 0.9)
		e.rotation.z = -0.12 * s
	# Mouth: a long vertical lipless slit with a black interior that can open.
	var mm := SphereMesh.new()
	mm.radius = 0.02
	mm.height = 0.2
	mm.radial_segments = 12
	mm.rings = 10
	_mouth = ListenerParts.add_mesh(_head, mm, dark, Vector3(0, 0.075, 0.05))
	_mouth.scale = Vector3(0.1, 1.0, 0.45)
	_head.rotation.z = 0.16


func _build_arm(i: int, skin: Material, thin: Material) -> void:
	var joint := ListenerParts.skin_material(0.0, false, 0.0, 0.0, 0.7)
	var s := 1.0 if i == 0 else -1.0
	var k: float = ARM_SCALE[i]
	var sh := Node3D.new()
	sh.position = Vector3(0.155 * s, 0.125 if i == 0 else 0.07, 0.0)     # one shoulder lower
	_spine[3].add_child(sh)
	ListenerParts.add_mesh(sh, ListenerParts.limb_mesh(UPPER_ARM * k, 0.034, 0.02, 1.0, 1.0, 0.004, 5, 8, true), skin)
	var el := Node3D.new()
	el.position = Vector3(0, -UPPER_ARM * k, 0)
	sh.add_child(el)
	ListenerParts.add_mesh(el, ListenerParts.limb_mesh(FORE_ARM * k, 0.021, 0.013, 1.0, 1.0, 0.004, 5, 8, true), skin)
	ListenerParts.add_mesh(el, _knob(0.033), joint)
	var wr := Node3D.new()
	wr.position = Vector3(0, -FORE_ARM * k, 0)
	el.add_child(wr)
	ListenerParts.add_mesh(wr, ListenerParts.limb_mesh(PALM, 0.014, 0.012, 2.1, 0.6, 0.0, 3, 8, true), thin)
	var hand: Array = []
	for f in 4:
		var fx := (f - 1.5) * 0.0165
		var chain: Array[Node3D] = []
		var parent: Node3D = wr
		for seg in 3:
			var sn := Node3D.new()
			sn.position = Vector3(fx, -PALM, 0.0) if seg == 0 else Vector3(0, -FINGER_LEN[seg - 1] * FINGER_VAR[f] * k, 0)
			parent.add_child(sn)
			var l: float = FINGER_LEN[seg] * FINGER_VAR[f] * k
			var r0 := 0.0085 - seg * 0.0016
			var r1 := 0.0035 if seg == 2 else r0 - 0.0012
			ListenerParts.add_mesh(sn, ListenerParts.limb_mesh(l, r0, r1, 1.0, 0.9, 0.0, 2, 6, true), thin)
			chain.append(sn)
			parent = sn
		hand.append(chain)
	_shoulders.append(sh)
	_elbows.append(el)
	_wrists.append(wr)
	_fingers.append(hand)


func _knob(r: float) -> SphereMesh:
	var m := SphereMesh.new()
	m.radius = r
	m.height = r * 2.0
	m.radial_segments = 10
	m.rings = 6
	return m


func _build_leg(i: int, skin: Material) -> void:
	var joint := ListenerParts.skin_material(0.0, false, 0.0, 0.0, 0.7)
	var s := 1.0 if i == 0 else -1.0
	var hip := Node3D.new()
	hip.position = Vector3(0.085 * s, -0.02, 0)
	_hips.add_child(hip)
	ListenerParts.add_mesh(hip, ListenerParts.limb_mesh(THIGH, 0.055, 0.038, 1.0, 1.0, 0.006, 5, 8, true), skin)
	var knee := Node3D.new()
	knee.position = Vector3(0, -THIGH, 0)
	hip.add_child(knee)
	ListenerParts.add_mesh(knee, ListenerParts.limb_mesh(SHIN, 0.03, 0.015, 1.0, 1.0, 0.0, 5, 8, true), skin)
	ListenerParts.add_mesh(knee, _knob(0.042), joint)
	var ankle := Node3D.new()
	ankle.position = Vector3(0, -SHIN, 0)
	knee.add_child(ankle)
	var foot := ListenerParts.add_mesh(ankle, ListenerParts.limb_mesh(0.24, 0.022, 0.007, 1.0, 0.5, 0.0, 3, 8), skin, Vector3(0, -0.02, -0.04))
	foot.rotation.x = PI * 0.5
	_hip_j.append(hip)
	_knee_j.append(knee)
	_ankle_j.append(ankle)


# ---------------------------------------------------------------------------
# State targets
# ---------------------------------------------------------------------------

func _targets(st: int) -> Dictionary:
	var d := {"crouch": 0.1, "lean": 0.3, "jut": 0.32, "hpitch": -0.4, "arm_fwd": 0.12, "swing": 0.32,
			"jaw": 0.05, "splay": 0.15, "tremor": 0.0, "curl": 0.5, "elbow": 0.12, "out": 0.06,
			"drag": 1.0, "bob": 0.028, "irr": 1.0, "sag": 0.0}
	match st:
		S.LISTEN:
			d.merge({"crouch": 0.0, "lean": -0.03, "jut": -0.05, "hpitch": -0.25, "swing": 0.0, "jaw": 0.4,
					"splay": 1.0, "tremor": 1.0, "curl": 0.04, "elbow": 0.05, "out": 0.2, "drag": 0.0, "bob": 0.0, "irr": 0.0}, true)
		S.INVESTIGATE:
			d.merge({"crouch": 0.26, "lean": 0.5, "jut": 0.36, "hpitch": -0.3, "swing": 0.28, "jaw": 0.15,
					"splay": 0.3, "curl": 0.4, "elbow": 0.2, "drag": 0.0, "bob": 0.035, "irr": 0.2}, true)
		S.SEARCH:
			d.merge({"crouch": 0.14, "lean": 0.3, "jut": 0.2, "hpitch": -0.3, "swing": 0.2, "jaw": 0.14,
					"splay": 0.55, "tremor": 0.2, "curl": 0.2, "out": 0.12, "drag": 0.4, "bob": 0.02}, true)
		S.HUNT:
			d.merge({"crouch": 0.5, "lean": 0.95, "jut": 0.5, "hpitch": -0.5, "arm_fwd": 0.8, "swing": 0.6,
					"jaw": 1.0, "splay": 0.6, "tremor": 0.1, "curl": 0.5, "elbow": 0.3, "out": 0.1, "drag": 0.0,
					"bob": 0.07, "irr": 0.0}, true)
		S.ATTACK:
			d.merge({"crouch": 0.35, "lean": 1.05, "jut": 0.7, "hpitch": -0.45, "arm_fwd": 1.15, "swing": 0.0,
					"jaw": 1.0, "splay": 1.0, "tremor": 0.3, "curl": 0.0, "elbow": 0.0, "out": 0.14, "drag": 0.0,
					"bob": 0.02, "irr": 0.0}, true)
		S.RETURN:
			d.merge({"crouch": 0.16, "lean": 0.32, "jut": 0.25, "hpitch": 0.5, "swing": 0.1, "jaw": 0.1,
					"splay": 0.0, "curl": 0.55, "elbow": 0.25, "out": 0.0, "bob": 0.015, "irr": 0.5, "sag": 1.0}, true)
	return d


func _on_enter(new_state: int, pos: Vector3) -> void:
	_tgt = _targets(new_state)
	_dir_timer = 0.2
	match new_state:
		S.LISTEN:
			# Sudden freeze: head snaps to the travel direction, then tilts ear-first.
			_listen_t = 0.0
			_ear_side = 1.0 if randf() < 0.5 else -1.0
			_hy_t = 0.0
			_hr_t = 0.0
			_hp_t = 0.0
			_h_rate = 45.0
			_hy = clampf(_hy, -0.9, 0.9) + _ear_side * 0.5          # a visible whip
			_imp["jolt"] = 1.0
			_freeze = 0.0
			_joint_sound(pos + Vector3.UP * 2.2, -5.0, true)
		S.ATTACK:
			_attack_t = 0.0
			_imp["lunge"] = 1.0
			_h_rate = 30.0
		S.SEARCH:
			_wall_timer = randf_range(2.5, 5.0)
			_turn_timer = randf_range(4.0, 8.0)
		S.HUNT:
			_h_rate = 14.0
	if _prev_state == S.LISTEN or _prev_state == S.SEARCH:
		_hr_t = 0.0


func _joint_sound(pos: Vector3, db: float, force := false) -> void:
	if _joint_cd > 0.0 and not force:
		return
	_joint_cd = 0.6
	AudioManager.play_variant_3d(&"listener_joint", 4, pos, db)


# ---------------------------------------------------------------------------
# Public API (unchanged)
# ---------------------------------------------------------------------------

func push(pos: Vector3, yaw: float, state: int, p_speed: float) -> void:
	if not _have or not visible:
		global_position = pos
		rotation.y = yaw
		AudioManager.start_loop_3d(&"listener_breath", &"listener_breath_loop", pos, -4.0, 22.0)
		_tgt = _targets(state)
		_P = _tgt.duplicate()
	_have = true
	visible = true
	_target_pos = pos
	_target_yaw = yaw
	ai_state = state
	speed = p_speed
	if state != _prev_state:
		if state == ListenerAI.State.LISTEN:
			AudioManager.play_3d(&"listener_alert", pos + Vector3.UP * 1.8, -2.0)
		elif state == ListenerAI.State.HUNT:
			AudioManager.play_variant_3d(&"listener_vocal", 4, pos + Vector3.UP * 1.8, 2.0)
			AudioManager.start_loop_3d(&"listener_hunt", &"listener_hunt_loop", pos, -3.0, 30.0)
		if _prev_state == ListenerAI.State.HUNT:
			AudioManager.stop_loop(&"listener_hunt", 1.0)
		_on_enter(state, pos)
		_prev_state = state
	var want_search := state == ListenerAI.State.LISTEN or state == ListenerAI.State.SEARCH
	if want_search and not _search_on:
		_search_on = true
		AudioManager.start_loop_3d(&"listener_search", &"listener_search_loop", pos, -9.0, 14.0)
	elif not want_search and _search_on:
		_search_on = false
		AudioManager.stop_loop(&"listener_search", 0.8)


func hide_now() -> void:
	if visible:
		AudioManager.stop_loop(&"listener_breath", 1.0)
		AudioManager.stop_loop(&"listener_hunt", 1.0)
		AudioManager.stop_loop(&"listener_search", 0.5)
	_search_on = false
	visible = false
	_have = false


# ---------------------------------------------------------------------------
# Per-frame
# ---------------------------------------------------------------------------

func _process(delta: float) -> void:
	if not visible:
		return
	delta = minf(delta, 0.1)
	_t += delta
	_joint_cd = maxf(0.0, _joint_cd - delta)
	var k := 1.0 - exp(-12.0 * delta)
	var before := global_position
	global_position = global_position.lerp(_target_pos, k)
	rotation.y = lerp_angle(rotation.y, _target_yaw, k)
	var vraw := before.distance_to(global_position) / maxf(delta, 0.0001)
	_v = lerpf(_v, minf(vraw, 7.0), 1.0 - exp(-6.0 * delta))
	_mv = lerpf(_mv, clampf((_v - 0.12) / 0.45, 0.0, 1.0), 1.0 - exp(-8.0 * delta))
	AudioManager.move_loop(&"listener_breath", global_position + Vector3.UP * 1.8)
	AudioManager.move_loop(&"listener_hunt", global_position + Vector3.UP * 1.5)
	if _search_on:
		AudioManager.move_loop(&"listener_search", global_position + Vector3.UP * 2.1)

	_smooth_params(delta)
	_direct(delta)
	_apply(delta)

	_vocal_timer -= delta
	if _vocal_timer <= 0.0:
		_vocal_timer = randf_range(9.0, 22.0)
		if ai_state != ListenerAI.State.LISTEN:
			AudioManager.play_variant_3d(&"listener_vocal", 4, global_position + Vector3.UP * 1.8, -8.0)


func _smooth_params(delta: float) -> void:
	for key: String in _tgt:
		var r: float = RATES.get(key, 3.0)
		_P[key] = lerpf(float(_P.get(key, _tgt[key])), float(_tgt[key]), 1.0 - exp(-r * delta))
	for key: String in _imp:
		var rate := 3.0
		if key.begins_with("sh"):
			rate = 5.0
		elif key.begins_with("nk"):
			rate = 5.0
		elif key == "lunge":
			rate = 2.2
		_imp[key] = move_toward(float(_imp[key]), 0.0, delta * rate)


## Decides head looks, freezes, twitches, wall touches and full-body turns.
func _direct(delta: float) -> void:
	var st := ai_state
	var calm := st == S.PATROL or st == S.SEARCH or st == S.INVESTIGATE or st == S.RETURN or st == S.DORMANT
	# Sudden stops: the upper body locks for a moment.
	if _freeze > 0.0:
		_freeze -= delta
	elif calm:
		_next_freeze -= delta
		if _next_freeze <= 0.0:
			_freeze = randf_range(0.35, 0.9)
			_next_freeze = randf_range(4.0, 9.0)
			_imp["jolt"] = 0.4
	_osc = lerpf(_osc, 0.0 if _freeze > 0.0 else 1.0, 1.0 - exp(-18.0 * delta))
	if _freeze <= 0.0:
		_dir_timer -= delta
	match st:
		S.PATROL, S.DORMANT, S.RETURN:
			if _dir_timer <= 0.0:
				_dir_timer = randf_range(2.5, 5.0)
				_hy_t = randf_range(-0.85, 0.85)
				_hr_t = (0.2 if randf() < 0.6 else -0.2) + randf_range(-0.1, 0.1)
				_hp_t = randf_range(-0.1, 0.15)
				_h_rate = 1.4
			_twist_t = _hy_t * 0.2
		S.INVESTIGATE:
			if _dir_timer <= 0.0:
				_dir_timer = randf_range(1.2, 2.6)
				_hy_t = randf_range(-0.3, 0.3)
				_hr_t = randf_range(-0.12, 0.12)
				_hp_t = randf_range(-0.1, 0.05)
				_h_rate = 3.0
			_twist_t = 0.0
		S.LISTEN:
			_listen_t += delta
			if _listen_t > 0.22 and _listen_t - delta <= 0.22:
				_hr_t = _ear_side * 0.58                 # ear first
				_hp_t = 0.08
				_hy_t = _ear_side * -0.12
				_h_rate = 7.0
			if _listen_t > 0.7:
				_hr_t = _ear_side * (0.58 + 0.06 * sin(_t * 1.7))
			_twist_t = 0.0
		S.SEARCH:
			if _dir_timer <= 0.0:
				_dir_timer = randf_range(0.55, 1.7)
				var side := signf(-_hy_t) if absf(_hy_t) > 0.3 else (1.0 if randf() < 0.5 else -1.0)
				var nt := side * randf_range(0.7, 1.2)
				if absf(nt - _hy_t) > 0.8:
					_joint_sound(global_position + Vector3.UP * 2.2, -6.0)
				_hy_t = nt
				_hr_t = randf_range(-0.3, 0.3)
				_hp_t = randf_range(-0.08, 0.12)
				_h_rate = 24.0
			_twist_t = _hy_t * 0.55
			_turn_timer -= delta
			if _turn_timer <= 0.0 and _turn_hold <= 0.0:
				_turn_timer = randf_range(5.0, 9.0)
				_turn_hold = 0.9
				_body_yaw_t = (1.0 if randf() < 0.5 else -1.0) * randf_range(1.0, 1.7)
				_joint_sound(global_position + Vector3.UP * 1.4, -4.0, true)
			if _turn_hold > 0.0:
				_turn_hold -= delta
				if _turn_hold <= 0.0:
					_body_yaw_t = 0.0
			# One hand reaches out to touch a wall.
			if _wall_t < 0.0:
				_wall_timer -= delta
				if _wall_timer <= 0.0:
					_wall_timer = randf_range(4.5, 8.5)
					_wall_t = 0.0
					_wall_side = 0 if randf() < 0.5 else 1
					_wall_scraped = 0
		S.HUNT:
			_hy_t = 0.0
			_hr_t = 0.0
			_hp_t = 0.0
			_h_rate = 14.0
			_twist_t = 0.0
		S.ATTACK:
			_attack_t += delta
			_hy_t = 0.0
			_hr_t = 0.0
			_hp_t = -0.1 if fmod(_attack_t, 0.7) < 0.4 else 0.25     # snap back and forth
			_h_rate = 30.0
			_twist_t = 0.0
	if st != S.SEARCH:
		_body_yaw_t = 0.0
		_wall_t = -1.0
	if _wall_t >= 0.0:
		_wall_t += delta
		if _wall_scraped == 0 and _wall_t > 0.55:
			_wall_scraped = 1
			AudioManager.play_variant_3d(&"listener_scrape", 2, _wrists[_wall_side].global_position, -7.0)
		elif _wall_scraped == 1 and _wall_t > 1.25 and randf() < 0.5:
			_wall_scraped = 2
			AudioManager.play_variant_3d(&"listener_scrape", 2, _wrists[_wall_side].global_position, -9.0)
		if _wall_t > 2.4:
			_wall_t = -1.0

	# Random twitches in every state (shoulder, neck, finger) at irregular intervals.
	_twitch_timer -= delta
	if _twitch_timer <= 0.0:
		var busy := st == S.HUNT or st == S.ATTACK
		_twitch_timer = randf_range(0.7, 3.2) * (2.0 if busy else 1.0)
		var kind := randi() % 3
		var h := randi() % 2
		match kind:
			0:
				_imp["sh%d" % h] = 1.0
				if randf() < 0.4:
					_joint_sound(_shoulders[h].global_position, -9.0)
			1:
				_imp["nk_y"] = randf_range(-0.4, 0.4)
				_imp["nk_r"] = randf_range(-0.25, 0.25)
				_imp["nk_p"] = randf_range(-0.1, 0.15)
				if randf() < 0.6:
					_joint_sound(_head.global_position, -8.0)
			2:
				_imp["fg%d" % h] = 1.0
				if randf() < 0.3:
					_joint_sound(_wrists[h].global_position, -11.0)


# ---------------------------------------------------------------------------
# Pose
# ---------------------------------------------------------------------------

func _leg_target(u: float, a: float, lift_h: float, duty: float) -> Vector2:
	if u < duty:
		return Vector2(a * (1.0 - 2.0 * u / duty), 0.0)
	var w := (u - duty) / (1.0 - duty)
	var e := w * w * (3.0 - 2.0 * w)
	return Vector2(-a + 2.0 * a * e, sin(w * PI) * lift_h)


## Two-bone IK in the leg's sagittal plane: foot at fx (forward) and `lift` above the ground.
func _solve_leg(i: int, fx: float, lift: float, hips_y: float, toe: float) -> void:
	var dy := hips_y - 0.02 - ANKLE - lift
	var dist := clampf(Vector2(fx, dy).length(), 0.15, THIGH + SHIN - 0.004)
	var alpha := acos(clampf((THIGH * THIGH + dist * dist - SHIN * SHIN) / (2.0 * THIGH * dist), -1.0, 1.0))
	var kappa := PI - acos(clampf((THIGH * THIGH + SHIN * SHIN - dist * dist) / (2.0 * THIGH * SHIN), -1.0, 1.0))
	var phi := atan2(fx, dy) + alpha
	_hip_j[i].rotation = Vector3(-phi, 0.0, 0.03 * (1.0 if i == 0 else -1.0))
	_knee_j[i].rotation = Vector3(kappa, 0.0, 0.0)
	_ankle_j[i].rotation = Vector3(phi - kappa + toe, 0.0, 0.0)


func _apply(delta: float) -> void:
	var P := _P
	var sw: float = P.swing * _osc
	var tr: float = P.tremor
	var vscale := clampf(_v / 5.0, 0.0, 1.0)

	# ---- Gait ---------------------------------------------------------------
	var crouch: float = P.crouch
	var hip_h := HIP_H - crouch * 0.36
	var dy0 := hip_h - 0.02 - ANKLE
	var amax := sqrt(maxf(0.01, pow(THIGH + SHIN - 0.04, 2.0) - dy0 * dy0))
	var s_des := lerpf(0.78, 1.55, clampf((_v - 1.0) / 4.0, 0.0, 1.0))
	var a_len := minf(s_des * 0.5, amax * 0.9)
	var duty := lerpf(0.62, 0.5, vscale)
	if _v > 0.12:
		var cyc_rate := _v * duty / (2.0 * a_len)
		cyc_rate *= 1.0 + float(P.irr) * 0.12 * sin(_t * 2.1 + sin(_t * 0.7) * 2.0)
		_ph += cyc_rate * delta
	var off := 0.5 + 0.07 * float(P.drag)                    # off-beat: second step lags
	var bob_amp: float = float(P.bob) * _mv
	var hips_y := hip_h - bob_amp * cos(TAU * 2.0 * _ph) - bob_amp * 0.6
	_hips.position.y = hips_y
	_hips.rotation = Vector3(0.0, sin(TAU * _ph) * 0.09 * _mv, sin(TAU * _ph) * 0.03 * _mv + 0.02)
	var leg_fx: Array[float] = [0.0, 0.0]
	for i in 2:
		var u := fposmod(_ph + (0.0 if i == 0 else off), 1.0)
		var drag_leg := float(P.drag) if i == 1 else float(P.drag) * 0.3
		var lift_h := lerpf(0.13 + 0.12 * vscale, 0.03, drag_leg)
		var gt := _leg_target(u, a_len, lift_h, duty)
		var stand := Vector2((0.05 if i == 0 else -0.05) + 0.02 * sin(_t * 0.4), 0.0)
		var tgt := stand.lerp(gt, _mv)
		leg_fx[i] = tgt.x / maxf(a_len, 0.01) * _mv
		var toe := 0.0
		if u >= duty:
			toe = sin((u - duty) / (1.0 - duty) * PI) * (0.2 + 0.4 * drag_leg)
		_solve_leg(i, tgt.x, tgt.y, hips_y, toe)
		if u < _prev_u[i] and _mv > 0.5:
			AudioManager.play_variant_3d(&"listener_step", 4, global_position + Vector3(0.08 * (1 if i == 0 else -1), 0, 0), -3.0 + minf(_v, 5.0))
		_prev_u[i] = u

	# ---- Spine --------------------------------------------------------------
	var lean: float = float(P.lean) - float(_imp.jolt) * 0.25 + sin(_t * 1.1) * 0.015
	_twist = lerpf(_twist, _twist_t, 1.0 - exp(-7.0 * delta))
	var gait_twist := sin(TAU * _ph) * 0.12 * _mv
	var wall_w := 0.0
	if _wall_t >= 0.0:
		wall_w = smoothstep(0.0, 0.6, _wall_t) * (1.0 - smoothstep(1.8, 2.4, _wall_t))
	var wall_s := 1.0 if _wall_side == 0 else -1.0
	_bend = lerpf(_bend, wall_w * wall_s * 0.22, 1.0 - exp(-6.0 * delta))
	var breathe := sin(_t * 1.9) * 0.012
	for i in 4:
		var rest: Vector3 = SPINE_REST[i]
		var shake := tr * 0.01 * sin(_t * 47.0 + i * 1.7)
		_spine[i].rotation = Vector3(
			rest.x + lean * LEAN_W[i] + breathe + shake,
			rest.y + (_twist + gait_twist) * TWIST_W[i] + sin(_t * 0.37 + i) * 0.02,
			rest.z + _bend * TWIST_W[i] * 2.0 + sin(_t * 0.8 + i * 0.6) * 0.02)

	# ---- Head and neck ------------------------------------------------------
	var hk := 1.0 - exp(-_h_rate * delta)
	_hy = lerpf(_hy, _hy_t, hk)
	_hr = lerpf(_hr, _hr_t, hk)
	_hp = lerpf(_hp, _hp_t, hk)
	var hsway := (sin(_t * 0.31) * 0.12 + sin(_t * 0.17) * 0.1) * _osc * (1.0 if ai_state == S.PATROL else 0.0)
	var yaw := _hy + hsway + float(_imp.nk_y)
	var roll := _hr + float(_imp.nk_r)
	var jut: float = P.jut
	var tx := tr * 0.012 * sin(_t * 53.0)
	for i in 3:
		var w: float = [0.2, 0.25, 0.25][i]
		_neck[i].rotation = Vector3(jut * 0.34 - lean * 0.2 + float(_imp.nk_p) * 0.3 + (0.04 if i == 0 else 0.0),
			yaw * w + tx, roll * 0.1 + 0.02 * (i - 1))
	_head.rotation = Vector3(float(P.hpitch) + _hp + float(_imp.nk_p), yaw * 0.3 + tx * 2.0, roll * 0.7 + 0.16 + tr * 0.01 * sin(_t * 61.0))
	var open: float = float(P.jaw) + 0.05 * sin(_t * 2.2)
	if ai_state == S.ATTACK:
		open = 1.0 if fmod(_attack_t, 0.7) < 0.4 else 0.0           # jaws snap shut
	open = clampf(open, 0.0, 1.0)
	_mouth.scale = Vector3(0.5 + open * 1.3, 0.8 + open * 0.5, 0.5 + open * 0.5)

	# ---- Arms ---------------------------------------------------------------
	for i in 2:
		var s := 1.0 if i == 0 else -1.0
		var sh := _shoulders[i]
		var wlw := wall_w if i == _wall_side else 0.0
		var swing_a := leg_fx[i] * sw                      # opposite leg: forward leg -> arm back
		var arm_x := -float(P.arm_fwd) * 1.45 + swing_a + sin(_t * 0.9 + i * 2.0) * 0.03 * _osc
		var arm_z := (float(P.out) + 0.04 * float(i)) * s + sin(_t * 0.7 + i) * 0.03 * _osc
		arm_x = lerpf(arm_x, -0.55, wlw)
		arm_z = lerpf(arm_z, 1.05 * s, wlw)
		var sh_up := float(_imp["sh%d" % i])
		sh.rotation = Vector3(arm_x, 0.0, arm_z + sh_up * 0.22 * s + (0.05 if i == 1 else 0.0) + float(P.sag) * 0.1 * s)
		sh.position.y = (0.125 if i == 0 else 0.07) + sh_up * 0.035 - float(P.sag) * 0.03
		var el_bend := float(P.elbow) + absf(leg_fx[1 - i]) * sw * 0.15 + float(P.arm_fwd) * 0.2
		_elbows[i].rotation = Vector3(-lerpf(el_bend, 0.35, wlw) + 0.3 * (1.0 - minf(float(P.arm_fwd), 1.0)) * (1.0 - wlw), 0.0, 0.02 * s)
		_wrists[i].rotation = Vector3(-float(P.arm_fwd) * 0.5 + sin(_t * 9.0) * 0.12 * wlw, 0.0, sin(_t * 0.6 + i) * 0.04)
		var fg := float(_imp["fg%d" % i])
		for f in 4:
			var curl_v := float(P.curl) + fg * 0.8 * (0.5 + 0.5 * sin(f * 1.9 + 1.0))
			curl_v += tr * 0.07 * sin(_t * 59.0 + f * 1.3 + i)
			curl_v = lerpf(curl_v, 0.05 + 0.04 * sin(_t * 8.0 + f), wlw)
			var splay := lerpf(float(P.splay), 0.9, wlw)
			var chain: Array = _fingers[i][f]
			for sg in 3:
				var cn: Node3D = chain[sg]
				var cv: float = [0.55, 0.95, 0.75][sg] * curl_v * [1.0, 0.8, 1.1, 1.25][f]
				cn.rotation = Vector3(cv, 0.0, (f - 1.5) * splay * 0.2 if sg == 0 else 0.0)

	# ---- Whole-body offsets -------------------------------------------------
	_body_yaw = lerpf(_body_yaw, _body_yaw_t, 1.0 - exp(-(16.0 if absf(_body_yaw_t) > 0.0 else 4.0) * delta))
	_root.rotation.y = _body_yaw
	_root.position = Vector3(0, 0, float(_imp.lunge) * 0.22)
