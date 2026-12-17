extends "res://tests/unit/gut_case.gd"

## PARTY 页：鼠标第一次点精灵只移光标，再次点当前格才打开动作菜单。

const MenuScene = preload("res://game/menu/screen/menu/menu.tscn")
const Story = preload("res://game/field/runtime/story_runtime/story.gd")


func test_party_second_click_opens_actions() -> void:
	var assets := get_node("/root/AssetCatalog")
	var menu: Control = MenuScene.instantiate()
	add_child_autofree(menu)
	var progress: Dictionary = Story.initial_progress(0, 2)
	progress["monsters"] = [{"species": 1, "level": 2, "brainCurrent": 0,
		"brainLimit": 99, "nickname": 0, "nativeArguments": [1, 5, 0, -1, 0]},
		{"species": 2, "level": 2, "brainCurrent": 0,
		"brainLimit": 99, "nickname": 0, "nativeArguments": [2, 5, 0, -1, 0]}]
	progress["partyOrder"] = [0, 1]
	progress["monsterCapacity"] = 6
	menu.bind(menu_fixture_story(progress), assets.load_gameplay_catalog(), null)
	menu.party_navigation_open = true
	menu.selected_tab = 2
	menu._render_content()
	var grid: Control = menu.get_node("party/Grid")
	grid._on_cell_pressed(1)
	assert_false(menu.party_actions_open, "第一次点击只切光标")
	grid._on_cell_pressed(1)
	assert_true(menu.party_actions_open, "再次点击打开动作菜单")
	menu.press("ArrowDown")
	grid._on_cell_pressed(0)
	for redraw: int in range(3):
		menu._render_content()
	assert_eq([menu.selected_party_member_index, menu.selected_party_action], [1, 1])
	menu.press("Escape")
	assert_false(menu.party_actions_open)
	assert_eq(menu.selected_party_member_index, 1)
