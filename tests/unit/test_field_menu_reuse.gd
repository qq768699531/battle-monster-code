extends "res://tests/unit/gut_case.gd"

const FieldScene = preload("res://game/field/runtime/field_runtime/field_runtime.tscn")
const FieldRuntime = preload("res://game/field/runtime/field_runtime/field_runtime.gd")
const Story = preload("res://game/field/runtime/story_runtime/story.gd")
const WorldResources = preload("res://game/field/world_resources/world_resources.gd")
const MessageStack = preload("res://engine/ui/message_stack/message_stack.gd")
const Msg = preload("res://engine/ui/msg/msg.gd")


class Slot extends RefCounted:
	var progress: Dictionary
	var saves := 0

	func load_slot(_slot: int) -> Dictionary:
		return {"status": "ready", "progress": progress.duplicate(true)}

	func save(_slot: int, state: Dictionary) -> int:
		saves += 1
		progress = state
		return OK


class FakeStack extends Control:
	var messages: Array[String] = []

	func push(_icon: int, text: String) -> void:
		messages.append(text)


func _tap(viewport: SubViewport, position: Vector2) -> void:
	var touch := InputEventScreenTouch.new()
	touch.position = position
	touch.pressed = true
	viewport.push_input(touch, true)
	touch = InputEventScreenTouch.new()
	touch.position = position
	touch.pressed = false
	viewport.push_input(touch, true)


func _field_with_items(parent: Node, inventory: Dictionary) -> FieldRuntime:
	var resources := WorldResources.new()
	assert_true(resources.initialize(AssetCatalog))
	var slot := Slot.new()
	slot.progress = Story.initial_progress(0, 2)
	Story.place_hero(slot.progress, 41, Vector2i(3, 2))
	slot.progress.eventId = 65535
	slot.progress.inventory = inventory
	var field: FieldRuntime = FieldScene.instantiate()
	autofree(field)
	parent.add_child(field)
	assert_true(field.start_slot(slot, 0, resources, AssetCatalog))
	return field


func test_field_menu_does_not_open_with_a_missing_quest_record() -> void:
	var field := _field_with_items(self, {})
	field.story.progress.quest = 999999
	field.press(KEY_ESCAPE)
	assert_push_error("事件提示记录不存在")
	assert_eq([field.menu_open, field.menu_view], [false, null], "资源错误不能用占位提示继续开菜单")
	field.story.progress.quest = -1
	field.press(KEY_ESCAPE)
	assert_true(field.menu_open, "正常无任务仍可打开菜单")


func test_first_menu_direct_item_use_while_stopping() -> void:
	var field: FieldRuntime = _field_with_items(self, {"7008": 3})
	field.story.progress.monsterCapacity = 60
	field.press(KEY_RIGHT)
	assert_eq(int(field._actor(0).action), FieldAction.Hero.WALK, "进入菜单前正在移动")
	field._open_menu()
	var menu: Control = field.menu_view
	assert_true(is_same(menu.story_runtime.progress, field.story.progress), "菜单与野外共享同一份活进度")
	menu.select_tab(MenuModel.Tab.ITEMS)
	menu._pages.items.grid.focus_grid()
	var stack := FakeStack.new()
	add_child_autofree(stack)
	var previous: Node = MessageStack.active
	MessageStack.active = stack
	field.press(KEY_ENTER)
	field.press(KEY_ENTER)
	field.press(KEY_ENTER)
	field.press(KEY_ENTER)
	assert_eq(field.story.progress.inventory.get("7008", 0), 1,
		"首次打开菜单时连续两次使用均应提交")
	assert_eq(field.story.progress.monsterCapacity, 100, "两次扩容均生效")
	assert_eq(int(field._actor(0).action), FieldAction.Hero.IDLE, "菜单提交不得覆盖野外停步状态")
	assert_true(stack.messages.is_empty(), "成功使用没有技术错误提示")
	field.press(KEY_ENTER)
	field.press(KEY_ENTER)
	MessageStack.active = previous
	assert_eq(field.story.progress.inventory["7008"], 1, "达到上限后不消耗道具")
	assert_eq(stack.messages, [AssetCatalog.text_message(Msg.SOURCE, Msg.Id.ITEM_UNUSABLE)],
		"业务拒绝仍显示原版提示")


func test_shared_page_touch_is_forwarded_once_after_menu_reuse() -> void:
	var field: FieldRuntime = _field_with_items(self, {})
	var events: Array = []
	field.shared_page_touch_pressed.connect(func(key: int) -> void: events.append(["down", key]))
	field.shared_page_touch_released.connect(func(key: int) -> void: events.append(["up", key]))
	field._open_menu()
	var menu: Control = field.menu_view
	for iteration in range(2):
		if iteration > 0:
			field._open_menu()
			assert_same(field.menu_view, menu)
		field.menu_view.touch_key_pressed.emit(TouchCode.Key.OK)
		field.menu_view.touch_key_released.emit(TouchCode.Key.OK)
		menu.close_menu()
	assert_eq(events, [["down", TouchCode.Key.OK], ["up", TouchCode.Key.OK],
		["down", TouchCode.Key.OK], ["up", TouchCode.Key.OK]])


func test_reused_menu_saves_one_stable_checkpoint_and_refuses_busy_requests() -> void:
	var field := _field_with_items(self, {})
	var store: Slot = field._store
	field._open_menu()
	field.menu_view.close_menu()
	field._open_menu()
	field.narration = {"text": "busy"}
	field.menu_view.request_save()
	field.narration.clear()
	field.story.progress.cursor = 1
	field.menu_view.request_save()
	assert_eq(store.saves, 0)
	field.story.progress.cursor = 0
	field.story.progress.parameter.moneyBalance = 321
	field.menu_view.request_save()
	field.story.progress.parameter.moneyBalance = 123
	assert_eq([store.saves, store.progress.parameter.moneyBalance], [1, 321])
	field.menu_view.close_menu()


func test_touch_direct_item_use_after_first_menu_open() -> void:
	var container := SubViewportContainer.new()
	container.size = Vector2(400, 240)
	add_child_autofree(container)
	var viewport := SubViewport.new()
	viewport.size = Vector2i(400, 240)
	viewport.handle_input_locally = true
	container.add_child(viewport)
	var field: FieldRuntime = _field_with_items(viewport, {"7008": 3})
	field._touch_view.key_pressed.emit(TouchCode.Pad.RIGHT)
	assert_eq(int(field._actor(0).action), FieldAction.Hero.WALK)
	field._open_menu()
	var menu: Control = field.menu_view
	menu.select_tab(MenuModel.Tab.ITEMS)
	menu._pages.items.grid.focus_grid()
	menu._render_content()
	await get_tree().process_frame
	var grid: Control = menu._pages.items.grid
	var actions: Control = menu._pages.items.actions
	var use_button: Button = actions.get_child(0)
	_tap(viewport, grid.cell(0).get_global_rect().get_center())
	await get_tree().process_frame
	_tap(viewport, use_button.get_global_rect().get_center())
	await get_tree().process_frame
	_tap(viewport, grid.cell(0).get_global_rect().get_center())
	await get_tree().process_frame
	_tap(viewport, use_button.get_global_rect().get_center())
	assert_eq(field.story.progress.inventory["7008"], 1, "触控两次使用各消耗一个")
	assert_eq(field.story.progress.monsterCapacity, 60, "触控两次扩容均生效")
	assert_eq(int(field._actor(0).action), FieldAction.Hero.IDLE, "提交保留野外角色状态")
	menu._on_touch_key_pressed(TouchCode.Key.OK)
	menu._on_touch_key_pressed(TouchCode.Key.OK)
	assert_false(field.story.progress.inventory.has("7008"), "同一轮触控确认不依赖帧推进")
	assert_eq(field.story.progress.monsterCapacity, 80, "连续确认立即提交效果")


func test_field_item_target_layout_and_touch_selection() -> void:
	var viewport := SubViewport.new()
	viewport.size = Vector2i(400, 240)
	add_child_autofree(viewport)
	var field: FieldRuntime = _field_with_items(viewport, {"1001": 2})
	field.story.progress.monsters = [
		{"species": 49, "level": 5, "nativeArguments": [49, 5, 0, -1, 0],
			"nickname": 0, "hp": 1, "sp": 1, "feel": 0, "food": 100},
		{"species": 49, "level": 5, "nativeArguments": [49, 5, 0, -1, 0],
			"nickname": 0, "hp": 1, "sp": 1, "feel": 0, "food": 100}]
	field.story.progress.partyOrder = [0, 1]
	field._open_menu()
	var menu: Control = field.menu_view
	menu.select_tab(MenuModel.Tab.ITEMS)
	menu._pages.items.grid.focus_grid()
	field.press(KEY_ENTER)
	field.press(KEY_ENTER)
	await wait_seconds(0.3)
	assert_true(menu.item_target_open, "野外菜单经道具使用进入目标页")
	var target: Control = menu._pages.item_target
	var party: Control = target._party
	assert_eq(party.global_position, Vector2(0, -13), "选择页正文保留设计坐标")
	var slots: Array = party.selection_geometry().slots
	for slot: Rect2i in slots:
		assert_true(target.window.window_rect().encloses(Rect2(slot)), "精灵格完整位于窗口内")
	_tap(viewport, Vector2(slots[1].get_center()))
	assert_eq(menu.selected_party_member_index, 1, "触控选择第二只精灵")
	field.press(KEY_ENTER)
	assert_eq(field.story.progress.inventory["1001"], 1, "确认仅消耗一件道具")
	field.press(KEY_ESCAPE)
	await wait_seconds(0.3)
	assert_false(menu.item_target_open, "返回道具页")


func test_item_data_error_only_reaches_native_error_output() -> void:
	var field: FieldRuntime = _field_with_items(self, {"7009": 1})
	field._open_menu()
	var menu: Control = field.menu_view
	menu.select_tab(MenuModel.Tab.ITEMS)
	menu._pages.items.grid.focus_grid()
	field.story.progress.quests = {"slots": "invalid"}
	var before: Dictionary = field.story.progress.duplicate(true)
	var stack := FakeStack.new()
	add_child_autofree(stack)
	var previous: Node = MessageStack.active
	MessageStack.active = stack
	menu.use_selected_item()
	MessageStack.active = previous
	assert_push_error("任务槽数据损坏")
	assert_eq(field.story.progress, before, "数据错误不得消耗道具或改变进度")
	assert_true(stack.messages.is_empty(), "技术错误不进入提示栈")
	assert_null(menu._pages.quest.quest_log(), "损坏的任务槽不能被替换为空记录")
	assert_push_error("任务槽数据损坏")
	MessageStack.active = stack
	assert_false(menu.discard_quest(0))
	MessageStack.active = previous
	assert_push_error("任务记录损坏")
	assert_true(stack.messages.is_empty(), "任务数据错误不进入提示栈")
	assert_eq(field.story.progress, before, "读取任务页不得覆盖损坏的数据")


func test_reopen_resets_selection_and_reads_live_progress() -> void:
	var resources := WorldResources.new()
	assert_true(resources.initialize(AssetCatalog))
	var slot := Slot.new()
	slot.progress = Story.initial_progress(0, 2)
	Story.place_hero(slot.progress, 41, Vector2i(3, 2))
	slot.progress.eventId = 65535
	slot.progress.monsters = [{"species": 49, "level": 80,
		"nativeArguments": [49, 80, 0, -1, 0], "nickname": 0, "experience": 0}]
	slot.progress.partyOrder = [0]
	var field: FieldRuntime = FieldScene.instantiate()
	add_child(field)
	assert_true(field.start_slot(slot, 0, resources, AssetCatalog))
	field._open_menu()
	var menu: Control = field.menu_view
	menu.select_tab(MenuModel.Tab.ITEMS)
	menu._pages.items.grid.select_category(2)
	menu.close_menu()
	assert_false(field.menu_open)
	field.story.progress.parameter.moneyBalance = 123
	field._open_menu()
	assert_same(field.menu_view, menu, "正常关闭后复用场景")
	assert_eq(menu.selected_tab, MenuModel.Tab.STATUS, "重开回到默认页签")
	assert_eq(menu.selected_bag_category, 0, "重开回到默认背包")
	assert_eq(menu.story_runtime.progress.parameter.moneyBalance, 123, "重开读取实时进度")
	var replaced: Dictionary = field.story.progress.duplicate(true)
	replaced.itemCapacity[0] = 11
	field.story.progress = replaced
	assert_eq(menu.item_capacity(0), 11, "运行时更换进度后菜单不保留旧引用")
	field._close_menu()
	field._open_menu()
	assert_ne(field.menu_view, menu, "宿主强制关闭时不复用可能未完成的子窗口")
	field.queue_free()
	await get_tree().process_frame


func test_main_quest_details_recount_items_when_cached_menu_reopens() -> void:
	var resources := WorldResources.new()
	assert_true(resources.initialize(AssetCatalog))
	var slot := Slot.new()
	slot.progress = Story.initial_progress(0, 4)
	slot.progress.eventId = 4
	slot.progress.quest = 2
	Story.place_hero(slot.progress, 3, Vector2i(3, 2))
	slot.progress.monsters = [{"species": 49, "level": 80, "nativeArguments": [49, 80, 0, -1, 0],
		"nickname": 0, "experience": 0}]
	slot.progress.partyOrder = [0]
	var field: FieldRuntime = FieldScene.instantiate()
	add_child(field)
	assert_true(field.start_slot(slot, 0, resources, AssetCatalog))
	var shown: Array[String] = []
	for count in [0, 2, 5, 8]:
		field.story.progress.inventory["6004"] = count
		field._open_menu()
		var menu: Control = field.menu_view
		menu.select_tab(MenuModel.Tab.QUEST)
		menu.press("Enter")
		menu.press("Enter")
		await get_tree().process_frame
		await get_tree().process_frame
		var detail: Control = menu._pages.quest_detail
		assert_true(detail.goal.is_visible_in_tree(), "实际菜单详情必须显示独立条件区")
		shown.append(detail.goal_text.text)
		assert_lte(detail.goal_text.get_global_rect().end.y,
			detail.regions_view.get_global_rect().position.y, "条件行不得被地域区遮住")
		menu.close_menu()
	assert_eq(shown, ["猫毛 0/5", "猫毛 2/5", "猫毛 5/5", "猫毛 5/5"],
		"真实事件4的物品6004按原版清点、达标夹紧，缓存菜单重开仍更新")
	field.queue_free()
	await get_tree().process_frame
