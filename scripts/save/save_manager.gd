class_name SaveManager
extends RefCounted
## JSON persistence under user://. The dedicated server writes shared checkpoint
## saves (solo practice runs a local server, so its saves live on the player's PC).
## Clients only keep a small profile file (endings seen, last session).

const DEFAULT_DIR := "user://saves"
## Test servers pass --save-dir=<path> so automated runs never touch the player's saves.
static var DIR: String = _resolve_dir()


static func _resolve_dir() -> String:
	var d := String(Config.cmd_args().get("save-dir", ""))
	return d if d != "" else DEFAULT_DIR


static func _path(save_name: String) -> String:
	return "%s/%s.json" % [DIR, save_name]


static func save_json(save_name: String, data: Dictionary) -> bool:
	DirAccess.make_dir_recursive_absolute(DIR)
	# Write to a temp file first so a crash mid-write never corrupts the save.
	var tmp := _path(save_name) + ".tmp"
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		push_warning("SaveManager: cannot write %s" % tmp)
		return false
	f.store_string(JSON.stringify(_encode(data)))
	f.close()
	DirAccess.rename_absolute(tmp, _path(save_name))
	return true


static func load_json(save_name: String) -> Dictionary:
	if not FileAccess.file_exists(_path(save_name)):
		return {}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(_path(save_name)))
	if typeof(parsed) != TYPE_DICTIONARY:
		return {}
	return _decode(parsed)


static func exists(save_name: String) -> bool:
	return FileAccess.file_exists(_path(save_name))


static func delete(save_name: String) -> void:
	if exists(save_name):
		DirAccess.remove_absolute(_path(save_name))


static func record_ending(ending: String) -> void:
	var p := load_json("profile")
	var seen: Array = p.get("endings", [])
	if not seen.has(ending):
		seen.append(ending)
	p["endings"] = seen
	save_json("profile", p)


# Vector3 is the only non-JSON type that appears in saves.
static func _encode(v: Variant) -> Variant:
	match typeof(v):
		TYPE_DICTIONARY:
			var d := {}
			for k: Variant in v:
				d[String(k)] = _encode(v[k])
			return d
		TYPE_ARRAY:
			var a: Array = []
			for e: Variant in v:
				a.append(_encode(e))
			return a
		TYPE_VECTOR3:
			return {"__v3": [v.x, v.y, v.z]}
		TYPE_STRING_NAME:
			return String(v)
	return v


static func _decode(v: Variant) -> Variant:
	match typeof(v):
		TYPE_DICTIONARY:
			if v.has("__v3"):
				return Vector3(v["__v3"][0], v["__v3"][1], v["__v3"][2])
			var d := {}
			for k: Variant in v:
				d[k] = _decode(v[k])
			return d
		TYPE_ARRAY:
			var a: Array = []
			for e: Variant in v:
				a.append(_decode(e))
			return a
	return v
