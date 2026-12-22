extends "res://game/field/runtime/story_runtime/story_rules.gd"

## 地图运行时状态：滤镜、全屏特效、通行矩形、事件物件表、NPC 记录、物件暂停。
## 这些表都在存档／事件表里（原生 `MapData.reserved_0x152`、`ParamData` 的物件表），
## 宿主只持有字段，读写口径集中在本模块；换事件时由事件机调 `_reset_*()` 复位。

var _story

func _init(story: Object) -> void:
	_story = story


## 断开对宿主的反向引用：宿主与模块互相持有，RefCounted 的环不会被回收，
## 宿主 `dispose()` 时逐个调它。
func release() -> void:
	_story = null


## case 0x1A：事件地图物件表（map_id、tile_x、tile_y、frame_code），p[3] 非 0 时删除匹配项。
func _event_object_update(p: Array) -> bool:
	var entry := [p[0], int(p[1] / 100), p[1] % 100, p[2]]
	if p[3] == 0:
		_story._event_objects.append(entry)
		return true
	for index in range(_story._event_objects.size()):
		if _story._event_objects[index] == entry:
			_story._event_objects.remove_at(index)
			break
	return true


## case 0x1B：通行矩形表（map_id、tile_x、tile_y、宽、高），p[3] 非 0 时撤掉匹配项。
func _move_rect_update(p: Array) -> bool:
	var entry := [p[0], int(p[1] / 100), p[1] % 100, int(p[2] / 100), p[2] % 100]
	if p[3] == 0:
		_story._move_rects.append(entry)
		return true
	for index in range(_story._move_rects.size()):
		if _story._move_rects[index] == entry:
			_story._move_rects.remove_at(index)
			break
	return true


## case 0x1C：事件 NPC 记录（map_id、tile_x、tile_y、npc、direction_code），p[4] 非 0 时删除匹配项。
func _npc_record_update(p: Array) -> bool:
	var entry := [p[0], int(p[1] / 100), p[1] % 100, p[2], p[3]]
	if p[4] == 0:
		_story.progress["extraNpcs"].append(entry)
		return true
	for index in range(_story.progress["extraNpcs"].size()):
		if _story.progress["extraNpcs"][index] == entry:
			_story.progress["extraNpcs"].remove_at(index)
			return true
	return true


## 原生 `Map_tileSetMove` 的最终通行判定：事件矩形内可走，其余按地形标志。
## 通行规则由游戏地图模块 MapCollision 实现；这里只提供地图载荷与事件矩形。
func tile_blocked(x: int, y: int) -> bool:
	var terrain: Dictionary = _story.map.get("terrain", {})
	return MapCollision.blocked(terrain, _story._move_rects, int(_story.progress["mapId"]), Vector2i(x, y))


func map_filter() -> int:
	return _story._map_filter


## 当前全屏地图特效状态（原生 `MapData.reserved_0x152[2..9]`）。
func map_effect() -> Dictionary:
	return _story._map_effect.duplicate(true)


## 原生 Evt_stdINIT 把 MapData+46 清 0：换事件时地图滤镜复位。
func _reset_map_filter() -> void:
	if _story._map_filter == 0:
		return
	_story._map_filter = 0
	_story._emit("map-filter", {"mode": 0})


## 同一条 `Evt_stdINIT:29` 也调 `Map_eftReset(1)`：换事件时全屏特效复位。
func _reset_map_effect() -> void:
	if _story._map_effect.is_empty() or int(_story._map_effect["tier"]) == MapEffectCatalog.Kind.BLANK:
		return
	_story._map_effect = MapEffectCatalog.blank()
	_story._emit("map-effect", _story._map_effect)


## 原生 `Object_procRUN:13` 的整轮跳过条件：`EvtData.step_index > 0`（正在执行记录）
## 且 `EvtData+0x28`（`pause_objects`）`== 1`。标志本身只由 opcode 22 写（`Evt_stdPROC:465`）、
## `Evt_stdINIT` 不清，所以链尾与等触发器（`cursor == 0`，原生 `step_index == 0`）
## 时对象照常推进。
func objects_paused() -> bool:
	return _story._pause_objects and int(_story.progress["cursor"]) > 0


## 原生 `Evt_stdPROC:465` 对 `EvtData+0x28` 的整字节写入点。
func _set_pause_objects(value: int) -> void:
	_story._pause_objects = (value & 0xff) == PAUSE_OBJECTS_ON
	_story._emit("objects-paused", {"paused": _story._pause_objects})


## 当前地图上由 opcode 26 增删的事件物件（原生 event_map_object 表）。
func event_map_objects() -> Array:
	var result: Array = []
	for entry: Array in _story._event_objects:
		if int(entry[0]) != int(_story.progress["mapId"]):
			continue
		result.append({"frame_id": int(entry[3]), "tile_x": int(entry[1]), "tile_y": int(entry[2])})
	return result
