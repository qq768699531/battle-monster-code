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
	menu.bind(menu_fixture_story(progress), assets.load_gameplay_catalog(), null)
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
	assert_eq(menu.story_runtime.progress["monsters"].size(), 0, "确认后删除成员")
	await wait_seconds(0.5)
	assert_false(menu.party_discard_open, "关闭确认框")


func test_party_discard_separates_party_rejection_from_corrupt_order() -> void:
	var menu: Control = MenuScene.instantiate()
	add_child_autofree(menu)
	var progress: Dictionary = Story.initial_progress(0, 2)
	progress["monsters"] = [{"species": 1, "level": 2, "brainCurrent": 0,
		"brainLimit": 99, "nickname": 0, "nativeArguments": [1, 5, 0, -1, 0]}]
	progress["partyOrder"] = [0]
	menu.bind(menu_fixture_story(progress), get_node("/root/AssetCatalog").load_gameplay_catalog(), null)
	menu.selected_tab = 2
	menu.selected_party_member_index = 0
	menu.open_party_discard()
	assert_eq([menu.party_discard_open, menu.notice], [false, "请先让成员离开队伍，再丢弃。"],
		"出战成员是可显示的业务拒绝")
	menu.notice = ""
	menu.story_runtime.progress["partyOrder"] = [0, 0]
	menu.story_runtime.progress["monsters"].append(menu.story_runtime.progress["monsters"][0].duplicate(true))
	menu.selected_party_member_index = 1
	menu.open_party_discard()
	assert_eq([menu.party_discard_open, menu.notice, menu.story_runtime.progress["monsters"].size()],
		[false, "", 2], "队伍记录损坏原生报错，不写画面提示也不删除")
	assert_push_error("出战队伍记录无效")


func test_party_join_separates_native_rejection_from_corrupt_hero_level() -> void:
	var menu: Control = MenuScene.instantiate()
	add_child_autofree(menu)
	var progress: Dictionary = Story.initial_progress(0, 2)
	var member: Dictionary = {"species": 1, "level": 2, "brainCurrent": 0,
		"brainLimit": 99, "nickname": 0, "nativeArguments": [1, 5, 0, -1, 0]}
	progress["monsters"] = [member, member.duplicate(true), member.duplicate(true),
		member.duplicate(true)]
	progress["partyOrder"] = [0, 1, 2]
	menu.bind(menu_fixture_story(progress), get_node("/root/AssetCatalog").load_gameplay_catalog(), null)
	menu.selected_tab = 2
	menu.selected_party_member_index = 3
	assert_false(menu.join_selected_party_member())
	assert_ne(menu.notice, "", "队伍已满是原生 msg 提示")
	menu.notice = ""
	menu.story_runtime.progress["partyOrder"] = []
	menu.story_runtime.progress["parameter"] = {"level": "bad"}
	assert_eq([menu.join_selected_party_member(), menu.notice, menu.story_runtime.progress.partyOrder],
		[false, "", []], "主角等级损坏原生报错，不写画面提示也不改队伍")
	assert_push_error("主角等级记录不可用")


func test_item_discard_resolves_cell_from_item_id() -> void:
	var menu: Control = MenuScene.instantiate()
	add_child_autofree(menu)
	var catalog: GameplayData = AssetCatalog.load_gameplay_catalog()
	menu.bind(menu_fixture_story(Story.initial_progress(0, 2)), catalog, null)
	var item: ItemDefinition = catalog.item(1003)
	menu.item_discard_item = {"id": item.id, "quantity": 2}
	menu.item_discard_open = true
	var page: Control = menu.get_node("item_discard")
	page.render()
	assert_eq(page._frame_texture, SlotFrames.FILLED)
	assert_eq(page._grade_color, SlotGrade.of(item.grade_index, false))
