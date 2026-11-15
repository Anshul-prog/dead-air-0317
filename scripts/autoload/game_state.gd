extends Node
## Shared, server-authoritative team progression. The server mutates it through
## the methods below; every change is replicated as one small dictionary.
## Clients treat it as read-only.

signal changed
signal objective_changed(id: StringName)
signal item_added(id: StringName)

var data: Dictionary = {}
var dirty := false


func _ready() -> void:
	reset()


func reset() -> void:
	data = {
		"items": {},          # item_id -> count (team-shared key items)
		"flags": {},          # story / puzzle flags
		"objective": "",      # current objective id
		"done": [],           # completed objective ids
		"found": [],          # collectible ids (documents, tapes, terminals)
		"tasks": [],          # task checklist of the current objective group (server-evaluated)
		"checkpoint": "",
		"ending": "",
		"time": 0.0,
	}
	dirty = true
	changed.emit()


# --- queries (both sides) -------------------------------------------------------
func has_item(id: StringName) -> bool:
	return int(data.items.get(String(id), 0)) > 0


func item_count(id: StringName) -> int:
	return int(data.items.get(String(id), 0))


func flag(id: StringName) -> bool:
	return bool(data.flags.get(String(id), false))


func objective() -> StringName:
	return StringName(data.objective)


func is_found(id: StringName) -> bool:
	return (data.found as Array).has(String(id))


# --- mutations (server only) ----------------------------------------------------
func add_item(id: StringName, n: int = 1) -> void:
	data.items[String(id)] = item_count(id) + n
	_touch()
	item_added.emit(id)


func remove_item(id: StringName, n: int = 1) -> bool:
	if item_count(id) < n:
		return false
	data.items[String(id)] = item_count(id) - n
	_touch()
	return true


func set_flag(id: StringName, v: bool = true) -> void:
	if flag(id) == v:
		return
	data.flags[String(id)] = v
	_touch()


func set_objective(id: StringName) -> void:
	if objective() == id:
		return
	if data.objective != "" and not (data.done as Array).has(data.objective):
		data.done.append(data.objective)
	data.objective = String(id)
	_touch()
	objective_changed.emit(id)


func set_tasks(t: Array) -> void:
	if (data.get("tasks", []) as Array) == t:
		return
	data["tasks"] = t
	_touch()


func mark_found(id: StringName) -> bool:
	if is_found(id):
		return false
	data.found.append(String(id))
	_touch()
	return true


func _touch() -> void:
	dirty = true
	changed.emit()


# --- replication ----------------------------------------------------------------
func snapshot() -> Dictionary:
	return data.duplicate(true)


func apply_remote(d: Dictionary) -> void:
	var old_obj: String = data.get("objective", "")
	var old_items: Dictionary = data.get("items", {})
	data = d
	for k: String in ["items", "flags", "objective", "done", "found", "checkpoint", "ending", "time"]:
		if not data.has(k):
			data[k] = {} if k in ["items", "flags"] else ([] if k in ["done", "found"] else ("" if k != "time" else 0.0))
	if not data.has("tasks"):
		data["tasks"] = []
	changed.emit()
	if String(data.objective) != old_obj:
		objective_changed.emit(StringName(data.objective))
	for k: String in data.items:
		if int(data.items[k]) > int(old_items.get(k, 0)):
			item_added.emit(StringName(k))
