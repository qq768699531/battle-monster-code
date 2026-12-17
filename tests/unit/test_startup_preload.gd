extends "res://tests/unit/gut_case.gd"

## 启动预载场景：资源去重、地图目录分档与嵌套扫描、物种清单、调用方指定扩展名。
## 嵌套地图目录不能重复预载或进入直接欢迎档；扩展名只按调用方配置扫描。

const StartupPreload = preload("res://engine/data/startup_preload/startup_preload.gd")
const StartupPreloadConfig = preload("res://game/prime/entry/startup_preload_config.gd")
const MonsterCatalog = preload("res://engine/data/monster_content/monster_content_catalog.gd")

func test_each_resource_appears_once() -> void:
	var loader = StartupPreloadConfig.create(
		AssetCatalog.map_scene_directory, AssetCatalog.load_monster_content_catalog())
	var total: int = loader.total()
	var paths: PackedStringArray = loader._paths
	var unique := {}
	for path: String in paths:
		unique[path] = true
	assert_eq(paths.size(), total, "清单长度与 total 一致")
	assert_eq(unique.size(), paths.size(), "同一份资源只进清单一次")
	assert_eq(loader.roots()[0], "res://engine", "首组仍是共用 UI 组件")
	assert_false(loader.roots().has("res://content/monsters"), "精灵场景不能按目录扫描")


func test_map_terrain_belongs_to_the_map_tier() -> void:
	var loader = StartupPreloadConfig.create(
		AssetCatalog.map_scene_directory, AssetCatalog.load_monster_content_catalog())
	loader.total()
	var paths: PackedStringArray = loader._paths
	var misplaced := 0
	for i in paths.size():
		if not paths[i].begins_with(AssetCatalog.map_scene_directory + "/"):
			continue
		if i < loader._direct_welcome_total:
			misplaced += 1
	assert_eq(misplaced, 0, "地形场景与 TileSet 归地图档，不混进直接档")
	assert_true(loader._welcome_total > loader._direct_welcome_total, "地图档不是空的")


func test_map_tier_uses_configured_directory() -> void:
	var loader = StartupPreloadConfig.create(
		"res://tests/unit/map_catalog_fixture", AssetCatalog.load_monster_content_catalog())
	loader.total()
	assert_true(loader._paths.has("res://tests/unit/map_catalog_fixture/m37/m37.tscn"),
		"地图档扫描配置目录")
	assert_true(loader._paths.find("res://tests/unit/map_catalog_fixture/m37/m37.tscn") >=
		loader._direct_welcome_total, "配置目录位于地图档")


func test_welcome_monsters_are_not_queued_a_second_time() -> void:
	var catalog: MonsterCatalog = AssetCatalog.monster_manifest.duplicate()
	catalog.entries = [preload("res://content/monsters/species/monster_000/monster_000.monster.gd")]
	assert_true(catalog.load_manifest())
	var loader = StartupPreloadConfig.create(AssetCatalog.map_scene_directory, catalog)
	loader.total()
	var monster: Resource = catalog.monsters[0]
	assert_false(loader._paths.has(monster.scene_path))
	assert_eq(monster.scene.resource_path, monster.scene_path)
	assert_same(monster.scene, monster.scene)
	assert_false(loader._paths.has("res://content/monsters/species/monster_001/monster_001.tscn"))
	assert_true(loader._paths.has("res://content/monsters/mon2/m_b_999_1/m_b_999_1.tscn"))


func test_nested_map_directory_is_not_scanned_twice() -> void:
	var nested_directory: String = "res://game/field/map"
	var loader: StartupPreload = StartupPreloadConfig.create(
		nested_directory, AssetCatalog.load_monster_content_catalog())
	loader.total()
	var nested_paths: Dictionary = {}
	for index: int in loader._paths.size():
		var path: String = loader._paths[index]
		if not path.begins_with(nested_directory + "/"):
			continue
		assert_true(index >= loader._direct_welcome_total, "嵌套目录只进入地图档")
		assert_false(nested_paths.has(path), "嵌套资源不重复")
		nested_paths[path] = true
	assert_false(nested_paths.is_empty(), "测试覆盖实际嵌套资源")


func test_groups_and_extensions_are_supplied_by_caller() -> void:
	var groups: Array[Dictionary] = [
		{"root": "res://tests/unit/map_catalog_fixture", "extensions": PackedStringArray(["tres"])}
	]
	var loader: StartupPreload = StartupPreload.new(groups, [], [])
	assert_eq(loader.total(), 0, "只扫描调用方指定的扩展名")
	groups[0]["extensions"] = PackedStringArray(["tscn"])
	loader = StartupPreload.new(groups, [], [])
	assert_eq(loader.total(), 1, "调用方可指定场景扩展名")
	assert_eq(loader.roots()[0], "res://tests/unit/map_catalog_fixture", "使用调用方目录")
