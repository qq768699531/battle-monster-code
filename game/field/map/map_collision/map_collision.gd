extends RefCounted

## 本作地图通行规则：事件矩形优先于地形；缺失地形和越界按阻挡处理。
const BLOCK_MASK := 7


static func blocked(terrain: Dictionary, rects: Array, map_id: int, cell: Vector2i) -> bool:
	if in_rects(rects, map_id, cell):
		return false
	var width := int(terrain.get("width_tiles", 0))
	var height := int(terrain.get("height_tiles", 0))
	if cell.x < 0 or cell.y < 0 or cell.x >= width or cell.y >= height:
		return true
	var rows: Variant = terrain.get("cell_flags")
	if not rows is Array or cell.y >= rows.size() or not rows[cell.y] is Array:
		return true
	var row: Array = rows[cell.y]
	if cell.x >= row.size():
		return true
	return (int(row[cell.x]) & BLOCK_MASK) != 0


static func in_rects(rects: Array, map_id: int, cell: Vector2i) -> bool:
	for rect: Array in rects:
		if int(rect[0]) != map_id:
			continue
		var x := int(rect[1])
		var y := int(rect[2])
		if cell.x >= x and cell.y >= y and cell.x < x + int(rect[3]) and cell.y < y + int(rect[4]):
			return true
	return false
