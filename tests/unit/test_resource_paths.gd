extends "res://tests/unit/gut_case.gd"

## 导出包里的 `res://` 目录给的是 `<原名>.remap`（文本资源）与 `<原名>.import`（导入资源），
## 按扩展名扫描前必须还原逻辑名，否则导出 exe 启动时报
## `Gameplay object tree is empty: res://content/monsters`（2026-11-29 实测）。

const ResourcePaths = preload("res://engine/data/resource_paths/resource_paths.gd")


func test_exported_names_resolve_back_to_the_original_path() -> void:
	assert_eq(ResourcePaths.logical_file_name("m_b_000_1.tres.remap"), "m_b_000_1.tres",
		"文本资源还原成 .tres")
	assert_eq(ResourcePaths.logical_file_name("01_title.ogg.import"), "01_title.ogg",
		"导入资源还原成 .ogg")
	assert_eq(ResourcePaths.logical_file_name("monster_definition.gd.uid"), "",
		".uid 侧车文件不算资源")


func test_a_gameplay_object_directory_lists_its_tres() -> void:
	var names := ResourcePaths.list_files("res://content/monsters/mon2/m_b_000_1")
	assert_true(names.has("m_b_000_1.tres"), "对象目录里的 .tres 能被列出")
	assert_false(names.has("m_b_000_1.webp.import"), "导入副作用文件不混进逻辑名表")
