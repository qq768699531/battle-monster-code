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
const MonsterContentCatalog = preload("res://engine/data/monster_content/monster_content_catalog.gd")
const MonsterContent = preload("res://engine/data/monster_content/monster_content.gd")
## GameplayData 中的字段由引擎定义，具体目录和表由组装层提供。
const GAMEPLAY_TABLE_FIELDS := ["passives", "items", "encounters", "script_battles"]
## 组装层提供任务与文本切片加载脚本；游戏层经此目录读取任务表。
@export var quest_set_provider: Script
## 启动时读取来源清单并注册内容提供的翻译。
@export var text_source_provider: Script
@export var text_translation: Translation
## 各内容目录可放 *.text.tres，正文结构及翻译随内容一起维护。
@export var text_fragment_directories: Array[String] = []
## 内容组装提供文本结构适配与由任务提供者生成的前缀。
@export var text_adapter: Script
@export var generated_text_prefixes: Array[String] = []
## 翻译键的源标识与数字记录约定由内容组装提供。
@export var translation_external_sources: Array[String] = []
@export var translation_source_prefixes: Array[String] = []
@export var translation_integer_suffixes: Array[String] = []
## 其他文本结构表按来源前缀懒加载；未列出的前缀使用指定的默认表。
@export var text_table_files: Dictionary[String, String] = {}
## 组装层提供带静态 scene_path(identity) 方法的脚本。
@export var animation_scene_provider: Script
## 组装层提供帧标识到图集路径与矩形的索引。
@export var sprite_index_provider: Script
@export var scrollbar_arrow_sprite_id: String
## 道具图标编号对应的精灵帧前缀由内容组装提供。
@export var item_icon_sprite_prefix: String = ""
## 彩虹变体图标号 → 原图标号。共用图集原帧，首次请求时才生成独立纹理。
@export var rainbow_item_icons: Dictionary[int, int] = {}
@export var sprite_origins: SpriteOrigins
## 动态 NPC 的默认对白来源由内容配置。
## 字段到资源目录／表文件的映射；首次加载后结果会被缓存。
@export var gameplay_table_files: Dictionary[String, String] = {}
@export_file("*.tres") var monster_manifest_path: String
var monster_manifest: MonsterContentCatalog:
	get:
		if monster_manifest == null and not monster_manifest_path.is_empty():
			monster_manifest = load(monster_manifest_path)
		return monster_manifest
@export_dir var npc_definition_directory: String = ""
@export var battle_drop_tables: Resource
@export var encounter_weights: Resource
@export var wild_skill_tables: Resource
@export var food_recipes: Resource
@export var shop_tables: Resource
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
## 合成石配置由游戏层资源提供并自行校验。
@export var monster_mix_stones: Resource
## 地图目录包含 `m<id>/m<id>.tscn`；地形由地图场景引用。
@export_dir var map_scene_directory: String = ""
## 地图场景适配由组装层提供。
@export var map_scene_reader: Script
## 音频编号与文件名的约定由加载器解释，具体目录由内容组装提供。
@export_dir var audio_directory: String = ""
@export_dir var platform_image_directory: String = ""
@export var default_event_scripts: EventScripts
@export var world_map_data: WorldMapData

var _origins: Dictionary = {}
var _text_tables: Dictionary = {}
var _audio_ids: Dictionary = {}
var _gameplay_data: GameplayData
var _monster_content_catalog: MonsterContentCatalog
var _npc_definitions: Array[Resource] = []
var _data_cache: Dictionary = {}
var _sprite_cache: Dictionary = {}
var _stream_cache: Dictionary = {}
var _startup_errors: Array[String] = []
var _text_messages: Dictionary = {}
var _text_ids: Dictionary = {}
var _text_source_ids: Dictionary = {}
var _content_text_payloads: Dictionary = {}
var _text_values: Dictionary = {}
var _localized_keys: Dictionary = {}
var _registered_translations: Array[Translation] = []
var _sprite_frames: Dictionary = {}
var _sprite_frames_loaded := false


## 资源访问使用标识与组装配置：
## 精灵帧索引、精灵原点表由组装层提供、
## 动画全部是 `scenes/monsters`、`scenes/actors`、`scenes/ani` 下的动画 Scene、
## 任务与事件文本由注入的提供者装载，其他文本按配置的前缀表装载（颜色与换行随正文保存在翻译资源里）、
## 玩法表按配置合并成 `GameplayData`、平台图标按配置目录与相对路径查找、
## 音频按编号扫 `audio/ogg`，未知岛规则与校验器由组装层注入。
func _ready() -> void:
	var mix_stones_error := _mix_stones_validation_error()
	if not mix_stones_error.is_empty():
		_report_error(mix_stones_error)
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
	_text_source_ids = sources.duplicate()
	if text_translation == null:
		_report_error("Text translation is not configured")
		return
	if sprite_origins == null:
		_report_error("Sprite origins are not configured")
		return
	_origins = sprite_origins.origins
	var translations: Array[Translation] = [text_translation]
	for directory: String in text_fragment_directories:
		if not _collect_text_fragments(directory, translations):
			return
	for translation: Translation in translations:
		if not _index_translation(translation, _localized_keys):
			return
	for translation: Translation in translations:
		TranslationServer.add_translation(translation)
		_registered_translations.append(translation)


func _index_translation(translation: Translation, localized_keys: Dictionary) -> bool:
	for key: String in translation.get_message_list():
		var parts := key.split(":", true, 1)
		if parts.size() != 2 or parts[0].is_empty() or parts[1].is_empty():
			_report_error("Translation key must be source:record_id: %s" % key)
			return false
		var kind_ok := _has_text_payload(parts[0]) or translation_external_sources.has(parts[0])
		for prefix: String in translation_source_prefixes:
			kind_ok = kind_ok or parts[0].begins_with(prefix)
		if not kind_ok:
			_report_error("Translation key references an unregistered text source: %s" % key)
			return false
		var numeric := translation_external_sources.has(parts[0])
		for suffix: String in translation_integer_suffixes:
			numeric = numeric or parts[0].ends_with(suffix)
		if numeric and (not parts[1].is_valid_int() or parts[1] != str(int(parts[1]))):
			_report_error("Translation record requires an integer ID: %s" % key)
			return false
		var record_id: Variant = parts[1]
		if numeric:
			record_id = int(parts[1])
		if not _text_ids.has(parts[0]):
			_text_ids[parts[0]] = []
		var locale_key := "%s:%s" % [translation.locale, key]
		if localized_keys.has(locale_key):
			_report_error("Translation record ID is duplicated: %s" % key)
			return false
		localized_keys[locale_key] = true
		if not _text_ids[parts[0]].has(record_id):
			_text_ids[parts[0]].append(record_id)
		if not _text_values.has(key) or translation.locale == text_translation.locale:
			_text_values[key] = translation.get_message(key)
	return true


func _collect_text_fragments(path: String, translations: Array[Translation]) -> bool:
	var directory := DirAccess.open(path)
	if directory == null:
		_report_error("Text fragment directory could not be opened: %s" % path)
		return false
	for file: String in ResourcePaths.list_files(path):
		if not file.ends_with(".text.tres"):
			continue
		var fragment := load(path.path_join(file)) as TextTables
		if fragment == null:
			_report_error("Text fragment could not be loaded: %s" % path.path_join(file))
			return false
		for source: Variant in fragment.payloads:
			if not source is String or not _is_safe_source_id(source) or \
					not fragment.payloads[source] is Dictionary:
				_report_error("Invalid text fragment source: %s" % source)
				return false
			if _text_source_ids.has(source):
				_report_error("Duplicate text fragment source: %s" % source)
				return false
			_text_source_ids[source] = true
			_content_text_payloads[source] = fragment.payloads[source]
		for translation: Translation in fragment.translations:
			if translation == null:
				_report_error("Text fragment translation is missing: %s" % path.path_join(file))
				return false
			translations.append(translation)
	for subdirectory: String in directory.get_directories():
		if not _collect_text_fragments(path.path_join(subdirectory), translations):
			return false
	return true


func _exit_tree() -> void:
	for translation: Translation in _registered_translations:
		TranslationServer.remove_translation(translation)
	_registered_translations.clear()

func text_messages(source_id: String) -> Dictionary:
	if _text_messages.has(source_id):
		return _text_messages[source_id]
	if not _text_ids.has(source_id):
		_report_error("Native text table is unavailable: %s" % source_id)
		return {}
	var messages := {}
	for record_id: Variant in _text_ids[source_id]:
		messages[record_id] = String(_text_values["%s:%s" % [source_id, record_id]])
	messages.make_read_only()
	_text_messages[source_id] = messages
	return messages


func text_message(source_id: String, record_id: Variant) -> String:
	var messages := text_messages(source_id)
	if not messages.has(record_id):
		_report_error("Native text record is unavailable: %s:%s" % [source_id, record_id])
		return "【文本 %s:%s 不可用】" % [source_id, record_id]
	var key := "%s:%s" % [source_id, record_id]
	var translated := TranslationServer.translate(key)
	if translated == key and messages[record_id].is_empty():
		return ""
	return translated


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
	if origin is Vector2i:
		return origin
	return Vector2i.ZERO


func npc_declared_dialogue_source(npc_id: int) -> Variant:
	if npc_definition_directory.is_empty():
		return ""
	for definition: Resource in load_npc_definitions():
		if int(definition.get("id")) != npc_id or not definition.has_method("dialogue_source_id"):
			continue
		var source: String = definition.call("dialogue_source_id")
		if not source.is_empty() and not _is_safe_source_id(source):
			_report_error("Unsafe NPC dialogue source: %s" % source)
			return null
		return source
	return ""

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


## `icon_id < 0` 表示该道具没有图标，返回 null。
func item_icon(icon_id: int) -> Texture2D:
	if icon_id < 0:
		return null
	if item_icon_sprite_prefix.is_empty():
		_report_error("Item icon sprite prefix is not configured")
		return null
	var key := item_icon_sprite_prefix + ("%03d" % icon_id)
	if not rainbow_item_icons.has(icon_id):
		return load_sprite(key)
	if not _sprite_cache.has(key):
		var source := load_sprite(item_icon_sprite_prefix + ("%03d" % rainbow_item_icons[icon_id]))
		if source == null:
			return null
		_sprite_cache[key] = _rainbow_icon(source.get_image())
	return _sprite_cache[key]


## 沿球壳斜向分布色相，只给青色区域换色，保留原有明暗、金属高光和轮廓。
static func _rainbow_icon(pixels: Image) -> Texture2D:
	for y in pixels.get_height():
		for x in pixels.get_width():
			var color := pixels.get_pixel(x, y)
			if color.g <= color.r or color.b <= color.r:
				continue
			var hue := fposmod((x + 0.4 * y) / pixels.get_width() - 0.25, 1.0)
			pixels.set_pixel(x, y, Color.from_hsv(hue, color.s, sqrt(color.v), color.a))
	return ImageTexture.create_from_image(pixels)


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


func _map_scene_reader_instance() -> RefCounted:
	if map_scene_reader == null:
		_report_error("Map scene reader is not configured")
		return null
	var reader: RefCounted = map_scene_reader.new(
		Callable(self, "map_scene_path"), Callable(self, "_report_error"))
	if reader == null or not reader.has_method("load_map") or not reader.has_method("load_map_terrain"):
		_report_error("Map scene reader must implement load_map and load_map_terrain")
		return null
	return reader


func load_map(map_id: int) -> Variant:
	var reader := _map_scene_reader_instance()
	if reader != null:
		return reader.call("load_map", map_id)
	return null


func load_map_terrain(map_id: int) -> Variant:
	var reader := _map_scene_reader_instance()
	if reader != null:
		return reader.call("load_map_terrain", map_id)
	return null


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


func load_monster_content_catalog() -> MonsterContentCatalog:
	if _monster_content_catalog == null:
		if monster_manifest == null:
			_report_error("Monster manifest is not configured")
			return null
		if not monster_manifest.load_manifest():
			return null
		var translations: Variant = _monster_translations()
		if translations == null:
			return null
		var previous_ids := _text_ids.duplicate(true)
		var previous_values := _text_values.duplicate()
		var previous_keys := _localized_keys.duplicate()
		for translation: Translation in translations:
			if not _index_translation(translation, _localized_keys):
				_text_ids = previous_ids
				_text_values = previous_values
				_localized_keys = previous_keys
				return null
		if not translations.is_empty():
			_text_messages.clear()
		for translation: Translation in translations:
			TranslationServer.add_translation(translation)
			_registered_translations.append(translation)
		_monster_content_catalog = monster_manifest
	return _monster_content_catalog


func _monster_translations() -> Variant:
	var translations: Array[Translation] = []
	for monster: Resource in monster_manifest.monsters.values():
		if not monster is MonsterContent:
			continue
		for translation: Translation in monster.translations:
			if translation == null:
				_report_error("Monster %d has a missing translation" % monster.id)
				return null
			translations.append(translation)
	return translations


func load_gameplay_catalog() -> GameplayData:
	if _gameplay_data == null:
		var data := GameplayData.new()
		var manifest := load_monster_content_catalog()
		if manifest == null:
			return null
		for monster: Resource in manifest.monsters.values():
			if monster is MonsterDefinition:
				data.monsters.append(monster)
				continue
			var error: String = monster.gameplay_configuration_error()
			if not error.is_empty():
				_report_error("Monster %d: %s" % [monster.id, error])
				return null
			data.monsters.append(monster.gameplay_definition())
		if data.monsters.is_empty():
			_report_error("Monster manifest contains no gameplay records")
			return null
		data.monsters.sort_custom(func(a: MonsterDefinition, b: MonsterDefinition) -> bool: return a.id < b.id)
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


func _mix_stones_validation_error() -> String:
	if monster_mix_stones == null or not monster_mix_stones.has_method("validation_error"):
		return "Monster mix stones must implement validation_error()"
	var error: Variant = monster_mix_stones.call("validation_error")
	if not error is String:
		return "Monster mix stones returned an invalid validation result"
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
	if text_adapter == null or not text_adapter.has_method("localize"):
		_report_error("Text adapter must implement localize(source_id, source, text_message)")
		return null
	var localized: Variant = text_adapter.call("localize", source_id, source,
		Callable(self, "text_message"))
	if not localized is Dictionary:
		_report_error("Native text format is unsupported: %s" % source_id)
		return null
	if is_same(localized, source):
		return localized
	_data_cache[cache_key] = localized
	return localized


## 文本结构按前缀懒加载，首次加载结果按前缀缓存。
func _text_table(prefix: String) -> Variant:
	if _text_tables.has(prefix):
		return _text_tables[prefix]
	var table: Variant
	if generated_text_prefixes.has(prefix):
		if quest_set_provider == null or not quest_set_provider.has_method("build_text"):
			_report_error("Quest text provider must implement build_text(prefix)")
			return null
		table = quest_set_provider.call("build_text", prefix)
		if not table is TextTables:
			_report_error("Quest text provider returned an invalid table: %s" % prefix)
			return null
	else:
		var path: String = text_table_files.get(prefix, "")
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
	if _content_text_payloads.has(source_id):
		return _content_text_payloads[source_id]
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
	var summary := {
		"sprites": _sprite_frame_count(),
		"sprite_origins": _origins.size(),
		"map_scenes": _map_scene_count(),
		"text_tables": _text_ids.size(),
	}
	summary["text_messages"] = 0
	if text_translation != null:
		summary["text_messages"] = text_translation.get_message_count()
	return summary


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
	if frames != null:
		return frames.size()
	return 0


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
