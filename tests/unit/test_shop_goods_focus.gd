extends "res://tests/unit/gut_case.gd"

## 商店买/卖页的进入焦点：与菜单物品栏一致，先落在类型选择（页签行），
## 按 ↓ 才进具体栏位；←/→ 在页签行换货架组。

const ShopScene = preload("res://game/field/shops/shop_goods/shop_goods.tscn")
const TypedItemGrid = preload("res://engine/ui/typed_item_grid/typed_item_grid.gd")
const MessageStack = preload("res://engine/ui/message_stack/message_stack.gd")


class FakeStory extends RefCounted:
	var progress: Dictionary

	func _init() -> void:
		# 97 号地图的装备店有两档（装备组 1、技能书组 3），货架来自当日库存。
		progress = {"mapId": 97, "inventory": {}, "parameter": {"moneyBalance": 500},
			"islandStock": {"equipment": [2000, 2002], "books": [4000, 4001]}}


class NoticeCapture extends Control:
	var messages: Array[String] = []

	func push(_icon: int, text: String) -> void:
		messages.append(text)


func _opened() -> Control:
	var page: Control = ShopScene.instantiate()
	get_tree().root.add_child(page)
	page.call("present", FakeStory.new(), get_node("/root/AssetCatalog"), 0, 1)
	# 开窗动画期间页面会先吃掉按键（原生同理），等它放完再测焦点。
	for _index in range(60):
		if not page.window.is_transitioning():
			break
		await get_tree().process_frame
	return page


func test_item_shop_body_has_two_pixels_inside_both_borders() -> void:
	var page: Control = ShopScene.instantiate()
	add_child_autofree(page)
	page.present(FakeStory.new(), AssetCatalog, page.BUY, 0)
	page.window.advance_transition(0.3)
	var tab: Rect2 = page._typed_grid.tabs[0].get_global_rect()
	var detail: Rect2 = page.body.detail.get_global_rect()
	var frame: Rect2 = page.window.get_global_rect()
	# Box4 上沿 3 像素，页脚和下沿合计 15 像素，正文上下各有 1 像素灰框。
	assert_eq(tab.position.y - (frame.position.y + 3 + page.window.header_height + 1), 2.0)
	assert_eq(frame.end.y - 15 - 1 - detail.end.y, 2.0)
	assert_eq(frame.position.y + 51 - tab.end.y, 1.0)


func test_book_tab_changes_visible_rows_without_shrinking_the_bag() -> void:
	for mode in [0, 1]:
		var page: Control = ShopScene.instantiate()
		add_child_autofree(page)
		var story := FakeStory.new()
		story.progress.inventory = {"2000": 1, "4000": 1}
		story.progress.itemCapacity = [72, 72, 72, 72, 72, 72]
		page.present(story, AssetCatalog, mode, 1)
		page.window.advance_transition(0.3)
		var grid: Control = page._typed_grid
		# Field_Item_DrawList:274–290，装备三行，技能书两行，切回装备恢复三行。
		for step in range(3):
			if step > 0:
				page.handle_key("ArrowRight")
			var books := step == 1
			assert_eq(page.group_code(), 3 if books else 1)
			assert_eq(grid.first_index(), 0)
			if mode == page.BUY:
				assert_eq(page.capacity, 12 if books else 18)
				continue
			assert_eq(page.capacity, 72, "缩短可见列表不能缩减背包容量")
			page.handle_key("ArrowDown")
			page.handle_key("ArrowDown")
			assert_eq(grid.cursor(), 6)
			assert_eq(grid.first_index(), 0)
			page.handle_key("ArrowDown")
			assert_eq(grid.cursor(), 12)
			assert_eq(grid.first_index(), 6 if books else 0, "第 13 格仅在技能书页触发滚动")
			page.handle_key("Escape")
		page.hide()


func test_shop_page_opens_on_the_type_tabs() -> void:
	var page: Control = await _opened()
	var grid: Control = page.get_node("Window/Bounds/Content/Layout/Body/Grid")
	assert_eq(int(grid.zone), 0, "进页焦点在类型选择上")
	assert_eq(int(grid.category), 0, "默认第一档（装备）")
	assert_false(bool(grid.slot_grid.focus_enabled), "还没进栏位，格子不画选中框")
	page.free()


func test_shop_grid_owns_selection_through_refresh_and_cancel() -> void:
	var page: Control = await _opened()
	var grid: Control = page._typed_grid
	page._story.progress.parameter.moneyBalance = 999999
	page.handle_key("ArrowDown")
	grid.cell(1).pressed.emit()
	assert_eq(page.selected_id(), 2002)
	assert_false(page._input_blocked(), "第一次点击只选中")
	for redraw: int in range(3):
		page._refresh()
	assert_eq([grid.cursor(), grid.first_index(), page.selected_id()], [1, 0, 2002])
	grid.cell(1).pressed.emit()
	assert_true(page._input_blocked(), "再次点击打开数量窗")
	grid.cell(0).pressed.emit()
	assert_eq(page.selected_id(), 2002, "数量窗阻断底层点击")
	await wait_seconds(0.3)
	page.handle_key("Escape")
	await wait_seconds(0.3)
	assert_false(page._input_blocked())
	assert_eq(page.selected_id(), 2002)
	page.handle_key("Escape")
	page.handle_key("ArrowRight")
	assert_eq([grid.category, grid.cursor(), page.selected_id()], [1, 0, 4000])
	page.free()


func test_shop_frame_keeps_count_and_money() -> void:
	var page: Control = await _opened()
	var frame: Control = page.body.get_node("ListFrame")
	assert_true(frame._count.visible)
	assert_true(frame._right_content.visible)
	var count: Node = frame._count.get_child(0)
	assert_eq(count.get_child_count(), 4, "商店显示 2/18")
	var offsets: Array[int] = []
	for glyph: Control in count.get_children():
		if glyph.visible:
			var image: TextureRect = glyph.get_child(0)
			var atlas: AtlasTexture = image.texture
			offsets.append(int(atlas.region.position.x))
	assert_eq(offsets, [9, 57, 6, 45], "计数须来自当前货架与容量")
	var amount: Control = frame._right_content._number
	assert_eq(amount.get_child(0).get_child_count(), 3, "金币余额 500 保持显示")
	page.free()


func test_shop_uses_catalog_shelf_configuration() -> void:
	var original: Resource = AssetCatalog.shop_tables
	var custom := ShopTable.new()
	custom.stocks = {1: {97: [2004]}}
	AssetCatalog.shop_tables = custom
	var page: Control = await _opened()
	assert_eq(page.selected_id(), 2004)
	AssetCatalog.shop_tables = original
	page.free()


func test_missing_catalog_shelf_is_reported() -> void:
	var original: Resource = AssetCatalog.shop_tables
	var previous: Node = MessageStack.active
	var notices: NoticeCapture = NoticeCapture.new()
	MessageStack.active = notices
	AssetCatalog.shop_tables = null
	var page: Control = await _opened()
	assert_push_error("野外商店：资源目录未提供有效货架表")
	assert_true(notices.messages.is_empty(), "技术错误不能进入游戏画面的消息栈")
	AssetCatalog.shop_tables = original
	MessageStack.active = previous
	notices.free()
	page.free()


func test_down_enters_the_shelf_and_left_right_reach_the_other_type() -> void:
	var page: Control = await _opened()
	var grid: Control = page.get_node("Window/Bounds/Content/Layout/Body/Grid")
	assert_true(page.call("handle_key", "ArrowDown"), "↓ 归页面处理")
	assert_eq(int(grid.zone), 1, "↓ 进入具体栏位")
	assert_true(bool(grid.slot_grid.focus_enabled), "进栏位后格子才画选中框")
	# 回到页签行再换档（原生里页签行才是换档的地方）。
	page.call("handle_key", "Escape")
	assert_eq(int(grid.zone), 0, "Esc 回到页签行")
	assert_true(page.call("handle_key", "ArrowRight"), "→ 归页面处理")
	assert_eq(int(grid.category), 1, "→ 换到第二档（技能书）")
	page.free()


func test_island_skill_book_description_uses_shared_item_description() -> void:
	var page: Control = await _opened()
	page.call("handle_key", "ArrowRight")
	var record: ItemDefinition = AssetCatalog.load_gameplay_catalog().item(4000)
	var expected := AssetCatalog.text_message("common/item_skill.dat",
		record.result_description_record)
	var detail: Control = page.get_node("Window/Bounds/Content/Layout/Body/Detail")
	var displayed := ""
	for line: Node in detail.get_node("Lines").get_children():
		if line.get("visible"):
			displayed += str(line.get("text"))
	assert_eq(displayed, expected, "未知岛技能书说明从技能书文本表显示")
	page.free()


## 类型选择的光标呼吸：焦点在页签行时选中页签呼吸，进栏位后停。
func test_type_row_breathes_only_while_the_type_tabs_have_focus() -> void:
	var page: Control = await _opened()
	var tab: Control = page.get_node("Window/Bounds/Content/Layout/Body/Tab0")
	assert_true(bool(tab.call("is_breathing")), "进页焦点在类型选择上，选中的页签呼吸")
	page.call("handle_key", "ArrowDown")
	assert_false(bool(tab.call("is_breathing")), "进栏位后页签不再呼吸")
	page.call("handle_key", "Escape")
	assert_true(bool(tab.call("is_breathing")), "回到类型选择重新呼吸")
	page.free()


## 同一时刻只有一层在呼吸：进页在类型行（页签呼吸、格子不呼吸），↓ 进栏位后反过来。
func test_only_the_focused_layer_breathes() -> void:
	var page: Control = await _opened()
	var grid: Control = page.get_node("Window/Bounds/Content/Layout/Body/Grid")
	var tab: Control = page.get_node("Window/Bounds/Content/Layout/Body/Tab0")
	var cell: Control = grid.slot_grid.cell(0)
	assert_true(bool(tab.call("is_breathing")), "进页：类型页签呼吸")
	assert_false(_cell_breathing(cell), "进页：物品格没有焦点，不呼吸")
	page.call("handle_key", "ArrowDown")
	assert_false(bool(tab.call("is_breathing")), "进栏位：类型页签停止呼吸")
	assert_true(_cell_breathing(cell), "进栏位：选中格开始呼吸")
	page.free()


## 物品格的呼吸就是格底材质的 `focused` 开关。
func _cell_breathing(cell: Control) -> bool:
	return bool((cell.frame_view.material as ShaderMaterial).get_shader_parameter("focused"))


## 点页签与菜单物品栏一致：换到该档并把焦点放回类型选择。
func test_clicking_a_tab_returns_to_the_type_row() -> void:
	var page: Control = await _opened()
	var grid: Control = page.get_node("Window/Bounds/Content/Layout/Body/Grid")
	page.call("handle_key", "ArrowDown")
	assert_eq(int(grid.zone), 1, "先进栏位")
	var tab: Button = page.get_node("Window/Bounds/Content/Layout/Body/Tab1")
	tab.pressed.emit()
	assert_eq(int(grid.zone), 0, "点页签把焦点放回类型选择")
	assert_eq(int(grid.category), 1, "并换到该档")
	page.free()


func test_trade_confirmation_separates_parent_footer_from_box2_actions() -> void:
	var page := await _opened()
	var window: Control = page.window
	var dialog: Control = page.get_node("Select")
	var frame: Control = dialog.get_node("Window").window
	var slots := [window.FooterSlot.LEFT, window.FooterSlot.RIGHT]
	for slot in slots:
		assert_false(window.footer_available(slot))
	page._story.progress.parameter.moneyBalance = 999999
	page.handle_key("ArrowDown")
	page.handle_key("Enter")
	frame.advance_transition(1.0)
	await get_tree().process_frame
	assert_true(dialog.visible)
	for slot in slots:
		assert_true(window.footer_available(slot), "双键画在底层商品页")
		assert_false(frame.footer_available(slot), "数量框没有页脚")
	_tap_footer(window, window.FooterSlot.LEFT)
	assert_eq(dialog.step, 1)
	_tap_footer(window, window.FooterSlot.RIGHT, true)
	assert_eq(dialog.step, 0)
	_tap_footer(window, window.FooterSlot.RIGHT)
	assert_false(window.is_transitioning())
	frame.advance_transition(1.0)
	await get_tree().process_frame
	assert_false(dialog.visible)
	for slot in slots:
		assert_false(window.footer_available(slot))
	page.free()


func test_shop_page_opens_quantity_dialog_for_selected_item() -> void:
	var page := await _opened()
	page._story.progress.parameter.moneyBalance = 999999
	page.handle_key("ArrowDown")
	page.handle_key("ArrowRight")
	page.handle_key("Enter")
	var dialog := page.get_node("Select")
	assert_true(dialog.visible)
	assert_eq(page.selected_id(), 2002)
	assert_eq(dialog.maximum, mini(99, page.max_quantity()))
	page.free()
