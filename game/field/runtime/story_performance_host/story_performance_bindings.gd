extends Resource

## Content bindings select authored scene timelines; unmatched commands keep their normal story semantics.
@export var entries: Array[Dictionary] = []


func find_binding(map_id: int, event_id: int, cursor: int, opcode: int,
		actor_id: int) -> Dictionary:
	for entry: Dictionary in entries:
		if int(entry.get("map_id", -1)) != map_id:
			continue
		if int(entry.get("event_id", -1)) != event_id:
			continue
		if int(entry.get("cursor", -1)) != cursor:
			continue
		if int(entry.get("opcode", -1)) != opcode:
			continue
		if int(entry.get("actor_id", -1)) != actor_id:
			continue
		return entry.duplicate()
	return {}
