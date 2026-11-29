extends "res://tests/unit/gut_case.gd"

## `get_resource_summary()` 的数字要跟真实资源走。图集合并后一帧一个精灵、
## `assets/sprite/` 已经不存在；地图场景也改成一个地图一个目录（`map_set/m<id>/m<id>.tscn`）。
## 这两处曾经都恒为 0。

const SpriteIndex = preload("res://engine/data/sprite_index/sprite_index.gd")
const MAP_SCENE_DIR := "res://game/field/map/map_set"


func test_sprites_count_frames_from_the_index() -> void:
	var summary := AssetCatalog.get_resource_summary()
	assert_gt(int(summary.sprites), 1000, "精灵数按帧数统计，不再是 0")
	assert_eq(int(summary.sprites), SpriteIndex.FRAMES.size(), "与精灵帧索引一致")


func test_map_scenes_count_recursively() -> void:
	var summary := AssetCatalog.get_resource_summary()
	var expected := _count_map_scenes(MAP_SCENE_DIR)
	assert_gt(expected, 100, "测试自己的递归计数也要数到地图")
	assert_eq(int(summary.map_scenes), expected, "地图场景递归统计（地块 t*.tscn 不算）")


## 独立于实现的一份递归计数（不用 `ResourcePaths`）：两边一致才说明递归没漏层。
func _count_map_scenes(directory: String) -> int:
	var dir := DirAccess.open(directory)
	if dir == null:
		return 0
	var count := 0
	for file_name: String in dir.get_files():
		if file_name.begins_with("m") and file_name.ends_with(".tscn"):
			count += 1
	for sub: String in dir.get_directories():
		count += _count_map_scenes(directory.path_join(sub))
	return count
