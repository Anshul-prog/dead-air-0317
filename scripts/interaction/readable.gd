class_name Readable
extends Interactable
## Document, security terminal or audio tape. Content lives in Lore (by id).
## Reading is recorded for the whole team; tapes play for everyone nearby.
## state: {} (discovery is tracked in GameState.found)


func _build() -> void:
	var kind: String = def.get("kind", "doc")
	match kind:
		"terminal":
			add_box_mesh(Vector3(0.7, 0.9, 0.5), Vector3(0, 0.45, 0), Color(0.15, 0.16, 0.17))
			add_box_mesh(Vector3(0.55, 0.4, 0.06), Vector3(0, 1.15, 0), Color(0.2, 0.9, 0.6), 0.8)
			add_interact_box(Vector3(0.8, 0.8, 0.6), Vector3(0, 1.0, 0))
		"tape":
			add_box_mesh(Vector3(0.5, 0.8, 0.5), Vector3(0, 0.4, 0), Color(0.16, 0.17, 0.17))
			add_box_mesh(Vector3(0.26, 0.09, 0.18), Vector3(0, 0.86, 0), Color(0.75, 0.6, 0.3), 0.4)
			add_interact_box(Vector3(0.6, 0.5, 0.6), Vector3(0, 0.95, 0))
		_:
			add_box_mesh(Vector3(0.5, 0.8, 0.5), Vector3(0, 0.4, 0), Color(0.16, 0.17, 0.17))
			add_box_mesh(Vector3(0.24, 0.02, 0.32), Vector3(0, 0.82, 0), Color(0.85, 0.82, 0.7), 0.25)
			add_interact_box(Vector3(0.6, 0.5, 0.6), Vector3(0, 0.95, 0))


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
