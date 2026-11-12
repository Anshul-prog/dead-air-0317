class_name Door
extends Interactable
## Sliding bulkhead door. Opening or closing it is loud. state: {open, locked}
## Lock options (FacilityMap.DOORS): key (item id), power (auxiliary power), flag (any
## GameState flag) + why (text shown while that flag is unset), locked, sealed.

const WIDTH := 1.4
const HEIGHT := 2.3

var _leaf: Node3D
var _body: StaticBody3D
var _shape: CollisionShape3D
var _tween: Tween


func _build() -> void:
	state = {"open": bool(def.get("open", false)),
		"locked": def.has("key") or def.has("flag") or bool(def.get("power", false)) or bool(def.get("locked", false)) or bool(def.get("sealed", false))}
	_leaf = Node3D.new()
	add_child(_leaf)
	_body = StaticBody3D.new()
	_body.collision_layer = Config.L_DOOR | Config.L_INTERACT
	_body.collision_mask = 0
	_body.set_meta(&"interactable", self)
	_shape = CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(WIDTH, HEIGHT, 0.16)
	_shape.shape = box
	_shape.position = Vector3(0, HEIGHT * 0.5, 0)
	_body.add_child(_shape)
	add_child(_body)
	if visual:
		var mi := MeshInstance3D.new()
		var mesh := BoxMesh.new()
		mesh.size = Vector3(WIDTH, HEIGHT, 0.12)
		mi.mesh = mesh
		mi.position = Vector3(0, HEIGHT * 0.5, 0)
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color(0.23, 0.27, 0.27)
		mat.metallic = 0.7
		mat.roughness = 0.55
		mi.material_override = mat
		_leaf.add_child(mi)
		# Status strip: red = locked, dim green = usable.
		var strip := MeshInstance3D.new()
		var sm := BoxMesh.new()
		sm.size = Vector3(0.5, 0.05, 0.14)
		strip.mesh = sm
		strip.position = Vector3(0, 1.5, 0)
		strip.name = "Strip"
		var smat := StandardMaterial3D.new()
		smat.emission_enabled = true
		strip.material_override = smat
		_leaf.add_child(strip)


func prompt(_my: Dictionary) -> String:
	if def.get("sealed", false):
		return "%s (Sealed)" % display_name
	if state.locked:
		if def.has("key") and GameState.has_item(StringName(def.key)):
			return "Unlock %s" % display_name
		if def.get("power", false):
			return "%s (No Power)" % display_name
		if def.has("flag") and GameState.flag(StringName(def.flag)):
			return "Unlock %s" % display_name
		return "%s (Locked)" % display_name
	return ("Close %s" if state.open else "Open %s") % display_name


func server_interact(rec: PlayerRecord, _arg: int, m: Node) -> void:
	if def.get("sealed", false):
		m.emit_noise(global_position, 0.6, &"door_locked", rec.slot)
		return
	if state.locked:
		var can_unlock := false
		if def.has("key"):
			can_unlock = GameState.has_item(StringName(def.key))
		elif def.get("power", false):
			can_unlock = GameState.flag(&"power")
		elif def.has("flag"):
			can_unlock = GameState.flag(StringName(def.flag))
		if not can_unlock:
			m.emit_noise(global_position, 1.0, &"door_locked", rec.slot)
			var why := "Needs power." if def.get("power", false) else String(def.get("why", "Locked."))
			m.notify(rec.slot, "%s: %s" % [display_name, why])
			return
		state.locked = false
		m.story_event(&"door_unlocked", id)
	if state.open and m.anyone_near(global_position, 0.95):
		return   # never close a door on somebody
	state.open = not state.open
	m.emit_noise(global_position, 1.0, &"door", rec.slot)
	m.push_world(self)
	if state.open:
		m.story_event(&"door_opened", id)


## Server: The Listener pushes through unlocked doors.
func force_open(m: Node) -> bool:
	if state.open:
		return true
	if state.locked:
		# Powered doors stay flagged locked until somebody first uses them; once
		# power is on they are no obstacle to it either.
		if not (def.get("power", false) and GameState.flag(&"power")) or def.get("sealed", false):
			return false
		state.locked = false
	state.open = true
	m.emit_noise(global_position, 0.8, &"door", -2)   # -2 = The Listener itself (it ignores its own noise)
	m.push_world(self)
	return true


func apply_state(instant: bool) -> void:
	_shape.set_deferred(&"disabled", state.open)
	if not visual:
		return
	var strip: MeshInstance3D = _leaf.get_node("Strip")
	var smat: StandardMaterial3D = strip.material_override
	smat.albedo_color = Color(0.8, 0.1, 0.08) if state.locked else Color(0.15, 0.6, 0.3)
	smat.emission = smat.albedo_color
	smat.emission_energy_multiplier = 1.6 if state.locked else 0.6
	var target_y := HEIGHT - 0.12 if state.open else 0.0
	if _tween:
		_tween.kill()
	if instant:
		_leaf.position.y = target_y
	else:
		_tween = create_tween()
		_tween.tween_property(_leaf, "position:y", target_y, 0.7).set_trans(Tween.TRANS_SINE)
		AudioManager.play_3d(&"door_metal_open" if state.open else &"door_metal_close", global_position)
