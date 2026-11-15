class_name Pickup
extends Interactable
## Collectable item. Key items go into the shared team inventory (GameState);
## consumables (distraction / medkit / decoy) go to the player who picked them up.
## state: {taken}

const KEY_COLORS := {
	"access_card": Color(0.9, 0.85, 0.3), "fuse": Color(0.9, 0.5, 0.15), "research_key": Color(0.4, 0.8, 0.9),
	"master_recording": Color(0.8, 0.8, 0.85), "transmitter_key": Color(0.9, 0.25, 0.2),
	"distraction": Color(0.55, 0.55, 0.6), "medkit": Color(0.8, 0.2, 0.2), "decoy": Color(0.3, 0.8, 0.4),
}

var _mesh: Node3D
var _body: StaticBody3D
var _glint: OmniLight3D
var _t := 0.0


func _build() -> void:
	state = {"taken": false}
	var item: String = def.get("item", "")
	# A small stand so items are easy to spot at flashlight height.
	add_model("stand", Vector3(0, 0, -stand_back))
	_mesh = add_model("bolts" if item == "distraction" else item, Vector3(0, 0.8, -stand_back * 0.6))
	_body = add_interact_box(Vector3(0.6, 0.5, 0.6), Vector3(0, 0.95, 0))
	if visual:
		# Playtest: small items vanished in dark rooms. Slightly larger than life, plus a
		# faint slow glint that only reads as a highlight when the room is dark.
		_mesh.scale *= 1.35
		_glint = OmniLight3D.new()
		_glint.light_color = Color(1.0, 0.86, 0.6)
		_glint.light_energy = 0.0
		_glint.omni_range = 1.1
		_glint.shadow_enabled = false
		_glint.position = _mesh.position + Vector3(0, 0.22, 0.12)
		add_child(_glint)
	# The stand is solid (Facility puts it against a wall, clear of the cell centre).
	add_solid_box(Vector3(0.5, 1.6, 0.5), Vector3(0, 0.8, -stand_back))


func prompt(_my: Dictionary) -> String:
	return "" if state.taken else "Collect %s" % display_name


func can_interact(_rec: PlayerRecord, _m: Node) -> bool:
	return not state.taken


func server_interact(rec: PlayerRecord, _arg: int, m: Node) -> void:
	var item := StringName(def.get("item", ""))
	var n: int = int(def.get("count", 1))
	match item:
		&"distraction":
			rec.distractions += n
			m.mark_player(rec)
		&"medkit":
			rec.medkits += n
			m.mark_player(rec)
		&"decoy":
			rec.decoys += n
			m.mark_player(rec)
		_:
			GameState.add_item(item, n)
	state.taken = true
	m.emit_noise(global_position, 1.0, &"pickup", rec.slot)
	m.push_world(self)
	m.event_all(&"pickup", {"id": id, "slot": rec.slot, "item": item, "name": display_name})
	m.story_event(&"item", item)


func apply_state(_instant: bool) -> void:
	_mesh.visible = not state.taken
	if _glint != null:
		_glint.visible = not state.taken
		set_process(not state.taken)
	(_body.get_child(0) as CollisionShape3D).set_deferred(&"disabled", state.taken)


func _process(delta: float) -> void:
	if _glint == null:
		return
	_t += delta
	# Slow, irregular breathing so the eye catches it without a strobe.
	_glint.light_energy = 0.22 + 0.16 * (0.5 + 0.5 * sin(_t * 1.7 + float(id.hash() % 7)))
