extends "res://tests/unit/gut_case.gd"

## 原生 `Field_Item_DrawSelect:60-62`：窗高 = 常量表[n2] + 33（丢弃 81、买／卖 93；
## 常量表 48／60／60 见 `libjconvertor.so` 0x98A30+80..104 的实测）；
## 买／卖在道具行与正文之间多 12 px 价格行，金额 = 单价 × 数量（`:117-138`）。

const ShopSelectScene = preload("res://game/field/shops/shop_select/shop_select.tscn")
const ConfirmLayout = preload("res://engine/ui/confirm_layout/confirm_layout.gd")
const ItemSelect = preload("res://game/menu/item/item_select/item_select.gd")
const SlotFrames = preload("res://game/menu/party/slot_frames/slot_frames.gd")
const SlotGrade = preload("res://game/menu/party/slot_grade/slot_grade.gd")


func _present(kind: int, unit_price: int) -> Control:
	var page: Control = ShopSelectScene.instantiate()
	add_child_autofree(page)
	page.present("要购买吗?", "是", "否", null, 9, kind, unit_price)
	return page


func test_purchase_and_discard_layouts_show_the_correct_price() -> void:
	var discard := _present(ConfirmLayout.ItemSelect.DISCARD, 0)
	var discard_window: Control = discard.get_node("Window")
	assert_eq(discard_window.window_size, Vector2i(160, 81),
		"丢弃分支窗高用常量表 48 + 33 = 81（`Field_Item_DrawSelect:60-62`）")
	assert_false(discard.get_node("Window/WindowFrame/Bounds/Content/Layout/Body/Price").visible,
		"丢弃分支没有价格行")
	# 两份布局独立验证，避免购买框排入跨用例才释放的提示窗队列。
	discard.free()

	var buy := _present(ConfirmLayout.ItemSelect.BUY, 120)
	var buy_window: Control = buy.get_node("Window")
	assert_eq(buy_window.window_size, Vector2i(160, 93),
		"买／卖分支窗高用常量表 60 + 33 = 93（价格行 12 px）")
	var price: Control = buy.get_node("Window/WindowFrame/Bounds/Content/Layout/Body/Price")
	assert_true(price.visible and price.size == Vector2(48, 9),
		"买／卖分支画 48×9 价格牌（`Field_Item_Buy_DrawPrice`）")
	# 价格牌是通用金币控件：内部图标／数字按 length／height 自己排，不能按默认的 92×7 走。
	var number: Control = price.get_node("Number")
	assert_eq([number.position, number.size], [Vector2(10, 2), Vector2(35, 5)],
		"数字按 48×9 排版：右缩进 3 px，竖直居中")
	assert_eq(price.size.x - (number.position.x + number.size.x), 3.0,
		"数字右沿离牌右沿 3 px（原生 `Menu_num2DrawNumber`）")
	assert_eq(buy.get_node("Window/WindowFrame/Bounds/Content/Layout/ConfirmBody/Lines").offset_top, 50.0,
		"价格行把正文压到窗顶 + 50（`Field_Item_DrawSelect:121-138`）")
	assert_true(buy.get_node("Window/WindowFrame/Bounds/Content/Layout/Body/Price/Number").get_child_count() > 0,
		"价格牌按单价 × 数量写金额")

	buy.quantity = 3
	buy._render()
	var visible_glyphs := 0
	for glyph: Node in number.get_node("Glyphs").get_children():
		if glyph.visible:
			visible_glyphs += 1
	assert_eq(visible_glyphs, 3, "单价 120 × 3 = 360 是三位数字，数量步进后价格行重画")


## 是/否与一般确认框一致：光标不在按钮上时第一次点只移光标（数量阶段从「无光标」切进框），
## 光标已经在那颗按钮上再点一次才是真正确认。
func test_choice_click_moves_cursor_then_confirms() -> void:
	var page := _present(ConfirmLayout.ItemSelect.BUY, 120)
	var window: Control = page.get_node("Window")
	window.get_node("WindowFrame/AnimationPlayer").advance(1.0)
	var no: Button = window.get_node("WindowFrame/Bounds/Content/Layout/ConfirmBody/No")
	var cancelled := [0]
	page.cancelled.connect(func() -> void: cancelled[0] += 1)
	assert_eq([page.step, window.selection()], [0, 1], "数量阶段是中性格，光标还没进框")
	no.pressed.emit()
	assert_eq([page.step, page.selected, window.selection()], [1, 1, 1],
		"第一次点「否」：切到是/否阶段并把光标移过去")
	assert_eq(cancelled[0], 0, "第一次点不确认")
	no.pressed.emit()
	window.get_node("WindowFrame/AnimationPlayer").advance(1.0)
	assert_eq(cancelled[0], 1, "光标已在「否」上，第二次点才真正取消")


func test_item_select_emits_state_and_close_events() -> void:
	var page := _present(ConfirmLayout.ItemSelect.BUY, 120)
	var window: Control = page.get_node("Window")
	window.get_node("WindowFrame/AnimationPlayer").advance(1.0)
	var states: Array[Vector2i] = []
	var quantities: Array[int] = []
	var transitions: Array[bool] = []
	var outcomes: Array[String] = []
	page.selection_changed.connect(func(step: int, selected: int) -> void:
		states.append(Vector2i(step, selected)))
	page.quantity_changed.connect(func(quantity: int) -> void: quantities.append(quantity))
	page.cancelled.connect(func() -> void: outcomes.append("cancelled"))
	page.transition_finished.connect(func(opened: bool) -> void:
		transitions.append(opened)
		if not opened:
			outcomes.append("closed"))
	page.handle_key("ArrowRight")
	page.handle_key("ArrowDown")
	page.handle_key("ArrowRight")
	assert_eq(states, [Vector2i(0, 0), Vector2i(1, 0), Vector2i(1, 1)],
		"数量、阶段与选择变化通过类型化信号上报")
	assert_eq(quantities, [2], "数量变化通过专用信号上报")
	page.handle_key("Enter")
	window.get_node("WindowFrame/AnimationPlayer").advance(1.0)
	assert_eq(transitions, [false], "收窗结束后发出关闭事件")
	assert_eq(outcomes, ["cancelled", "closed"], "取消事件先于收窗完成事件")


func test_body_quantity_step_updates_the_dialog() -> void:
	var page := _present(ConfirmLayout.ItemSelect.BUY, 120)
	page.body.quantity_step_requested.emit(1)
	assert_eq(page.quantity, 2, "正文组件的步进事件沿用数量框的步进逻辑")


## 第一次点「是」同样只移光标；第二次点才按当前数量确认。
func test_choice_yes_needs_two_clicks() -> void:
	var page := _present(ConfirmLayout.ItemSelect.BUY, 120)
	var window: Control = page.get_node("Window")
	window.get_node("WindowFrame/AnimationPlayer").advance(1.0)
	var yes: Button = window.get_node("WindowFrame/Bounds/Content/Layout/ConfirmBody/Yes")
	var accepted: Array[int] = []
	page.decided.connect(func(count: int) -> void: accepted.append(count))
	yes.pressed.emit()
	assert_eq([page.step, page.selected, accepted.size()], [1, 0, 0], "第一次点只移光标")
	yes.pressed.emit()
	window.get_node("WindowFrame/AnimationPlayer").advance(1.0)
	assert_eq(accepted, [1], "第二次点才以数量 1 确认")

## 数量框里的道具格必须有图标与格底：买／卖页要把四帧格底交给框，否则格底是 null，
## 画面上只剩一个悬空的图标。
func test_quantity_dialog_draws_the_item_cell() -> void:
	var page: Control = ShopSelectScene.instantiate()
	add_child_autofree(page)
	var icon := GradientTexture2D.new()
	var frame: Texture2D = load("res://engine/ui/window_frame/slot_filled.tres")
	page.present("要购买吗?", "是", "否", icon, 3, ConfirmLayout.ItemSelect.BUY, 120, frame, Color.WHITE)
	var cell: Control = page.get_node("Window/WindowFrame/Bounds/Content/Layout/Body/Item")
	assert_eq([cell.icon_view.texture, cell.frame_view.texture], [icon, frame],
		"数量框的道具格带图标与格底")


func test_quantity_dialog_resolves_item_id() -> void:
	var page: Control = ShopSelectScene.instantiate()
	add_child_autofree(page)
	var catalog: GameplayData = AssetCatalog.load_gameplay_catalog()
	var item: ItemDefinition = catalog.item(1003)
	page.present_entity(AssetCatalog, catalog, ItemSelect.Content.ITEM, item.id,
		"获得物品", "是", "否", 3)
	var cell: Control = page.get_node("Window/WindowFrame/Bounds/Content/Layout/Body/Item")
	assert_eq(cell.frame_view.texture, SlotFrames.FILLED)
	assert_eq(cell.icon_view.texture, AssetCatalog.item_icon(item.icon))
	assert_eq(page._grade_color, SlotGrade.of(item.grade_index, false))


func test_item_quantity_is_limited_per_transaction() -> void:
	var page: Control = ShopSelectScene.instantiate()
	add_child_autofree(page)
	var catalog: GameplayData = AssetCatalog.load_gameplay_catalog()
	page.present_entity(AssetCatalog, catalog, ItemSelect.Content.ITEM, 1003,
		"获得物品", "是", "否", 65535, 200)
	assert_eq([page.maximum, page.quantity], [99, 99], "上限和初始值都不能超过 99")
	page.present_entity(AssetCatalog, catalog, ItemSelect.Content.ITEM, 1003,
		"获得物品", "是", "否", 3)
	assert_eq(page.maximum, 3, "较小的持有或可购买数量仍然生效")


func test_shop_page_hands_real_frames_to_the_dialog() -> void:
	var page: Control = load("res://game/field/shops/shop_goods/shop_goods.tscn").instantiate()
	var frames: Array = page.get("cell_frames")
	assert_eq(frames.size(), 4, "买/卖页把四帧格底交给数量框（否则格底缺失）")
	page.free()
