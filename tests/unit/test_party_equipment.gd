extends "res://tests/unit/gut_case.gd"

## 部件装备页的节点查找不依赖 scene-unique 名字：导出包里 `%Grid` 这类写法会解析不到，
## 页面统一走 `$Window/Bounds/Content/...` 显式路径。

const PageScene = preload("res://game/menu/party/party_equipment/party_equipment.tscn")


func test_nodes_resolve_by_explicit_path() -> void:
	var host := Control.new()
	add_child_autofree(host)
	var page: Control = PageScene.instantiate() as Control
	host.add_child(page)
	for node_name: String in ["Grid", "Count", "Money", "Scrollbar", "DetailFrame"]:
		assert_not_null(page.get_node("Window/Bounds/Content/Layout/Body/" + node_name), node_name)
	assert_eq(page.get_node("Window/Bounds/Content/Layout/Body/Grid").get_child_count(), 18, "18 个装备格")