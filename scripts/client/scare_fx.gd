class_name ScareFx
extends Node3D
## Client-side presentation of server-authored scares (ScareDirector -> "scare" event).
## It never decides that a scare happens; it only renders the event it was given, at the
## world position it was given, so every client sees / hears the same thing in the same
## place. Phantom figures are local visuals (no collision, no gameplay effect).
##
## Setting "reduce_intense_effects": stings 6 dB quieter, lights dim instead of cutting
## out, figures leave by fading instead of darting away. There are no full-screen flashes,
## camera jolts or strobing in any mode.

const STING_DB := -2.0
const REDUCED_DB := -6.0

var game: Node            # ClientGame (or a test harness with .facility / .hud)
var facility: Facility
var _figures: Array[Dictionary] = []
var _dimmed: Dictionary = {}       # light node -> {entry, base, flicker, energy}
var _props: Array[Node3D] = []
var _anim: Array[Dictionary] = []  # per-frame animated props {node, kind, t, ...}
var _last_sting := 0
var rendered: Array[String] = []   # what was rendered (debug / tests)


func setup(p_game: Node, p_facility: Facility) -> void:
	game = p_game
	facility = p_facility
	Net.event.connect(_on_net_event)


func _on_net_event(ev: StringName, _d: Dictionary) -> void:
	if ev == &"checkpoint_restored":
		reset()


func reduced() -> bool:
	return bool(Settings.get_value("reduce_intense_effects"))


## Restores every light and removes figures (checkpoint restore / leaving).
func reset() -> void:
	for f: Dictionary in _figures:
		if is_instance_valid(f.node):
			(f.node as Node).queue_free()
	_figures.clear()
	for node: Variant in _dimmed.keys():
		_restore_light(node)
	_dimmed.clear()


func _exit_tree() -> void:
	reset()


# --- entry point ------------------------------------------------------------------------------
func play(d: Dictionary) -> void:
	var kind := String(d.get("kind", ""))
	var pos: Vector3 = d.get("pos", Vector3.ZERO)
	var p: Dictionary = d.get("params", {})
	var strong := bool(d.get("strong", false))
	rendered.append("%s:%s" % [d.get("id", "?"), kind])
	match kind:
		"silhouette":
			_silhouette(pos, p, strong)
		"glimpse":
			_glimpse(pos, d.get("pos2", pos + Vector3(4, 0, 0)), p, strong)
		"door_creak":
			AudioManager.play_variant_3d(&"creak", 3, pos + Vector3.UP * 1.2, -2.0)
		"door_slam":
			_door_slam(pos, p, strong)
		"lights_out":
			_lights_out(String(d.get("room", p.get("room", ""))), p, pos, strong)
		"light_follow":
			_light_follow(pos, d.get("pos2", pos), p)
		"monitor":
			_monitor(pos, p)
		"impact":
			AudioManager.play_3d(StringName("scare_impact_far_%d" % clampi(int(p.get("n", 1)), 1, 2)), pos + Vector3.UP, 0.0)
			if strong:
				_sting(2)
		"footsteps":
			_footsteps(pos, d.get("pos2", pos), p)
		"radio":
			AudioManager.play_3d(StringName("scare_radio_burst_%d" % clampi(int(p.get("n", 1)), 1, 3)), pos + Vector3.UP * 1.2, 0.0)
			var text := String(d.get("text", ""))
			if text != "" and game != null and game.get(&"hud") != null:
				game.hud.call(&"subtitle", "RADIO", text, 5.0)
		"object_move":
			if String(p.get("what", "chair")) == "lamp":
				_lamp(pos)
			else:
				_chair(pos)
		"whisper_close":
			_near_head(StringName("scare_whisper_close_%d" % clampi(int(p.get("n", 1)), 1, 2)), Vector3(0.55, 0.05, 0.35), -11.0, 1.0)
		"breath_on_neck":
			_near_head(&"scare_whisper_close_2", Vector3(-0.15, -0.05, 0.45), -14.0, 0.82)
		"false_threat":
			_false_threat(pos, String(p.get("what", "steam")))
		"lure":
			pass   # the real Listener is the scare; nothing phantom to show


# --- helpers ------------------------------------------------------------------------------------
func _cam() -> Camera3D:
	return get_viewport().get_camera_3d()


## True when the local camera looks toward `pos` (within ~25 degrees) with no wall between.
func _seen(pos: Vector3, dot_min: float = 0.9) -> bool:
	var cam := _cam()
	if cam == null:
		return false
	var to := pos - cam.global_position
	if to.length() < 0.5:
		return true
	if (-cam.global_transform.basis.z).dot(to.normalized()) < dot_min:
		return false
	var q := PhysicsRayQueryParameters3D.create(cam.global_position, pos, Config.L_WORLD | Config.L_DOOR)
	return get_world_3d().direct_space_state.intersect_ray(q).is_empty()


func _cam_dist(pos: Vector3) -> float:
	var cam := _cam()
	return 999.0 if cam == null else Vector2(cam.global_position.x - pos.x, cam.global_position.z - pos.z).length()


func _sting(which: int) -> void:
	if which == _last_sting:
		which = which % 3 + 1   # never the same sting twice in a row
	_last_sting = which
	AudioManager.play_ui(StringName("scare_sting_%d" % which), STING_DB + (REDUCED_DB if reduced() else 0.0))


func _near_head(id: StringName, local_off: Vector3, db: float, pitch: float) -> void:
	var cam := _cam()
	if cam == null:
		return
	var b := cam.global_transform.basis
	var p := cam.global_position + b.x * local_off.x + b.y * local_off.y + b.z * local_off.z
	AudioManager.play_3d(id, p, db, pitch)


func _mat(c: Color, emission: float = 0.0) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = c
	mat.roughness = 0.8
	if emission > 0.0:
		mat.emission_enabled = true
		mat.emission = c
		mat.emission_energy_multiplier = emission
	return mat


func _box(size: Vector3, c: Color, parent: Node3D, at: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = _mat(c)
	mi.position = at
	parent.add_child(mi)
	return mi


func _ceiling(pos: Vector3) -> float:
	var c := facility.cell_of(pos) if facility != null else Vector2i.ZERO
	var ch := facility.cell_char(c.x, c.y) if facility != null else ""
	var h := float(FacilityMap.ROOMS.get(ch, {}).get("height", 3.0))
	return h if h > 0.0 else 4.0


# --- figures --------------------------------------------------------------------------------------
## A Listener-shaped body frozen in a standing pose. Only the pose code of ListenerVisual
## runs (driven from here): no breath loop, no vocals, never the real Listener's sounds.
func _make_figure(pos: Vector3, yaw: float) -> ListenerVisual:
	var f := ListenerVisual.new()
	add_child(f)
	f.set_process(false)
	f.global_position = pos
	f.rotation.y = yaw
	f.visible = true
	f._vocal_timer = 9999.0
	return f


func _silhouette(pos: Vector3, p: Dictionary, strong: bool) -> void:
	var f := _make_figure(pos, deg_to_rad(float(p.get("yaw", 0.0))))
	# Dim cold light behind it so it reads as a dark shape against the far wall.
	var back := OmniLight3D.new()
	back.light_color = Color(0.55, 0.65, 0.75)
	back.light_energy = 0.9
	back.omni_range = 4.0
	back.position = Vector3(0, 1.8, -1.6)
	f.add_child(back)
	_figures.append({"node": f, "mode": "silhouette", "t": 0.0, "seen": 0.0, "strong": strong,
		"hold": float(p.get("hold", 14.0)), "near": float(p.get("fade_near", 9.0)), "leave": -1.0,
		"dir": Vector3(sin(f.rotation.y), 0, cos(f.rotation.y)), "start": pos})


func _glimpse(pos: Vector3, to: Vector3, p: Dictionary, strong: bool) -> void:
	var yaw := atan2(to.x - pos.x, to.z - pos.z)
	var f := _make_figure(pos, yaw)
	_figures.append({"node": f, "mode": "glimpse", "t": 0.0, "strong": strong, "wait": float(p.get("wait", 8.0)),
		"from": pos, "to": to, "run": -1.0})


func _tick_figures(delta: float) -> void:
	for fd: Dictionary in _figures.duplicate():
		var f: ListenerVisual = fd.node
		if not is_instance_valid(f):
			_figures.erase(fd)
			continue
		fd["t"] = float(fd.t) + delta
		f._t += delta
		var done := false
		match String(fd.mode):
			"silhouette":
				f._v = 0.0
				f._mv = 0.0
				if float(fd.leave) < 0.0:
					var close := _cam_dist(f.global_position) < float(fd.near)
					if _seen(f.global_position + Vector3.UP * 1.6, 0.93):
						fd["seen"] = float(fd.seen) + delta
					if close or float(fd.seen) > 0.7 or float(fd.t) > float(fd.hold):
						fd["leave"] = 0.0
						if fd.strong and (close or float(fd.seen) > 0.7):
							_sting(1)
				else:
					# Steps back out of sight (or fades, with reduced effects).
					fd["leave"] = float(fd.leave) + delta
					if reduced():
						f.scale = Vector3.ONE * maxf(0.01, 1.0 - float(fd.leave) / 1.2)
					else:
						f._v = 2.5
						f._mv = 1.0
						f.global_position += -(fd.dir as Vector3) * 2.5 * delta
					done = float(fd.leave) > 1.2
			"glimpse":
				if float(fd.run) < 0.0:
					f._v = 0.0
					f._mv = 0.0
					var mid: Vector3 = ((fd.from as Vector3) + (fd.to as Vector3)) * 0.5 + Vector3.UP * 1.4
					if _seen(mid, 0.8) or float(fd.t) > float(fd.wait):
						fd["run"] = 0.0
						if fd.strong and float(fd.t) <= float(fd.wait):
							_sting(1)
				else:
					var speed := 3.5 if reduced() else 6.5
					var to: Vector3 = fd.to
					var step := to - f.global_position
					step.y = 0.0
					f._v = speed
					f._mv = 1.0
					if step.length() < speed * delta:
						done = true
					else:
						f.global_position += step.normalized() * speed * delta
		f._smooth_params(delta)
		f._apply(delta)
		if done:
			f.queue_free()
			_figures.erase(fd)


# --- doors ------------------------------------------------------------------------------------------
func _door_slam(pos: Vector3, p: Dictionary, strong: bool) -> void:
	AudioManager.play_3d(&"scare_door_slam", pos + Vector3.UP * 1.2, 0.0)
	if strong:
		_sting(2)
	var door: Node3D = facility.items.get(StringName(p.get("door", ""))) if facility != null else null
	if door == null:
		return
	var leaf: Node3D = door.get(&"_leaf")
	if leaf == null or bool((door.get(&"state") as Dictionary).get("open", false)):
		return
	# The closed leaf shudders in its frame (no state change: nothing is closed or locked).
	var base := leaf.position
	var tw := create_tween()
	for i in 6:
		var a := 0.05 * (1.0 - i / 6.0)
		tw.tween_property(leaf, "position", base + Vector3(0, 0, a if i % 2 == 0 else -a), 0.05)
	tw.tween_property(leaf, "position", base, 0.06)


# --- lights -------------------------------------------------------------------------------------------
func _dim_light(l: Dictionary, mult: float) -> void:
	var node: OmniLight3D = l.node
	if not _dimmed.has(node):
		_dimmed[node] = {"entry": l, "base": float(l.base), "flicker": float(l.flicker), "energy": node.light_energy}
	var saved: Dictionary = _dimmed[node]
	l.base = float(saved.base) * mult
	l.flicker = 0.0
	node.light_energy = float(saved.base) * mult
	if node.get_child_count() > 0:
		(node.get_child(0) as Node3D).visible = mult > 0.3


func _restore_light(node: Variant) -> void:
	if not _dimmed.has(node) or not is_instance_valid(node):
		return
	var saved: Dictionary = _dimmed[node]
	var l: Dictionary = saved.entry
	l.base = float(saved.base)
	l.flicker = float(saved.flicker)
	(node as OmniLight3D).light_energy = float(saved.energy) if float(saved.flicker) <= 0.0 else float(saved.base)
	if (node as Node).get_child_count() > 0:
		((node as Node).get_child(0) as Node3D).visible = true
	_dimmed.erase(node)


func _room_lights(room: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if facility == null:
		return out
	for l: Dictionary in facility.lights:
		var node: OmniLight3D = l.node
		if is_instance_valid(node) and facility.room_name_at(node.global_position) == room:
			out.append(l)
	return out


func _lights_out(room: String, p: Dictionary, pos: Vector3, strong: bool) -> void:
	var ls := _room_lights(room)
	var mult := 0.25 if reduced() else 0.0
	var secs := float(p.get("secs", 6.0))
	var first: OmniLight3D = null
	for l in ls:
		_dim_light(l, mult)
		if first == null:
			first = l.node
	if not ls.is_empty():
		AudioManager.play_3d(&"switch_heavy", (ls[0].node as Node3D).global_position, -6.0)
	if bool(p.get("impact", false)):
		AudioManager.play_3d(&"scare_impact_far_2", pos + Vector3.UP, 0.0)
	if strong:
		_sting(2)
	if bool(p.get("flicker_back", false)) and first != null:
		get_tree().create_timer(secs * 0.55).timeout.connect(func() -> void:
			if _dimmed.has(first):
				# One fixture comes back weak and unsteady (the facility's own slow flicker).
				var e: Dictionary = _dimmed[first].entry
				e.base = float(_dimmed[first].base) * 0.5
				e.flicker = 0.5
				first.light_energy = float(e.base)
				if first.get_child_count() > 0:
					(first.get_child(0) as Node3D).visible = true)
	get_tree().create_timer(secs).timeout.connect(func() -> void:
		for l in ls:
			_restore_light(l.node))


func _light_follow(from: Vector3, to: Vector3, p: Dictionary) -> void:
	if facility == null:
		return
	var seg := to - from
	seg.y = 0.0
	var len2 := maxf(0.01, seg.length_squared())
	var hits: Array = []
	for l: Dictionary in facility.lights:
		var lp: Vector3 = (l.node as Node3D).global_position
		var rel := Vector3(lp.x - from.x, 0, lp.z - from.z)
		var u := clampf(rel.dot(seg) / len2, 0.0, 1.0)
		var closest := from + seg * u
		if Vector2(lp.x - closest.x, lp.z - closest.z).length() < 2.6:
			hits.append([u, l])
	hits.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	var step := float(p.get("step", 0.5))
	var mult := 0.25 if reduced() else 0.0
	for i in hits.size():
		var l: Dictionary = hits[i][1]
		get_tree().create_timer(0.2 + step * i).timeout.connect(func() -> void:
			_dim_light(l, mult)
			AudioManager.play_3d(&"switch_heavy", (l.node as Node3D).global_position, -10.0))
	get_tree().create_timer(float(p.get("secs", 9.0)) + step * hits.size()).timeout.connect(func() -> void:
		for h: Array in hits:
			_restore_light((h[1] as Dictionary).node))


# --- props ---------------------------------------------------------------------------------------------
func _monitor(pos: Vector3, p: Dictionary) -> void:
	var root := Node3D.new()
	add_child(root)
	var yaw := deg_to_rad(float(p.get("yaw", 0.0)))
	var at := pos + Vector3.UP * 1.05
	root.global_position = at
	root.rotation.y = yaw
	_box(Vector3(0.62, 0.46, 0.12), Color(0.08, 0.09, 0.09), root)
	_box(Vector3(0.1, 0.82, 0.1), Color(0.08, 0.09, 0.09), root, Vector3(0, -0.64, 0))
	_box(Vector3(0.4, 0.04, 0.3), Color(0.08, 0.09, 0.09), root, Vector3(0, -1.03, 0))
	var screen := MeshInstance3D.new()
	var qm := QuadMesh.new()
	qm.size = Vector2(0.54, 0.38)
	screen.mesh = qm
	screen.position = Vector3(0, 0, 0.065)
	var smat := StandardMaterial3D.new()
	smat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var noise := NoiseTexture2D.new()
	noise.width = 96
	noise.height = 64
	var fn := FastNoiseLite.new()
	fn.frequency = 0.9
	noise.noise = fn
	smat.albedo_texture = noise
	smat.albedo_color = Color(0.75, 0.8, 0.8)
	smat.uv1_scale = Vector3(1, 1, 1)
	screen.material_override = smat
	root.add_child(screen)
	var glow := OmniLight3D.new()
	glow.light_color = Color(0.6, 0.75, 0.75)
	glow.light_energy = 0.6
	glow.omni_range = 2.5
	glow.position = Vector3(0, 0, 0.4)
	root.add_child(glow)
	var label := Label3D.new()
	label.text = String(p.get("text", ""))
	label.font_size = 64
	label.pixel_size = 0.0022
	label.modulate = Color(0.85, 0.95, 0.9, 0.0)
	label.outline_size = 0
	label.position = Vector3(0, 0, 0.07)
	label.shaded = false
	root.add_child(label)
	_props.append(root)
	var key := StringName("scare_monitor_%d" % _props.size())
	AudioManager.start_loop_3d(key, &"static_loop", at, -10.0, 10.0)
	_anim.append({"node": screen, "kind": "static", "t": 0.0, "mat": smat})
	var secs := float(p.get("secs", 4.5))
	var tw := create_tween()
	tw.tween_interval(0.8)
	if label.text != "":
		# Static thins out, the text holds, then the screen dies.
		tw.tween_property(smat, "albedo_color", Color(0.12, 0.16, 0.15), 0.4)
		tw.parallel().tween_property(label, "modulate:a", 1.0, 0.25)
		tw.tween_interval(secs)
		tw.tween_property(label, "modulate:a", 0.0, 0.2)
	else:
		tw.tween_interval(secs)
	tw.tween_property(smat, "albedo_color", Color(0.02, 0.02, 0.02), 0.25)
	tw.parallel().tween_property(glow, "light_energy", 0.0, 0.25)
	tw.tween_callback(func() -> void: AudioManager.stop_loop(key, 0.2))


func _chair(pos: Vector3) -> void:
	var root := Node3D.new()
	add_child(root)
	root.global_position = pos
	root.rotation.y = randf() * TAU
	var c := Color(0.2, 0.22, 0.24)
	_box(Vector3(0.46, 0.05, 0.46), c, root, Vector3(0, 0.46, 0))
	_box(Vector3(0.46, 0.5, 0.05), c, root, Vector3(0, 0.72, -0.21))
	for x: float in [-0.2, 0.2]:
		for z: float in [-0.2, 0.2]:
			_box(Vector3(0.04, 0.46, 0.04), Color(0.12, 0.12, 0.13), root, Vector3(x, 0.23, z))
	_props.append(root)
	AudioManager.play_3d(&"scare_chair_scrape", pos + Vector3.UP * 0.3, -1.0)
	var tw := create_tween()
	tw.tween_property(root, "position", root.position + root.global_transform.basis.z * 0.55, 1.2).set_trans(Tween.TRANS_SINE)
	tw.parallel().tween_property(root, "rotation:y", root.rotation.y + 0.35, 1.2)


func _lamp(pos: Vector3) -> void:
	var top := _ceiling(pos)
	var pivot := Node3D.new()
	add_child(pivot)
	pivot.global_position = Vector3(pos.x, top - 0.05, pos.z)
	_box(Vector3(0.02, 1.1, 0.02), Color(0.05, 0.05, 0.05), pivot, Vector3(0, -0.55, 0))
	var shade := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.06
	cm.bottom_radius = 0.28
	cm.height = 0.22
	shade.mesh = cm
	shade.material_override = _mat(Color(0.25, 0.27, 0.25))
	shade.position = Vector3(0, -1.15, 0)
	pivot.add_child(shade)
	var bulb := OmniLight3D.new()
	bulb.light_color = Color(1.0, 0.75, 0.45)
	bulb.light_energy = 0.9
	bulb.omni_range = 6.0
	bulb.position = Vector3(0, -1.3, 0)
	pivot.add_child(bulb)
	_props.append(pivot)
	AudioManager.play_3d(&"scare_lamp_creak", pivot.global_position, -2.0)
	_anim.append({"node": pivot, "kind": "swing", "t": 0.0, "amp": 0.45})


func _false_threat(pos: Vector3, what: String) -> void:
	match what:
		"steam":
			AudioManager.play_3d(&"scare_steam", pos + Vector3.UP * 2.0, 0.0)
			var ps := CPUParticles3D.new()
			ps.amount = 60
			ps.lifetime = 1.6
			ps.one_shot = false
			ps.direction = Vector3(0, -1, 0.3)
			ps.spread = 18.0
			ps.initial_velocity_min = 2.0
			ps.initial_velocity_max = 3.5
			ps.gravity = Vector3(0, 0.6, 0)
			ps.scale_amount_min = 0.5
			ps.scale_amount_max = 1.0
			var grow := Curve.new()
			grow.add_point(Vector2(0, 0.3))
			grow.add_point(Vector2(1, 1.6))
			ps.scale_amount_curve = grow
			var ramp := Gradient.new()
			ramp.set_color(0, Color(1, 1, 1, 0.0))
			ramp.set_color(1, Color(1, 1, 1, 0.0))
			ramp.add_point(0.15, Color(1, 1, 1, 1.0))
			ps.color_ramp = ramp
			var qm := QuadMesh.new()
			qm.size = Vector2(0.9, 0.9)
			var puff := GradientTexture2D.new()
			puff.fill = GradientTexture2D.FILL_RADIAL
			puff.fill_from = Vector2(0.5, 0.5)
			puff.fill_to = Vector2(1.0, 0.5)
			var g := Gradient.new()
			g.set_color(0, Color(1, 1, 1, 1))
			g.set_color(1, Color(1, 1, 1, 0))
			puff.gradient = g
			var mat := StandardMaterial3D.new()
			mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
			mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			mat.albedo_texture = puff
			mat.albedo_color = Color(0.8, 0.85, 0.88, 0.22)
			mat.vertex_color_use_as_albedo = true
			qm.material = mat
			ps.mesh = qm
			add_child(ps)
			ps.global_position = Vector3(pos.x, _ceiling(pos) - 0.3, pos.z)
			get_tree().create_timer(2.2).timeout.connect(func() -> void: ps.emitting = false)
			get_tree().create_timer(5.0).timeout.connect(ps.queue_free)
		"tile":
			var tile := _box(Vector3(0.6, 0.03, 0.6), Color(0.55, 0.56, 0.52), self)
			var top := _ceiling(pos)
			tile.global_position = Vector3(pos.x, top - 0.05, pos.z)
			_props.append(tile)
			var tw := create_tween()
			tw.tween_property(tile, "global_position:y", 0.03, sqrt(2.0 * top / 9.8)).set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_QUAD)
			tw.parallel().tween_property(tile, "rotation", Vector3(0.4, 0.8, 0.2), 0.6)
			tw.tween_callback(func() -> void:
				tile.rotation = Vector3(0, randf() * TAU, 0)
				AudioManager.play_3d(&"scare_tile_drop", tile.global_position, 0.0))
		"cable":
			var pivot := Node3D.new()
			add_child(pivot)
			pivot.global_position = Vector3(pos.x, _ceiling(pos) - 0.05, pos.z)
			_box(Vector3(0.025, 1.4, 0.025), Color(0.03, 0.03, 0.03), pivot, Vector3(0, -0.7, 0))
			_props.append(pivot)
			_anim.append({"node": pivot, "kind": "swing", "t": 0.0, "amp": 0.7})
			AudioManager.play_variant_3d(&"spark", 2, pivot.global_position + Vector3.DOWN * 1.4, 0.0)
			var sp := CPUParticles3D.new()
			sp.amount = 24
			sp.lifetime = 0.5
			sp.one_shot = true
			sp.explosiveness = 0.9
			sp.direction = Vector3(0, -1, 0)
			sp.spread = 60.0
			sp.initial_velocity_min = 1.5
			sp.initial_velocity_max = 3.0
			var sm := SphereMesh.new()
			sm.radius = 0.012
			sm.height = 0.024
			sm.material = _mat(Color(1.0, 0.65, 0.3), 4.0)
			sp.mesh = sm
			pivot.add_child(sp)
			sp.position = Vector3(0, -1.4, 0)
			sp.emitting = true


func _footsteps(from: Vector3, to: Vector3, p: Dictionary) -> void:
	var n := maxi(2, int(p.get("steps", 6)))
	var gap := 0.33 if bool(p.get("run", false)) else 0.58
	for i in n:
		var at := from.lerp(to, float(i) / float(n - 1))
		get_tree().create_timer(gap * i + randf_range(-0.03, 0.03)).timeout.connect(func() -> void:
			var surf: StringName = facility.surface_at(at) if facility != null else &"concrete"
			AudioManager.footstep(surf, at, 0.75, false))


func _process(delta: float) -> void:
	_tick_figures(delta)
	for a: Dictionary in _anim.duplicate():
		var node: Node3D = a.node
		if not is_instance_valid(node):
			_anim.erase(a)
			continue
		a["t"] = float(a.t) + delta
		match String(a.kind):
			"static":
				var mat: StandardMaterial3D = a.mat
				mat.uv1_offset = Vector3(randf(), randf(), 0)
				if float(a.t) > 8.0:
					_anim.erase(a)
			"swing":
				var amp := float(a.amp) * exp(-float(a.t) / 9.0)
				node.rotation.z = sin(float(a.t) * 2.7) * amp
				node.rotation.x = sin(float(a.t) * 1.9 + 0.7) * amp * 0.3
				if amp < 0.01:
					_anim.erase(a)
