extends "res://tests/unit/gut_case.gd"

const DebugMenu = preload("res://game/debug/debug_menu/debug_menu.tscn")
const Story = preload("res://game/field/runtime/story_runtime/story.gd")
const StoryBattle = preload("res://game/field/runtime/story_battle/story_battle.gd")
const WorldResources = preload("res://game/field/world_resources/world_resources.gd")
const MapCollision = preload("res://game/field/map/map_collision/map_collision.gd")
const InventoryRules = preload("res://game/inventory/item_inventory_rules/item_inventory_rules.gd")
const MonsterTraits = preload("res://game/monsters/monster_traits/monster_traits.gd")
const FieldScene = preload("res://game/field/runtime/field_runtime/field_runtime.tscn")
const FieldAction = preload("res://game/field/runtime/field_action/field_action.gd")
const SlotFrames = preload("res://game/menu/party/slot_frames/slot_frames.gd")
const SlotGrade = preload("res://game/menu/party/slot_grade/slot_grade.gd")
const ItemGridFrame = preload("res://game/field/runtime/item_grid_window/item_grid_frame.tscn")
const AtlasNumber = preload("res://engine/ui/atlas_number/atlas_number.gd")
const DebugMoney = preload("res://game/debug/debug_money/debug_money.tscn")


func _rendered_count(frame: Control) -> String:
	var symbols := "0123456789/"
	var offsets := {}
	var x := 0
	for index in symbols.length():
		offsets[x] = symbols[index]
		x += AtlasNumber.NUMBER_WIDTHS[index]
	var result := ""
	for glyph: Control in frame._count.get_child(0).get_children():
		if glyph.visible:
			var image: TextureRect = glyph.get_child(0)
			var atlas: AtlasTexture = image.texture
			result += offsets[int(atlas.region.position.x)]
	return result


func test_item_grid_frame_count_and_optional_right_content() -> void:
	var frame: Control = ItemGridFrame.instantiate()
	add_child_autofree(frame)
	var strip: ColorRect = frame.get_node("InfoStrip")
	var border: Control = frame.get_node("InsetPixelBorder")
	assert_lt(strip.get_index(), border.get_index(), "底部信息底色不能盖住边框内角")
	assert_eq(_rendered_count(frame), "0/0", "默认显示数量和上限")
	assert_true(frame._right_content.visible)
	frame.present_count(12, 345)
	frame.show_right_content = false
	assert_eq(_rendered_count(frame), "12/345")
	assert_false(frame._right_content.visible)
	frame.show_right_content = true
	assert_true(frame._right_content.visible, "右侧内容应能重新显示")


func test_debug_grants_and_cycles_owned_monster() -> void:
	var resources := WorldResources.new()
	assert_true(resources.initialize(AssetCatalog))
	var story := Story.new(resources, Story.initial_progress(0, 2), StoryBattle)
	var page: Control = DebugMenu.instantiate()
	add_child_autofree(page)
	page.present(story, AssetCatalog)
	page._grant_monster(1)
	assert_eq(story.progress.monsters.size(), 1)
	assert_eq([story.progress.monsters[0].level, story.progress.monsters[0].nickname], [1, 0])
	page._grant_skill(ItemKind.id_of(ItemKind.Kind.SKILL_BOOK, 3))
	assert_eq(int(story.progress.inventory.get("4003", 0)), 1)
	page._page = page.Page.ITEMS
	page._item_id = 1003
	page._amount_decided(2)
	assert_eq(int(story.progress.inventory.get("1003", 0)), 2)
	assert_false(story.progress.inventory.has("7030"))
	page._item_id = 7030
	page._amount_decided(1)
	assert_eq(story.progress.inventory.get("7030", 0), 1)
	page._page = page.Page.MONEY
	page._money_decided(123)
	assert_eq(story.progress.parameter.moneyBalance, 123)
	page._page = page.Page.PARTY
	page._party_selected(0)
	assert_eq(story.progress.monsters[0].nickname, 1)
	for i in range(MonsterTraits.NICKNAMES.size() - 1):
		page._party_selected(0)
	assert_eq(story.progress.monsters[0].nickname, 0)
	story.dispose()


func test_debug_rejects_rewards_that_do_not_fit() -> void:
	var resources := WorldResources.new()
	assert_true(resources.initialize(AssetCatalog))
	var story := Story.new(resources, Story.initial_progress(0, 2), StoryBattle)
	story.progress.monsterCapacity = 1
	var page: Control = DebugMenu.instantiate()
	add_child_autofree(page)
	page.present(story, AssetCatalog)
	page._grant_monster(1)
	var before: Dictionary = story.progress.duplicate(true)
	page._grant_monster(2)
	assert_eq(story.progress, before, "精灵球已满时不能发放")
	page._page = page.Page.ITEMS
	page._item_id = 1003
	page._amount_decided(65536)
	assert_eq(story.progress, before, "超出数量上限时不能发放")
	story.dispose()


func test_debug_pages_and_pointer_selection() -> void:
	var resources := WorldResources.new()
	assert_true(resources.initialize(AssetCatalog))
	var story := Story.new(resources, Story.initial_progress(0, 2), StoryBattle)
	var page: Control = DebugMenu.instantiate()
	add_child_autofree(page)
	page.present(story, AssetCatalog)
	page._window.advance_transition(1.0)
	var book_before: Dictionary = story.progress.book.duplicate(true)
	page.handle_key("Enter")
	page._window.advance_transition(1.0)
	page._monster.window.advance_transition(1.0)
	assert_eq(page._page, page.Page.MONSTER)
	assert_eq(story.progress.book, book_before, "显示全部目录不应解锁存档图鉴")
	page.handle_key("Enter")
	page.handle_key("Enter")
	assert_eq(story.progress.monsters.size(), 1)
	page._return_to_menu()
	page._monster.window.advance_transition(1.0)
	page._window.advance_transition(1.0)
	page._cursor = 1
	page._choose()
	page._window.advance_transition(1.0)
	page._items.window.advance_transition(1.0)
	assert_eq(page._page, page.Page.ITEMS)
	var frames: Array = page._items._body.get_children().filter(func(node: Node) -> bool:
		return node.scene_file_path == "res://game/field/runtime/item_grid_window/item_grid_frame.tscn")
	assert_eq(frames.size(), 1, "物品栏应复用商店外框")
	if frames.size() == 1:
		var frame: Control = frames[0]
		assert_true(frame.is_visible_in_tree(), "物品栏外框必须可见")
		assert_true(frame.get_global_rect().encloses(page._items._grid.get_global_rect()),
			"外框应包含完整格阵")
		assert_false(frame._right_content.visible, "调试目录不显示右侧金币")
		assert_eq(_rendered_count(frame), "%d/%d" % [page._items._records.size(),
			maxi(18, page._items._records.size())])
	for item: ItemDefinition in page._catalog.items:
		if InventoryRules.bag_of(item.type, item.index) in [0, 4]:
			assert_true(page._items._records.has(item), "普通物品和捕获球应在目录中")
	page._items._grid.select_category(1)
	assert_eq(_rendered_count(page._items._body.get_node("ListFrame")), "%d/%d" % [
		page._items._records.size(), maxi(18, page._items._records.size())])
	for item: ItemDefinition in page._catalog.items:
		if InventoryRules.bag_of(item.type, item.index) == 1:
			assert_true(page._items._records.has(item), "装备应在目录中")
	page._items._grid.select_category(2)
	assert_eq(_rendered_count(page._items._body.get_node("ListFrame")), "%d/%d" % [
		page._items._records.size(), maxi(18, page._items._records.size())])
	for item: ItemDefinition in page._catalog.items:
		if InventoryRules.bag_of(item.type, item.index) == 2:
			assert_true(page._items._records.has(item), "材料应在目录中")
	var selected_item: int = page._items._records[2].id
	var clicked_cell: Button = page._items._grid.cell(2)
	clicked_cell.pressed.emit()
	assert_eq(page._items._cursor, 2, "点击物品应同步页面光标")
	assert_eq(page._items._grid.zone, 1, "点击物品应把焦点从页签切换到格阵")
	assert_true(page._items._grid.focus_enabled, "点击物品后格阵光标应可见")
	assert_true(bool((clicked_cell.frame_view.material as ShaderMaterial).get_shader_parameter("focused")),
		"被点击的物品格应显示光标")
	clicked_cell.pressed.emit()
	assert_true(page._amount.visible)
	assert_eq(page._item_id, selected_item, "再次点击应选中该物品")
	var selected_record: ItemDefinition = page._catalog.item(selected_item)
	assert_eq(page._amount._frame_texture, SlotFrames.FILLED, "数量框应保留道具栏位格底")
	assert_eq(page._amount._grade_color, SlotGrade.of(selected_record.grade_index, false))
	page._select_item(1003)
	assert_eq(page._item_id, selected_item, "数量框打开期间不能替换待发放物品")
	page._amount.window.window.advance_transition(1.0)
	assert_eq(page._amount.maximum, 99, "调试页单次获得物品最多 99 个")
	page.handle_key("ArrowLeft")
	assert_eq(page._amount.quantity, 99, "数量从 1 向左循环到 99")
	page.handle_key("ArrowRight")
	assert_eq(page._amount.quantity, 1, "数量从 99 向右循环到 1")
	page.handle_key("Enter")
	page.handle_key("Enter")
	page._amount.window.window.advance_transition(1.0)
	assert_false(page._amount.visible)
	assert_eq(story.progress.inventory.get(str(selected_item), 0), 1)
	page.handle_key("ArrowRight")
	assert_eq(page._items._cursor, 3, "关闭数量窗后方向键应从点击的物品继续移动")
	page._return_to_menu()
	page._items.window.advance_transition(1.0)
	page._window.advance_transition(1.0)
	page._cursor = 2
	page._choose()
	page._window.advance_transition(1.0)
	page._skill.window.advance_transition(1.0)
	assert_eq(page._page, page.Page.SKILL)
	var skill_id := ItemKind.id_of(ItemKind.Kind.SKILL_BOOK, page._skill.cursor)
	page.handle_key("Enter")
	assert_eq(story.progress.inventory.get(str(skill_id), 0), 1)
	page._return_to_menu()
	page._skill.window.advance_transition(1.0)
	page._window.advance_transition(1.0)
	page._cursor = 3
	page._choose()
	page._money.dialog.window.advance_transition(1.0)
	page._money._digit(2)
	page.handle_key("Enter")
	assert_eq(story.progress.parameter.moneyBalance, 0)
	page.handle_key("Enter")
	page._money.dialog.window.advance_transition(1.0)
	assert_eq(story.progress.parameter.moneyBalance, 2)
	page._choose()
	page._money.dialog.window.advance_transition(1.0)
	page.handle_key("Escape")
	page._money.dialog.window.advance_transition(1.0)
	assert_eq(page._page, page.Page.MENU)
	assert_eq(story.progress.parameter.moneyBalance, 2)
	page._cursor = 4
	page._choose()
	page._window.advance_transition(1.0)
	page._party.presentation_window().advance_transition(1.0)
	assert_eq(page._page, page.Page.PARTY)
	page._party.party_page._open_party_actions(0)
	assert_eq(story.progress.monsters[0].nickname, 1)
	assert_eq(page._party._last_progress.monsters[0].nickname, 1)
	assert_false(page._party.party_actions_open, "选择精灵不应打开动作菜单")
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	page._party_footer_input(0, click)
	assert_eq(story.progress.monsters[0].nickname, 2)
	page._party_footer_input(1, click)
	page._party.presentation_window().advance_transition(1.0)
	page._window.advance_transition(1.0)
	assert_eq(page._page, page.Page.MENU)
	assert_true(Story.validate_progress(story.progress, 0), "调试操作产生的进度应可保存")
	story.dispose()


func test_money_editing_changes_only_on_mode_transitions() -> void:
	var money := DebugMoney.instantiate()
	add_child_autofree(money)
	watch_signals(money)
	money.open_dialog(AssetCatalog, 100)
	money.dialog.window.advance_transition(1.0)
	money._render()
	money._render()
	assert_signal_emit_count(money, "editing_changed", 1)
	money._value = 1
	money._confirm()
	money._edit()
	money._finish(false)
	assert_signal_emit_count(money, "editing_changed", 4)
	assert_eq(get_signal_parameters(money, "editing_changed", 0), [true])
	assert_eq(get_signal_parameters(money, "editing_changed", 1), [false])
	assert_eq(get_signal_parameters(money, "editing_changed", 2), [true])
	assert_eq(get_signal_parameters(money, "editing_changed", 3), [false])


func test_debug_money_input_limit_and_cancel() -> void:
	var resources := WorldResources.new()
	assert_true(resources.initialize(AssetCatalog))
	var story := Story.new(resources, Story.initial_progress(0, 2), StoryBattle)
	var page: Control = DebugMenu.instantiate()
	add_child_autofree(page)
	page.present(story, AssetCatalog)
	page._window.advance_transition(1.0)
	page._cursor = 3
	page._choose()
	page._money._digit(9)
	assert_eq(page._money._value, 0, "开窗动画期间不能输入")
	page._money.dialog.window.advance_transition(1.0)
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	click.position = Vector2(17, 77)
	click.global_position = click.position
	get_viewport().push_input(click)
	assert_eq(page._money._value, 1, "点击数字键应输入对应数字")
	page.handle_key("Backspace")
	page.handle_key("ArrowRight")
	page.handle_key("ArrowLeft")
	page.handle_key("Enter")
	assert_eq(page._money._value, 1, "手柄确认应输入当前数字")
	page.handle_key("Backspace")
	page.handle_key("Enter")
	assert_eq(page._money._value, 1)
	page.handle_key("Backspace")
	var digit := InputEventKey.new()
	digit.keycode = KEY_1
	digit.pressed = true
	get_viewport().push_input(digit)
	page._money._pad.digit_pressed.emit(2)
	assert_eq(page._money._value, 12)
	page.handle_key("Backspace")
	assert_eq(page._money._value, 1)
	page.handle_key("Enter")
	page._money._choice_pressed(1)
	page._money._choice_pressed(1)
	page._money.dialog.window.advance_transition(1.0)
	assert_eq(story.progress.parameter.moneyBalance, 0, "选择否不应发放金币")
	page._choose()
	page._money.dialog.window.advance_transition(1.0)
	assert_eq(page._money._value, 0, "重新打开时应清空金额")
	for i in range(12):
		page._money._digit(9)
	assert_eq(page._money._value, page._money._maximum, "输入金额不能超过余额上限")
	page.handle_key("Enter")
	page.handle_key("Enter")
	page._money.dialog.window.advance_transition(1.0)
	assert_eq(story.progress.parameter.moneyBalance, page._money._maximum)
	story.dispose()


func test_debug_npc_is_on_a_walkable_airship_tile() -> void:
	var resources := WorldResources.new()
	assert_true(resources.initialize(AssetCatalog))
	var map: Dictionary = resources.load_map(148)
	var candidates: Array = map.info.npcs.filter(func(npc: Dictionary) -> bool:
		return npc.resource_id == 52)
	assert_eq(candidates.size(), 1)
	if candidates.size() == 1:
		var tile := Vector2i(candidates[0].tile_x, candidates[0].tile_y)
		assert_eq(tile, Vector2i(17, 10), "调试 NPC 位于精灵专家与道具商人之间")
		assert_false(MapCollision.blocked(map.terrain, [], 148, tile), "调试 NPC 不能放在不可通行地形")
		var occupied := {}
		for npc: Dictionary in map.info.npcs:
			occupied[Vector2i(npc.tile_x, npc.tile_y)] = true
		for object: Dictionary in map.info.map_objects:
			occupied[Vector2i(object.tile_x, object.tile_y)] = true
		var visited := _reachable_tiles(map.terrain, occupied)
		assert_true([Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT].any(
			func(step: Vector2i) -> bool: return visited.has(tile + step)),
			"从飞艇入口应能到达调试 NPC 的相邻格")
		var bindings: Array = resources.npc_bindings().filter(func(binding: Dictionary) -> bool:
			return binding.record_index == 52)
		assert_eq(bindings.size(), 1)
		if bindings.size() == 1:
			assert_eq(bindings[0].name_text, "调试")


func _reachable_tiles(terrain: Variant, occupied: Dictionary) -> Dictionary:
	var queue: Array[Vector2i] = [Vector2i(7, 12)]
	var visited := {queue[0]: true}
	while not queue.is_empty():
		var current: Vector2i = queue.pop_front()
		for step: Vector2i in [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]:
			var next := current + step
			if not visited.has(next) and not occupied.has(next) and \
					not MapCollision.blocked(terrain, [], 148, next):
				visited[next] = true
				queue.append(next)
	return visited


func test_airship_npc_opens_and_closes_debug_service() -> void:
	var resources := WorldResources.new()
	assert_true(resources.initialize(AssetCatalog))
	var progress: Dictionary = Story.initial_progress(0, 2)
	Story.place_hero(progress, 148, Vector2i(16, 10))
	progress.eventId = 9999
	var story := Story.new(resources, progress, StoryBattle)
	story.initialize(true)
	var hero: Dictionary = story._actor(0)
	hero.lastDirection = FieldAction.Facing.RIGHT
	var field: Node2D = FieldScene.instantiate()
	add_child_autofree(field)
	field.story = story
	field._assets = AssetCatalog
	field._resources = resources
	field._actors.configure(AssetCatalog)
	field._drain_effects()
	assert_true(story._actor(Story.DEBUG_NPC_ID).is_empty(), "默认不生成调试 NPC")
	field.set_cheats_enabled(true)
	field.set_cheats_enabled(false)
	assert_true(story._actor(Story.DEBUG_NPC_ID).is_empty(), "原地禁用也会移除调试 NPC")
	field.set_cheats_enabled(true)
	assert_true(field.interact_npc())
	assert_eq(field.service_page, field.ServicePage.DEBUG)
	assert_true(field._field_paused())
	var window: Control = field.debug_menu_view.presentation_window()
	assert_true(window.is_transitioning(), "实际 NPC 入口必须启动通用开窗动画")
	assert_eq(window.phase, window.BoxPhase.BAR_FADED)
	assert_lt(window.window_rect().size.y, float(window.window_size.y))
	field.debug_menu_view.handle_key("Enter")
	assert_true(window.is_transitioning(), "开窗期间不能切换内容页")
	var drawn_progress: Array[Vector2] = []
	RenderingServer.frame_pre_draw.connect(
		func() -> void: drawn_progress.append(Vector2(window.phase, window.phase_fraction())),
		CONNECT_ONE_SHOT)
	for frame in 4:
		await get_tree().process_frame
		if not drawn_progress.is_empty():
			break
	assert_eq(drawn_progress, [Vector2(window.BoxPhase.BAR_FADED, 0.0)],
		"请求所在帧必须保留首相位，不能被初始化耗时吞掉")
	assert_true(window.is_transitioning(), "首个可处理帧仍须保留开窗过程")
	Engine.time_scale = 10.0
	for frame in 12:
		await get_tree().process_frame
		if not window.is_transitioning():
			break
	Engine.time_scale = 1.0
	assert_false(window.is_transitioning())
	assert_eq(window.phase, window.BoxPhase.STABLE)
	for step in 3:
		field.debug_menu_view.handle_key("ArrowDown")
	field.debug_menu_view.handle_key("Enter")
	assert_false(field._service_direction_pad_enabled, "数字键盘不能与方向盘叠放")
	field.debug_menu_view._money.dialog.window.advance_transition(1.0)
	field.debug_menu_view.handle_key("Escape")
	field.debug_menu_view._money.dialog.window.advance_transition(1.0)
	assert_true(field._service_direction_pad_enabled, "关闭数字键盘后恢复方向盘")
	field.debug_menu_view.handle_key("Escape")
	assert_true(window.is_transitioning(), "退出必须先播通用关窗动画")
	assert_eq(field.service_page, field.ServicePage.DEBUG)
	window.advance_transition(1.0)
	await get_tree().process_frame
	assert_eq(field.service_page, field.ServicePage.NONE)
	assert_null(field.debug_menu_view)
	assert_false(field._field_paused())
	story.dispose()
