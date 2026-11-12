extends Node
## AudioManager (autoload) - all sound playback for DEAD AIR: 03:17.
##
## Complete no-op on a headless dedicated server: `enabled` is false there and
## every public method returns immediately (no streams loaded, no players made).
## Streams are loaded lazily from res://assets/sounds/<id>.wav and cached; a
## missing file produces exactly one warning and is then silently ignored.
## See docs/AUDIO.md for the sound id list and mixing notes.

const SOUND_DIR: String = "res://assets/sounds/"
const POOL_3D_SIZE: int = 24
const POOL_2D_SIZE: int = 8
const SILENT_DB: float = -60.0

const UNIT_SIZE: float = 4.0
const MAX_DISTANCE: float = 45.0
const MUFFLE_CUTOFF_HZ: float = 3200.0
const MUFFLE_DB: float = -24.0

const AMBIENCE_FADE: float = 2.0
const TENSION_DUCK_DB: float = -14.0
const TENSION_SMOOTHING: float = 2.5
const TENSION_LAYER_START: float = 0.5
const RADIO_SMOOTHING: float = 6.0
const INCIDENTAL_MIN_GAP: float = 8.0
const INCIDENTAL_MAX_GAP: float = 25.0
const INCIDENTAL_MIN_DIST: float = 10.0
const INCIDENTAL_MAX_DIST: float = 25.0

const BUS_MASTER: StringName = &"Master"
const BUS_MUSIC: StringName = &"Music"
const BUS_AMBIENCE: StringName = &"Ambience"
const BUS_SFX: StringName = &"SFX"
const BUS_DIALOGUE: StringName = &"Dialogue"

const SURFACES: Array[StringName] = [&"concrete", &"metal", &"grate", &"gravel", &"rubber"]
const FOOTSTEP_VARIANTS: int = 4

## zone -> { loop id -> volume_db }. Levels are deliberately low: silence matters.
const AMBIENCE_ZONES: Dictionary = {
	&"none": {},
	&"menu": {&"amb_wind_loop": -16.0, &"amb_deep_loop": -12.0},
	&"exterior": {&"amb_wind_loop": -8.0, &"amb_rain_loop": -11.0},
	&"entrance": {&"amb_wind_loop": -20.0, &"amb_hum_loop": -18.0},
	&"admin": {&"amb_hum_loop": -16.0, &"amb_vent_loop": -17.0},
	&"research": {&"amb_vent_loop": -16.0, &"amb_deep_loop": -13.0, &"static_loop": -30.0},
	&"signal": {&"amb_hum_loop": -15.0, &"static_loop": -23.0, &"amb_deep_loop": -14.0},
	&"chamber": {&"amb_chamber_loop": -10.0, &"amb_deep_loop": -13.0, &"static_tuned_loop": -25.0},
}

## Random incidental one-shots: [prefix, variant count, weight]. Whispers are rare.
const INCIDENTALS: Array[Array] = [
	[&"drip", 4, 34.0],
	[&"creak", 3, 24.0],
	[&"distant_metal", 3, 20.0],
	[&"distant_steps", 2, 15.0],
	[&"whisper", 3, 7.0],
]

## False on a headless dedicated server; every method is then a no-op.
## Initialised here as well as in _ready() so that autoloads which run before this
## one (e.g. Settings) can already call set_bus_volume() from their own _ready().
var enabled: bool = DisplayServer.get_name() != "headless"
## Set false to suppress the automatic random drips / creaks / whispers.
var incidentals_enabled: bool = true

var _streams: Dictionary[StringName, AudioStream] = {}
var _missing: Dictionary[StringName, bool] = {}
var _warned_buses: Dictionary[StringName, bool] = {}
var _last_variant: Dictionary[StringName, int] = {}

## True once _ready() has built the player pools (never true when disabled).
var _active: bool = false

var _pool_3d: Array[AudioStreamPlayer3D] = []
var _pool_2d: Array[AudioStreamPlayer] = []
var _next_3d: int = 0
var _next_2d: int = 0

var _loops: Dictionary[StringName, AudioStreamPlayer3D] = {}
var _loop_ids: Dictionary[StringName, StringName] = {}

var _zone: StringName = &"none"
var _amb_players: Dictionary[StringName, AudioStreamPlayer] = {}
var _incidental_timer: float = 12.0

var _tension: float = 0.0
var _tension_target: float = 0.0
var _duck_db: float = 0.0
var _presence_player: AudioStreamPlayer = null
var _heartbeat_player: AudioStreamPlayer = null

var _radio: float = 0.0
var _radio_target: float = 0.0
var _radio_player: AudioStreamPlayer = null

var _music_player: AudioStreamPlayer = null
var _music_id: StringName = &""
var _dialogue_player: AudioStreamPlayer = null

var _bus_linear: Dictionary[StringName, float] = {}


func _ready() -> void:
	enabled = DisplayServer.get_name() != "headless"
	if not enabled:
		set_process(false)
		return
	process_mode = Node.PROCESS_MODE_ALWAYS
	for i: int in POOL_3D_SIZE:
		var p3: AudioStreamPlayer3D = AudioStreamPlayer3D.new()
		p3.name = "Pool3D_%02d" % i
		_configure_3d(p3, UNIT_SIZE, MAX_DISTANCE)
		add_child(p3)
		_pool_3d.append(p3)
	for i: int in POOL_2D_SIZE:
		var p2: AudioStreamPlayer = AudioStreamPlayer.new()
		p2.name = "Pool2D_%02d" % i
		add_child(p2)
		_pool_2d.append(p2)
	_presence_player = _make_layer("TensionPresence", BUS_SFX)
	_heartbeat_player = _make_layer("TensionHeartbeat", BUS_SFX)
	_radio_player = _make_layer("RadioInterference", BUS_SFX)
	_dialogue_player = _make_layer("Dialogue", BUS_DIALOGUE)
	for bus: StringName in [BUS_MASTER, BUS_MUSIC, BUS_AMBIENCE, BUS_SFX, BUS_DIALOGUE]:
		var idx: int = AudioServer.get_bus_index(bus)
		if idx >= 0 and not _bus_linear.has(bus):
			_bus_linear[bus] = db_to_linear(AudioServer.get_bus_volume_db(idx))
	_incidental_timer = randf_range(INCIDENTAL_MIN_GAP, INCIDENTAL_MAX_GAP)
	_active = true


func _process(delta: float) -> void:
	if not _active:
		return
	_update_tension(delta)
	_update_radio(delta)
	_update_incidentals(delta)


# ---------------------------------------------------------------------------
# One-shots
# ---------------------------------------------------------------------------

func play_3d(id: StringName, pos: Vector3, volume_db: float = 0.0, pitch: float = 1.0, bus: StringName = &"SFX") -> void:
	if not _active:
		return
	var stream: AudioStream = _get_stream(id)
	if stream == null:
		return
	_emit_3d(stream, pos, volume_db, pitch, bus, UNIT_SIZE, MAX_DISTANCE)


func play_ui(id: StringName, volume_db: float = 0.0) -> void:
	if not _active:
		return
	var stream: AudioStream = _get_stream(id)
	if stream == null:
		return
	_emit_2d(stream, volume_db, 1.0, BUS_SFX)


func play_variant_3d(prefix: StringName, count: int, pos: Vector3, volume_db: float = 0.0) -> void:
	if not _active:
		return
	var id: StringName = _pick_variant(prefix, count)
	play_3d(id, pos, volume_db, randf_range(0.94, 1.06))


func footstep(surface: StringName, pos: Vector3, loudness: float, is_local: bool) -> void:
	if not _active:
		return
	var surf: StringName = surface if SURFACES.has(surface) else &"concrete"
	var loud: float = clampf(loudness, 0.0, 1.0)
	if loud <= 0.01:
		return
	var id: StringName = _pick_variant(StringName("footstep_" + String(surf)), FOOTSTEP_VARIANTS)
	var stream: AudioStream = _get_stream(id)
	if stream == null:
		return
	var vol: float = lerpf(-26.0, -3.0, sqrt(loud))
	var pitch: float = randf_range(0.93, 1.07)
	if is_local:
		_emit_2d(stream, vol - 4.0, pitch, BUS_SFX)
	else:
		_emit_3d(stream, pos, vol, pitch, BUS_SFX, UNIT_SIZE, MAX_DISTANCE)


# ---------------------------------------------------------------------------
# Keyed positional loops
# ---------------------------------------------------------------------------

func start_loop_3d(key: StringName, id: StringName, pos: Vector3, volume_db: float = 0.0, max_distance: float = 40.0) -> void:
	if not _active:
		return
	var stream: AudioStream = _get_stream(id)
	if stream == null:
		return
	if _loops.has(key):
		var existing: AudioStreamPlayer3D = _loops[key]
		if _loop_ids.get(key, &"") == id and is_instance_valid(existing):
			existing.position = pos
			existing.max_distance = max_distance
			_fade(existing, volume_db, 0.15)
			return
		_drop_loop(key, 0.15)
	var p: AudioStreamPlayer3D = AudioStreamPlayer3D.new()
	p.name = "Loop_" + String(key).validate_node_name()
	_configure_3d(p, UNIT_SIZE, max_distance)
	p.bus = BUS_SFX
	p.stream = stream
	p.position = pos
	p.volume_db = SILENT_DB
	add_child(p)
	p.play()
	_fade(p, volume_db, 0.15)
	_loops[key] = p
	_loop_ids[key] = id


func move_loop(key: StringName, pos: Vector3) -> void:
	if not _active:
		return
	if _loops.has(key):
		_loops[key].position = pos


func set_loop_volume(key: StringName, volume_db: float, fade: float = 0.3) -> void:
	if not _active:
		return
	if _loops.has(key):
		_fade(_loops[key], volume_db, fade)


func stop_loop(key: StringName, fade: float = 0.5) -> void:
	if not _active:
		return
	_drop_loop(key, fade)


# ---------------------------------------------------------------------------
# Ambience / tension / radio
# ---------------------------------------------------------------------------

func set_ambience(zone: StringName) -> void:
	if not _active:
		return
	var z: StringName = zone
	if not AMBIENCE_ZONES.has(z):
		push_warning("AudioManager: unknown ambience zone '%s', using 'none'" % zone)
		z = &"none"
	if z == _zone:
		return
	_zone = z
	_apply_ambience(AMBIENCE_FADE)
	_incidental_timer = randf_range(INCIDENTAL_MIN_GAP, INCIDENTAL_MAX_GAP)


func set_tension(t: float) -> void:
	if not _active:
		return
	_tension_target = clampf(t, 0.0, 1.0)


func set_radio_interference(t: float) -> void:
	if not _active:
		return
	_radio_target = clampf(t, 0.0, 1.0)


# ---------------------------------------------------------------------------
# Music / dialogue
# ---------------------------------------------------------------------------

func play_music(id: StringName, fade: float = 2.0) -> void:
	if not _active:
		return
	if id == _music_id and is_instance_valid(_music_player) and _music_player.playing:
		return
	var stream: AudioStream = _get_stream(id)
	_retire_music(fade)
	if stream == null:
		return
	_music_player = AudioStreamPlayer.new()
	_music_player.name = "Music"
	_music_player.bus = BUS_MUSIC
	_music_player.stream = stream
	_music_player.volume_db = SILENT_DB if fade > 0.0 else 0.0
	add_child(_music_player)
	_music_player.play()
	_fade(_music_player, 0.0, fade)
	_music_id = id


func stop_music(fade: float = 2.0) -> void:
	if not _active:
		return
	_retire_music(fade)


func play_dialogue(id: StringName, pos: Variant = null, volume_db: float = 0.0) -> float:
	if not _active:
		return 0.0
	var stream: AudioStream = _get_stream(id)
	if stream == null:
		return 0.0
	if pos is Vector3:
		var where: Vector3 = pos
		_emit_3d(stream, where, volume_db, 1.0, BUS_DIALOGUE, 7.0, 60.0)
	else:
		_kill_fade(_dialogue_player)
		_dialogue_player.stop()
		_dialogue_player.stream = stream
		_dialogue_player.volume_db = volume_db
		_dialogue_player.play()
	return stream.get_length()


# ---------------------------------------------------------------------------
# Buses
# ---------------------------------------------------------------------------

func set_bus_volume(bus: StringName, linear: float) -> void:
	if not enabled:
		return
	_bus_linear[bus] = clampf(linear, 0.0, 2.0)
	_apply_bus(bus)


func get_bus_volume(bus: StringName) -> float:
	if not enabled:
		return 1.0
	if _bus_linear.has(bus):
		return _bus_linear[bus]
	var idx: int = AudioServer.get_bus_index(bus)
	if idx < 0:
		return 1.0
	return db_to_linear(AudioServer.get_bus_volume_db(idx))


func stop_all() -> void:
	if not _active:
		return
	for p3: AudioStreamPlayer3D in _pool_3d:
		p3.stop()
	for p2: AudioStreamPlayer in _pool_2d:
		p2.stop()
	for key: StringName in _loops.keys():
		_drop_loop(key, 0.0)
	_zone = &"none"
	_apply_ambience(0.0)
	_retire_music(0.0)
	_dialogue_player.stop()
	_tension = 0.0
	_tension_target = 0.0
	_radio = 0.0
	_radio_target = 0.0
	_presence_player.stop()
	_heartbeat_player.stop()
	_radio_player.stop()
	_duck_db = 0.0
	_apply_bus(BUS_AMBIENCE)


# ---------------------------------------------------------------------------
# Internals
# ---------------------------------------------------------------------------

func _get_stream(id: StringName) -> AudioStream:
	if _streams.has(id):
		return _streams[id]
	if _missing.has(id):
		return null
	var path: String = SOUND_DIR + String(id) + ".wav"
	var stream: AudioStream = null
	if ResourceLoader.exists(path):
		stream = ResourceLoader.load(path) as AudioStream
	if stream == null and FileAccess.file_exists(path):
		# Not imported yet (fresh checkout run without the editor): read the raw WAV.
		stream = AudioStreamWAV.load_from_file(path)
	if stream == null:
		_missing[id] = true
		push_warning("AudioManager: missing sound '%s' (%s)" % [id, path])
		return null
	if String(id).ends_with("_loop") and stream is AudioStreamWAV:
		_make_loop(stream as AudioStreamWAV)
	_streams[id] = stream
	return stream


## Force forward looping over the whole file, independent of .import settings.
func _make_loop(wav: AudioStreamWAV) -> void:
	var channels: int = 2 if wav.stereo else 1
	var frames: int = 0
	if wav.format == AudioStreamWAV.FORMAT_16_BITS:
		@warning_ignore("integer_division")
		frames = wav.data.size() / (2 * channels)
	elif wav.format == AudioStreamWAV.FORMAT_8_BITS:
		@warning_ignore("integer_division")
		frames = wav.data.size() / channels
	else:
		frames = roundi(wav.get_length() * float(wav.mix_rate))
	if frames <= 0:
		return
	wav.loop_begin = 0
	wav.loop_end = frames
	wav.loop_mode = AudioStreamWAV.LOOP_FORWARD


func _configure_3d(p: AudioStreamPlayer3D, unit_size: float, max_distance: float) -> void:
	p.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_SQUARE_DISTANCE
	p.unit_size = unit_size
	p.max_distance = max_distance
	p.max_db = 3.0
	p.attenuation_filter_cutoff_hz = MUFFLE_CUTOFF_HZ
	p.attenuation_filter_db = MUFFLE_DB
	p.panning_strength = 1.2
	p.doppler_tracking = AudioStreamPlayer3D.DOPPLER_TRACKING_DISABLED


func _make_layer(node_name: String, bus: StringName) -> AudioStreamPlayer:
	var p: AudioStreamPlayer = AudioStreamPlayer.new()
	p.name = node_name
	p.bus = bus
	p.volume_db = SILENT_DB
	add_child(p)
	return p


func _emit_3d(stream: AudioStream, pos: Vector3, volume_db: float, pitch: float, bus: StringName, unit_size: float, max_distance: float) -> void:
	var p: AudioStreamPlayer3D = null
	for i: int in POOL_3D_SIZE:
		var idx: int = (_next_3d + i) % POOL_3D_SIZE
		if not _pool_3d[idx].playing:
			p = _pool_3d[idx]
			_next_3d = (idx + 1) % POOL_3D_SIZE
			break
	if p == null:  # pool exhausted: steal the oldest voice
		p = _pool_3d[_next_3d]
		_next_3d = (_next_3d + 1) % POOL_3D_SIZE
		p.stop()
	p.stream = stream
	p.position = pos
	p.volume_db = volume_db
	p.pitch_scale = clampf(pitch, 0.05, 4.0)
	p.bus = bus
	p.unit_size = unit_size
	p.max_distance = max_distance
	p.play()


func _emit_2d(stream: AudioStream, volume_db: float, pitch: float, bus: StringName) -> void:
	var p: AudioStreamPlayer = null
	for i: int in POOL_2D_SIZE:
		var idx: int = (_next_2d + i) % POOL_2D_SIZE
		if not _pool_2d[idx].playing:
			p = _pool_2d[idx]
			_next_2d = (idx + 1) % POOL_2D_SIZE
			break
	if p == null:
		p = _pool_2d[_next_2d]
		_next_2d = (_next_2d + 1) % POOL_2D_SIZE
		p.stop()
	p.stream = stream
	p.volume_db = volume_db
	p.pitch_scale = clampf(pitch, 0.05, 4.0)
	p.bus = bus
	p.play()


func _pick_variant(prefix: StringName, count: int) -> StringName:
	var n: int = maxi(count, 1)
	var pick: int = randi_range(1, n)
	if n > 1 and _last_variant.get(prefix, 0) == pick:  # never the same sample twice in a row
		pick = pick % n + 1
	_last_variant[prefix] = pick
	return StringName("%s_%d" % [prefix, pick])


func _kill_fade(player: Node) -> void:
	if player.has_meta(&"fade_tween"):
		var old: Tween = player.get_meta(&"fade_tween") as Tween
		if old != null and old.is_valid():
			old.kill()
		player.remove_meta(&"fade_tween")


## Tween volume_db; optionally stop or free the player when the fade completes.
func _fade(player: Node, to_db: float, time: float, then_stop: bool = false, then_free: bool = false) -> void:
	_kill_fade(player)
	if time <= 0.0:
		player.set(&"volume_db", to_db)
		if then_free:
			player.queue_free()
		elif then_stop:
			player.call(&"stop")
		return
	var tw: Tween = create_tween()
	tw.tween_property(player, ^"volume_db", to_db, time)
	if then_free:
		tw.tween_callback(player.queue_free)
	elif then_stop:
		tw.tween_callback(Callable(player, &"stop"))
	player.set_meta(&"fade_tween", tw)


func _drop_loop(key: StringName, fade: float) -> void:
	if not _loops.has(key):
		return
	var p: AudioStreamPlayer3D = _loops[key]
	_loops.erase(key)
	_loop_ids.erase(key)
	if is_instance_valid(p):
		_fade(p, SILENT_DB, fade, false, true)


func _retire_music(fade: float) -> void:
	if is_instance_valid(_music_player):
		_fade(_music_player, SILENT_DB, fade, false, true)
	_music_player = null
	_music_id = &""


func _apply_ambience(fade: float) -> void:
	var target: Dictionary = AMBIENCE_ZONES[_zone]
	for id: StringName in _amb_players.keys():
		if not target.has(id):
			_fade(_amb_players[id], SILENT_DB, fade, true)
	for id: StringName in target.keys():
		var p: AudioStreamPlayer = _amb_players.get(id, null)
		if p == null:
			var stream: AudioStream = _get_stream(id)
			if stream == null:
				continue
			p = _make_layer("Amb_" + String(id), BUS_AMBIENCE)
			p.stream = stream
			_amb_players[id] = p
		if not p.playing:
			p.volume_db = SILENT_DB
			# random start offset so layers never line up the same way twice
			p.play(randf() * maxf(p.stream.get_length() - 0.1, 0.0))
		var level: float = target[id]
		_fade(p, level, fade)


func _apply_bus(bus: StringName) -> void:
	var idx: int = AudioServer.get_bus_index(bus)
	if idx < 0:
		if not _warned_buses.has(bus):
			_warned_buses[bus] = true
			push_warning("AudioManager: audio bus '%s' does not exist" % bus)
		return
	var linear: float = _bus_linear.get(bus, 1.0)
	var db: float = linear_to_db(maxf(linear, 0.0001))
	if bus == BUS_AMBIENCE:
		db += _duck_db
	AudioServer.set_bus_volume_db(idx, maxf(db, -80.0))


func _set_layer(player: AudioStreamPlayer, id: StringName, amount: float, db: float, pitch: float = 1.0) -> void:
	if amount <= 0.0:
		if player.playing:
			player.stop()
		return
	if not player.playing:
		var stream: AudioStream = _get_stream(id)
		if stream == null:
			return
		player.stream = stream
		player.play()
	player.volume_db = db
	player.pitch_scale = pitch


func _update_tension(delta: float) -> void:
	if is_equal_approx(_tension, _tension_target) and _tension <= 0.0 and not _presence_player.playing:
		return
	_tension = lerpf(_tension, _tension_target, 1.0 - exp(-TENSION_SMOOTHING * delta))
	if absf(_tension - _tension_target) < 0.002:
		_tension = _tension_target
	var duck: float = TENSION_DUCK_DB * _tension
	if not is_equal_approx(duck, _duck_db):
		_duck_db = duck
		_apply_bus(BUS_AMBIENCE)
	var k: float = clampf((_tension - TENSION_LAYER_START) / (1.0 - TENSION_LAYER_START), 0.0, 1.0)
	_set_layer(_presence_player, &"listener_presence_loop", k, lerpf(-34.0, -3.0, sqrt(k)))
	_set_layer(_heartbeat_player, &"heartbeat_loop", k, lerpf(-32.0, -6.0, sqrt(k)), lerpf(1.0, 1.3, k))


func _update_radio(delta: float) -> void:
	if _radio == _radio_target and _radio <= 0.0:
		return
	_radio = lerpf(_radio, _radio_target, 1.0 - exp(-RADIO_SMOOTHING * delta))
	if absf(_radio - _radio_target) < 0.002:
		_radio = _radio_target
	_set_layer(_radio_player, &"static_loop", _radio, linear_to_db(maxf(_radio, 0.001)) - 6.0)


func _update_incidentals(delta: float) -> void:
	if _zone == &"none" or _zone == &"menu":
		return
	_incidental_timer -= delta
	if _incidental_timer > 0.0:
		return
	_incidental_timer = randf_range(INCIDENTAL_MIN_GAP, INCIDENTAL_MAX_GAP)
	if not incidentals_enabled or get_tree().paused:
		return
	var viewport: Viewport = get_viewport()
	if viewport == null:
		return
	var cam: Camera3D = viewport.get_camera_3d()
	if cam == null:
		return
	var total: float = 0.0
	for entry: Array in INCIDENTALS:
		total += float(entry[2])
	var roll: float = randf() * total
	var chosen: Array = INCIDENTALS[0]
	for entry: Array in INCIDENTALS:
		roll -= float(entry[2])
		if roll <= 0.0:
			chosen = entry
			break
	var prefix: StringName = chosen[0]
	var count: int = chosen[1]
	var stream: AudioStream = _get_stream(_pick_variant(prefix, count))
	if stream == null:
		return
	var angle: float = randf() * TAU
	var dist: float = randf_range(INCIDENTAL_MIN_DIST, INCIDENTAL_MAX_DIST)
	var pos: Vector3 = cam.global_position + Vector3(cos(angle) * dist, randf_range(-1.5, 3.0), sin(angle) * dist)
	# Larger unit_size than gameplay sounds: these are meant to be heard, faintly, from far away.
	_emit_3d(stream, pos, randf_range(-9.0, -3.0), randf_range(0.9, 1.08), BUS_AMBIENCE, 10.0, 70.0)
