extends "res://tests/unit/gut_case.gd"

const StartupPreload = preload("res://engine/data/startup_preload/startup_preload.gd")
const StartupPreloadConfig = preload("res://game/prime/entry/startup_preload_config.gd")


func test_nested_map_directory_is_not_scanned_twice() -> void:
	var nested_directory := "res://game/field/map"
	var loader = StartupPreloadConfig.create(nested_directory, AssetCatalog.load_monster_content_catalog())
	loader.total()
	var nested_paths := {}
	for index in loader._paths.size():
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
	var loader = StartupPreload.new(groups, [], [])
	assert_eq(loader.total(), 0, "只扫描调用方指定的扩展名")
	groups[0]["extensions"] = PackedStringArray(["tscn"])
	loader = StartupPreload.new(groups, [], [])
	assert_eq(loader.total(), 1, "调用方可指定场景扩展名")
	assert_eq(loader.roots()[0], "res://tests/unit/map_catalog_fixture", "使用调用方目录")
