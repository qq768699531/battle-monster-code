extends "res://tests/unit/gut_case.gd"

## PARTY 丢弃：动作菜单选「丢弃」后开确认框，确认「是」删除非出战成员。

const MenuScene = preload("res://game/menu/screen/menu/menu.tscn")
const Story = preload("res://game/field/runtime/story_runtime/story.gd")


func test_party_discard_opens_and_removes_member() -> void:
	var assets := get_node("/root/AssetCatalog")
	var menu: Control = MenuScene.instantiate()
	add_child_autofree(menu)
	var progress: Dictionary = Story.initial_progress(0, 2)
	progress["monsters"] = [{"species": 1, "level": 2, "brainCurrent": 0,
		"brainLimit": 99, "nickname": 0, "nativeArguments": [1, 5, 0, -1, 0]}]
	progress["partyOrder"] = []
	progress["monsterCapacity"] = 6
	menu.bind(progress, assets.load_gameplay_catalog(), null)
	menu.selected_tab = 2
	menu.party_navigation_open = true
	menu.selected_party_member_index = 0
	menu._render_content()
	menu.party_actions_open = true
	menu._render_content()
	var actions: Control = menu.get_node("party/ActionAnchor/Actions")
	actions.present()
	actions._select(3)
	actions._select(3)
	assert_true(menu.party_discard_open, "动作菜单「丢弃」打开确认框")
	var page: Control = menu.get_node("party_discard")
	var window: Control = page.get_node("Window")
	assert_true(window.visible, "确认窗口可见")
	window.stop_transition()
	assert_true(menu.selected_party_discard == 1, "默认落在否")
	page.selected = 0
	page.confirm()
	assert_eq(menu.story_progress["monsters"].size(), 0, "确认后删除成员")
	await wait_seconds(0.5)
	assert_false(menu.party_discard_open, "关闭确认框")
