extends Resource
## 原生世界地图节点表（`assets/assets/map/mini.mmi`）。
##
## `Map_worldCOUNT` 先读 int32 条数，`Map_worldGET` 再按 60 字节定长记录
## 读单条：+0 图标号（`obj/ui_world.fbm` 帧号）、+1 等级、+2 地图号、
## +4 起 32 字节原生字形名、+36 行、+38 列、+40 起四个邻接地图号（-1 为空）。
## 名称不复用字形字节：与地图 Scene 一致，走 `map/m<id>.mif:name` 翻译。
##
## 由 `script/export_world_map.py` 生成。
@export var nodes: Dictionary = {}

func count() -> int:
	return nodes.size()


func node(map_id: int) -> Dictionary:
	var record: Variant = nodes.get(map_id)
	if record is Dictionary:
		return record
	return {}


func column(map_id: int) -> int:
	return int(node(map_id).get("column", -1))


func row(map_id: int) -> int:
	return int(node(map_id).get("row", -1))


func icon(map_id: int) -> int:
	return int(node(map_id).get("icon", 0))


func level(map_id: int) -> int:
	return int(node(map_id).get("level", 1))


## 与该地图相邻的地图号（已去掉 -1）。
func links(map_id: int) -> Array:
	var result: Array = []
	for target: Variant in node(map_id).get("links", []):
		if int(target) >= 0:
			result.append(int(target))
	return result
