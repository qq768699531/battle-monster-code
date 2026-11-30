extends "res://tests/unit/gut_case.gd"

## 菜单顶部页签是 `menu_tab.tscn` 的 6 个实例，显示哪一格由组件里的 `Tab` 枚举决定
## （枚举顺序＝原生图集格序：状态、道具、队伍、任务、网络、选项）。

const MenuScene = preload("res://game/menu/screen/menu/menu.tscn")


func test_tabs_are_instances_with_enum() -> void:
	var view: Control = MenuScene.instantiate()
	add_child_autofree(view)
	await get_tree().process_frame
	var tabs: Array = []
	for index in range(6):
		var tab: MenuTab = view.get_node("Tab%d" % index) as MenuTab
		tabs.append(int(tab.tab))
	assert_eq(tabs, [0, 1, 2, 3, 5, 4], "六个页签各用枚举指向自己的图集格（网络在选项前）")
	var first: MenuTab = view.get_node("Tab0") as MenuTab
	assert_true(first.get_node("Breath").is_playing(), "页签组件自带亮度呼吸动画")
