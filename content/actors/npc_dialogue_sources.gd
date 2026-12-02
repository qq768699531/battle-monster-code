extends RefCounted


static func dialogue_source(npc_id: int) -> String:
	return "npc/npc%04d.cht" % npc_id
