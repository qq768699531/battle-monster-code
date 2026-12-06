extends "res://tests/unit/gut_case.gd"

## PARTY 丢弃：动作菜单选「丢弃」后开确认框，确认「是」删除非出战成员。

const MenuScene = preload("res://game/menu/screen/menu/menu.tscn")
const Story = preload("res://game/field/runtime/story_runtime/story.gd")
const SlotFrames = preload("res://game/menu/party/slot_frames/slot_frames.gd")
const SlotGrade = preload("res://game/menu/party/slot_grade/slot_grade.gd")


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
	assert_eq(page._grade_color, menu._party_grade_color(progress.monsters[0]),
		"丢弃框应使用队伍列表的精灵稀有度颜色")
	var window: Control = page.get_node("Window")
	assert_true(window.visible, "确认窗口可见")
	window.stop_transition()
	assert_true(menu.selected_party_discard == 1, "默认落在否")
	page.selected = 0
	page.confirm()
	assert_eq(menu.story_progress["monsters"].size(), 0, "确认后删除成员")
	await wait_seconds(0.5)
	assert_false(menu.party_discard_open, "关闭确认框")


func test_item_discard_resolves_cell_from_item_id() -> void:
	var menu: Control = MenuScene.instantiate()
	add_child_autofree(menu)
	var catalog: GameplayData = AssetCatalog.load_gameplay_catalog()
	menu.bind(Story.initial_progress(0, 2), catalog, null)
	var item: ItemDefinition = catalog.item(1003)
	menu.item_discard_item = {"id": item.id, "quantity": 2}
	menu.item_discard_open = true
	var page: Control = menu.get_node("item_discard")
	page.render()
	assert_eq(page._frame_texture, SlotFrames.FILLED)
	assert_eq(page._grade_color, SlotGrade.of(item.grade_index, false))
