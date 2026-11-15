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

var _mesh: MeshInstance3D
var _body: StaticBody3D


func _build() -> void:
	state = {"taken": false}
	var item: String = def.get("item", "")
	# A small stand so items are easy to spot at flashlight height.
	add_box_mesh(Vector3(0.5, 0.8, 0.5), Vector3(0, 0.4, -stand_back), Color(0.16, 0.17, 0.17), 0.0, 0.1)
	_mesh = add_box_mesh(Vector3(0.22, 0.08, 0.14), Vector3(0, 0.86, -stand_back * 0.6), KEY_COLORS.get(item, Color.WHITE), 0.5)
	_body = add_interact_box(Vector3(0.6, 0.5, 0.6), Vector3(0, 0.95, 0))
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
	(_body.get_child(0) as CollisionShape3D).set_deferred(&"disabled", state.taken)
