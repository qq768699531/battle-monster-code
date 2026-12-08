extends RefCounted
## 将本作地图场景元数据适配成世界数据；目录寻址与错误记录由资源目录提供。

## 地图实体位于格子中心；原有场景坐标每 16 像素对应一格。
const CELL := 16.0

var _map_path: Callable
var _report_error: Callable


func _init(map_path: Callable, report_error: Callable) -> void:
	_map_path = map_path
	_report_error = report_error


func load_map(map_id: int) -> Variant:
	var path: String = _map_path.call(map_id)
	if path.is_empty():
		return null
	if not ResourceLoader.exists(path):
		_report_error.call("Map scene is not registered: %d" % map_id)
		return null
	var packed := load(path) as PackedScene
	if packed == null:
		_report_error.call("Map scene could not be loaded: %s" % path)
		return null
	var state := packed.get_state()
	if state.get_node_count() == 0:
		_report_error.call("Map scene has no root node: %s" % path)
		return null
	var root := _state_metadata(state, 0)
	if not root.get("map_id") is int or int(root.map_id) != map_id or \
			not root.get("map_group") is int or not root.get("map_index") is int:
		_report_error.call("Map scene identity metadata is missing: %s" % path)
		return null
	var info := {
		"schema": "battlemonster.mif.runtime",
		"schema_version": 1,
		"map_group": int(root.map_group),
		"map_index": int(root.map_index),
		"name_text": null,
		"name_text_status": "unmapped",
		"palette_indices": _ints_from(root.get("map_palette_indices", PackedInt32Array())),
		"map_objects": _objects_from(root.get("map_objects", PackedInt32Array())),
		"npcs": [],
		"warps": [],
		"monster_spawns": [],
	}
	for node in range(state.get_node_count()):
		var meta := _state_metadata(state, node)
		if meta.has("map_warp"):
			info.warps.append(_warp_from(meta, _state_tile(state, node)))
		elif meta.has("map_npc"):
			info.npcs.append(_npc_from(meta, _state_tile(state, node)))
		elif meta.has("map_spawn"):
			info.monster_spawns.append(_tile_dict(_state_tile(state, node)))
	var terrain_packed: Variant = _terrain_packed(map_id)
	if terrain_packed == null:
		return null
	var terrain_state := (terrain_packed as PackedScene).get_state()
	var sheets: Array = _sheets_from_state(terrain_state)
	if sheets.is_empty():
		_report_error.call("Map terrain has no bound tile set sources: %s" % path)
		return null
	var terrain: Variant = _grid_from_state(terrain_state)
	if terrain == null:
		_report_error.call("Map passage grid is inconsistent: %s" % path)
		return null
	return {
		"id": map_id,
		"info": info,
		"layout": terrain,
		"images": sheets,
	}


## 地图 Scene 里实例化的地形子场景；不实例化地图本身。
func _terrain_packed(map_id: int) -> Variant:
	var path: String = _map_path.call(map_id)
	if path.is_empty():
		return null
	if not ResourceLoader.exists(path):
		_report_error.call("Map scene is missing: %s" % path)
		return null
	var packed := load(path) as PackedScene
	if packed == null:
		_report_error.call("Map scene could not be loaded: %s" % path)
		return null
	var state := packed.get_state()
	for node in range(state.get_node_count()):
		var instance: Variant = state.get_node_instance(node)
		if instance is PackedScene:
			return instance
	_report_error.call("Map scene has no terrain instance: %s" % path)
	return null


## 图集／调色板绑定从地形场景的 TileSet atlas source 派生：
## 每个 source 携带 `sprite_id` 与 `palette_index` 元数据，渲染用的也是这份 TileSet，
## 因此不再需要单独的资源清单。
func _sheets_from_state(terrain_state: SceneState) -> Array:
	for node in range(terrain_state.get_node_count()):
		for property in range(terrain_state.get_node_property_count(node)):
			if terrain_state.get_node_property_name(node, property) != &"tile_set":
				continue
			var tile_set: Variant = terrain_state.get_node_property_value(node, property)
			if not tile_set is TileSet:
				continue
			return _sheets_of(tile_set)
	return []


func _sheets_of(tile_set: TileSet) -> Array:
	var result: Array = []
	for index in tile_set.get_source_count():
		var slot := tile_set.get_source_id(index)
		var source := tile_set.get_source(slot) as TileSetAtlasSource
		if source == null:
			continue
		var status := "unbound"
		if source.texture != null:
			status = "resolved"
		result.append({
			"slot": slot,
			"status": status,
			"sprite_id": String(source.get_meta("sprite_id", "")),
			"palette_index": int(source.get_meta("palette_index", 0)),
		})
	return result


## 地图 Scene 里 `metadata/*` 形式的属性集合；用于按语义标记识别交互实体节点。
func _state_metadata(state: SceneState, node: int) -> Dictionary:
	var result := {}
	for property in range(state.get_node_property_count(node)):
		var name := state.get_node_property_name(node, property)
		if name.begins_with("metadata/"):
			result[String(name).trim_prefix("metadata/")] = state.get_node_property_value(node, property)
	return result


## 实体节点放在格子中心，回到格子坐标用 position / 16 向下取整。
func _state_tile(state: SceneState, node: int) -> Vector2i:
	for property in range(state.get_node_property_count(node)):
		if state.get_node_property_name(node, property) == &"position":
			var position: Variant = state.get_node_property_value(node, property)
			if position is Vector2:
				return Vector2i(floori(position.x / float(CELL)), floori(position.y / float(CELL)))
	return Vector2i.ZERO


func _tile_dict(tile: Vector2i) -> Dictionary:
	return {"tile_x": tile.x, "tile_y": tile.y}


func _warp_from(meta: Dictionary, tile: Vector2i) -> Dictionary:
	var record: Variant = meta.map_warp
	var result := _tile_dict(tile)
	result["destination_map_id"] = int(record.get("target_map_id", 0))
	var target: Variant = record.get("target_tile", Vector2i.ZERO)
	result["destination_tile_x"] = int(target.x)
	result["destination_tile_y"] = int(target.y)
	return result


## 对白源由地图节点自己声明（`metadata/npc_dialogue` = 原生 CHT 源标识，如 `npc/npc0027.cht`）；
## 没有声明时留空，由 `field_runtime.interact_npc()` 显式报错，这里不猜编号。
func _npc_from(meta: Dictionary, tile: Vector2i) -> Dictionary:
	var record: Variant = meta.map_npc
	var result := _tile_dict(tile)
	result["resource_id"] = int(record.get("resource_id", 0))
	result["direction_code"] = int(record.get("direction_code", 0))
	result["npc_dialogue"] = str(meta.get("npc_dialogue", ""))
	return result


func _ints_from(values: Variant) -> Array:
	var result: Array = []
	if values is PackedInt32Array:
		for value in values:
			result.append(int(value))
	return result


func _objects_from(values: Variant) -> Array:
	var result: Array = []
	if values is PackedInt32Array:
		for index in range(0, values.size() - 2, 3):
			result.append({"frame_id": values[index], "tile_x": values[index + 1],
				"tile_y": values[index + 2]})
	return result


## 从地形子场景根节点元数据还原每格通行标志，地形场景是唯一来源。
## `metadata/map_cell_flags` 按行优先保存每格原始字节；低 3 位是原生通行掩码（非 0 不可走），
## bit3-5 是原生可见性标志。不实例化地图，直接读 PackedScene 属性表与子场景引用。
func load_map_terrain(map_id: int) -> Variant:
	var terrain: Variant = _terrain_packed(map_id)
	if terrain == null:
		return null
	return _grid_from_state((terrain as PackedScene).get_state())


func _grid_from_state(terrain_state: SceneState) -> Variant:
	if terrain_state.get_node_count() == 0:
		return null
	var size: Variant = null
	var bytes: Variant = null
	for property in range(terrain_state.get_node_property_count(0)):
		match terrain_state.get_node_property_name(0, property):
			&"metadata/map_size_tiles":
				size = terrain_state.get_node_property_value(0, property)
			&"metadata/map_cell_flags":
				bytes = terrain_state.get_node_property_value(0, property)
	if not size is Vector2i or not bytes is PackedByteArray:
		return null
	var width: int = size.x
	var height: int = size.y
	if width <= 0 or height <= 0 or bytes.size() != width * height:
		return null
	var grid: Array = []
	grid.resize(height)
	for y in height:
		var row: Array = []
		row.resize(width)
		for x in width:
			row[x] = bytes[y * width + x]
		grid[y] = row
	return {"width_tiles": width, "height_tiles": height, "cell_flags": grid}
