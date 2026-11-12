class_name Interactable
extends Node3D
## Base class of every usable world object. The same script runs on the server
## and on clients:
##   - `state` is a small JSON-safe dictionary owned by the server and replicated.
##   - server_interact() runs only on the server after the request was validated.
##   - apply_state() runs on both sides and updates colliders / visuals.
##   - prompt() runs on the client to build the "[ E ] ..." text.

var id: StringName
var def: Dictionary = {}
var state: Dictionary = {}
var facility: Node3D = null
## True on clients with a renderer; false on the headless server.
var visual := false
var display_name := ""


func setup(p_id: StringName, p_def: Dictionary, p_facility: Node3D, p_visual: bool) -> void:
	id = p_id
	def = p_def
	facility = p_facility
	visual = p_visual
	display_name = String(p_def.get("name", ""))
	name = String(p_id)
	_build()
	apply_state(true)


# --- overridables -----------------------------------------------------------------
func _build() -> void:
	pass


## Client: text after "[ E ] ". Empty string hides the prompt.
func prompt(_my: Dictionary) -> String:
	return display_name


## Server: seconds the player must stay next to the object (0 = instant).
func hold_time(_rec: PlayerRecord, _arg: int) -> float:
	return 0.0


## Server: cheap precondition check before hold/interact.
func can_interact(_rec: PlayerRecord, _m: Node) -> bool:
	return true


## Server: perform the interaction. Mutate `state`, then call m.push_world(self).
func server_interact(_rec: PlayerRecord, _arg: int, _m: Node) -> void:
	pass


## Both sides: make the node match `state`. `instant` skips animations.
func apply_state(_instant: bool) -> void:
	pass


## Extra reach beyond Config.interact_range (large objects).
func reach_bonus() -> float:
	return 0.0


# --- helpers ----------------------------------------------------------------------
func set_state(s: Dictionary, instant: bool = false) -> void:
	state = s
	apply_state(instant)


## Adds the pickable collision volume the client interaction ray looks for.
func add_interact_box(size: Vector3, offset: Vector3 = Vector3.ZERO, extra_layers: int = 0) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.collision_layer = Config.L_INTERACT | extra_layers
	body.collision_mask = 0
	body.set_meta(&"interactable", self)
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	body.add_child(shape)
	body.position = offset
	add_child(body)
	return body


func add_box_mesh(size: Vector3, offset: Vector3, color: Color, emissive: float = 0.0, metallic: float = 0.3) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	if not visual:
		return mi
	var mesh := BoxMesh.new()
	mesh.size = size
	mi.mesh = mesh
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = 0.75
	mat.metallic = metallic
	if emissive > 0.0:
		mat.emission_enabled = true
		mat.emission = color
		mat.emission_energy_multiplier = emissive
	mi.material_override = mat
	mi.position = offset
	add_child(mi)
	return mi
