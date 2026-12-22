class_name BattleMap
extends Node2D
## 地图交互规则的唯一实现：通行判定、地形碰撞、传送点、地图组归属。
##
## 具体地图不再各写一套判定：场景根节点挂本脚本，由 `setup()` 接收
## WorldResources 的地图载荷（id/info/terrain），之后所有格子查询都走这里。
## 规则依据：原生 `Map_tileSetMove`、`Map_tileIsMoveRect`、`Map_warpProc`。
##
## 约定：
## - `cell_flags` 是 `cell_flags[y][x]`，低 3 位非 0 即阻挡。
## - 事件矩形在矩形内无条件放行，优先于地形标志。
## - 演员间不阻挡；地形碰撞与事件通行矩形共用同一张通行表。
## - 越界一律视为阻挡，不做回绕。
## 地形碰撞在装配时从原始通行表生成，场景不保存第二份格子分布。

signal warp_entered(warp: Dictionary)

const TILE_SIZE := 16.0
const MapCollision = preload("res://game/field/map/map_collision/map_collision.gd")
const TERRAIN_COLLISION := preload("res://game/field/map/terrain_collision.tres")
const BLOCK_MASK := MapCollision.BLOCK_MASK
const DIRECTION_STEP := {
	Vector2i.LEFT: Vector2i(-1, 0),
	Vector2i.RIGHT: Vector2i(1, 0),
	Vector2i.UP: Vector2i(0, -1),
	Vector2i.DOWN: Vector2i(0, 1),
}

var map_id := -1
var size_tiles := Vector2i.ZERO
var palette_indices: Array = []
var map_group := -1
var map_index := -1
var warps: Array = []
var npcs: Array = []
var move_rects: Array = []
var configured := false

var _cell_flags: Array = []
var _terrain_collision: TileMapLayer


func _ready() -> void:
	if not configured:
		_adopt_scene_metadata()
	_terrain_collision = TileMapLayer.new()
	_terrain_collision.name = "Collision"
	_terrain_collision.visible = false
	_terrain_collision.tile_set = TERRAIN_COLLISION
	add_child(_terrain_collision)
	if configured:
		_rebuild_collision()


## 用 WorldResources 的地图载荷装配规则；返回是否装配成功。
## 载荷结构：{"id", "info": {map_group, map_index, palette_indices, warps, npcs}, "terrain": {...}}
func setup(payload: Dictionary) -> bool:
	if not payload.get("terrain") is Dictionary or not payload.get("info") is Dictionary:
		return false
	map_id = int(payload.get("id", -1))
	if not _adopt_terrain(payload.terrain):
		return false
	_adopt_info(payload.info)
	configured = true
	if is_node_ready():
		_rebuild_collision()
	return true


## 只装配地形（单元测试与不依赖 info 的渲染路径）。
func setup_terrain(terrain: Dictionary) -> bool:
	if not _adopt_terrain(terrain):
		return false
	configured = true
	if is_node_ready():
		_rebuild_collision()
	return true


func _adopt_terrain(terrain: Dictionary) -> bool:
	var width := int(terrain.get("width_tiles", 0))
	var height := int(terrain.get("height_tiles", 0))
	var rows: Variant = terrain.get("cell_flags")
	if width <= 0 or height <= 0 or not rows is Array or rows.size() < height:
		return false
	for y in range(height):
		if not rows[y] is Array or (rows[y] as Array).size() < width:
			return false
	_cell_flags = rows
	size_tiles = Vector2i(width, height)
	return true


func _adopt_info(info: Dictionary) -> void:
	map_group = int(info.get("map_group", -1))
	map_index = int(info.get("map_index", -1))
	palette_indices = (info.get("palette_indices", []) as Array).duplicate()
	warps = (info.get("warps", []) as Array).duplicate(true)
	npcs = (info.get("npcs", []) as Array).duplicate(true)


## 场景自带的元数据（地图场景是编辑器产出的数据，运行时的通行表由 setup 注入）。
func _adopt_scene_metadata() -> void:
	map_id = int(get_meta("map_id", -1))
	map_group = int(get_meta("map_group", -1))
	map_index = int(get_meta("map_index", -1))
	size_tiles = get_meta("map_size_tiles", Vector2i.ZERO)
	palette_indices = (get_meta("map_palette_indices", PackedInt32Array()) as PackedInt32Array).duplicate()


## 静态入口：不持有场景时也能用同一套规则（Story 只有地图载荷，没有地图视图）。
static func blocked(terrain: Dictionary, rects: Array, map_id: int, cell: Vector2i) -> bool:
	return MapCollision.blocked(terrain, rects, map_id, cell)


static func in_rects(rects: Array, map_id: int, cell: Vector2i) -> bool:
	return MapCollision.in_rects(rects, map_id, cell)


func has_cell(cell: Vector2i) -> bool:
	return cell.x >= 0 and cell.y >= 0 and cell.x < size_tiles.x and cell.y < size_tiles.y


## 事件矩形放行：原生 `Map_tileIsMoveRect` 只认当前地图的矩形。
func in_move_rect(cell: Vector2i) -> bool:
	return MapCollision.in_rects(move_rects, map_id, cell)


## 地形阻挡：越界、标志位、缺少数据都算阻挡；事件矩形优先放行。
func terrain_blocked(cell: Vector2i) -> bool:
	if not has_cell(cell):
		return true
	if in_move_rect(cell):
		return false
	var row: Variant = _cell_flags[cell.y]
	return (int(row[cell.x]) & BLOCK_MASK) != 0


## 只看地形是否可走（不含实体占位）。
func is_walkable(cell: Vector2i) -> bool:
	return not terrain_blocked(cell)


## 原版脚点矩形使用整数中心和包含末像素的瓦片范围。
func actor_footprint_clear(center: Vector2i) -> bool:
	return movement_rect_clear(Rect2i(center - Vector2i(8, 8), Vector2i(16, 16)))


## Map_tileIsMoveRect:20–129，扫描矩形覆盖的全部格，右边和下边不包含末端坐标。
func movement_rect_clear(rect: Rect2i) -> bool:
	var first := rect.position
	var last := rect.end - Vector2i.ONE
	if not rect.has_area() or first.x < 0 or first.y < 0 or not has_cell(last / 16):
		return false
	for y: int in range(first.y / 16, last.y / 16 + 1):
		for x: int in range(first.x / 16, last.x / 16 + 1):
			if terrain_blocked(Vector2i(x, y)):
				return false
	return true


## 目标格上的传送点；没有返回空字典。目标非法不在这里判断（由换图流程报错）。
func warp_at(cell: Vector2i) -> Dictionary:
	for warp: Dictionary in warps:
		if Vector2i(int(warp.get("tile_x", -1)), int(warp.get("tile_y", -1))) == cell:
			return warp
	return {}


func npc_at(cell: Vector2i) -> Dictionary:
	for npc: Dictionary in npcs:
		if Vector2i(int(npc.get("tile_x", -1)), int(npc.get("tile_y", -1))) == cell:
			return npc
	return {}


## 事件矩形集合由 Story 在事件开始时下发；矩形格式 [map_id, x, y, w, h]。
func set_move_rects(rects: Array) -> void:
	var previous := move_rects
	move_rects = rects.duplicate(true)
	if not is_node_ready():
		return
	for rect: Array in previous:
		if not move_rects.has(rect):
			_refresh_collision_rect(rect)
	for rect: Array in move_rects:
		if not previous.has(rect):
			_refresh_collision_rect(rect)


func collision_layer() -> TileMapLayer:
	return _terrain_collision


## 外围一圈对应越界阻挡；事件矩形只影响地图内部。
func _rebuild_collision() -> void:
	_terrain_collision.clear()
	for y in range(-1, size_tiles.y + 1):
		for x in range(-1, size_tiles.x + 1):
			var cell := Vector2i(x, y)
			if terrain_blocked(cell):
				_terrain_collision.set_cell(cell, 0, Vector2i.ZERO)


func _refresh_collision_rect(rect: Array) -> void:
	if int(rect[0]) != map_id:
		return
	var x0 := clampi(int(rect[1]), 0, size_tiles.x)
	var y0 := clampi(int(rect[2]), 0, size_tiles.y)
	var x1 := clampi(int(rect[1]) + int(rect[3]), 0, size_tiles.x)
	var y1 := clampi(int(rect[2]) + int(rect[4]), 0, size_tiles.y)
	for y in range(y0, y1):
		for x in range(x0, x1):
			var cell := Vector2i(x, y)
			if terrain_blocked(cell):
				_terrain_collision.set_cell(cell, 0, Vector2i.ZERO)
			else:
				_terrain_collision.erase_cell(cell)


func to_world(cell: Vector2i) -> Vector2:
	return Vector2(cell) * TILE_SIZE


func to_cell(world: Vector2) -> Vector2i:
	return Vector2i(floori(world.x / TILE_SIZE), floori(world.y / TILE_SIZE))


## 请求朝某方向走一格，返回是否放行（同时发信号，不直接改地图状态）。
func request_warp(cell: Vector2i) -> bool:
	var warp := warp_at(cell)
	if warp.is_empty():
		return false
	warp_entered.emit(warp)
	return true
