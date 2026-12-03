extends RefCounted
## 世界地图的层、同格节点选择和显示范围；节点记录由内容提供。

const PLACEMENT_MISSING := 99


static func interior(data: Resource, map_id: int) -> bool:
	return data.column(map_id) > 99


## 同格优先保留带连线的节点；该选择来自现有显示结果，不代表原生逻辑已确认。
static func layer_ids(data: Resource, interior_layer: bool) -> Array:
	var cells := {}
	for map_id: Variant in data.nodes.keys():
		var id := int(map_id)
		if interior(data, id) != interior_layer or data.row(id) >= PLACEMENT_MISSING:
			continue
		var cell := Vector2i(data.column(id) % 100, data.row(id))
		if not cells.has(cell):
			cells[cell] = id
			continue
		var previous: int = cells[cell]
		if data.links(previous).is_empty() and not data.links(id).is_empty():
			cells[cell] = id
	var result: Array = []
	for cell: Variant in cells.keys():
		result.append(int(cells[cell]))
	result.sort()
	return result


static func extents(data: Resource, interior_layer: bool) -> Vector2i:
	var columns := 1
	var rows := 1
	for map_id: Variant in layer_ids(data, interior_layer):
		if data.row(int(map_id)) >= PLACEMENT_MISSING:
			continue
		columns = maxi(columns, data.column(int(map_id)) % 100 + 1)
		rows = maxi(rows, data.row(int(map_id)) + 1)
	return Vector2i(columns, rows)
