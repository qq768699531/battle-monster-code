extends "res://tests/unit/gut_case.gd"

const ResourceCatalog = preload("res://engine/data/resource_catalog/resource_catalog.gd")
const MonsterContentCatalog = preload("res://engine/data/monster_content/monster_content_catalog.gd")
const NativeTextAdapter = preload("res://game/field/text/native_text_adapter/native_text_adapter.gd")
const MonsterAnimation = preload("res://engine/anim/monster_animation/monster_animation.gd")
const WorldResources = preload("res://game/field/world_resources/world_resources.gd")
const WorldMapData = preload("res://engine/data/world_map/world_map_data.gd")
const FieldRuntime = preload("res://game/field/runtime/field_runtime/field_runtime.gd")
const StoryBattle = preload("res://game/field/runtime/story_battle/story_battle.gd")
const MapRendererScene = preload("res://game/field/map/map_renderer.tscn")
const BookRecords = preload("res://game/collection/book_records/book_records.gd")
const MonsterAttribute = preload("res://game/monsters/monster_attribute/monster_attribute.gd")
const MonsterMixStones = preload("res://game/growth/monster_mix/monster_mix_stones.gd")
const IslandRulesConfig = preload(
	"res://game/field/runtime/story_runtime/island_rules/island_rules.gd")
const BattlePresentation = preload("res://game/battle/presentation/presentation.gd")

class FixtureMonsterText:
	extends RefCounted

	func text_message(source: String, key: String) -> String:
		return "%s:%s" % [source, key]

	func text_messages(_source: String) -> Dictionary:
		return {"item_mon.group.7.entry.0.name": "legacy skill"}


func test_monster_text_sources_preserve_fallbacks() -> void:
	var assets := FixtureMonsterText.new()
	var monster := MonsterDefinition.new()
	monster.id = 7
	assert_eq(monster.skill_text(assets), "legacy skill")
	monster.content_text_keys["name"] = "custom:name"
	assert_eq(monster.skill_text(assets), "")
	monster.content_text_keys["skill_name"] = "custom:skill"
	assert_eq(monster.skill_text(assets), "custom:skill")


func test_battle_item_names_use_localized_records_and_report_missing_records() -> void:
	var presentation := BattlePresentation.new(AssetCatalog)
	var items: GameplayData = AssetCatalog.load_gameplay_catalog()
	assert_eq(presentation.item_name({"name_record": items.item(7024).name_record}), "橙色爱之补充")
	assert_eq(presentation.item_name({"name_record": items.item(4001).name_record}), "物理攻击M")
	var previous_locale := TranslationServer.get_locale()
	var translation := Translation.new()
	translation.locale = "en"
	translation.add_message("common/item_basic.dat:" + items.item(7024).name_record, "Hero supplement")
	TranslationServer.add_translation(translation)
	TranslationServer.set_locale("en")
	assert_eq(presentation.item_name({"name_record": items.item(7024).name_record}), "Hero supplement")
	TranslationServer.set_locale(previous_locale)
	TranslationServer.remove_translation(translation)
	assert_eq(presentation.item_name({"name": "备用"}), "备用")
	assert_eq(presentation.item_name({"name_record": "item_skill.missing", "name": "备用"}),
		"【文本 common/item_skill.dat:item_skill.missing 不可用】")
	assert_push_error("Native text record is unavailable: common/item_skill.dat:item_skill.missing")


class FixtureAnimationSceneProvider:
	extends RefCounted

	static func scene_path(identity: String) -> String:
		return "res://custom/%s.tscn" % identity


class FixtureTextSourceProvider:
	extends RefCounted

	const IDS := {"custom/example.fxt": true}


class FixtureSpriteIndexProvider:
	extends RefCounted

	const FRAMES := {"fixture/frame-000": [
		"res://game/battle/presentation/hud/ui_battle.webp", Rect2(0, 0, 78, 13)]}


class InvalidNpcRecord:
	extends Resource

	var id := 0
	var field_sprite_id := "invalid"
	var interaction_code := 0
	var idle_movement_gate := 0


class FixtureNpcCatalog:
	extends Node

	var npc_definitions: Array[Resource] = []

	func load_npc_definitions() -> Array[Resource]:
		return npc_definitions

	func text_messages(_source: String) -> Dictionary:
		return {}


func _new_catalog() -> ResourceCatalog:
	var catalog: ResourceCatalog = ResourceCatalog.new()
	catalog.mastery_species_validator = BookRecords
	catalog.island_rules_validator = IslandRulesConfig
	catalog.monster_attribute_validator = MonsterAttribute
	catalog.monster_mix_stones = AssetCatalog.monster_mix_stones
	catalog.map_scene_reader = AssetCatalog.map_scene_reader
	catalog.item_icon_sprite_prefix = AssetCatalog.item_icon_sprite_prefix
	catalog.text_adapter = AssetCatalog.text_adapter
	catalog.generated_text_prefixes = AssetCatalog.generated_text_prefixes.duplicate()
	catalog.translation_external_sources = AssetCatalog.translation_external_sources.duplicate()
	catalog.translation_source_prefixes = AssetCatalog.translation_source_prefixes.duplicate()
	catalog.translation_integer_suffixes = AssetCatalog.translation_integer_suffixes.duplicate()
	return catalog


func test_invalid_mix_stone_scale_is_reported() -> void:
	var catalog := _new_catalog()
	var stones := MonsterMixStones.new()
	stones.scales = {4: 0}
	catalog.monster_mix_stones = stones
	catalog._ready()
	assert_eq(catalog.get_startup_errors(), ["Invalid monster mix stone scale: 4"],
		"无效倍率不会被默默接受")
	assert_push_error("Invalid monster mix stone scale: 4")
	catalog.free()


func test_mix_stones_validation_boundaries() -> void:
	var stones := MonsterMixStones.new()
	stones.scales = {-1: 100}
	assert_eq(stones.validation_error(), "Invalid monster mix stone scale: -1")
	stones.scales = {ItemKind.ID_SCALE: 100}
	assert_eq(stones.validation_error(), "Invalid monster mix stone scale: %d" % ItemKind.ID_SCALE)
	stones.scales = {0: 1, ItemKind.ID_SCALE - 1: 100}
	assert_eq(stones.validation_error(), "")


func test_missing_mix_stones_are_reported() -> void:
	var catalog := _new_catalog()
	catalog.monster_mix_stones = null
	catalog._ready()
	assert_eq(catalog.get_startup_errors(), ["Monster mix stones must implement validation_error()"])
	assert_push_error("Monster mix stones must implement validation_error()")
	catalog.free()


func test_invalid_island_rules_are_reported() -> void:
	var catalog := _new_catalog()
	var rules: IslandRulesConfig = AssetCatalog.island_rules.duplicate(true) as IslandRulesConfig
	rules.stock_size = 0
	catalog.island_rules = rules
	catalog._ready()
	assert_eq(catalog.get_startup_errors(), ["Invalid island rules: 未知岛货架数量无效"],
		"无效的未知岛配置会在启动时明确报告")
	assert_push_error("Invalid island rules: 未知岛货架数量无效")
	catalog.free()


func test_missing_island_rules_validator_is_reported() -> void:
	var catalog: ResourceCatalog = ResourceCatalog.new()
	catalog.monster_mix_stones = AssetCatalog.monster_mix_stones
	catalog.island_rules = AssetCatalog.island_rules
	catalog._ready()
	assert_eq(catalog.get_startup_errors(),
		["Invalid island rules: Island rules validator must implement validate_island_rules(rules)"],
		"缺少游戏层岛屿规则校验器时明确报告")
	assert_push_error("Invalid island rules: Island rules validator must implement validate_island_rules(rules)")
	catalog.free()


func test_invalid_mastery_species_are_reported() -> void:
	var catalog := _new_catalog()
	catalog.island_rules = AssetCatalog.island_rules
	catalog.mastery_species_ids = []
	catalog._ready()
	assert_eq(catalog.get_startup_errors(),
		["Mastery species list must contain one species per monster category"],
		"流派候选表必须覆盖全部物种类别")
	assert_push_error("Mastery species list must contain one species per monster category")
	catalog.free()


func test_missing_mastery_species_validator_is_reported() -> void:
	var catalog: ResourceCatalog = ResourceCatalog.new()
	catalog.monster_mix_stones = AssetCatalog.monster_mix_stones
	catalog.island_rules = AssetCatalog.island_rules
	catalog.island_rules_validator = IslandRulesConfig
	catalog.mastery_species_ids = AssetCatalog.mastery_species_ids
	catalog._ready()
	assert_eq(catalog.get_startup_errors(),
		["Mastery species validator must implement validate_mastery_species(ids)"],
		"缺少游戏层候选编号校验器时明确报告")
	assert_push_error("Mastery species validator must implement validate_mastery_species(ids)")
	catalog.free()


func test_mastery_species_must_match_category_order() -> void:
	var catalog := _new_catalog()
	catalog.island_rules = AssetCatalog.island_rules
	catalog.mastery_species_ids = [22, 43, 65, 87, 109, 131]
	catalog._ready()
	assert_eq(catalog.get_startup_errors(), ["Invalid mastery species for category 0: 22"],
		"流派候选编号必须与图鉴类别顺序一致")
	assert_push_error("Invalid mastery species for category 0: 22")
	catalog.free()


func test_invalid_ball_icon_frame_count_is_reported() -> void:
	var catalog := _new_catalog()
	catalog.island_rules = AssetCatalog.island_rules
	catalog.mastery_species_ids = AssetCatalog.mastery_species_ids
	catalog.ball_icon_frame_ids = []
	catalog._ready()
	assert_eq(catalog.get_startup_errors(),
		["Ball icon list must contain one frame per monster attribute"],
		"属性球帧表必须覆盖全部属性组")
	assert_push_error("Ball icon list must contain one frame per monster attribute")
	catalog.free()


func test_missing_monster_attribute_validator_is_reported() -> void:
	var catalog := _new_catalog()
	catalog.island_rules = AssetCatalog.island_rules
	catalog.mastery_species_ids = AssetCatalog.mastery_species_ids
	catalog.monster_attribute_validator = null
	catalog._ready()
	assert_eq(catalog.get_startup_errors(),
		["Monster attribute validator must implement validate_ball_icon_frames(ids)"],
		"缺少属性组校验器时明确报告")
	assert_push_error("Monster attribute validator must implement validate_ball_icon_frames(ids)")
	catalog.free()


func test_negative_ball_icon_frame_is_reported() -> void:
	var catalog := _new_catalog()
	catalog.island_rules = AssetCatalog.island_rules
	catalog.mastery_species_ids = AssetCatalog.mastery_species_ids
	catalog.ball_icon_frame_ids = [153, 152, -1, 157, 156, 155]
	catalog._ready()
	assert_eq(catalog.get_startup_errors(), ["Invalid ball icon frame for attribute 2: -1"],
		"属性球帧不能使用无图标哨兵值")
	assert_push_error("Invalid ball icon frame for attribute 2: -1")
	catalog.free()


func test_ball_icon_frames_are_supplied_by_content() -> void:
	assert_eq(AssetCatalog.ball_icon_frames(), [153, 152, 154, 157, 156, 155],
		"保留原生属性球图标映射")


func test_invalid_default_enhancer_count_is_reported() -> void:
	var catalog := _new_catalog()
	catalog.island_rules = AssetCatalog.island_rules
	catalog.mastery_species_ids = AssetCatalog.mastery_species_ids
	catalog.ball_icon_frame_ids = AssetCatalog.ball_icon_frame_ids
	catalog.attribute_enhancer_item_indexes = []
	catalog._ready()
	assert_eq(catalog.get_startup_errors(),
		["Default enhancer list must contain one item per monster attribute"],
		"默认强化剂表必须覆盖全部属性组")
	assert_push_error("Default enhancer list must contain one item per monster attribute")
	catalog.free()


func test_negative_default_enhancer_index_is_reported() -> void:
	var catalog := _new_catalog()
	catalog.island_rules = AssetCatalog.island_rules
	catalog.mastery_species_ids = AssetCatalog.mastery_species_ids
	catalog.ball_icon_frame_ids = AssetCatalog.ball_icon_frame_ids
	catalog.attribute_enhancer_item_indexes = [25, 26, -1, 30, 28, 29]
	catalog._ready()
	assert_eq(catalog.get_startup_errors(), ["Invalid default enhancer item for attribute 2: -1"],
		"默认强化剂定义号不能为负")
	assert_push_error("Invalid default enhancer item for attribute 2: -1")
	catalog.free()


func test_default_enhancer_item_indexes_are_supplied_by_content() -> void:
	assert_eq(AssetCatalog.default_enhancer_item_indexes(), [25, 26, 27, 30, 28, 29],
		"按属性组使用原生默认强化剂定义号")


func test_gameplay_tables_are_supplied_by_content() -> void:
	var catalog := _new_catalog()
	catalog.monster_manifest = AssetCatalog.monster_manifest
	catalog.gameplay_table_files = AssetCatalog.gameplay_table_files.duplicate()
	catalog.npc_definition_directory = AssetCatalog.npc_definition_directory
	catalog.gameplay_table_files["items"] = "res://tests/unit/gameplay_catalog_fixture.tres"
	var data: GameplayData = catalog.load_gameplay_catalog()
	assert_not_null(data, "按配置加载玩法表")
	if data != null:
		assert_eq(data.items.size(), 1, "使用替换后的道具表")
		assert_eq(data.items[0].id, 987654, "替换表的记录保留")
		assert_eq(catalog.load_gameplay_catalog(), data, "重复加载使用同一份缓存")
	var npc_definitions: Array[Resource] = catalog.load_npc_definitions()
	assert_eq(npc_definitions.size(), 53, "NPC 记录由独立内容目录加载")
	assert_eq(npc_definitions[0].get("id"), 0, "NPC 记录编号不变")
	assert_eq(catalog.load_npc_definitions(), npc_definitions, "NPC 记录缓存只读复用")
	catalog.free()


func test_gameplay_loads_only_monsters_in_manifest() -> void:
	var catalog := _new_catalog()
	catalog.monster_manifest = AssetCatalog.monster_manifest.duplicate()
	var first: MonsterDefinition = AssetCatalog.load_gameplay_catalog().monster(0)
	catalog.monster_manifest.entries = [first]
	catalog.gameplay_table_files = AssetCatalog.gameplay_table_files.duplicate()
	var gameplay: GameplayData = catalog.load_gameplay_catalog()
	assert_not_null(gameplay.monster(0))
	assert_null(gameplay.monster(1))
	assert_eq(gameplay.monsters.size(), 1)
	catalog.free()


func test_monster_content_supplies_gameplay_definition() -> void:
	var catalog := _new_catalog()
	catalog.monster_manifest = AssetCatalog.monster_manifest.duplicate()
	catalog.monster_manifest.entries = [
		preload("res://content/monsters/species/monster_000/monster_000.monster.gd"),
	]
	catalog.gameplay_table_files = AssetCatalog.gameplay_table_files.duplicate()
	var gameplay: GameplayData = catalog.load_gameplay_catalog()
	assert_not_null(gameplay)
	if gameplay != null:
		var actual := gameplay.monster(0)
		var original: MonsterDefinition = AssetCatalog.load_gameplay_catalog().monster(0)
		assert_eq(actual.ability_inputs, original.ability_inputs)
		assert_eq(actual.attribute_inputs, original.attribute_inputs)
		assert_eq(actual.name_text(AssetCatalog), original.name_text(AssetCatalog))
		assert_false(actual.battle_profile.is_empty())
	catalog.free()


func test_converted_manifest_preserves_all_gameplay_species() -> void:
	var catalog := _new_catalog()
	catalog.monster_manifest = AssetCatalog.monster_manifest.duplicate()
	var scripts: Array[Resource] = []
	for id in range(132):
		var script := load("res://content/monsters/species/monster_%03d/monster_%03d.monster.gd" % [id, id])
		scripts.append(script)
	catalog.monster_manifest.entries = scripts
	catalog.gameplay_table_files = AssetCatalog.gameplay_table_files.duplicate()
	var gameplay: GameplayData = catalog.load_gameplay_catalog()
	assert_not_null(gameplay)
	if gameplay != null:
		assert_eq(gameplay.monsters.size(), 132)
		for definition: MonsterDefinition in gameplay.monsters:
			assert_false(definition.battle_profile.is_empty(),
				"物种 %d 的战斗配置保存在物种定义中" % definition.id)
			if definition.id in [0, 17, 106]:
				var old: MonsterDefinition = load(
					"res://content/monsters/mon2/m_b_%03d_1/m_b_%03d_1.tres" % [definition.id, definition.id])
				assert_eq([definition.kind, definition.attribute_group, definition.attribute_entry,
					definition.ability_inputs, definition.attribute_inputs, definition.portrait_offset],
					[old.kind, old.attribute_group, old.attribute_entry,
						old.ability_inputs, old.attribute_inputs, old.portrait_offset],
					"物种 %d 的玩法数据与原定义一致" % definition.id)
			var profile: Dictionary = definition.battle_profile.duplicate(true)
			if definition.id == 106:
				assert_eq(profile.animation_actions, {"21": 4, "22": 4, "23": 6})
				assert_eq(profile.draw["6"].size(), 7)
	catalog.free()


func test_incomplete_monster_content_cannot_be_silently_ignored() -> void:
	var catalog := _new_catalog()
	catalog.monster_manifest = AssetCatalog.monster_manifest.duplicate()
	catalog.monster_manifest.entries = [
		AssetCatalog.load_gameplay_catalog().monster(0),
		preload("res://tests/unit/monster_definition_fixture/little.monster.gd"),
	]
	assert_null(catalog.load_gameplay_catalog())
	assert_push_error("Monster 42: Unknown monster gameplay field: power")
	catalog.free()


func test_missing_gameplay_configuration_is_reported() -> void:
	var catalog := _new_catalog()
	assert_null(catalog.load_gameplay_catalog(), "缺少内容配置时不能返回空表")
	assert_push_error("Monster manifest is not configured")
	catalog.free()
	var catalog_without_npcs := _new_catalog()
	assert_true(catalog_without_npcs.load_npc_definitions().is_empty(),
		"缺少 NPC 内容目录时不能返回伪造记录")
	assert_push_error("NPC definition directory is not configured")
	catalog_without_npcs.free()
	var catalog_without_tables := _new_catalog()
	catalog_without_tables.monster_manifest = AssetCatalog.monster_manifest
	assert_null(catalog_without_tables.load_gameplay_catalog(), "缺少玩法表配置时不能返回部分数据")
	assert_push_error("Gameplay table is not configured: passives")
	catalog_without_tables.free()


func test_animation_scene_provider_is_used_by_player() -> void:
	var original: Script = AssetCatalog.animation_scene_provider
	AssetCatalog.animation_scene_provider = FixtureAnimationSceneProvider
	var path := MonsterAnimation.scene_path("mon2/example")
	AssetCatalog.animation_scene_provider = original
	assert_eq(path, "res://custom/mon2/example.tscn", "播放器使用内容提供的场景路径")


func test_map_discovery_and_loading_share_the_configured_directory() -> void:
	var catalog := _new_catalog()
	catalog.map_scene_directory = "res://tests/unit/map_catalog_fixture"
	catalog.text_translation = AssetCatalog.text_translation
	catalog.sprite_index_provider = AssetCatalog.sprite_index_provider
	var world := WorldResources.new()
	assert_true(world.initialize(catalog, {"scripts": {}}), "从指定目录注册地图")
	assert_eq(world.map_ids, [37], "仅登记指定目录中存在的地图")
	assert_eq(catalog.map_scene_path(37), "res://tests/unit/map_catalog_fixture/m37/m37.tscn",
		"地图加载使用相同目录")
	assert_eq(int(catalog.get_resource_summary().map_scenes), 1, "地图统计使用相同目录")
	catalog.free()


func test_configured_game_map_and_terrain_load() -> void:
	var ids: Variant = AssetCatalog.map_scene_ids()
	assert_true(ids is Array and ids.has(0), "默认内容目录登记地图 0")
	var map: Variant = AssetCatalog.load_map(0)
	var terrain: Variant = AssetCatalog.load_map_terrain(0)
	assert_true(map is Dictionary and int(map.get("id", -1)) == 0 and terrain is Dictionary,
		"默认内容的地图和地形仍可读取")


func test_missing_map_scene_reader_is_reported() -> void:
	var catalog := _new_catalog()
	catalog.map_scene_reader = null
	assert_null(catalog.load_map(0))
	assert_push_error("Map scene reader is not configured")
	catalog.free()


func test_map_renderer_uses_the_same_catalog_as_world_resources() -> void:
	var catalog := _new_catalog()
	catalog.map_scene_directory = "res://tests/unit/map_catalog_fixture"
	var renderer := MapRendererScene.instantiate()
	add_child_autofree(renderer)
	assert_true(renderer.render_map({"id": 37}, catalog), "使用指定目录中的地图场景")
	assert_eq(renderer.map_size_tiles, Vector2i(1, 1), "渲染目录与数据目录一致")
	assert_false(renderer.render_map({"id": 37}, null), "缺少地图目录时明确失败")
	assert_eq(renderer.last_error, "Map scene catalog is not configured")
	catalog.free()


func test_map_renderer_loads_configured_game_map() -> void:
	var world := WorldResources.new()
	assert_true(world.initialize(AssetCatalog))
	var map: Variant = world.load_map(0)
	assert_true(map is Dictionary, "世界资源提供地图载荷")
	if map is Dictionary:
		var renderer := MapRendererScene.instantiate()
		add_child_autofree(renderer)
		assert_true(renderer.render_map(map, AssetCatalog), "现有地图仍可实例化")
		assert_gt(renderer.tile_count, 0, "地图地形仍被绘制")


func test_configured_map_scenes_can_be_instantiated() -> void:
	var ids: Variant = AssetCatalog.map_scene_ids()
	assert_true(ids is Array and not ids.is_empty(), "内容目录中存在地图场景")
	if not ids is Array:
		return
	for map_id: int in ids:
		var path: String = AssetCatalog.map_scene_path(map_id)
		var scene := load(path) as PackedScene
		assert_not_null(scene, "地图场景可加载：%s" % path)
		if scene != null:
			var instance := scene.instantiate()
			assert_not_null(instance, "地图场景可实例化：%s" % path)
			if instance != null:
				instance.free()


func test_event_scripts_use_content_default_or_explicit_override() -> void:
	var world := WorldResources.new()
	assert_true(world.initialize(AssetCatalog), "默认事件表来自内容配置")
	assert_true(world.event_ids.has(0) and world.load_event(0) is Dictionary, "默认事件可读取")
	var event: Dictionary = world.load_event(4)
	assert_eq(event.records[0].params, [6004.0, 5.0, 112.0, 100.0, 0.0],
		"独立事件资源与原有内容合并")
	var custom := EventScripts.new()
	custom.scripts = {123: {"schema": "battlemonster.qst.v1",
		"records": [{"opcode": 0, "params": [0, 0, 0, 0, 0]}]}}
	assert_true(world.initialize(AssetCatalog, custom), "允许场景覆盖事件表")
	assert_eq(world.event_ids, [123], "覆盖不混入默认事件")
	assert_true(world.load_event(123) is Dictionary, "覆盖的事件可读取")


func test_event_scripts_reject_duplicate_fragment_ids() -> void:
	var custom := EventScripts.new()
	custom.scripts = {4: {}}
	custom.fragments_directory = "res://content/events"
	var world := WorldResources.new()
	assert_false(world.initialize(AssetCatalog, custom), "重复事件不能按扫描顺序覆盖")
	assert_eq(world.last_error, "事件编号重复：4")


func test_world_map_data_is_supplied_by_content() -> void:
	var catalog := _new_catalog()
	assert_null(catalog.load_world_map(), "未配置世界地图时报错")
	assert_push_error("World map table is not configured")
	var custom := WorldMapData.new()
	custom.nodes = {7: {"row": 1, "column": 2, "links": [8]}}
	catalog.world_map_data = custom
	assert_eq(catalog.load_world_map(), custom, "资源目录使用配置的世界地图")
	assert_eq(catalog.load_world_map().links(7), [8], "节点数据保持完整")
	catalog.free()


func test_audio_directory_is_supplied_by_content() -> void:
	var catalog := _new_catalog()
	assert_null(catalog.load_audio(101), "缺少音频目录时不能加载")
	assert_push_error("Audio directory is not configured")
	catalog.audio_directory = "res://tests/unit/map_catalog_fixture"
	assert_null(catalog.load_audio(101), "空内容目录不会回退到原音频")
	assert_push_error("Audio resource is not registered: 101")
	catalog.audio_directory = AssetCatalog.audio_directory
	assert_not_null(catalog.load_audio(101), "配置实际音频目录后能加载")
	catalog.free()


func test_platform_images_use_configured_directory() -> void:
	var catalog := _new_catalog()
	assert_null(catalog.load_platform_image("drawable/icon.webp"), "缺少平台图像目录时报错")
	assert_push_error("Platform image directory is not configured")
	catalog.platform_image_directory = "res://tests/unit/map_catalog_fixture"
	assert_null(catalog.load_platform_image("drawable/icon.webp"), "不会回退到其他内容目录")
	assert_push_error("Platform image is not registered: drawable/icon.webp")
	catalog.platform_image_directory = AssetCatalog.platform_image_directory
	assert_not_null(catalog.load_platform_image("drawable/icon.webp"), "可读取配置目录中的图像")
	catalog.free()


func test_native_text_adapter_localizes_without_mutating_sources() -> void:
	var lookup := func(source: String, id: Variant) -> String: return "%s:%s" % [source, id]
	var fxt := {"format": "battlemonster.fxt", "records": [{"index": 2, "text": "old"}]}
	var localized: Dictionary = NativeTextAdapter.localize("example", fxt, lookup)
	assert_eq(localized.records[0].text, "example:2")
	assert_eq(fxt.records[0].text, "old", "翻译不修改源数据")
	var cht := {"format": "cht", "groups": [{"records": [{"text": "old"}]}]}
	assert_eq(NativeTextAdapter.localize("example", cht, lookup).groups[0].records[0].text,
		"example:0/0")
	var qst := {"format": "qst", "records": []}
	assert_true(is_same(NativeTextAdapter.localize("example", qst, lookup), qst))
	assert_null(NativeTextAdapter.localize("example", {"format": "unknown"}, lookup))


func test_text_tables_use_configured_paths() -> void:
	var catalog := _new_catalog()
	assert_null(catalog.load_text("custom/example"), "缺少文本表配置时报错")
	assert_push_error("Text table is not configured: custom")
	assert_push_error("Text source is not registered: custom/example")
	catalog.text_table_files["custom"] = "res://tests/unit/text_catalog_fixture.tres"
	assert_eq(catalog.load_text("custom/example"), {"format": "qst", "value": 42},
		"按前缀加载配置的文本表")
	var assembled := AssetCatalog.duplicate() as ResourceCatalog
	assert_null(assembled.load_text("unknown/example"), "未登记的前缀不能使用其他表")
	assert_push_error("Text table is not configured: unknown")
	assert_push_error("Text source is not registered: unknown/example")
	assert_not_null(AssetCatalog.load_text("common/msg.fxt"), "原有文本表仍可加载")
	assembled.free()
	catalog.free()


func test_translation_and_source_index_are_supplied_by_content() -> void:
	var catalog := _new_catalog()
	catalog.text_source_provider = FixtureTextSourceProvider
	catalog.text_translation = Translation.new()
	catalog.text_translation.locale = "zh_CN"
	catalog.text_translation.add_message("custom/example.fxt:1", "fixture")
	catalog.text_translation.add_message("foreign:2", "external")
	catalog.text_translation.add_message("place/example:name", "location")
	catalog.translation_external_sources = ["foreign"]
	catalog.translation_source_prefixes = ["place/"]
	catalog.sprite_origins = SpriteOrigins.new()
	catalog.sprite_origins.origins = {"fixture/frame-000": Vector2i(3, 5)}
	catalog.island_rules = AssetCatalog.island_rules
	catalog.mastery_species_ids = AssetCatalog.mastery_species_ids
	catalog.ball_icon_frame_ids = AssetCatalog.ball_icon_frame_ids
	catalog.attribute_enhancer_item_indexes = AssetCatalog.attribute_enhancer_item_indexes
	add_child_autofree(catalog)
	assert_eq(catalog.get_startup_errors(), [], "配置的来源与翻译可用于启动校验")
	assert_true(catalog.has_text("custom/example.fxt"), "使用配置的来源索引")
	assert_eq(catalog.text_message("custom/example.fxt", 1), "fixture", "使用配置的翻译")
	assert_eq(catalog.text_message("foreign", 2), "external", "外部来源使用配置的整数记录")
	assert_eq(catalog.text_message("place/example", "name"), "location", "额外前缀使用配置")
	assert_eq(catalog.sprite_origin("fixture/frame-000"), Vector2i(3, 5), "使用配置的精灵原点")
	assert_eq(catalog.sprite_origin("not-registered"), Vector2i.ZERO, "未登记的原点保持归零")


func test_content_text_fragments_register_dialogue_and_translations() -> void:
	var root := "user://content-text-fragment-test"
	var npc_dir := root.path_join("npc")
	var event_dir := root.path_join("events")
	DirAccess.make_dir_recursive_absolute(npc_dir)
	DirAccess.make_dir_recursive_absolute(event_dir)
	var npc := TextTables.new()
	npc.payloads["npc/npc0100.cht"] = {
		"format": "cht", "schema": "battlemonster.cht.runtime.v1",
		"groups": [{"records": [{"text": "source", "text_status": "mapped"}]}]}
	var npc_text := Translation.new()
	npc_text.locale = "zh_CN"
	npc_text.add_message("npc/npc0100.cht:0/0", "NPC dialogue")
	npc_text.add_message("npc/npc0100.cht:0/1", "")
	npc_text.add_message("npc:100", "NPC name")
	npc.translations.append(npc_text)
	var npc_english := Translation.new()
	npc_english.locale = "en"
	npc_english.add_message("npc/npc0100.cht:0/0", "NPC dialogue in English")
	npc_english.add_message("npc/npc0100.cht:0/1", "English only")
	npc_english.add_message("npc:100", "NPC name in English")
	npc.translations.append(npc_english)
	var event := TextTables.new()
	event.payloads["evt/evt9998.cht"] = {
		"format": "cht", "schema": "battlemonster.cht.runtime.v1",
		"groups": [{"records": [{"text": "source", "text_status": "mapped"}]}]}
	var event_text := Translation.new()
	event_text.locale = "zh_CN"
	event_text.add_message("evt/evt9998.cht:0/0", "Event dialogue")
	event.translations.append(event_text)
	var npc_file := npc_dir.path_join("npc.text.tres")
	var event_file := event_dir.path_join("event.text.tres")
	assert_eq(ResourceSaver.save(npc, npc_file), OK)
	assert_eq(ResourceSaver.save(event, event_file), OK)
	var catalog := _new_catalog()
	catalog.text_source_provider = FixtureTextSourceProvider
	catalog.text_translation = Translation.new()
	catalog.text_translation.locale = "zh_CN"
	catalog.text_fragment_directories = [root]
	catalog.sprite_origins = SpriteOrigins.new()
	catalog.island_rules = AssetCatalog.island_rules
	catalog.mastery_species_ids = AssetCatalog.mastery_species_ids
	catalog.ball_icon_frame_ids = AssetCatalog.ball_icon_frame_ids
	catalog.attribute_enhancer_item_indexes = AssetCatalog.attribute_enhancer_item_indexes
	var old_locale := TranslationServer.get_locale()
	TranslationServer.set_locale("zh_CN")
	add_child_autofree(catalog)
	assert_eq(catalog.get_startup_errors(), [])
	assert_true(catalog.has_text("npc/npc0100.cht"))
	assert_eq(catalog.load_text("npc/npc0100.cht").groups[0].records[0].text, "NPC dialogue")
	assert_eq(catalog.load_text("evt/evt9998.cht").groups[0].records[0].text, "Event dialogue")
	var world := WorldResources.new()
	world._assets = catalog
	assert_eq(world.dialogue("evt/evt9998.cht").groups[0].records[0].text, "Event dialogue")
	assert_eq(catalog.text_messages("npc")[100], "NPC name")
	assert_eq(catalog.text_messages("npc/npc0100.cht")["0/1"], "")
	TranslationServer.set_locale("en")
	assert_eq(catalog.text_message("npc", 100), "NPC name in English")
	assert_eq(catalog.text_message("npc/npc0100.cht", "0/0"), "NPC dialogue in English")
	assert_eq(catalog.text_message("npc/npc0100.cht", "0/1"), "English only")
	TranslationServer.set_locale("zh_CN")
	var record := NpcDefinition.new()
	record.id = 100
	record.dialogue_source = "npc/npc0100.cht"
	catalog.npc_definition_directory = root
	catalog._npc_definitions.append(record)
	assert_eq(catalog.npc_declared_dialogue_source(100), "npc/npc0100.cht")
	catalog.free()
	assert_eq(TranslationServer.translate("evt/evt9998.cht:0/0"), "evt/evt9998.cht:0/0")
	TranslationServer.set_locale(old_locale)
	var invalid := _new_catalog()
	invalid._text_source_ids["npc/npc0100.cht"] = true
	var fragments: Array[Translation] = []
	assert_false(invalid._collect_text_fragments(npc_dir, fragments))
	assert_push_error("Duplicate text fragment source: npc/npc0100.cht")
	var duplicate := Translation.new()
	duplicate.locale = "zh_CN"
	duplicate.add_message("npc/npc0100.cht:0/0", "duplicate")
	invalid.text_translation = duplicate
	var keys := {}
	assert_true(invalid._index_translation(duplicate, keys))
	assert_false(invalid._index_translation(duplicate, keys))
	assert_push_error("Translation record ID is duplicated: npc/npc0100.cht:0/0")
	invalid.free()
	DirAccess.remove_absolute(npc_file)
	DirAccess.remove_absolute(event_file)
	DirAccess.remove_absolute(npc_dir)
	DirAccess.remove_absolute(event_dir)
	DirAccess.remove_absolute(root)


func test_only_manifest_monster_translations_are_registered() -> void:
	var catalog := _new_catalog()
	catalog.text_source_provider = FixtureTextSourceProvider
	catalog.text_translation = Translation.new()
	catalog.text_translation.locale = "zh_CN"
	catalog.text_translation.add_message("monster/fixture_local:other", "Other")
	catalog.sprite_origins = SpriteOrigins.new()
	catalog.island_rules = AssetCatalog.island_rules
	catalog.mastery_species_ids = AssetCatalog.mastery_species_ids
	catalog.ball_icon_frame_ids = AssetCatalog.ball_icon_frame_ids
	catalog.attribute_enhancer_item_indexes = AssetCatalog.attribute_enhancer_item_indexes
	catalog.monster_manifest = MonsterContentCatalog.new()
	catalog.monster_manifest.entries = [
		preload("res://tests/unit/monster_definition_fixture/localized.monster.gd")]
	var previous_locale := TranslationServer.get_locale()
	TranslationServer.set_locale("zh_CN")
	add_child_autofree(catalog)
	assert_eq(TranslationServer.translate("monster/fixture_local:name"), "monster/fixture_local:name")
	assert_false(catalog.text_messages("monster/fixture_local").has("name"))
	assert_not_null(catalog.load_monster_content_catalog())
	assert_eq(TranslationServer.translate("monster/fixture_local:name"), "Local monster")
	assert_eq(catalog.text_messages("monster/fixture_local")["name"], "Local monster")
	catalog.free()
	assert_eq(TranslationServer.translate("monster/fixture_local:name"), "monster/fixture_local:name")
	TranslationServer.set_locale(previous_locale)


func test_conflicting_manifest_translation_is_rejected_without_partial_index() -> void:
	var catalog := _new_catalog()
	catalog.text_source_provider = FixtureTextSourceProvider
	catalog.text_translation = Translation.new()
	catalog.text_translation.locale = "zh_CN"
	catalog.text_translation.add_message("monster/fixture_local:name", "Existing")
	catalog.sprite_origins = SpriteOrigins.new()
	catalog.island_rules = AssetCatalog.island_rules
	catalog.mastery_species_ids = AssetCatalog.mastery_species_ids
	catalog.ball_icon_frame_ids = AssetCatalog.ball_icon_frame_ids
	catalog.attribute_enhancer_item_indexes = AssetCatalog.attribute_enhancer_item_indexes
	catalog.monster_manifest = MonsterContentCatalog.new()
	catalog.monster_manifest.entries = [
		preload("res://tests/unit/monster_definition_fixture/localized.monster.gd")]
	add_child_autofree(catalog)
	assert_null(catalog.load_monster_content_catalog())
	assert_push_error("Translation record ID is duplicated: monster/fixture_local:name")
	assert_eq(catalog.text_messages("monster/fixture_local")["name"], "Existing")
	catalog.free()


func test_missing_text_startup_configuration_is_reported() -> void:
	var no_provider := _new_catalog()
	no_provider.island_rules = AssetCatalog.island_rules
	no_provider.mastery_species_ids = AssetCatalog.mastery_species_ids
	no_provider.ball_icon_frame_ids = AssetCatalog.ball_icon_frame_ids
	no_provider.attribute_enhancer_item_indexes = AssetCatalog.attribute_enhancer_item_indexes
	add_child_autofree(no_provider)
	assert_push_error("Text source provider is not configured")
	var no_translation := _new_catalog()
	no_translation.island_rules = AssetCatalog.island_rules
	no_translation.mastery_species_ids = AssetCatalog.mastery_species_ids
	no_translation.ball_icon_frame_ids = AssetCatalog.ball_icon_frame_ids
	no_translation.attribute_enhancer_item_indexes = AssetCatalog.attribute_enhancer_item_indexes
	no_translation.text_source_provider = FixtureTextSourceProvider
	add_child_autofree(no_translation)
	assert_push_error("Text translation is not configured")
	var no_origins := _new_catalog()
	no_origins.island_rules = AssetCatalog.island_rules
	no_origins.mastery_species_ids = AssetCatalog.mastery_species_ids
	no_origins.ball_icon_frame_ids = AssetCatalog.ball_icon_frame_ids
	no_origins.attribute_enhancer_item_indexes = AssetCatalog.attribute_enhancer_item_indexes
	no_origins.text_source_provider = FixtureTextSourceProvider
	no_origins.text_translation = Translation.new()
	add_child_autofree(no_origins)
	assert_push_error("Sprite origins are not configured")


func test_item_icon_uses_configured_sprite_prefix() -> void:
	var catalog := _new_catalog()
	catalog.sprite_index_provider = FixtureSpriteIndexProvider
	catalog.item_icon_sprite_prefix = "fixture/frame-"
	assert_not_null(catalog.item_icon(0), "图标从配置的帧前缀读取")
	assert_null(catalog.item_icon(-1), "负图标号表示没有图标")
	catalog.item_icon_sprite_prefix = ""
	assert_null(catalog.item_icon(0), "缺少帧前缀时报错")
	assert_push_error("Item icon sprite prefix is not configured")
	catalog.free()


func test_sprite_index_is_supplied_by_content() -> void:
	var catalog := _new_catalog()
	assert_false(catalog.sprite_exists("fixture/frame-000"), "缺少索引时报错")
	assert_push_error("Sprite index provider is not configured")
	catalog.sprite_index_provider = FixtureSpriteIndexProvider
	assert_true(catalog.sprite_exists("fixture/frame-000"), "使用配置的帧索引")
	var texture := catalog.load_sprite("fixture/frame-000") as AtlasTexture
	assert_not_null(texture, "从配置索引加载图集帧")
	if texture != null:
		assert_eq(texture.region, Rect2(0, 0, 78, 13), "保留帧矩形")
	assert_false(catalog.sprite_exists("common/ui_battle/frame-000"), "不会回退到其他索引")
	catalog.free()


func test_npc_dialogue_sources_preserve_declared_and_dynamic_rules() -> void:
	var catalog := _new_catalog()
	var field := FieldRuntime.new()
	field._assets = catalog
	var record := NpcDefinition.new()
	record.id = 27
	record.dialogue_source = "custom/27"
	catalog.npc_definition_directory = "fixture"
	catalog._npc_definitions.append(record)
	assert_eq(field._npc_dialogue_source(27), "custom/27", "动态 NPC 优先使用定义来源")
	record.dialogue_source = ""
	assert_eq(field._npc_dialogue_source(27), "npc/npc0027.cht", "动态 NPC 使用原生默认来源")
	record.dialogue_source = "../unsafe"
	assert_eq(field._npc_dialogue_source(27), "")
	assert_push_error("Unsafe NPC dialogue source: ../unsafe")
	record.dialogue_source = "custom/27"
	field.story = StoryRuntime.new(null, StoryRuntime.initial_progress(0, 2), StoryBattle)
	field.story.map = {"info": {"npcs": [{"resource_id": 27, "npc_dialogue": "map/override"}]}}
	assert_eq(field._npc_dialogue_source(27), "map/override", "静态 NPC 优先使用地图来源")
	field.story.map.info.npcs[0].npc_dialogue = ""
	assert_eq(field._npc_dialogue_source(27), "custom/27", "静态 NPC 使用定义来源")
	record.dialogue_source = ""
	assert_eq(field._npc_dialogue_source(27), "", "静态 NPC 不猜测来源")
	field.story.dispose()
	field.free()
	catalog.free()


func test_world_rejects_invalid_npc_record_fields() -> void:
	var catalog := FixtureNpcCatalog.new()
	catalog.npc_definitions.append(InvalidNpcRecord.new())
	var world := WorldResources.new()
	world._assets = catalog
	assert_null(world.npc_bindings(), "无效的内容记录不会被当成合法 NPC")
	assert_true(world.last_error.begins_with("NPC 绑定记录字段不合法"), "明确报告无效字段")
	catalog.free()


func test_world_rejects_invalid_npc_animation_behavior() -> void:
	var catalog := FixtureNpcCatalog.new()
	var record := NpcDefinition.new()
	record.animation_next = {105: 0}
	catalog.npc_definitions.append(record)
	var world := WorldResources.new()
	world._assets = catalog
	assert_null(world.npc_bindings(), "无效的动画结束行为不能载入")
	assert_true(world.last_error.begins_with("NPC 动画结束行为不合法"), "明确报告无效行为")
	catalog.free()
