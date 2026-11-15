class_name Readable
extends Interactable
## Document, security terminal or audio tape. Content lives in Lore (by id).
## Reading is recorded for the whole team; tapes play for everyone nearby.
## state: {} (discovery is tracked in GameState.found)


func _build() -> void:
	var kind: String = def.get("kind", "doc")
	match kind:
		"terminal":
			add_model("terminal", Vector3(0, 0, -stand_back))
			add_interact_box(Vector3(0.8, 0.8, 0.6), Vector3(0, 1.0, 0))
			add_solid_box(Vector3(0.7, 1.6, 0.5), Vector3(0, 0.8, -stand_back))
		"tape":
			add_model("stand", Vector3(0, 0, -stand_back))
			add_model("tape", Vector3(0, 0.8, -stand_back * 0.6))
			add_interact_box(Vector3(0.6, 0.5, 0.6), Vector3(0, 0.95, 0))
			add_solid_box(Vector3(0.5, 1.6, 0.5), Vector3(0, 0.8, -stand_back))
		_:
			add_model("stand", Vector3(0, 0, -stand_back))
			add_model("doc", Vector3(0, 0.8, -stand_back * 0.6))
			add_interact_box(Vector3(0.6, 0.5, 0.6), Vector3(0, 0.95, 0))
			add_solid_box(Vector3(0.5, 1.6, 0.5), Vector3(0, 0.8, -stand_back))


func prompt(_my: Dictionary) -> String:
	match String(def.get("kind", "doc")):
		"terminal":
			return "Access %s" % display_name
		"tape":
			return "Play %s" % display_name
	return "Read %s" % display_name


func server_interact(rec: PlayerRecord, _arg: int, m: Node) -> void:
	var first := GameState.mark_found(id)
	var kind: String = def.get("kind", "doc")
	if kind == "tape":
		m.event_all(&"tape", {"id": id, "pos": global_position, "slot": rec.slot})
	else:
		m.event_to(rec.slot, &"read", {"id": id})
		if first:
			m.event_all(&"found", {"id": id, "slot": rec.slot, "name": display_name})
	if first:
		m.story_event(&"found", id)
