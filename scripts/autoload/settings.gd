extends Node
## Client settings persisted to user://settings.cfg and applied live.

signal changed(key: String)

const PATH := "user://settings.cfg"
const RESOLUTIONS: Array[Vector2i] = [Vector2i(1280, 720), Vector2i(1600, 900), Vector2i(1920, 1080), Vector2i(2560, 1440)]
const QUALITY_NAMES: Array[String] = ["Low", "Medium", "High"]

var values: Dictionary = {
	"master_volume": 0.9, "music_volume": 0.7, "sfx_volume": 0.9, "dialogue_volume": 1.0, "ambience_volume": 0.8,
	"mouse_sensitivity": 0.25, "fov": 85.0,
	"resolution": 2, "display_mode": 1,   # 0 windowed, 1 borderless fullscreen, 2 exclusive fullscreen
	"vsync": true, "quality": 1, "subtitles": true, "camera_shake": true, "hud_scale": 1.0, "hud_opacity": 1.0,
	"reduce_intense_effects": false,   # scares: no sudden flashes / jolts, quieter stings, lights dim instead of cut
	"player_name": "", "role": 0, "backend_url": "", "client_id": "",
}
var headless := false


func _ready() -> void:
	# Screenshot/automation runs keep the window as launched and never touch settings.
	headless = DisplayServer.get_name() == "headless" or Config.cmd_args().has("screenshot") or Config.cmd_args().has("demo")
	load_settings()
	if String(values.client_id) == "":
		values.client_id = "%08x%08x" % [randi(), randi()]
		save_settings()
	if String(values.player_name) == "":
		values.player_name = "Tech-%03d" % (randi() % 1000)
	apply_all()


func get_value(key: String) -> Variant:
	return values.get(key)


func set_value(key: String, v: Variant, persist: bool = true) -> void:
	values[key] = v
	_apply(key)
	if persist:
		save_settings()
	changed.emit(key)


func backend_url() -> String:
	var u := String(values.backend_url)
	return u if u != "" else Config.BACKEND_URL_DEFAULT


func load_settings() -> void:
	var cf := ConfigFile.new()
	if cf.load(PATH) != OK:
		return
	for key: String in values.keys():
		if cf.has_section_key("settings", key):
			var v: Variant = cf.get_value("settings", key)
			if typeof(v) == typeof(values[key]) or (v is float and values[key] is int) or (v is int and values[key] is float):
				values[key] = v


func save_settings() -> void:
	if Config.cmd_args().has("bot") or Config.cmd_args().has("screenshot") or Config.cmd_args().has("demo"):
		return   # automated test clients never touch the player's settings
	var cf := ConfigFile.new()
	for key: String in values:
		cf.set_value("settings", key, values[key])
	cf.save(PATH)


func apply_all() -> void:
	for key: String in values:
		_apply(key)


func _apply(key: String) -> void:
	match key:
		"master_volume":
			AudioManager.set_bus_volume(&"Master", float(values[key]))
		"music_volume":
			AudioManager.set_bus_volume(&"Music", float(values[key]))
		"sfx_volume":
			AudioManager.set_bus_volume(&"SFX", float(values[key]))
		"dialogue_volume":
			AudioManager.set_bus_volume(&"Dialogue", float(values[key]))
		"ambience_volume":
			AudioManager.set_bus_volume(&"Ambience", float(values[key]))
	if headless:
		return
	match key:
		"vsync":
			DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED if values[key] else DisplayServer.VSYNC_DISABLED)
		"display_mode", "resolution":
			var mode: int = int(values.display_mode)
			var win := get_window()
			if mode == 0:
				win.mode = Window.MODE_WINDOWED
				win.size = RESOLUTIONS[clampi(int(values.resolution), 0, RESOLUTIONS.size() - 1)]
				win.move_to_center()
			elif mode == 1:
				win.mode = Window.MODE_FULLSCREEN
			else:
				win.mode = Window.MODE_EXCLUSIVE_FULLSCREEN
			# Render scale follows the chosen resolution even in fullscreen.
			var target: Vector2i = RESOLUTIONS[clampi(int(values.resolution), 0, RESOLUTIONS.size() - 1)]
			var screen := DisplayServer.screen_get_size()
			get_viewport().scaling_3d_scale = clampf(float(target.y) / maxf(1.0, float(screen.y)), 0.5, 1.0) if mode != 0 else 1.0
		"quality":
			_apply_quality(int(values[key]))


func _apply_quality(q: int) -> void:
	var vp := get_viewport()
	vp.msaa_3d = [Viewport.MSAA_DISABLED, Viewport.MSAA_2X, Viewport.MSAA_4X][clampi(q, 0, 2)]
	RenderingServer.directional_shadow_atlas_set_size([1024, 2048, 4096][clampi(q, 0, 2)], true)
	vp.positional_shadow_atlas_size = [1024, 2048, 4096][clampi(q, 0, 2)]
	# Environment-level toggles (volumetric fog, SSAO, glow) are read by ClientGame.
