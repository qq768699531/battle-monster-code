extends Node
## 资源目录（autoload AssetCatalog）：图片、音频、玩法数据、可变规则与统一文本的唯一入口。
## 启动时注册 zh_CN 翻译资源，退出时移除。

const GameplayData = preload("res://engine/data/gameplay_data/gameplay_data.gd")
const WorldMapData = preload("res://engine/data/world_map/world_map_data.gd")
const SpriteOrigins = preload("res://engine/data/sprite_origins/sprite_origins.gd")
const TextTables = preload("res://engine/data/text_tables/text_tables.gd")
const EventScripts = preload("res://engine/data/event_scripts/event_scripts.gd")
## 导出的 res:// 目录里文本资源是 `<原名>.remap`、导入资源是 `<原名>.import`：按目录扫描
## 一律经它还原逻辑名，否则导出包里所有扫描都拿不到文件（详见该脚本文件头）。
const ResourcePaths = preload("res://engine/data/resource_paths/resource_paths.gd")
## GameplayData 中的字段由引擎定义，具体目录和表由组装层提供。
const GAMEPLAY_OBJECT_FIELDS := ["monsters"]
const GAMEPLAY_TABLE_FIELDS := ["passives", "items", "encounters", "script_battles"]
## 记录号是整数的文本源：翻译键的后半段必须是规范整数。
const INTEGER_ID_SUFFIXES := [".fxt", ".nm"]
## 只存在于翻译资源、没有结构文件的正文源（NPC 名字由玩法记录索引）。
const EXTERNAL_TEXT_SOURCES := ["npc"]
## 地图实体节点放在格子中心，position / 16 还原成格子坐标。
const CELL := 16.0
## 组装层提供任务与文本切片加载脚本；游戏层经此目录读取任务表。
@export var quest_set_provider: Script
## 启动时读取来源清单并注册内容提供的翻译。
@export var text_source_provider: Script
@export var text_translation: Translation
## 其他文本结构表按来源前缀懒加载；未列出的前缀使用指定的默认表。
@export var text_table_files: Dictionary[String, String] = {}
@export_file("*.tres") var text_table_fallback: String = ""
## 组装层提供带静态 scene_path(identity) 方法的脚本。
@export var animation_scene_provider: Script
## 组装层提供帧标识到图集路径与矩形的索引。
@export var sprite_index_provider: Script
@export var sprite_origins: SpriteOrigins
## 动态 NPC 的默认对白来源由内容配置。
@export var npc_dialogue_provider: Script
## 字段到资源目录／表文件的映射；首次加载后结果会被缓存。
@export var gameplay_object_dirs: Dictionary[String, String] = {}
@export var gameplay_table_files: Dictionary[String, String] = {}
@export_dir var npc_definition_directory: String = ""
## 物种战斗动作表由内容组装提供，由战斗侧按需加载。
@export_file("*.tres") var battle_species_file: String = ""
@export var battle_drop_tables: Resource
@export var encounter_weights: Resource
@export var wild_skill_tables: Resource
@export var box_drop_tables: Resource
@export var music_rules: Resource
@export var island_rules: Resource
@export var island_rules_validator: Script
## `Game_Character_Select_init` 的流派候选物种：每类最后一只，顺序对应图鉴类别。
@export var mastery_species_ids: Array[int] = []
## 流派候选编号的游戏规则由内容组装注入的校验脚本负责。
@export var mastery_species_validator: Script
## 属性组配置的游戏规则由组装层注入。
@export var monster_attribute_validator: Script
## 属性组 0..5 对应的属性球图标帧。
@export var ball_icon_frame_ids: Array[int] = []
## `Game_Monster_Enchant_GetJewel` 的默认强化剂定义号，按属性组 0..5 排列。
@export var attribute_enhancer_item_indexes: Array[int] = []
@export_file("*.tres") var monster_mix_file: String = ""
## 合成石定义号到成功率百分比倍率的映射。
@export var monster_mix_stone_scales: Dictionary[int, int] = {}
## 物种技能的特殊行为以基础物种号索引；未列出的物种走普通技能规则。
@export var battle_action_overrides: Dictionary[int, Dictionary] = {}
@export var battle_action_validator: Script
## 地图目录包含 `m<id>/m<id>.tscn`；地形由地图场景引用。
@export_dir var map_scene_directory: String = ""
## 音频编号与文件名的约定由加载器解释，具体目录由内容组装提供。
@export_dir var audio_directory: String = ""
@export_dir var platform_image_directory: String = ""
@export var default_event_scripts: EventScripts
@export var world_map_data: WorldMapData

var _origins: Dictionary = {}
var _text_tables: Dictionary = {}
var _audio_ids: Dictionary = {}
var _gameplay_data: GameplayData
var _npc_definitions: Array[Resource] = []
var _data_cache: Dictionary = {}
var _sprite_cache: Dictionary = {}
var _stream_cache: Dictionary = {}
var _startup_errors: Array[String] = []
var _text_messages: Dictionary = {}
var _text_ids: Dictionary = {}
var _text_source_ids: Dictionary = {}
var _registered_translation: Translation
var _sprite_frames: Dictionary = {}
var _sprite_frames_loaded := false


## 资源访问使用标识与组装配置：
## 精灵帧索引、精灵原点表由组装层提供、
## 动画全部是 `scenes/monsters`、`scenes/actors`、`scenes/ani` 下的动画 Scene、
## 任务与事件文本由注入的提供者装载，其他文本按配置的前缀表装载（颜色与换行随正文保存在翻译资源里）、
## 玩法表按配置合并成 `GameplayData`、平台图标按配置目录与相对路径查找、
## 音频按编号扫 `audio/ogg`，未知岛规则与校验器由组装层注入。
func _ready() -> void:
	for stone_id: int in monster_mix_stone_scales:
		if stone_id < 0 or stone_id >= ItemKind.ID_SCALE or monster_mix_stone_scales[stone_id] <= 0:
			_report_error("Invalid monster mix stone scale: %d" % stone_id)
			return
	var battle_action_error := _battle_action_validation_error()
	if not battle_action_error.is_empty():
		_report_error(battle_action_error)
		return
	if island_rules == null:
		_report_error("Island rules are not configured")
		return
	var island_error := _island_rules_validation_error()
	if not island_error.is_empty():
		_report_error("Invalid island rules: %s" % island_error)
		return
	var mastery_species_error := _mastery_species_validation_error()
	if not mastery_species_error.is_empty():
		_report_error(mastery_species_error)
		return
	var ball_icon_error := _ball_icon_validation_error()
	if not ball_icon_error.is_empty():
		_report_error(ball_icon_error)
		return
	var enhancer_item_error := _attribute_enhancer_validation_error()
	if not enhancer_item_error.is_empty():
		_report_error(enhancer_item_error)
		return
	if text_source_provider == null:
		_report_error("Text source provider is not configured")
		return
	var sources: Variant = text_source_provider.get_script_constant_map().get("IDS")
	if not sources is Dictionary:
		_report_error("Text source provider must define an IDS dictionary")
		return
	_text_source_ids = sources
	if text_translation == null:
		_report_error("Text translation is not configured")
		return
	if sprite_origins == null:
		_report_error("Sprite origins are not configured")
		return
	_origins = sprite_origins.origins
	for key: String in text_translation.get_message_list():
		var parts := key.split(":", true, 1)
		if parts.size() != 2 or parts[0].is_empty() or parts[1].is_empty():
			_report_error("Translation key must be source:record_id: %s" % key)
			return
		# 这里不能用 has_text()：_text_ids 正在本循环里逐条构建。
		var kind_ok := _has_text_payload(parts[0]) or \
			EXTERNAL_TEXT_SOURCES.has(parts[0]) or parts[0].begins_with("map/")
		if not kind_ok:
			_report_error("Translation key references an unregistered text source: %s" % key)
			return
		var numeric := EXTERNAL_TEXT_SOURCES.has(parts[0])
		for suffix: String in INTEGER_ID_SUFFIXES:
			numeric = numeric or parts[0].ends_with(suffix)
		if numeric and (not parts[1].is_valid_int() or parts[1] != str(int(parts[1]))):
			_report_error("Translation record requires an integer ID: %s" % key)
			return
		var record_id: Variant = int(parts[1]) if numeric else parts[1]
		if not _text_ids.has(parts[0]):
			_text_ids[parts[0]] = []
		if _text_ids[parts[0]].has(record_id):
			_report_error("Translation record ID is duplicated: %s" % key)
			return
		_text_ids[parts[0]].append(record_id)
	_registered_translation = text_translation
	TranslationServer.add_translation(_registered_translation)


func _exit_tree() -> void:
	if _registered_translation != null:
		TranslationServer.remove_translation(_registered_translation)
		_registered_translation = null


func text_messages(source_id: String) -> Dictionary:
	if _text_messages.has(source_id):
		return _text_messages[source_id]
	if not _text_ids.has(source_id):
		_report_error("Native text table is unavailable: %s" % source_id)
		return {}
	var messages := {}
	for record_id: Variant in _text_ids[source_id]:
		messages[record_id] = String(text_translation.get_message("%s:%s" % [source_id, record_id]))
	messages.make_read_only()
	_text_messages[source_id] = messages
	return messages


func text_message(source_id: String, record_id: Variant) -> String:
	var messages := text_messages(source_id)
	if not messages.has(record_id):
		_report_error("Native text record is unavailable: %s:%s" % [source_id, record_id])
		return "【文本 %s:%s 不可用】" % [source_id, record_id]
	if messages[record_id].is_empty():
		return ""
	return TranslationServer.translate("%s:%s" % [source_id, record_id])


## 精灵是否存在：图集合并后按内容提供的帧索引查询。
func sprite_exists(sprite_id: String) -> bool:
	if not _is_safe_relative_path(sprite_id):
		return false
	var frames: Variant = _sprite_index()
	return frames != null and frames.has(sprite_id)


func animation_scene_path(identity: String) -> String:
	if animation_scene_provider == null or not animation_scene_provider.has_method("scene_path"):
		_report_error("Animation scene provider must implement scene_path(identity)")
		return ""
	var path: Variant = animation_scene_provider.call("scene_path", identity)
	if not path is String or path.is_empty():
		_report_error("Animation scene provider returned an invalid path: %s" % identity)
		return ""
	return path


func npc_dialogue_source(npc_id: int) -> String:
	if npc_dialogue_provider == null or not npc_dialogue_provider.has_method("dialogue_source"):
		_report_error("NPC dialogue provider must implement dialogue_source(npc_id)")
		return ""
	var source: Variant = npc_dialogue_provider.call("dialogue_source", npc_id)
	if not source is String or not _is_safe_source_id(source):
		_report_error("NPC dialogue provider returned an invalid source: %d" % npc_id)
		return ""
	return source


## 文本源是否存在：有结构 payload，或者翻译资源里有它的记录。
func has_text(source_id: String) -> bool:
	return _is_safe_source_id(source_id) and \
		(_has_text_payload(source_id) or _text_ids.has(source_id))


## 已登记的全部正文源标识（来自翻译资源）。
func text_sources() -> Array[String]:
	var result: Array[String] = []
	for source: Variant in _text_ids.keys():
		result.append(str(source))
	result.sort()
	return result


## 精灵原点（原 sprite manifest 的 xOffset／yOffset）；未登记表示 (0, 0)。
func sprite_origin(sprite_id: String) -> Vector2i:
	var origin: Variant = _origins.get(sprite_id)
	return origin if origin is Vector2i else Vector2i.ZERO


func load_sprite(sprite_id: String) -> Texture2D:
	if _sprite_cache.has(sprite_id):
		return _sprite_cache[sprite_id]
	if not _is_safe_relative_path(sprite_id):
		_report_error("Unsafe sprite identity: %s" % sprite_id)
		return null
	var frames: Variant = _sprite_index()
	if frames == null:
		return null
	if not frames.has(sprite_id):
		_report_error("Sprite frame missing: %s" % sprite_id)
		return null
	# 图集合并后，一帧就是图集上的一个矩形：按索引取图集再切区域。
	var entry: Array = frames[sprite_id]
	var sheet: Variant = load(entry[0])
	if not sheet is Texture2D:
		_report_error("Sprite sheet could not be loaded: %s" % entry[0])
		return null
	var atlas := AtlasTexture.new()
	atlas.atlas = sheet
	atlas.region = entry[1]
	_sprite_cache[sprite_id] = atlas
	return atlas


## 道具图标：原生记录里的 `icon` 字段就是 `common/ui_item` 的帧号，没有单独的图标表。
## `icon_id < 0` 表示该道具没有图标，返回 null。
func item_icon(icon_id: int) -> Texture2D:
	return load_sprite("common/ui_item/frame-%03d" % icon_id) if icon_id >= 0 else null


func map_scene_path(map_id: int) -> String:
	if map_scene_directory.is_empty():
		_report_error("Map scene directory is not configured")
		return ""
	return map_scene_directory.path_join("m%d/m%d.tscn" % [map_id, map_id])


func map_scene_ids() -> Variant:
	if map_scene_directory.is_empty():
		_report_error("Map scene directory is not configured")
		return null
	var directory := DirAccess.open(map_scene_directory)
	if directory == null:
		_report_error("Map scene directory is missing: %s" % map_scene_directory)
		return null
	var ids: Array[int] = []
	for name: String in directory.get_directories():
		if not name.begins_with("m") or not name.substr(1).is_valid_int():
			continue
		if ResourceLoader.exists(map_scene_directory.path_join("%s/%s.tscn" % [name, name])):
			ids.append(name.substr(1).to_int())
	ids.sort()
	return ids


func load_map(map_id: int) -> Variant:
	var path := map_scene_path(map_id)
	if path.is_empty():
		return null
	if not ResourceLoader.exists(path):
		_report_error("Map scene is not registered: %d" % map_id)
		return null
	var packed := load(path) as PackedScene
	if packed == null:
		_report_error("Map scene could not be loaded: %s" % path)
		return null
	var state := packed.get_state()
	if state.get_node_count() == 0:
		_report_error("Map scene has no root node: %s" % path)
		return null
	var root := _state_metadata(state, 0)
	if not root.get("map_id") is int or int(root.map_id) != map_id or \
			not root.get("map_group") is int or not root.get("map_index") is int:
		_report_error("Map scene identity metadata is missing: %s" % path)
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
		_report_error("Map terrain has no bound tile set sources: %s" % path)
		return null
	var terrain: Variant = _grid_from_state(terrain_state)
	if terrain == null:
		_report_error("Map passage grid is inconsistent: %s" % path)
		return null
	return {
		"id": map_id,
		"info": info,
		"layout": terrain,
		"images": sheets,
	}


## 地图 Scene 里实例化的地形子场景；不实例化地图本身。
func _terrain_packed(map_id: int) -> Variant:
	var path := map_scene_path(map_id)
	if path.is_empty():
		return null
	if not ResourceLoader.exists(path):
		_report_error("Map scene is missing: %s" % path)
		return null
	var packed := load(path) as PackedScene
	if packed == null:
		_report_error("Map scene could not be loaded: %s" % path)
		return null
	var state := packed.get_state()
	for node in range(state.get_node_count()):
		var instance: Variant = state.get_node_instance(node)
		if instance is PackedScene:
			return instance
	_report_error("Map scene has no terrain instance: %s" % path)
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
		result.append({
			"slot": slot,
			"status": "resolved" if source.texture != null else "unbound",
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



## 递归扫描目录树，收集同类对象（按 `id` 排序）。用于"一对象一 tres、放在各自场景目录"的表。
func _scan_object_tree(dir_path: String, collector: Array = []) -> Array:
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return collector
	for name: String in ResourcePaths.list_files(dir_path):
		if not name.ends_with(".tres"):
			continue
		var record: Variant = load(dir_path.path_join(name))
		if record != null and record.get("id") != null:
			collector.append(record)
	for sub: String in dir.get_directories():
		_scan_object_tree(dir_path.path_join(sub), collector)
	collector.sort_custom(func(a: Object, b: Object) -> bool: return a.get("id") < b.get("id"))
	return collector


func load_gameplay_catalog() -> GameplayData:
	if _gameplay_data == null:
		var data := GameplayData.new()
		for key: String in GAMEPLAY_OBJECT_FIELDS:
			var path: String = gameplay_object_dirs.get(key, "")
			if path.is_empty():
				_report_error("Gameplay object directory is not configured: %s" % key)
				return null
			var records := _scan_object_tree(path)
			if records.is_empty():
				_report_error("Gameplay object tree is empty: %s" % path)
				return null
			var target: Array = data.get(key)
			for record: Variant in records:
				target.append(record)
		for key: String in GAMEPLAY_TABLE_FIELDS:
			var path: String = gameplay_table_files.get(key, "")
			if path.is_empty():
				_report_error("Gameplay table is not configured: %s" % key)
				return null
			var part: Variant = load(path)
			if not part is GameplayData:
				_report_error("Gameplay table could not be loaded: %s" % path)
				return null
			data.set(key, (part.get(key) as Array).duplicate(true))
		_gameplay_data = data
	return _gameplay_data


## 任务定义由内容提供者合并；游戏层不直接依赖 QuestSet 脚本。
func load_quest_table() -> Resource:
	if quest_set_provider == null or not quest_set_provider.has_method("load_table"):
		_report_error("Quest set provider must implement load_table()")
		return null
	var table: Variant = quest_set_provider.call("load_table")
	if not table is Resource:
		_report_error("Quest set provider returned an invalid quest table")
		return null
	return table


## 返回副本，调用方可以构造效果数据而不修改共享内容配置。
func mastery_species_choices() -> Array[int]:
	return mastery_species_ids.duplicate()


func _battle_action_validation_error() -> String:
	if battle_action_validator == null or \
			not battle_action_validator.has_method("validate_action_overrides"):
		return "Battle action validator must implement validate_action_overrides(overrides)"
	var error: Variant = battle_action_validator.call(
		"validate_action_overrides", battle_action_overrides)
	if not error is String:
		return "Battle action validator returned an invalid result"
	return error


func _island_rules_validation_error() -> String:
	if island_rules_validator == null or \
			not island_rules_validator.has_method("validate_island_rules"):
		return "Island rules validator must implement validate_island_rules(rules)"
	var error: Variant = island_rules_validator.call("validate_island_rules", island_rules)
	if not error is String:
		return "Island rules validator returned an invalid result"
	return error


func _mastery_species_validation_error() -> String:
	if mastery_species_validator == null or \
			not mastery_species_validator.has_method("validate_mastery_species"):
		return "Mastery species validator must implement validate_mastery_species(ids)"
	var error: Variant = mastery_species_validator.call(
		"validate_mastery_species", mastery_species_ids)
	if not error is String:
		return "Mastery species validator returned an invalid result"
	return error


## 返回副本，供消息提示和菜单投影读取属性球图标帧。
func ball_icon_frames() -> Array[int]:
	return ball_icon_frame_ids.duplicate()


func _ball_icon_validation_error() -> String:
	if monster_attribute_validator == null or \
			not monster_attribute_validator.has_method("validate_ball_icon_frames"):
		return "Monster attribute validator must implement validate_ball_icon_frames(ids)"
	var error: Variant = monster_attribute_validator.call("validate_ball_icon_frames", ball_icon_frame_ids)
	if not error is String:
		return "Monster attribute ball icon validator returned an invalid result"
	return error


## 返回副本，供强化规则按物种属性组选择默认强化剂。
func default_enhancer_item_indexes() -> Array[int]:
	return attribute_enhancer_item_indexes.duplicate()


func _attribute_enhancer_validation_error() -> String:
	if monster_attribute_validator == null or \
			not monster_attribute_validator.has_method("validate_default_enhancer_items"):
		return "Monster attribute validator must implement validate_default_enhancer_items(ids)"
	var error: Variant = monster_attribute_validator.call(
		"validate_default_enhancer_items", attribute_enhancer_item_indexes)
	if not error is String:
		return "Monster attribute enhancer validator returned an invalid result"
	return error


## NPC 绑定记录属于内容目录，不混入通用玩法表；返回的资源只读共享。
func load_npc_definitions() -> Array[Resource]:
	if not _npc_definitions.is_empty():
		return _npc_definitions
	if npc_definition_directory.is_empty():
		_report_error("NPC definition directory is not configured")
		return []
	var records := _scan_object_tree(npc_definition_directory)
	if records.is_empty():
		_report_error("NPC definition directory is empty: %s" % npc_definition_directory)
		return []
	for record: Variant in records:
		if not record is Resource:
			_report_error("NPC definition could not be loaded: %s" % npc_definition_directory)
			return []
		_npc_definitions.append(record)
	return _npc_definitions


## 世界地图节点表（`map/mini.mmi` 导出）；只读共享，不做拷贝。
func load_world_map() -> WorldMapData:
	if world_map_data == null:
		_report_error("World map table is not configured")
		return null
	if world_map_data.count() <= 0:
		_report_error("World map table is empty: %s" % world_map_data.resource_path)
		return null
	return world_map_data


func load_text(source_id: String) -> Variant:
	if not _is_safe_source_id(source_id):
		_report_error("Unsafe text source: %s" % source_id)
		return null
	var cache_key := "text/%s" % source_id
	if _data_cache.has(cache_key):
		return _data_cache[cache_key]
	var source: Variant = _text_payload(source_id)
	if not source is Dictionary:
		_report_error("Text source is not registered: %s" % source_id)
		return null
	if source.get("format") == "qst":
		return source
	var localized: Dictionary = source.duplicate(true)
	match localized.get("format", localized.get("schema", "")):
		"battlemonster.fxt", "battlemonster.dat.item-text":
			for record: Dictionary in localized.records:
				if record.text is String:
					record.text = text_message(source_id,
						int(record.index) if localized.get("format") == "battlemonster.fxt" else record.id)
		"cht":
			for group_index in range(localized.groups.size()):
				var records: Array = localized.groups[group_index].records
				for index in range(records.size()):
					if records[index].text is String:
						records[index].text = text_message(source_id, "%d/%d" % [group_index, index])
		"battlemonster.mif.runtime":
			localized.name_text = text_message(source_id, "name")
		_:
			_data_cache.erase(cache_key)
			_report_error("Native text format is unsupported: %s" % source_id)
			return null
	_data_cache[cache_key] = localized
	return localized


## 文本结构按前缀懒加载，首次加载结果按前缀缓存。
func _text_table(prefix: String) -> Variant:
	if _text_tables.has(prefix):
		return _text_tables[prefix]
	var table: Variant
	if prefix == "qst" or prefix == "evt":
		if quest_set_provider == null or not quest_set_provider.has_method("build_text"):
			_report_error("Quest text provider must implement build_text(prefix)")
			return null
		table = quest_set_provider.call("build_text", prefix)
		if not table is TextTables:
			_report_error("Quest text provider returned an invalid table: %s" % prefix)
			return null
	else:
		var path: String = text_table_files.get(prefix, text_table_fallback)
		if path.is_empty():
			_report_error("Text table is not configured: %s" % prefix)
			return null
		table = load(path)
		if not table is TextTables:
			_report_error("Text table could not be loaded: %s" % path)
			return null
	_text_tables[prefix] = table
	return table


func _text_payload(source_id: String) -> Variant:
	var table: Variant = _text_table(source_id.get_slice("/", 0))
	if table == null:
		return null
	return table.payloads.get(source_id)


func _has_text_payload(source_id: String) -> bool:
	# 启动期只查来源清单，不加载正文表；正文在第一次取用时才载入。
	return _text_source_ids.has(source_id)


## 窗框图集拆分后的帧入口：按原生帧号取图，不再经过 `common/ui_window` 图集。
const WindowFrames = preload("res://engine/ui/window_frame/window_frames.gd")
var _window_frame_cache: Dictionary = {}


func load_window_frame(index: int) -> Texture2D:
	if _window_frame_cache.has(index):
		return _window_frame_cache[index]
	var path: String = WindowFrames.FRAMES.get(index, "")
	if path.is_empty():
		_report_error("Window frame is not registered: %d" % index)
		return null
	var texture: Variant = load(path)
	if not texture is Texture2D:
		_report_error("Window frame could not be loaded: %s" % path)
		return null
	_window_frame_cache[index] = texture
	return texture


func load_platform_image(relative_path: String) -> Texture2D:
	if not relative_path.ends_with(".webp") or not _is_safe_relative_path(relative_path):
		_report_error("Platform image is not registered: %s" % relative_path)
		return null
	if platform_image_directory.is_empty():
		_report_error("Platform image directory is not configured")
		return null
	var path: String = platform_image_directory.path_join(relative_path)
	if not ResourceLoader.exists(path):
		_report_error("Platform image is not registered: %s" % relative_path)
		return null
	var texture: Variant = load(path)
	if not texture is Texture2D:
		_report_error("Platform image could not be loaded: %s" % path)
		return null
	return texture


func load_audio(resource_id: int) -> AudioStream:
	var key := str(resource_id)
	if _stream_cache.has(key):
		return _stream_cache[key]
	if audio_directory.is_empty():
		_report_error("Audio directory is not configured")
		return null
	var files := _audio_table()
	var relative_path: Variant = files.get(key)
	if not relative_path is String:
		_report_error("Audio resource is not registered: %d" % resource_id)
		return null
	var path: String = audio_directory.path_join(relative_path)
	var stream: Variant = load(path)
	if not stream is AudioStream:
		_report_error("Audio stream could not be loaded: %s" % path)
		return null
	_stream_cache[key] = stream
	return stream


## 音频编号 → 文件：原生编号 101..151 依次对应 `NN_<名字>.ogg`（NN = 编号 - 100），
## 152 是 `Logo.ogg`；名字本身只在文件名里，所以按目录扫描建立一次。
func _audio_table() -> Dictionary:
	if not _audio_ids.is_empty():
		return _audio_ids
	var directory := DirAccess.open(audio_directory)
	if directory == null:
		_report_error("Audio directory is missing: %s" % audio_directory)
		return _audio_ids
	# 导出包里只有 `01_title.ogg.import`：要经 `ResourcePaths` 还原出 `.ogg` 才能建表。
	for name: String in ResourcePaths.list_files(audio_directory):
		if not name.ends_with(".ogg"):
			continue
		if name == "Logo.ogg":
			_audio_ids["152"] = name
			continue
		var prefix := name.substr(0, 2)
		if not prefix.is_valid_int():
			continue
		_audio_ids[str(100 + prefix.to_int())] = name
	return _audio_ids


func release_audio(resource_id: int) -> void:
	_stream_cache.erase(str(resource_id))


func get_resource_summary() -> Dictionary:
	if text_translation == null:
		_report_error("Text translation is not configured")
	return {
		"sprites": _sprite_frame_count(),
		"sprite_origins": _origins.size(),
		"map_scenes": _map_scene_count(),
		"text_tables": _text_ids.size(),
		"text_messages": text_translation.get_message_count() if text_translation != null else 0,
	}


func get_startup_errors() -> Array[String]:
	return _startup_errors.duplicate()


## 地图场景按一个地图一个目录存放（`map_set/m<id>/m<id>.tscn`，同级还有 `t<id>_<n>.tscn`
## 地块场景），所以要递归扫并只数 `m*.tscn`。
func _map_scene_count() -> int:
	if map_scene_directory.is_empty():
		_report_error("Map scene directory is not configured")
		return 0
	return _count_map_scenes(map_scene_directory)


func _count_map_scenes(directory: String) -> int:
	if DirAccess.open(directory) == null:
		return 0
	var count := 0
	for name: String in ResourcePaths.list_files(directory):
		if name.begins_with("m") and name.ends_with(".tscn"):
			count += 1
	for child: String in DirAccess.get_directories_at(directory):
		count += _count_map_scenes(directory.path_join(child))
	return count


func _sprite_index() -> Variant:
	if _sprite_frames_loaded:
		return _sprite_frames
	if sprite_index_provider == null:
		_report_error("Sprite index provider is not configured")
		return null
	var frames: Variant = sprite_index_provider.get_script_constant_map().get("FRAMES")
	if not frames is Dictionary:
		_report_error("Sprite index provider must define a FRAMES dictionary")
		return null
	_sprite_frames = frames
	_sprite_frames_loaded = true
	return _sprite_frames


## 精灵数按帧算：一个图集可能包含多帧。
func _sprite_frame_count() -> int:
	var frames: Variant = _sprite_index()
	return frames.size() if frames != null else 0


func _is_safe_source_id(value: String) -> bool:
	if value.is_empty() or value.begins_with("/") or value.contains("\\") or value.contains(":"):
		return false
	for part: String in value.split("/"):
		if part.is_empty() or part == "." or part == "..":
			return false
	return true


func _is_safe_relative_path(value: String) -> bool:
	return _is_safe_source_id(value)


func _report_error(message: String) -> void:
	_startup_errors.append(message)
	push_error(message)
