extends "res://tests/unit/gut_case.gd"

const StartupPreload = preload("res://engine/data/startup_preload/startup_preload.gd")


func test_nested_map_directory_is_not_scanned_twice() -> void:
	var nested_directory := "res://game/field/map"
	var loader = StartupPreload.new(nested_directory)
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
