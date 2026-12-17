extends "res://tests/unit/gut_case.gd"

## 道具使用／合成的二级选择：原生 `Menu_Item_mPaint` 在 quest_layer 9／10 开独立窗口，
## 重制里窗口正文直接实例化 `party.tscn`，与 PARTY 页同一份页面／脚本、同一套坐标，
## 不裁剪立绘与格位；开／关走 `WindowTransition` 相位动画，屏幕上只剩这一个窗口。

const MenuScene = preload("res://game/menu/screen/menu/menu.tscn")
const WindowScript = preload("res://game/menu/item/item_target/item_target_window.gd")
const PartyScript = preload("res://game/menu/party/party.gd")
const Fixtures = preload("res://tests/unit/gameplay_fixtures.gd")


class TitleWindow extends Control:
	var title := ""
	var requests: int = 0

	func set_title(value: String) -> void:
		title = value

	func open_window() -> void:
		requests += 1

	func close_window() -> void:
		requests += 1


func _assert_refresh_only(menu: Control, target: Control) -> void:
	var original: Control = target.window
	var probe: TitleWindow = TitleWindow.new()
	target.window = probe
	for pass_index: int in range(3):
		menu._render_content()
	target.window = original
	assert_eq(probe.requests, 0, "刷新不请求开关窗口")
	probe.free()


func test_open_refreshes_title() -> void:
	var target = WindowScript.new()
	autofree(target)
	var window := TitleWindow.new()
	autofree(window)
	target.window = window
	window.title = "stale"
	target.open_target()
	assert_eq(window.title, AssetCatalog.text_message(Msg.SOURCE, Msg.Id.ITEM_TARGET_TITLE))


func test_item_target_opens_as_single_window() -> void:
	var menu: Control = MenuScene.instantiate()
	menu.story_runtime = menu_fixture_story(MenuFixtureStory.initial_progress(0, 2))
	get_tree().root.add_child(menu)
	await get_tree().process_frame
	await get_tree().process_frame
	var window: Control = menu.get_node("item_target")
	var win: Control = window.get_node("Window")
	var window_party: Control = win.get_node("Bounds/Content/Layout/Body/Party")
	var menu_party: Control = menu.get_node("party")
	menu.story_runtime.progress = {"monsters": [{"nativeArguments": [49, 5, 0, -1, 0],
		"nickname": 0, "hp": 5, "sp": 5}], "partyOrder": [0], "monsterCapacity": 6, "itemCapacity": [72, 72, 72, 72, 72, 72],
		"parameter": {}, "guildCode": 99, "inventory": {}}
	menu.gameplay_catalog = Fixtures.data({"monsters": [{"id": 49, "kind": 0, "name_record": "item_mon.group.49.name",
		"attribute_group": 3, "attribute_entry": 0,
		"ability_inputs": [14, 13, 12, 11, 17, 16],
		"attribute_inputs": [16, 4, 22, 2, 11, 2]}]})
	assert_eq(window.get_script(), WindowScript, "二级选择继承 WindowTransition")
	assert_eq(win.window_size, Vector2i(228, 214), "原生 Menu_Monster_DrawList 窗宽高")
	assert_false(window.visible, "初始不显示")
	assert_eq(window_party.get_script(), PartyScript, "正文复用 party.gd，不另写一套")
	assert_ne(window_party, menu_party, "窗口自带独立实例")
	menu.selected_tab = MenuModel.Tab.ITEMS
	menu.begin_item_target({"id": 1031})
	_assert_refresh_only(menu, window)
	assert_true(window.visible, "进入二级选择时开窗")
	await wait_seconds(0.3)
	assert_eq(win.phase, 4, "开窗动画到稳态相位")
	assert_false(menu.get_node("Frame").visible, "菜单窗框收起，只剩二级选择窗")
	assert_false(menu_party.visible, "菜单里的队伍页同时收起")
	# 与 PARTY 页一致：立绘与六个精灵格位都要画出来，不能裁剪。
	assert_true(window_party.visible, "窗口内的队伍页已挂上")
	assert_true(window_party.get_node("Portrait").visible, "精灵立绘显示")
	assert_true(window_party.get_node("Portrait/StatusPortraitLayers/Monster").visible,
		"窗口内那份 party 的立绘已 present")
	var slots: Control = window_party.get_node("Grid")
	for index in range(6):
		assert_true(slots.cell(index).visible, "第 %d 个精灵格位显示" % index)
	assert_true(window_party.get_node("Monster/Skills").visible, "被动技能栏显示")
	assert_false(window_party.get_node("Monster/Equipment").visible, "装备栏不同时显示")
	menu.cancel_item_target()
	_assert_refresh_only(menu, window)
	await wait_seconds(0.3)
	assert_false(window.visible, "关窗动画结束后隐藏")
	assert_true(menu.get_node("Frame").visible, "关窗后菜单窗框回来")
	# 回到 PARTY 页时技能与装备栏仍互斥（上一轮的重叠回归），立绘也由 party.gd 自己绘制。
	menu.party_navigation_open = true
	menu.selected_tab = MenuModel.Tab.PARTY
	menu._render_content()
	var monster: Control = menu_party.get_node("Monster")
	assert_true(menu_party.get_node("Portrait/StatusPortraitLayers/Monster").visible,
		"队伍页立绘由 party.gd 自己 present")
	assert_true(monster.get_node("Skills").visible, "队伍页默认显示被动技能")
	assert_false(monster.get_node("Equipment").visible, "队伍页不同时显示装备栏")
	# STATUS 页的立绘也改由自己的 _render_status 驱动。
	menu.selected_tab = MenuModel.Tab.STATUS
	menu.selected_status_page = 0
	menu._render_content()
	assert_true(menu.get_node("status/Portrait/StatusPortraitLayers/Hero").visible,
		"状态页立绘由 status.gd 自己 present")


## 原生 `Menu_Item_mKeyPressed` 的 quest_layer 9：OK 只调 `Ball_stdUseEx`，不改 layer，
## 所以二级窗能连续使用；CLR（-16）才关窗回背包。
func test_item_use_stays_open_until_clear() -> void:
	var viewport := SubViewport.new()
	viewport.size = Vector2i(400, 240)
	add_child_autofree(viewport)
	var menu: Control = MenuScene.instantiate()
	menu.story_runtime = menu_fixture_story(MenuFixtureStory.initial_progress(0, 2))
	viewport.add_child(menu)
	await get_tree().process_frame
	await get_tree().process_frame
	menu.story_runtime.progress = {"monsters": [
		{"nativeArguments": [49, 5, 0, -1, 0], "nickname": 0, "hp": 5, "sp": 5},
		{"nativeArguments": [49, 5, 0, -1, 0], "nickname": 0, "hp": 5, "sp": 5}],
		"partyOrder": [0], "monsterCapacity": 6, "itemCapacity": [72, 72, 72, 72, 72, 72], "inventory": {"1001": 2, "1017": 1},
		"parameter": {}}
	menu.gameplay_catalog = Fixtures.data({
		"items": [
			{"id": 1001, "type": 1, "index": 1, "icon": 1,
				"detail_slots": [0, 0, 0, 0, 0, 0, 30, 0, 0, 0, 0, 0, 0, 0]},
			{"id": 1017, "type": 1, "index": 17, "icon": 1,
				"detail_slots": [0, 0, 0, 0, 0, 0, 0, 0, 100, 0, 0, 0, 0, 0]}],
		"monsters": [{"id": 49, "kind": 0, "name_record": "item_mon.group.49.name", "attribute_group": 3, "attribute_entry": 0,
			"ability_inputs": [14, 13, 12, 11, 17, 16],
			"attribute_inputs": [16, 4, 22, 2, 11, 2]}]})
	menu.selected_tab = MenuModel.Tab.ITEMS
	menu.selected_item_index = 0
	assert_true(menu.use_selected_item(), "进二级选择窗")
	var target: Control = menu._pages.item_target
	target.window.advance_transition(0.075)
	await RenderingServer.frame_post_draw
	assert_lt(target.window.window_rect().size.y, 214.0, "选择页正文随窗展开")
	assert_true((target.window.get_node("Bounds/Content") as Control).clip_contents)
	var target_body: Control = target._party.get_parent()
	var target_body_size: Vector2 = target_body.size
	await wait_seconds(0.3)
	assert_eq(target_body.size, target_body_size, "选择页内容自身布局不随裁切区伸缩")
	var party: Control = target._party
	var frame: Rect2 = target.window.window_rect()
	assert_eq(party.global_position, Vector2(0, -13), "选择页正文保留设计坐标")
	var slots: Array = party.selection_geometry().slots
	for slot: Rect2i in slots:
		assert_true(frame.encloses(Rect2(slot)), "精灵格完整位于窗口内")
	var toggle: Button = party.get_node("Monster").toggle
	assert_true(frame.encloses(toggle.get_global_rect()), "选择页切换按钮位于底栏")
	_click(viewport, toggle.get_global_rect().get_center())
	assert_true(menu.party_equipment_display_open, "选择页切换按钮可点击")
	_click(viewport, toggle.get_global_rect().get_center())
	assert_false(menu.party_equipment_display_open, "选择页切换按钮可恢复")
	_click(viewport, Vector2(slots[1].get_center()))
	assert_eq(menu.selected_party_member_index, 1, "点击窗口内第二只精灵")
	_click(viewport, Vector2(slots[0].get_center()))
	assert_eq(menu.selected_party_member_index, 0, "点击返回第一只精灵")
	assert_true(menu.confirm_item_target(), "第一次 OK 使用成功")
	assert_true(menu.item_target_open, "OK 使用后不关窗")
	assert_eq(int(menu.story_runtime.progress.inventory.get("1001", 0)), 1, "第一次扣掉一个")
	menu._select_party_slot(1)
	assert_true(menu.confirm_item_target(), "换一只精灵继续 OK 使用")
	assert_true(menu.item_target_open, "连续使用后仍停在二级窗")
	assert_eq(int(menu.story_runtime.progress.inventory.get("1001", 0)), 0, "第二次扣掉最后一个")
	# 道具用完后仍停在二级窗；锁定的是进入时的那件道具，不会误用到背包里别的道具。
	menu.confirm_item_target()
	assert_true(menu.item_target_open, "用完仍不自动退出，等 CLR")
	assert_eq(int(menu.story_runtime.progress.inventory.get("1017", 0)), 1, "不会换成别的道具继续用")
	# 与 PARTY 页一致：补齐的空格也能点击选中，只是 OK 什么都不做。
	menu._select_party_slot(5)
	assert_eq(menu.selected_party_member_index, 5, "空位可以选中")
	assert_false(menu.confirm_item_target(), "空位按 OK 不生效")
	assert_true(menu.item_target_open, "空位按 OK 不关窗")
	assert_eq(int(menu.story_runtime.progress.inventory.get("1017", 0)), 1, "空位不会消耗道具")
	menu.cancel_item_target()
	target.window.advance_transition(0.075)
	await RenderingServer.frame_post_draw
	assert_lt(target.window.window_rect().size.y, 214.0, "选择页正文随窗收缩")
	await wait_seconds(0.3)
	assert_false(menu.get_node("item_target").visible, "CLR 后关窗")
	assert_true(menu.get_node("Frame").visible, "关窗后菜单窗框回来")
	menu.selected_tab = MenuModel.Tab.PARTY
	menu.selected_party_member_index = 0
	menu.open_party_detail()
	var detail: Control = menu._pages.party_detail
	detail.window.advance_transition(0.075)
	await RenderingServer.frame_post_draw
	assert_lt(detail.window.window_rect().size.y, 199.0, "详细情报随窗展开")
	assert_true((detail.window.get_node("Bounds/Content") as Control).clip_contents)
	var detail_body: Control = detail.monster.get_parent()
	var detail_body_size: Vector2 = detail_body.size
	await wait_seconds(0.3)
	assert_eq(detail_body.size, detail_body_size, "详细情报内部布局不随裁切区伸缩")
	assert_true(menu.party_details_open, "打开详细情报")
	assert_eq(detail.monster.global_position, Vector2.ZERO, "详细情报正文保留设计坐标")
	assert_true(detail.window.window_rect().encloses(detail._caption.get_global_rect()),
		"详细情报标题完整位于窗口内")
	var detail_toggle: Button = detail.monster.toggle
	assert_true(detail.window.window_rect().encloses(detail_toggle.get_global_rect()),
		"详细情报切换按钮位于窗口内")
	_click(viewport, detail_toggle.get_global_rect().get_center())
	assert_true(menu.party_equipment_display_open, "详细情报切换按钮可点击")
	detail.handle_key("Escape")
	detail.window.advance_transition(0.075)
	await RenderingServer.frame_post_draw
	assert_lt(detail.window.window_rect().size.y, 199.0, "详细情报随窗收缩")
	await wait_seconds(0.3)
	assert_false(menu.party_details_open, "详细情报可返回")
	menu.queue_free()
	await get_tree().process_frame


func _click(viewport: SubViewport, point: Vector2) -> void:
	var motion := InputEventMouseMotion.new()
	motion.position = point
	viewport.push_input(motion, true)
	for pressed in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.position = point
		event.pressed = pressed
		viewport.push_input(event, true)
