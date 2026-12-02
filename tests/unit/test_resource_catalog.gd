extends "res://tests/unit/gut_case.gd"

const ResourceCatalog = preload("res://engine/data/resource_catalog/resource_catalog.gd")


func test_gameplay_tables_are_supplied_by_content() -> void:
	var catalog := ResourceCatalog.new()
	catalog.gameplay_object_dirs = AssetCatalog.gameplay_object_dirs.duplicate()
	catalog.gameplay_table_files = AssetCatalog.gameplay_table_files.duplicate()
	catalog.gameplay_table_files["items"] = "res://tests/unit/gameplay_catalog_fixture.tres"
	var data: GameplayData = catalog.load_gameplay_catalog()
	assert_not_null(data, "按配置加载玩法表")
	if data != null:
		assert_eq(data.items.size(), 1, "使用替换后的道具表")
		assert_eq(data.items[0].id, 987654, "替换表的记录保留")
		assert_eq(catalog.load_gameplay_catalog(), data, "重复加载使用同一份缓存")
	catalog.free()


func test_missing_gameplay_configuration_is_reported() -> void:
	var catalog := ResourceCatalog.new()
	assert_null(catalog.load_gameplay_catalog(), "缺少内容配置时不能返回空表")
	assert_push_error("Gameplay object directory is not configured: monsters")
	catalog.free()
	var catalog_without_tables := ResourceCatalog.new()
	catalog_without_tables.gameplay_object_dirs = AssetCatalog.gameplay_object_dirs.duplicate()
	assert_null(catalog_without_tables.load_gameplay_catalog(), "缺少玩法表配置时不能返回部分数据")
	assert_push_error("Gameplay table is not configured: passives")
	catalog_without_tables.free()
