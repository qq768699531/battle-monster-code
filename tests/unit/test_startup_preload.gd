extends "res://tests/unit/gut_case.gd"

const StartupPreload = preload("res://engine/data/startup_preload/startup_preload.gd")

## 预载清单只扫目录、不 load 资源，所以整份构建可以在用例里跑。
## 回归点：`game/field` 递归包含 `map_set`，地图又有自己的地图档；两边都扫的话
## 274 个地形场景会进清单两次（清单 1333 项里只有 1059 个唯一资源）。

func test_each_resource_appears_once() -> void:
	var loader = StartupPreload.new(AssetCatalog.map_scene_directory)
	var total: int = loader.total()
	var paths: PackedStringArray = loader._paths
	var unique := {}
	for path: String in paths:
		unique[path] = true
	assert_eq(paths.size(), total, "清单长度与 total 一致")
	assert_eq(unique.size(), paths.size(), "同一份资源只进清单一次")
	assert_eq(loader.roots()[0], "res://engine", "首组仍是共用 UI 组件")
	assert_eq(loader.roots()[-1], "res://content/monsters", "末组仍是怪物 ANI")


func test_map_terrain_belongs_to_the_map_tier() -> void:
	var loader = StartupPreload.new(AssetCatalog.map_scene_directory)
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
	var loader = StartupPreload.new("res://tests/unit/map_catalog_fixture")
	loader.total()
	assert_true(loader._paths.has("res://tests/unit/map_catalog_fixture/m37/m37.tscn"),
		"地图档扫描配置目录")
	assert_true(loader._paths.find("res://tests/unit/map_catalog_fixture/m37/m37.tscn") >=
		loader._direct_welcome_total, "配置目录位于地图档")
