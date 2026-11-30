extends "res://tests/unit/gut_case.gd"

## 世界地图窗口的打开路径：`open()` 先让画布装好节点表，再标页脚，最后 `show()`＋`open_window()`。
## 曾经页脚调用已被换掉的 `footer.configure()`（现为 `configure_option`），GDScript 在标页脚时
## 抛 Invalid call 直接中断 `open()`，窗口永远不会出现。

const WorldMapScene = preload("res://game/menu/world_map/world_map.tscn")
const WorldMapData = preload("res://game/menu/world_map/world-map.tres")

var _window: Control


func before_each() -> void:
	super()
	_window = WorldMapScene.instantiate()
	add_child_autofree(_window)


func test_open_shows_the_window_and_labels_the_footers() -> void:
	var map_id := int(WorldMapData.nodes.keys()[0])
	assert_true(_window.open(AssetCatalog, WorldMapData, map_id, {}, {}), "世界地图窗能打开")
	assert_true(_window.visible, "打开后窗口要露出来")
	assert_not_null(_window.get_node("Window/Content/Body/FooterOk/Accept/Icon").texture, "页脚 OK 图标已标")
	assert_not_null(_window.get_node("Window/Content/Body/FooterBack/Back/Icon").texture, "页脚 BACK 图标已标")
