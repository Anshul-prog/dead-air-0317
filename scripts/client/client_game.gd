class_name ClientGame
extends Node3D
## Client-side presentation of a running match: builds the same facility as the
## server, owns the local player, teammates' avatars, The Listener's body, HUD and
## turns replicated state / events into visuals and audio. It never decides
## gameplay outcomes.

const HUD_SCRIPT := "res://scripts/ui/hud.gd"

var app: Node
var facility: Facility
var player: LocalPlayer
var hud: Node
var listener_vis: ListenerVisual
var my_slot := -1
var players: Dictionary = {}       # slot -> public state dict
var avatars: Dictionary = {}       # slot -> Avatar
var solo := false
var debug_enabled := false
var debug_visible := false
var listener_debug: Array = []
var _projectiles: Dictionary = {}  # id -> {node, vel}
var _decoys: Dictionary = {}       # id -> Node3D
var _env: Environment
var _zone: StringName = &""
var _listener_seen := 0.0
var _ended := false


func my_data() -> Dictionary:
	return players.get(my_slot, {})


func interact_arg(_item: Interactable) -> int:
	return 0


func start(data: Dictionary, p_app: Node) -> void:
	app = p_app
	my_slot = int(data.slot)
	solo = bool(data.get("solo", false))
	debug_enabled = Config.cmd_args().has("debug") or OS.is_debug_build()
	_build_environment()
	facility = Facility.new()
	facility.name = "Facility"
	add_child(facility)
	facility.build(true)
	facility.load_states(data.world)
	NoiseManager.space_owner = self
	NoiseManager.clear()
	listener_vis = ListenerVisual.new()
	add_child(listener_vis)
	player = LocalPlayer.new()
	player.game = self
	add_child(player)
	player.global_position = data.pos
	player.set_look(float(data.get("yaw", 0.0)))
	hud = (load(HUD_SCRIPT) as Script).new()
	add_child(hud)
	hud.call(&"setup", self)
	player.prompt_changed.connect(func(t: String) -> void: hud.call(&"set_prompt", t))
	for slot: int in data.players:
		_on_player_state(int(slot), data.players[slot])
	Net.snapshot.connect(_on_snapshot)
	Net.world_state.connect(_on_world_state)
	Net.world_full.connect(func(states: Dictionary) -> void: facility.load_states(states))
	Net.player_state.connect(_on_player_state)
	Net.noise.connect(_on_noise)
	Net.event.connect(_on_event)
	GameState.changed.connect(_on_game_state)
	GameState.objective_changed.connect(_on_objective)
	_on_game_state()
	_on_objective(GameState.objective())
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	hud.call(&"fade_from_black", 2.5)


func _exit_tree() -> void:
	AudioManager.stop_all()
	NoiseManager.space_owner = null


func _build_environment() -> void:
	var q := int(Settings.get_value("quality"))
	_env = Environment.new()
	_env.background_mode = Environment.BG_COLOR
	_env.background_color = Color(0.012, 0.018, 0.03)
	# Cold, low ambient fill: keeps corridors navigable without flattening the light pools.
	_env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	_env.ambient_light_color = Color(0.36, 0.46, 0.58)
	_env.ambient_light_energy = 0.8
	_env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	_env.tonemap_exposure = 1.2
	_env.tonemap_white = 6.0
	_env.glow_enabled = true
	_env.glow_intensity = 0.7
	_env.glow_strength = 1.0
	_env.glow_bloom = 0.08
	_env.glow_hdr_threshold = 0.9
	_env.glow_blend_mode = Environment.GLOW_BLEND_MODE_SOFTLIGHT
	_env.fog_enabled = true
	_env.fog_light_color = Color(0.06, 0.09, 0.11)
	_env.fog_density = 0.016
	_env.fog_sky_affect = 1.0
	_env.volumetric_fog_enabled = q >= 1
	_env.volumetric_fog_density = 0.01
	_env.volumetric_fog_albedo = Color(0.55, 0.65, 0.72)
	_env.volumetric_fog_emission = Color(0.01, 0.015, 0.02)
	_env.volumetric_fog_anisotropy = 0.45
	_env.volumetric_fog_length = 30.0
	_env.volumetric_fog_detail_spread = 2.0
	_env.ssao_enabled = q >= 1
	_env.ssao_radius = 1.4
	_env.ssao_intensity = 2.2
	_env.ssao_power = 1.6
	_env.ssao_detail = 0.6
	_env.adjustment_enabled = true
	_env.adjustment_saturation = 0.86
	_env.adjustment_contrast = 1.08
	var we := WorldEnvironment.new()
	we.environment = _env
	add_child(we)


# --- replicated state ------------------------------------------------------------------
func _on_snapshot(_t: int, plist: Array, lst: Array) -> void:
	for p: Array in plist:
		var slot: int = p[0]
		if slot == my_slot:
			continue
		var av: Avatar = avatars.get(slot)
		if av != null:
			av.push(p[1], p[2], p[3], p[4])
	if lst.is_empty():
		_listener_seen += 1.0
		if _listener_seen > 10.0:
			listener_vis.hide_now()
	else:
		_listener_seen = 0.0
		listener_vis.push(lst[0], lst[1], lst[2], lst[3])
		listener_debug = lst


func _on_world_state(id: StringName, state: Dictionary) -> void:
	var it: Interactable = facility.items.get(id)
	if it != null:
		it.set_state(state, false)


func _on_player_state(slot: int, data: Dictionary) -> void:
	var old: Dictionary = players.get(slot, {})
	players[slot] = data
	if slot == my_slot:
		var st := int(data.get("state", 0))
		player.state = st
		player.hidden = String(data.get("hidden", "")) != ""
		if player.hidden:
			var spot: Interactable = facility.items.get(StringName(data.hidden))
			if spot != null:
				player.server_teleport(spot.global_position)
	else:
		var av: Avatar = avatars.get(slot)
		if av == null:
			av = Avatar.new()
			add_child(av)
			av.setup(slot, data)
			avatars[slot] = av
		else:
			av.apply_data(data)
	if not old.is_empty() and int(old.get("state", 0)) != int(data.get("state", 0)):
		hud.call(&"on_player_state_changed", slot, int(old.get("state", 0)), int(data.get("state", 0)))


func _on_game_state() -> void:
	facility.set_power_visual(GameState.flag(&"power"))


func _on_objective(id: StringName) -> void:
	var text := StoryData.text_for(id)
	if text != "":
		hud.call(&"show_objective", text)


func _on_noise(ev: Dictionary) -> void:
	var cat: StringName = ev.category
	var pos: Vector3 = ev.pos
	match cat:
		&"land":
			if int(ev.slot) != my_slot:
				AudioManager.footstep(ev.surface, pos, 1.0, false)
				AudioManager.footstep(ev.surface, pos, 0.8, false)
		&"crouch", &"walk", &"sprint":
			if int(ev.slot) != my_slot:
				AudioManager.footstep(ev.surface, pos, clampf(float(ev.radius) / 16.0, 0.15, 1.0), false)
		&"distraction":
			AudioManager.play_variant_3d(&"impact_metal", 3, pos, 3.0)
		&"drop":
			AudioManager.play_variant_3d(&"impact_metal", 3, pos, -6.0)
		&"door_locked":
			AudioManager.play_3d(&"door_locked", pos)
		&"decoy":
			AudioManager.play_3d(&"decoy_beep_loop", pos, 2.0)
		&"pickup":
			AudioManager.play_3d(&"pickup", pos, -4.0)
	if debug_visible:
		_debug_ring(pos, float(ev.radius), cat)


func _on_event(ev: StringName, d: Dictionary) -> void:
	match ev:
		&"teleport":
			player.server_teleport(d.pos)
		&"notify":
			hud.call(&"notify", String(d.text))
		&"line":
			var line: Dictionary = Lore.LINES.get(String(d.id), {})
			if not line.is_empty():
				if String(line.get("voice", "")) != "":
					AudioManager.play_dialogue(StringName(line.voice))
				hud.call(&"subtitle", String(line.speaker), String(line.text), float(line.seconds))
		&"read":
			var doc: Dictionary = Lore.DOCS.get(String(d.id), {})
			if not doc.is_empty():
				hud.call(&"show_document", String(doc.title), String(doc.body))
		&"tape":
			var tape: Dictionary = Lore.TAPES.get(String(d.id), {})
			if not tape.is_empty():
				AudioManager.play_dialogue(StringName(tape.get("voice", "voice_radio_1")), d.pos)
				hud.call(&"play_tape", String(tape.title), tape.lines)
		&"found":
			hud.call(&"notify", "%s found: %s" % [_name(int(d.slot)), String(d.name)])
		&"pickup":
			if int(d.slot) == my_slot:
				hud.call(&"notify", "Collected: %s" % String(d.name))
			else:
				hud.call(&"notify", "%s collected %s" % [_name(int(d.slot)), String(d.name)])
		&"hold":
			hud.call(&"set_hold", float(d.time))
		&"throw":
			_spawn_projectile(int(d.id), d.pos, d.vel)
			AudioManager.play_3d(&"throw_whoosh", d.pos, -4.0)
		&"throw_land":
			var p: Dictionary = _projectiles.get(int(d.id), {})
			if not p.is_empty():
				(p.node as Node3D).global_position = d.pos
				p.vel = Vector3.ZERO
				p.landed = true
		&"decoy":
			var node := MeshInstance3D.new()
			var bm := BoxMesh.new()
			bm.size = Vector3(0.18, 0.1, 0.12)
			node.mesh = bm
			var mat := StandardMaterial3D.new()
			mat.albedo_color = Color(0.2, 0.9, 0.4)
			mat.emission_enabled = true
			mat.emission = Color(0.2, 0.9, 0.4)
			node.material_override = mat
			add_child(node)
			node.global_position = (d.pos as Vector3) + Vector3.UP * 0.06
			_decoys[int(d.id)] = node
		&"decoy_end":
			var dn: Node3D = _decoys.get(int(d.id))
			if dn != null:
				dn.queue_free()
				_decoys.erase(int(d.id))
		&"downed":
			AudioManager.play_3d(&"downed_hit", d.pos, 2.0)
			if int(d.slot) == my_slot:
				hud.call(&"on_self_downed")
			else:
				hud.call(&"notify", "%s is DOWN" % _name(int(d.slot)))
		&"eliminated":
			if int(d.slot) == my_slot:
				hud.call(&"notify", "You are out until the team reaches a checkpoint.")
			else:
				hud.call(&"notify", "%s is gone." % _name(int(d.slot)))
		&"revived":
			AudioManager.play_ui(&"revive_done")
			hud.call(&"notify", "%s is back up" % _name(int(d.slot)))
		&"call_help":
			if int(d.slot) != my_slot:
				hud.call(&"add_ping", d.pos, int(d.slot), 3)
				hud.call(&"notify", "%s is calling for help" % _name(int(d.slot)))
		&"ping":
			AudioManager.play_ui(&"ping", -8.0)
			hud.call(&"add_ping", d.pos, int(d.slot), int(d.kind))
		&"quick_msg":
			hud.call(&"chat", _name(int(d.slot)), Lore.QUICK_MESSAGES[int(d.index)])
		&"chat":
			hud.call(&"chat", _name(int(d.slot)), String(d.text))
		&"listener_attack":
			AudioManager.play_3d(&"listener_attack", d.pos, 4.0)
			if int(d.slot) == my_slot:
				hud.call(&"on_attacked")
		&"team_fail":
			AudioManager.play_ui(&"death_sting")
			hud.call(&"show_fail")
		&"checkpoint_restored":
			for id: int in _projectiles:
				(_projectiles[id].node as Node3D).queue_free()
			_projectiles.clear()
			listener_vis.hide_now()
			hud.call(&"fade_from_black", 2.0)
			hud.call(&"notify", "Returned to last checkpoint")
		&"autosave":
			AudioManager.play_ui(&"autosave_tick", -10.0)
			hud.call(&"autosave")
		&"player_removed":
			var av: Avatar = avatars.get(int(d.slot))
			if av != null:
				av.queue_free()
				avatars.erase(int(d.slot))
			players.erase(int(d.slot))
			hud.call(&"notify", "%s left the team." % String(d.name))
		&"ending":
			_ended = true
			hud.call(&"show_ending", String(d.ending))
		&"session_end":
			if not _ended:
				app.call(&"leave")


func _name(slot: int) -> String:
	return String(players.get(slot, {}).get("name", "Someone"))


# --- thrown distractions (visual only; the server owns the real trajectory) ------------------
func _spawn_projectile(id: int, pos: Vector3, vel: Vector3) -> void:
	var node := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.09, 0.05, 0.07)
	node.mesh = bm
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.5, 0.5, 0.55)
	mat.metallic = 0.9
	mat.roughness = 0.35
	node.material_override = mat
	add_child(node)
	node.global_position = pos
	_projectiles[id] = {"node": node, "vel": vel, "landed": false}


func _process(delta: float) -> void:
	var space := get_world_3d().direct_space_state
	for id: int in _projectiles:
		var p: Dictionary = _projectiles[id]
		if p.landed:
			continue
		var node: Node3D = p.node
		p.vel += Vector3.DOWN * ServerMatch.GRAVITY * delta
		var next: Vector3 = node.global_position + p.vel * delta
		var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(node.global_position, next,
			Config.L_WORLD | Config.L_DOOR | Config.L_CEIL | Config.L_PROP))
		if hit.is_empty():
			node.global_position = next
			node.rotate_x(delta * 9.0)
		else:
			node.global_position = (hit.position as Vector3) + (hit.normal as Vector3) * 0.05
			p.vel = (p.vel as Vector3).bounce(hit.normal) * 0.35

	# Spectating: ride along with a living teammate.
	if player.state >= Config.PState.ELIMINATED:
		for slot: int in avatars:
			var st := int(players.get(slot, {}).get("state", 9))
			if st <= Config.PState.INJURED:
				var av: Avatar = avatars[slot]
				player.global_position = player.global_position.lerp(av.global_position - av.global_transform.basis.z * -1.2, clampf(delta * 6.0, 0.0, 1.0))
				break

	# Dynamic audio: ambience by zone, tension + torch flicker by proximity to The Listener.
	var zone := facility.zone_at(player.global_position)
	if zone != _zone and zone != &"":
		_zone = zone
		AudioManager.set_ambience(zone)
		hud.call(&"show_area", facility.room_name_at(player.global_position))
	var tension := 0.0
	var flick := 0.0
	if listener_vis.visible:
		var d := listener_vis.global_position.distance_to(player.global_position)
		tension = clampf(1.0 - d / 20.0, 0.0, 1.0)
		flick = clampf(1.0 - d / 9.0, 0.0, 1.0)
	AudioManager.set_tension(tension)
	player.flicker = flick


func _unhandled_input(event: InputEvent) -> void:
	if debug_enabled and event.is_action_pressed(&"debug_toggle"):
		debug_visible = not debug_visible
		hud.call(&"set_debug", debug_visible)


func _debug_ring(pos: Vector3, radius: float, cat: StringName) -> void:
	var mi := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = radius - 0.06
	tm.outer_radius = radius
	mi.mesh = tm
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.no_depth_test = true
	mat.albedo_color = Color(1, 0.3, 0.2, 0.8) if cat in [&"sprint", &"distraction", &"generator", &"machine"] else Color(0.3, 0.9, 1.0, 0.8)
	mi.material_override = mat
	add_child(mi)
	mi.global_position = pos + Vector3.UP * 0.1
	var tw := create_tween()
	tw.tween_property(mat, "albedo_color:a", 0.0, 1.8)
	tw.tween_callback(mi.queue_free)
