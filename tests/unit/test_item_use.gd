extends "res://tests/unit/gut_case.gd"

const ItemEffect = preload("res://game/battle/combat/item_effect/item_effect.gd")
const ItemKind = preload("res://engine/data/item_kind/item_kind.gd")
const Menu = preload("res://game/menu/screen/menu_model/menu_model.gd")
const ItemInventoryRules = preload("res://game/inventory/item_inventory_rules/item_inventory_rules.gd")
const MessageStack = preload("res://engine/ui/message_stack/message_stack.gd")
const Msg = preload("res://engine/ui/msg/msg.gd")
const Story = preload("res://game/field/runtime/story_runtime/story.gd")
const SaveData = preload("res://game/save/save_data/save_data.gd")
const RewardGrant = preload("res://game/rewards/reward_grant/reward_grant.gd")


const SlotGrade = preload("res://game/menu/party/slot_grade/slot_grade.gd")
const SaveStore = preload("res://engine/data/save_store/save_store.gd")


func _item(group: int, index: int) -> Dictionary:
	return {"id": ItemKind.id_of(group, index), "type": group, "index": index,
		"quantity": 1, "name": "测试"}


func test_item_actions_open_on_first_and_scrolled_rows() -> void:
	var progress: Dictionary = Story.initial_progress(0, 2)
	progress["inventory"] = {}
	for index in range(1, 14):
		progress["inventory"][str(ItemKind.id_of(ItemKind.Kind.CONSUMABLE, index))] = 1
	var menu: Control = load("res://game/menu/screen/menu/menu.tscn").instantiate()
	add_child_autofree(menu)
	menu.bind(menu_fixture_story(progress), AssetCatalog.load_gameplay_catalog(), null)
	menu.selected_tab = MenuModel.Tab.ITEMS
	menu._pages.items.grid.focus_grid()
	for index in [0, 12]:
		menu.item_actions_open = false
		menu._pages.items.grid.set_cursor(index)
		menu._render_content()
		assert_true(menu.open_selected_item_actions(), "选中道具可以打开动作菜单")
		assert_true(menu.item_actions_open, "动作菜单保持打开")


func test_bag_cursor_and_scroll_follow_navigation_not_redraw() -> void:
	var progress: Dictionary = Story.initial_progress(0, 2)
	progress.inventory = {"1001": 1}
	progress.itemCapacity[0] = 18
	var menu: Control = load("res://game/menu/screen/menu/menu.tscn").instantiate()
	add_child_autofree(menu)
	menu.bind(menu_fixture_story(progress), AssetCatalog.load_gameplay_catalog(), null)
	menu.select_tab(MenuModel.Tab.ITEMS)
	var grid: Control = menu._pages.items.grid
	grid.focus_grid()
	menu.press("ArrowDown")
	menu.press("ArrowDown")
	assert_eq([grid.cursor(), grid.first_index()], [12, 6])
	progress.inventory.clear()
	for redraw: int in range(3):
		menu._render_content()
	assert_eq([grid.category, grid.cursor(), grid.first_index()], [0, 12, 6],
		"空背包仍可选择容量内的格子，刷新不改变导航")
	assert_false(menu.open_selected_item_actions())
	progress.itemCapacity[0] = 6
	menu.bind(menu_fixture_story(progress), menu.gameplay_catalog, null)
	assert_eq([grid.cursor(), grid.first_index()], [5, 0], "重新绑定容量时收回越界光标")
	grid.press_tab(3)
	assert_eq([grid.category, grid.cursor(), grid.first_index()], [3, 0, 0])
	var items: Control = menu._pages.items
	for layout: Array in [[3, 119], [0, 151], [3, 119]]:
		grid.press_tab(layout[0])
		await get_tree().process_frame
		assert_eq(items.count.global_position - items.global_position, Vector2(23, layout[1]))
		assert_eq(items.money.global_position - items.global_position, Vector2(211, layout[1]))


func test_clicking_another_item_closes_the_actions_menu() -> void:
	var progress: Dictionary = Story.initial_progress(0, 2)
	progress["inventory"] = {}
	for index in range(1, 3):
		progress["inventory"][str(ItemKind.id_of(ItemKind.Kind.CONSUMABLE, index))] = 1
	var menu: Control = load("res://game/menu/screen/menu/menu.tscn").instantiate()
	add_child_autofree(menu)
	menu.bind(menu_fixture_story(progress), AssetCatalog.load_gameplay_catalog(), null)
	menu.selected_tab = MenuModel.Tab.ITEMS
	menu._pages.items.grid.focus_grid()
	menu._render_content()
	menu.open_selected_item_actions()
	var grid: Control = menu._pages.items.grid
	grid.cell(1).pressed.emit()
	assert_eq([menu.selected_item_index, menu.item_actions_open], [1, false],
		"切换到另一个道具时关闭原动作菜单")
	grid.cell(1).pressed.emit()
	assert_true(menu.item_actions_open, "再次点击新道具可打开其动作菜单")
	grid.cell(2).pressed.emit()
	assert_eq([menu.selected_item_index, menu.item_actions_open], [2, false],
		"切换到空栏位也关闭动作菜单")


func test_discard_items_can_be_reopened_after_cancel_and_confirmation() -> void:
	var catalog: GameplayData = AssetCatalog.load_gameplay_catalog()
	var progress: Dictionary = Story.initial_progress(0, 2)
	progress["inventory"] = {"7008": 2, "3001": 2, "4001": 2, "7006": 1, "1001": 2}
	var menu: Control = load("res://game/menu/screen/menu/menu.tscn").instantiate()
	add_child_autofree(menu)
	menu.bind(menu_fixture_story(progress), catalog, null)
	menu.selected_tab = MenuModel.Tab.ITEMS
	menu._pages.items.grid.focus_grid()
	for entry: Array in [[7008, 0], [3001, 2], [4001, 3], [7006, 4], [1001, 0]]:
		var item_id: int = entry[0]
		menu._pages.items.grid.select_category(entry[1])
		var rows: Array = ItemInventoryRules.rows_for_bag(menu.story_runtime.progress, catalog, entry[1])
		menu._pages.items.grid.set_cursor(rows.find_custom(func(row: Dictionary) -> bool:
			return row.id == item_id))
		assert_true(menu.selected_item_index >= 0, "待丢弃物品在对应背包中")
		menu._render_content()
		if item_id == 7008:
			menu.open_selected_item_actions()
			menu.press("ArrowDown")
			menu.press("Enter")
			var cancel_page: Control = menu._pages.item_discard
			cancel_page.window.stop_transition()
			menu.press("Escape")
			await wait_seconds(0.5)
			assert_false(menu.item_discard_open, "取消后关闭丢弃框")
		assert_true(menu.open_selected_item_actions(), "物品可以打开动作菜单")
		if Menu.item_actions(menu._selected_inventory_item()).size() > 1:
			menu.press("ArrowDown")
		menu.press("Enter")
		var page: Control = menu._pages.item_discard
		assert_true(menu.item_discard_open and page.visible, "丢弃框重新打开")
		assert_eq(int(menu.item_discard_item.id), item_id, "丢弃框绑定当前物品")
		page.window.stop_transition()
		if menu.item_discard_step == 0:
			menu.press("Enter")
		menu.press("Enter")
		assert_true(is_same(menu.story_runtime.progress, progress), "丢弃直接更新共享进度")
		assert_false(menu.story_runtime.progress.inventory.has(str(item_id)), "确认后扣除所选数量")
		await wait_seconds(0.5)
		assert_false(menu.item_discard_open, "确认后关闭丢弃框")


## `Menu_Item_SetMenuList@0x4A49C`：第 7 组 9–18 的第二层状态号是 5（直用），其余是 9（选精灵）。
func test_capacity_item_expands_monster_capacity() -> void:
	assert_true(Menu.item_actions(_item(ItemKind.Kind.CASH_ITEM, 8)).has(Menu.ITEM_ACTION_USE),
		"精灵包菜单有使用选项")
	var catalog: GameplayData = AssetCatalog.load_gameplay_catalog()
	var item_id := ItemKind.id_of(ItemKind.Kind.CASH_ITEM, 8)
	var live := {"inventory": {str(item_id): 1}, "monsters": [], "monsterCapacity": 24,
		"itemCapacity": [99, 99, 99, 99, 99, 99], "parameter": {"moneyBalance": 0},
		"quests": {"slots": []}}
	var result: Dictionary = Menu.use_item(live, catalog, item_id, -1)
	assert_true(bool(result.get("ok", false)) and bool(result.get("consumed", false)),
		"精灵包可使用并消耗")
	assert_eq(int(live["monsterCapacity"]), 44, "精灵包扩容 +20")
	assert_false(live["inventory"].has(str(item_id)), "使用后扣掉精灵包")


func test_capacity_item_stops_at_max_and_shows_stack_message() -> void:
	var progress: Dictionary = Story.initial_progress(0, 2)
	progress.inventory = {"7008": 2}
	progress.monsterCapacity = SaveData.MONSTER_CAPACITY_MAX - 10
	var menu: Control = load("res://game/menu/screen/menu/menu.tscn").instantiate()
	add_child_autofree(menu)
	menu.bind(menu_fixture_story(progress), AssetCatalog.load_gameplay_catalog(), null)
	menu.selected_tab = MenuModel.Tab.ITEMS
	menu._pages.items.grid.focus_grid()
	menu._render_content()
	var changes: Array = []
	menu.progress_changed.connect(func(snapshot: Dictionary) -> void: changes.append(snapshot))
	var stack := FakeStack.new()
	add_child_autofree(stack)
	var previous = MessageStack.active
	MessageStack.active = stack
	menu.open_selected_item_actions()
	menu.press("Enter")
	assert_eq(progress.monsterCapacity, SaveData.MONSTER_CAPACITY_MAX, "扩容夹到上限")
	assert_eq(progress.inventory["7008"], 1, "扩容消耗一个精灵包")
	assert_false(menu.item_actions_open, "无目标道具使用后退出动作菜单")
	menu.press("Enter")
	assert_true(menu.item_actions_open, "再次按确认只打开动作菜单")
	assert_eq(progress.inventory["7008"], 1, "不会连续使用")
	menu.press("Enter")
	MessageStack.active = previous
	assert_eq(progress.monsterCapacity, SaveData.MONSTER_CAPACITY_MAX, "满额时容量不变")
	assert_eq(progress.inventory["7008"], 1, "满额时不消耗精灵包")
	assert_eq(changes.size(), 1, "满额时不提交无效变更")
	assert_eq(stack.last, [[-1, AssetCatalog.text_message(Msg.SOURCE, Msg.Id.ITEM_UNUSABLE)]],
		"满额时通过消息栈显示原版无法使用提示")
	assert_false(menu.item_actions_open, "使用失败后也退出动作菜单")


func test_direct_use_ignores_stale_action_selection() -> void:
	var progress: Dictionary = Story.initial_progress(0, 2)
	progress.inventory = {"7008": 3}
	var menu: Control = load("res://game/menu/screen/menu/menu.tscn").instantiate()
	add_child_autofree(menu)
	menu.bind(menu_fixture_story(progress), AssetCatalog.load_gameplay_catalog(), null)
	menu.selected_tab = MenuModel.Tab.ITEMS
	menu._pages.items.grid.focus_grid()
	menu._render_content()
	menu.open_selected_item_actions()
	var actions: Control = menu._pages.items.actions
	actions._select(0)
	assert_eq(progress.inventory["7008"], 2, "首次确认使用一个")
	actions._select(0)
	assert_eq(progress.inventory["7008"], 2, "动作菜单关闭后不能再次使用")
	assert_false(menu.item_actions_open, "直用后保持在物品列表")


func test_partial_discard_exits_and_blocks_grid_during_close() -> void:
	var progress: Dictionary = Story.initial_progress(0, 2)
	progress.inventory = {"7008": 3, "1001": 1}
	var menu: Control = load("res://game/menu/screen/menu/menu.tscn").instantiate()
	add_child_autofree(menu)
	menu.bind(menu_fixture_story(progress), AssetCatalog.load_gameplay_catalog(), null)
	menu.selected_tab = MenuModel.Tab.ITEMS
	menu._pages.items.grid.focus_grid()
	menu._render_content()
	var rows: Array = ItemInventoryRules.rows_for_bag(progress, menu.gameplay_catalog, 0)
	menu._pages.items.grid.set_cursor(rows.find_custom(func(row: Dictionary) -> bool: return row.id == 7008))
	menu._render_content()
	menu.open_selected_item_actions()
	menu.press("ArrowDown")
	menu.press("Enter")
	var page: Control = menu._pages.item_discard
	page.window.stop_transition()
	menu.press("ArrowLeft")
	menu.press("Enter")
	menu.press("Enter")
	assert_eq(progress.inventory["7008"], 1, "只丢弃选定的两个道具")
	page.decided.emit(1)
	assert_eq(progress.inventory["7008"], 1, "关窗期间重复确认不会再次丢弃")
	var selected_index: int = menu.selected_item_index
	var other_index := 0
	if selected_index == 0:
		other_index = 1
	menu._pages.items._on_item_focused(other_index)
	menu._pages.items._on_item_activated(other_index)
	menu.press("Enter")
	assert_true(menu.item_discard_open, "关窗动画期间仍锁定丢弃状态")
	assert_eq(menu.selected_item_index, selected_index, "关窗时不能穿透操作物品栏")
	assert_eq(progress.inventory["7008"], 1, "关窗期间不会再次丢弃")
	await wait_seconds(0.5)
	assert_false(menu.item_discard_open, "关窗动画结束后退出丢弃状态")
	assert_false(menu.item_actions_open, "不会返回连续丢弃动作菜单")
	page.decided.emit(1)
	assert_eq(progress.inventory["7008"], 1, "退出后不能再次丢弃")


func test_needs_target_follows_the_native_menu_list() -> void:
	assert_false(ItemEffect.needs_target(_item(ItemKind.Kind.CASH_ITEM, 9)), "随机球直用")
	assert_false(ItemEffect.needs_target(_item(ItemKind.Kind.CASH_ITEM, 13)), "随机书直用")
	assert_false(ItemEffect.needs_target(_item(ItemKind.Kind.CASH_ITEM, 18)), "经验加成直用")
	assert_true(ItemEffect.needs_target(_item(ItemKind.Kind.CASH_ITEM, 3)), "脑力上限要选精灵")
	assert_true(ItemEffect.needs_target(_item(ItemKind.Kind.CASH_ITEM, 21)), "清被动要选精灵")
	assert_true(ItemEffect.needs_target(_item(ItemKind.Kind.CONSUMABLE, 1)), "第 1 组都要选精灵")
	assert_false(ItemEffect.needs_target(_item(ItemKind.Kind.CASH_ITEM, 24)), "橙色直接使用")
	assert_true(ItemEffect.needs_target(_item(ItemKind.Kind.CASH_ITEM, 25)), "紫色选择精灵")


func test_level_supplements_catalog_and_replay() -> void:
	var catalog: GameplayData = AssetCatalog.load_gameplay_catalog()
	var live: Dictionary = Story.initial_progress(0, 2)
	live.inventory = {"7024": 1, "7025": 1}
	live.monsters = [{"species": 49, "level": 5, "nativeArguments": [49, 5, 0, -1, 0],
		"nickname": 0, "experience": 37, "hp": 1, "sp": 1, "feel": 0, "food": 100}]
	live.partyOrder = [0]
	live.parameter.level = 5
	live.parameter.development.experience = 23
	var offers := Menu.native_network_offers()
	for id in [7024, 7025]:
		assert_not_null(catalog.item(id), "新增道具进入总目录")
		assert_not_null(AssetCatalog.item_icon(catalog.item(id).icon), "新增图标可加载")
		assert_eq(AssetCatalog.item_icon(catalog.item(id).icon).get_size(),
			AssetCatalog.item_icon(catalog.item(7018).icon).get_size(), "与原爱之补充的消息图标尺寸一致")
		var expected_name := "紫色爱之补充"
		var expected_explanation := "选择一只精灵，获得升至下一等级所需的经验值。"
		if id == 7024:
			expected_name = "橙色爱之补充"
			expected_explanation = "主人公获得升至下一等级所需的经验值。"
		assert_eq(AssetCatalog.text_message("common/item_basic.dat", catalog.item(id).name_record),
			expected_name, "道具显示名称可解析")
		assert_eq(Menu.native_item_explanation(ItemInventoryRules.item_row(catalog.item(id)), Callable()),
			expected_explanation, "说明表明获得升级所需经验")
		assert_true(offers.any(func(offer: Dictionary) -> bool:
			return offer.id == id and offer.cash_price == 1000), "NET 货架出售该道具")
	var hero_before: Dictionary = live.duplicate(true)
	var hero := Menu.use_item(live, catalog, 7024, -1)
	assert_true(hero.get("consumed", false), "橙色道具直接消耗")
	assert_eq([live.parameter.level, live.parameter.development.experience,
		live.parameter.development.points],
		[6, 0, hero_before.parameter.development.points + 3], "补足升级经验并获得成长点")
	var monster := Menu.use_item(live, catalog, 7025, 0)
	assert_true(monster.get("consumed", false), "紫色道具消耗")
	assert_eq([live.monsters[0].level, live.monsters[0].nativeArguments[1],
		live.monsters[0].experience], [6, 6, 0], "补足所选精灵的升级经验")
	live.inventory = {"7024": 1, "7025": 1}
	live.parameter.level = 98
	live.monsters[0].level = 98
	live.monsters[0].nativeArguments[1] = 98
	assert_true(Menu.use_item(live, catalog, 7024, -1).consumed, "主角可升到满级")
	assert_true(Menu.use_item(live, catalog, 7025, 0).consumed, "精灵可升到满级")
	assert_eq([live.parameter.development.experience, live.monsters[0].experience], [0, 0],
		"达到满级时清除经验余量")
	live.inventory = {"7024": 1, "7025": 1}
	live.parameter.level = 99
	live.monsters[0].level = 99
	live.monsters[0].nativeArguments[1] = 99
	var capped: Dictionary = live.duplicate(true)
	assert_false(Menu.use_item(live, catalog, 7024, -1).ok, "主角满级拒绝使用")
	assert_false(Menu.use_item(live, catalog, 7025, 0).ok, "精灵满级拒绝使用")
	assert_eq(live, capped, "满级不消耗道具或改变进度")


func test_growth_supplements_catalog_effects_and_replay() -> void:
	var catalog: GameplayData = AssetCatalog.load_gameplay_catalog()
	var progress: Dictionary = Story.initial_progress(0, 2)
	progress.inventory = {"7026": 1, "7027": 1, "7028": 1}
	progress.monsters = [{"species": 49, "level": 5, "nativeArguments": [49, 5, 0, -1, 0],
		"nickname": 0, "experience": 37, "hp": 1, "sp": 1, "feel": 0, "food": 100,
		"brainCurrent": 4, "brainLimit": 5}]
	progress.partyOrder = [0]
	progress.guildCode = 90
	progress.parameter.development.growth = [1, 99, 7, 1, 1, 1]
	progress.parameter.development.masteryExperience = [0, 50, 123, 0, 0, 0]
	var names := ["黄色爱之补充", "青色爱之补充", "蓝色爱之补充"]
	var original: Image = AssetCatalog.item_icon(catalog.item(7018).icon).get_image()
	for id in [7026, 7027, 7028]:
		var item: ItemDefinition = catalog.item(id)
		assert_not_null(item)
		assert_true(ItemEffect.supports(_item(ItemKind.Kind.CASH_ITEM, id - 7000)))
		assert_eq(ItemEffect.needs_target(_item(ItemKind.Kind.CASH_ITEM, id - 7000)), id == 7027)
		assert_eq(ItemEffect.apply({}, _item(ItemKind.Kind.CASH_ITEM, id - 7000)).error,
			ItemEffect.item_text("menu_only"), "战斗中不可使用")
		assert_eq(AssetCatalog.text_message("common/item_basic.dat", item.name_record), names[id - 7026])
		assert_false(Menu.native_item_explanation(ItemInventoryRules.item_row(item), Callable()).is_empty())
		assert_true(Menu.native_network_offers().any(func(offer: Dictionary) -> bool:
			return offer.id == id and offer.cash_price == 1000))
		var icon: Image = AssetCatalog.item_icon(item.icon).get_image()
		assert_eq(icon.get_size(), original.get_size())
		var color := icon.get_pixel(5, 9)
		if id == 7026:
			assert_true(color.r > 0.7 and color.g > 0.7 and color.b < 0.2, "黄色图标")
		elif id == 7027:
			assert_true(color.r < 0.2 and color.g > 0.7 and color.b > 0.7, "青色图标")
		else:
			assert_true(color.b > 0.7 and color.r < 0.3 and color.g < 0.6, "蓝色图标")
		assert_true(_same_alpha(icon, original), "图标轮廓与原补充剂一致")
		var target := _supplement_target(id)
		assert_true(Menu.use_item(progress, catalog, id, target).consumed)
	assert_eq(progress.guildCode, 89, "黄色提升一名 RANK")
	assert_eq(progress.monsters[0].brainCurrent, 5, "青色提升所选精灵的强化等级")
	assert_eq(progress.parameter.development.growth, [1, 99, 8, 1, 1, 1])
	assert_eq(progress.parameter.development.masteryExperience, [0, 50, 0, 0, 0, 0],
		"蓝色只补足当前属性的升级经验，不改变其他属性")


func test_growth_supplements_reject_unavailable_and_capped_targets() -> void:
	var catalog: GameplayData = AssetCatalog.load_gameplay_catalog()
	var progress: Dictionary = Story.initial_progress(0, 2)
	progress.inventory = {"7026": 1, "7027": 1, "7028": 1}
	progress.monsters = [{"species": 49, "level": 5, "nativeArguments": [49, 5, 0, -1, 0],
		"nickname": 0, "experience": 0, "hp": 1, "sp": 1, "feel": 0, "food": 100,
		"brainCurrent": 5, "brainLimit": 5}]
	progress.guildCode = 1
	progress.parameter.development.growth[2] = 99
	var before: Dictionary = progress.duplicate(true)
	for id in [7026, 7027, 7028]:
		var target := _supplement_target(id)
		assert_false(Menu.use_item(progress, catalog, id, target).ok, "达到上限不可使用")
	assert_eq(progress, before, "达到上限不消耗道具或改变进度")
	progress.parameter.preferredMastery = -1
	before = progress.duplicate(true)
	assert_false(Menu.use_item(progress, catalog, 7028, -1).ok, "没有当前属性时不可使用")
	assert_eq(progress, before)


func test_growth_supplements_reach_the_last_level() -> void:
	var catalog: GameplayData = AssetCatalog.load_gameplay_catalog()
	var progress: Dictionary = Story.initial_progress(0, 2)
	progress.inventory = {"7026": 1, "7027": 1, "7028": 1}
	progress.monsters = [{"species": 49, "level": 5, "nativeArguments": [49, 5, 0, -1, 0],
		"nickname": 0, "experience": 0, "hp": 1, "sp": 1, "feel": 0, "food": 100,
		"brainCurrent": 98, "brainLimit": 99}]
	progress.guildCode = 2
	progress.parameter.development.growth[2] = 98
	progress.parameter.development.masteryExperience[2] = 17
	var before: Dictionary = progress.duplicate(true)
	assert_false(Menu.use_item(progress, catalog, 7027, -1).ok, "青色必须选择精灵")
	assert_false(Menu.use_item(progress, catalog, 7026, 0).ok, "黄色不能用于精灵")
	assert_false(Menu.use_item(progress, catalog, 7028, 0).ok, "蓝色不能用于精灵")
	assert_eq(progress, before, "错误目标不消耗道具")
	for id in [7026, 7027, 7028]:
		assert_true(Menu.use_item(progress, catalog, id, _supplement_target(id)).consumed)
	assert_eq([progress.guildCode, progress.monsters[0].brainCurrent,
		progress.parameter.development.growth[2], progress.parameter.development.masteryExperience[2]],
		[1, 99, 99, 0], "可以提升到各自的最高等级")


func test_cyan_supplement_opens_monster_selection() -> void:
	var progress: Dictionary = Story.initial_progress(0, 2)
	progress.inventory = {"7027": 1}
	progress.monsters = [{"species": 49, "level": 5, "nativeArguments": [49, 5, 0, -1, 0],
		"nickname": 0, "experience": 0, "hp": 1, "sp": 1, "feel": 0, "food": 100,
		"brainCurrent": 3, "brainLimit": 5}]
	var menu: Control = load("res://game/menu/screen/menu/menu.tscn").instantiate()
	add_child_autofree(menu)
	menu.bind(menu_fixture_story(progress), AssetCatalog.load_gameplay_catalog(), null)
	menu.selected_tab = MenuModel.Tab.ITEMS
	menu._pages.items.grid.focus_grid()
	menu._render_content()
	assert_true(menu.use_selected_item())
	assert_true(menu.item_target_open, "青色道具应选择精灵")
	assert_true(menu.use_selected_item_on_target())
	assert_eq(menu.story_runtime.progress.monsters[0].brainCurrent, 4)


func test_ultimate_ball_is_a_debug_capture_item() -> void:
	var catalog: GameplayData = AssetCatalog.load_gameplay_catalog()
	var item := catalog.item(7030)
	assert_eq(AssetCatalog.text_message("common/item_basic.dat", item.name_record), "究极M精灵球")
	assert_eq(ItemInventoryRules.bag_of(item.type, item.index), ItemInventoryRules.Bag.CAPTURE_BALLS)
	assert_eq(ItemInventoryRules.max_stack(item.type, item.index), 1)
	var row := ItemInventoryRules.item_row(item)
	assert_false(ItemEffect.supports(row))
	assert_true(Menu.native_item_explanation(row, Callable()).contains("必定捕获"))
	assert_false(Menu.native_network_offers().any(func(offer: Dictionary) -> bool:
		return offer.id == item.id))
	var icon: Image = AssetCatalog.item_icon(item.icon).get_image()
	var original: Image = AssetCatalog.item_icon(catalog.item(7007).icon).get_image()
	assert_eq(icon.get_size(), original.get_size())
	var hues := {}
	for y in icon.get_height():
		for x in icon.get_width():
			var pixel := icon.get_pixel(x, y)
			var source := original.get_pixel(x, y)
			if pixel != source:
				assert_eq(pixel.a, source.a)
				assert_true(source.g > source.r and source.b > source.r)
				hues[int(pixel.h * 6)] = true
	assert_eq(hues.size(), 6)


func test_talent_book_assigns_and_replays() -> void:
	var catalog: GameplayData = AssetCatalog.load_gameplay_catalog()
	var item: ItemDefinition = catalog.item(7029)
	var row := ItemInventoryRules.item_row(item)
	assert_eq(AssetCatalog.text_message("common/item_basic.dat", item.name_record), "天赋的咒语书")
	assert_true(ItemEffect.supports(row) and ItemEffect.needs_target(row))
	assert_eq(ItemEffect.apply({}, row).error, ItemEffect.item_text("menu_only"))
	assert_false(Menu.native_item_explanation(row, Callable()).is_empty())
	assert_true(Menu.native_network_offers().any(func(offer: Dictionary) -> bool:
		return offer.id == 7029 and offer.cash_price == 1000))
	var icon: Image = AssetCatalog.item_icon(item.icon).get_image()
	var original: Image = AssetCatalog.item_icon(catalog.item(7021).icon).get_image()
	assert_eq(icon.get_size(), original.get_size())
	assert_true(icon.get_pixel(10, 4).get_luminance() < 0.3, "咒语书主体为黑色")
	var outline_preserved := true
	for y in range(original.get_height()):
		for x in range(original.get_width()):
			if original.get_pixel(x, y) == Color8(50, 0, 0) and \
					icon.get_pixel(x, y) != original.get_pixel(x, y):
				outline_preserved = false
	assert_true(outline_preserved, "保留原咒语书的通用边缘颜色")

	var progress: Dictionary = Story.initial_progress(0, 2)
	progress.inventory = {"7029": 1}
	progress.monsters = [{"species": 49, "level": 50, "nativeArguments": [49, 50, 0, -1, 0],
		"nickname": 6, "hp": 1, "sp": 1, "feel": 0, "food": 100}]
	var old_details := Menu.native_member_details(progress, catalog, 0)
	progress.monsters[0].hp = old_details.ball.max_hp
	var seed := 0
	while ItemEffect.roll_talent({"random_seed": seed}) != 5:
		seed += 1
		if seed >= 100:
			break
	assert_true(seed < 100, "固定种子可抽到降低 HP 的词条")
	var before: Dictionary = progress.duplicate(true)
	assert_false(Menu.use_item(progress, catalog, 7029, -1, seed).ok, "必须选择目标")
	assert_eq(progress, before, "错误目标不消耗道具")
	assert_true(Menu.use_item(progress, catalog, 7029, 0, seed).consumed)
	assert_eq(progress.monsters[0].nickname, 5, "覆盖已有词条")
	var new_details := Menu.native_member_details(progress, catalog, 0)
	assert_true(new_details.ball.max_hp < old_details.ball.max_hp, "词条改变派生属性")
	assert_eq(progress.monsters[0].hp, new_details.ball.max_hp, "当前 HP 不超过新上限")
	assert_eq(progress.monsters[0].sp, 1, "不恢复当前 SP")
	var after: Dictionary = progress.duplicate(true)
	assert_false(Menu.use_item(progress, catalog, 7029, 0, seed).ok, "用完后不能使用")
	assert_eq(progress, after)

	progress.inventory = {"7029": 1}
	progress.monsters[0].erase("nickname")
	assert_true(Menu.use_item(progress, catalog, 7029, 0, seed).consumed, "旧存档缺少词条时可赋予")
	assert_eq(progress.monsters[0].nickname, 5)


func test_talent_book_selects_monster_without_success_message() -> void:
	var catalog: GameplayData = AssetCatalog.load_gameplay_catalog()
	var progress: Dictionary = Story.initial_progress(0, 2)
	progress.inventory = {"7029": 1}
	progress.monsters = [{"species": 49, "level": 5, "nativeArguments": [49, 5, 0, -1, 0],
		"nickname": 0, "hp": 0, "sp": 1, "feel": 0, "food": 100}]
	var menu: Control = load("res://game/menu/screen/menu/menu.tscn").instantiate()
	add_child_autofree(menu)
	menu.bind(menu_fixture_story(progress), catalog, null)
	menu.selected_tab = MenuModel.Tab.ITEMS
	menu._pages.items.grid.focus_grid()
	menu._render_content()
	assert_true(menu.use_selected_item())
	assert_true(menu.item_target_open, "打开精灵选择窗")
	var stack := FakeStack.new()
	add_child_autofree(stack)
	var previous = MessageStack.active
	MessageStack.active = stack
	assert_true(menu.use_selected_item_on_target(), "可给倒下的精灵赋予词条")
	assert_true(progress.monsters[0].nickname >= 1 and progress.monsters[0].nickname <= 6)
	assert_eq(progress.monsters[0].hp, 0, "不复活目标")
	assert_true(stack.last.is_empty(), "获得词条时不显示栈消息")
	assert_false(progress.inventory.has("7029"), "直接消耗共享进度中的道具")
	assert_false(menu.use_selected_item_on_target(), "用完后继续使用失败")
	assert_false(stack.last.is_empty(), "用完后仍提示无法使用")
	MessageStack.active = previous
	assert_true(menu.item_target_open, "用完不关闭选择窗")


func test_purple_supplement_reuses_monster_selection() -> void:
	var progress: Dictionary = Story.initial_progress(0, 2)
	progress.inventory = {"7025": 2}
	progress.monsters = [{"species": 49, "level": 5, "nativeArguments": [49, 5, 0, -1, 0],
		"nickname": 0, "experience": 10, "hp": 1, "sp": 1, "feel": 0, "food": 100}]
	progress.monsters.append(progress.monsters[0].duplicate(true))
	progress.partyOrder = [0, 1]
	var menu: Control = load("res://game/menu/screen/menu/menu.tscn").instantiate()
	add_child_autofree(menu)
	menu.bind(menu_fixture_story(progress), AssetCatalog.load_gameplay_catalog(), null)
	menu.selected_tab = MenuModel.Tab.ITEMS
	menu._pages.items.grid.focus_grid()
	menu._render_content()
	assert_true(menu.use_selected_item(), "紫色道具打开现有精灵选择窗")
	assert_true(menu.item_target_open, "选择前不消耗")
	assert_true(menu.use_selected_item_on_target(), "选择精灵后升级")
	assert_true(menu.item_target_open, "使用后保持精灵选择窗")
	menu._pages.item_target._party.grid.move_step(1)
	assert_true(menu.use_selected_item_on_target(), "可继续选择另一只精灵使用")
	assert_eq([menu.story_runtime.progress.monsters[0].level, menu.story_runtime.progress.monsters[1].level],
		[6, 6], "两只精灵分别升级")
	assert_true(menu.item_target_open, "道具用完后选择窗仍保持打开")
	assert_false(menu.use_selected_item_on_target(), "道具用完后不能再使用")
	menu.cancel_item_target()
	assert_false(menu.item_target_open, "取消时关闭选择窗")


func test_skill_book_names_use_rarity_colors() -> void:
	var catalog: GameplayData = AssetCatalog.load_gameplay_catalog()
	var progress: Dictionary = Story.initial_progress(0, 2)
	var menu: Control = load("res://game/menu/screen/menu/menu.tscn").instantiate()
	add_child_autofree(menu)
	menu.bind(menu_fixture_story(progress), catalog, null)
	var page: Control = menu._pages.items
	var title: Control = page.get_node("BookDetailFrame/HeaderClip/Content/SelectedItem")
	var row := ItemInventoryRules.item_row(catalog.item(4001))
	for grade in range(SlotGrade.ITEM_GRADE_RGB.size()):
		row.grade_index = grade
		page._present_book(row)
		assert_eq(title.color, SlotGrade.ITEM_GRADE_RGB[grade], "技能书标题使用对应品级色")
	var detail: Control = load("res://game/menu/item/item_description/item_description.tscn").instantiate()
	add_child_autofree(detail)
	var detail_title: Control = detail.get_node("HeaderClip/SelectedItem")
	var ordinary_color: Color = detail_title.color
	detail.present_id(4001, 1, 3)
	assert_eq(detail_title.color, SlotGrade.of(catalog.item(4001).grade_index, false),
		"共用说明中的技能书标题使用品级色")
	detail.present_id(1000, 1, 0)
	assert_eq(detail_title.color, ordinary_color, "普通物品恢复原来的名称颜色")


func test_passive_upgrade_menu_replay_and_save() -> void:
	var catalog: GameplayData = AssetCatalog.load_gameplay_catalog()
	var card_id := 1020 # 水属性技能上升卡
	var progress: Dictionary = Story.initial_progress(0, 2)
	progress.inventory = {str(card_id): 2}
	progress.monsters = [{"species": 0, "level": 5,
		"nativeArguments": [0, 5, 0, -1, 0], "nickname": 0, "hp": 1, "sp": 1,
		"passiveSlots": [[1, 9], [0, 0], [0, 0], [0, 0], [0, 0], [0, 0]]},
		{"species": 5, "level": 5,
		"nativeArguments": [5, 5, 0, -1, 0], "nickname": 0, "hp": 1, "sp": 1,
		"passiveSlots": [[1, 8], [0, 0], [0, 0], [0, 0], [0, 0], [0, 0]]}]
	progress.partyOrder = []
	var before := progress.duplicate(true)
	var menu: Control = load("res://game/menu/screen/menu/menu.tscn").instantiate()
	add_child_autofree(menu)
	menu.bind(menu_fixture_story(progress), catalog, null)
	menu.selected_tab = MenuModel.Tab.ITEMS
	menu._pages.items.grid.focus_grid()
	menu._render_content()
	menu.open_selected_item_actions()
	menu.press("Enter")
	assert_true(menu.item_target_open, "升级卡从道具菜单进入持有精灵选择窗")
	assert_false(menu.confirm_item_target(), "绿海龟的技能已到上限")
	assert_eq(progress, before, "失败时不能修改活进度")
	menu._pages.item_target._party.grid.move_step(1)
	assert_true(menu.confirm_item_target(), "水属性卡可升级河童的技能，即使它与绿海龟的 kind 不同")
	assert_eq([progress.monsters[1].passiveSlots[0], progress.inventory[str(card_id)]],
		[[1, 9], 1], "技能升到九级并消耗一张卡")
	assert_false(menu.confirm_item_target(), "达到上限后不再升级")
	assert_eq(progress.inventory[str(card_id)], 1, "达到上限不消耗卡")
	var directory := "user://passive-upgrade-%d-%d" % [OS.get_process_id(), Time.get_ticks_usec()]
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(directory))
	var store := SaveStore.new(directory, Callable(Story, "initial_progress"),
		Callable(Story, "validate_progress"), Callable(Story, "save_summary"))
	assert_eq(store.save(0, progress), OK, "升级后的进度可写入存档")
	var loaded: Dictionary = store.load_slot(0).progress
	assert_eq(loaded.monsters[1].passiveSlots[0], [1, 9], "重新读取保留技能等级")
	var definition: PassiveDefinition = catalog.passive(1)
	var ball: Dictionary = Menu.native_member_details(loaded, catalog, 1).ball
	assert_eq(ball.passives[definition.effect], definition.base + 8 * definition.increment,
		"重新构造战斗属性时按保存的等级计算被动效果")
	store.delete_slot(0)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(directory))


func test_passive_upgrade_cards_match_only_their_native_attribute() -> void:
	var catalog: GameplayData = AssetCatalog.load_gameplay_catalog()
	# 各系首只精灵，按 item_mon.dat 的水、火、木、风、光、暗顺序列出对应卡。
	var cards := {0: 1020, 22: 1019, 44: 1021, 66: 1024, 88: 1023, 110: 1022}
	var mismatches: Array[String] = []
	for species: int in cards:
		for card_id: int in cards.values():
			var progress: Dictionary = Story.initial_progress(0, 2)
			progress.inventory = {str(card_id): 1}
			progress.monsters = [{"species": species, "level": 5,
				"nativeArguments": [species, 5, 0, -1, 0], "nickname": 0, "hp": 1, "sp": 1,
				"passiveSlots": [[1, 1], [0, 0], [0, 0], [0, 0], [0, 0], [0, 0]]}]
			var result := Menu.use_item(progress, catalog, card_id, 0)
			var matches := card_id == int(cards[species])
			var expected := ItemEffect.Code.PASSIVE_UPGRADE_DONE if matches else ItemEffect.Code.PASSIVE_UPGRADE_WRONG_KIND
			if result.get("code") != expected or result.get("consumed") != matches:
				mismatches.append("精灵 %d，卡 %d，结果 %s" % [species, card_id, result])
	assert_eq(mismatches, [], "仅同属性卡可升级并消耗")


func test_fire_card_rejects_water_kappa() -> void:
	var progress: Dictionary = Story.initial_progress(0, 2)
	progress.inventory = {"1019": 1}
	progress.monsters = [{"species": 5, "level": 5,
		"nativeArguments": [5, 5, 0, -1, 0], "nickname": 0, "hp": 1, "sp": 1,
		"passiveSlots": [[1, 1], [0, 0], [0, 0], [0, 0], [0, 0], [0, 0]]}]
	var before := progress.duplicate(true)
	var result := Menu.use_item(progress, AssetCatalog.load_gameplay_catalog(), 1019, 0)
	assert_eq(AssetCatalog.text_message(Msg.SOURCE, result.message_id), "技能卡与精灵属性不匹配")
	assert_eq(progress, before, "火属性卡不能升级水属性河童，也不扣卡")


func test_passive_upgrade_business_rejection_keeps_shared_progress() -> void:
	var catalog: GameplayData = AssetCatalog.load_gameplay_catalog()
	var card_id := 1021 # 49 号精灵为木属性
	var progress: Dictionary = Story.initial_progress(0, 2)
	progress.inventory = {str(card_id): 1}
	progress.monsters = [{"species": 49, "level": 5,
		"nativeArguments": [49, 5, 0, -1, 0], "nickname": 0, "hp": 1, "sp": 1,
		"passiveSlots": [[1, 1], [0, 0], [0, 0], [0, 0], [0, 0], [0, 0]]}]
	var menu: Control = load("res://game/menu/screen/menu/menu.tscn").instantiate()
	add_child_autofree(menu)
	menu.bind(menu_fixture_story(progress), catalog, null)
	menu.selected_tab = MenuModel.Tab.ITEMS
	menu._pages.items.grid.focus_grid()
	menu._render_content()
	menu.open_selected_item_actions()
	menu.press("Enter")
	progress.monsters[0].passiveSlots[0] = [1, 9]
	assert_false(menu.confirm_item_target(), "达到上限不能报告升级成功")
	assert_eq([menu.story_runtime.progress.monsters[0].passiveSlots[0],
		menu.story_runtime.progress.inventory[str(card_id)]], [[1, 9], 1], "业务拒绝不消耗道具")


func test_skill_book_mix_selects_owned_monster() -> void:
	var catalog: GameplayData = AssetCatalog.load_gameplay_catalog()
	var progress: Dictionary = Story.initial_progress(0, 2)
	var book := ItemInventoryRules.item_row(catalog.item(4001))
	progress.inventory = {"4001": 1}
	for slot: int in Menu.MIX_RECIPE_SLOTS:
		var recipe: int = book.detail_slots[slot]
		if recipe != 0:
			progress.inventory[str(ItemKind.id_of(ItemKind.Kind.MATERIAL,
				recipe & Menu.MIX_RECIPE_INDEX_MASK)).pad_zeros(10)] = \
				(recipe >> Menu.MIX_RECIPE_COUNT_SHIFT) & Menu.MIX_RECIPE_COUNT_MASK
	progress.parameter.moneyBalance = 500
	progress.monsters = [{"species": 49, "level": 5,
		"nativeArguments": [49, 5, 0, -1, 0], "nickname": 0, "hp": 1, "sp": 1}]
	progress.partyOrder = []
	var menu: Control = load("res://game/menu/screen/menu/menu.tscn").instantiate()
	add_child_autofree(menu)
	menu.bind(menu_fixture_story(progress), catalog, null)
	menu.selected_tab = MenuModel.Tab.ITEMS
	menu._pages.items.grid.select_category(3)
	menu._pages.items.grid.focus_grid()
	menu._render_content()
	menu.open_selected_item_actions()
	menu.press("Enter")
	assert_true(menu.item_target_open, "合成可选择未出战的持有精灵")
	assert_eq(int(menu.item_target_item.get("id", -1)), 4001, "选择窗保留技能书")
	var skill_slot = menu._pages.item_target._party.get_node("Monster/Skills/Slots/Skill0")
	assert_eq(skill_slot.learned_level, 0, "合成前技能槽为空")
	var stack := FakeStack.new()
	add_child_autofree(stack)
	var previous = MessageStack.active
	MessageStack.active = stack
	assert_true(menu.confirm_item_target(), "确认目标后合成")
	assert_eq(progress.monsters[0].passiveSlots[0], [1, 1], "技能写入目标精灵")
	assert_eq(skill_slot.learned_level, 1, "合成后精灵资料立即显示被动等级")
	assert_true(skill_slot.icon_view.visible and skill_slot.icon_view.texture != null,
		"合成后精灵资料显示技能书图标")
	menu.party_details_open = true
	var detail = menu._pages.party_detail
	detail.present(progress.monsters[0], Menu.native_member_details(progress, catalog, 0))
	var detail_slot = detail.monster.get_node("Skills/Slots/Skill0")
	assert_eq(detail_slot.learned_level, 1, "精灵详情页也显示合成后的技能等级")
	var skill_name_key: String = catalog.item(4001).result_name_record
	assert_true(detail.monster.get_node("Skills/Description").text.contains(
		AssetCatalog.text_message("common/item_skill.dat", skill_name_key)),
		"选中被动技能时显示技能名称")
	var skill_line: Dictionary = detail.monster.get_node("Skills/Description").line
	assert_false(skill_line.text.contains("#C"), "技能描述不显示颜色控制码")
	assert_eq(skill_line.glyphs[0].color, Color8(0xC6, 0x76, 0xFB), "技能名称使用书的品级颜色")
	detail.monster._present_active("")
	assert_eq(detail.monster.get_node("Skills/ActiveClip").line.text, "--", "主动技能缺失时保留占位文字")
	menu.party_details_open = false
	assert_eq(progress.parameter.moneyBalance, 300, "合成扣除金币")
	assert_true(progress.inventory.is_empty(), "技能书及带前导零的材料均按原键扣完")
	assert_true(menu.item_target_open, "合成后保留精灵选择窗")
	var definition: ItemDefinition = catalog.item(4001)
	var skill_name := AssetCatalog.text_message("common/item_skill.dat",
		definition.result_name_record)
	assert_eq(stack.last, [[-1, AssetCatalog.text_message(Msg.SOURCE, Msg.Id.ITEM_MIX_DONE) % [
		RewardGrant.ITEM_GRADE_COLORS[definition.grade_index], skill_name, "#C0"]]],
		"成功消息按书的品级和技能名格式化")
	assert_false(menu.confirm_item_target(), "用完后不能继续合成")
	MessageStack.active = previous
	assert_eq(stack.last.back(), [-1, AssetCatalog.text_message(Msg.SOURCE, Msg.Id.ITEM_UNUSABLE)],
		"技能书用完后提示无法使用")
	assert_eq(progress.monsters[0].passiveSlots[0], [1, 1], "重复尝试不改变技能")
	assert_eq(progress.parameter.moneyBalance, 100, "技能书耗尽仍按原版先扣费")
	assert_true(menu.item_target_open, "重复提示不关闭选择窗")


func test_skill_book_rejects_other_rarities_of_same_effect() -> void:
	var catalog: GameplayData = AssetCatalog.load_gameplay_catalog()
	for existing_id in [0, 1, 2]:
		for selected_id in [0, 1, 2]:
			var progress := {"monsters": [{"nativeArguments": [49, 5, 0, -1, 0],
				"passiveSlots": [[existing_id, 1], [0, 0], [0, 0], [0, 0], [0, 0], [0, 0]]}],
				"inventory": {str(4000 + selected_id): 1}, "parameter": {"moneyBalance": 200}}
			var result := Menu.mix_item(progress, ItemInventoryRules.item_row(catalog.item(4000 + selected_id)),
				0, catalog)
			assert_eq(result.code, ItemEffect.Code.MIX_DUPLICATE, "不同稀有度的同类技能不能共存")
			assert_eq(progress.monsters[0].passiveSlots[0], [existing_id, 1], "原技能保持不变")
	var progress := {"monsters": [{"nativeArguments": [49, 5, 0, -1, 0],
		"passiveSlots": [[0, 1], [0, 0], [0, 0], [0, 0], [0, 0], [0, 0]]}],
		"inventory": {"4003": 1}, "parameter": {"moneyBalance": 200}}
	var distinct := ItemInventoryRules.item_row(catalog.item(4003))
	distinct.detail_slots = [0, 0, 0]
	assert_eq(Menu.mix_item(progress, distinct, 0, catalog).code, ItemEffect.Code.MIX_DONE,
		"不同类型技能可合成到空槽")
	var down := {"monsters": [{"hp": 0, "nativeArguments": [49, 5, 0, -1, 0],
		"passiveSlots": [[0, 0], [0, 0], [0, 0], [0, 0], [0, 0], [0, 0]]}],
		"inventory": {"4000": 1, "4003": 1}, "parameter": {"moneyBalance": 200}}
	assert_eq(Menu.mix_item(down, distinct, 0, catalog).code, ItemEffect.Code.TARGET_DOWN,
		"倒下的精灵不能合成")
	assert_eq(down.parameter.moneyBalance, 0, "倒下时仍按原版先扣费")
	assert_eq(down.monsters[0].passiveSlots[0], [0, 0], "倒下时不会写入技能")
	var first_book := ItemInventoryRules.item_row(catalog.item(4000))
	first_book.detail_slots = [0, 0, 0]
	down.monsters[0].hp = 1
	down.parameter.moneyBalance = 200
	assert_eq(Menu.mix_item(down, first_book, 0, catalog).code, ItemEffect.Code.MIX_DONE,
		"编号为零的技能书可以合成")
	assert_eq(down.monsters[0].passiveSlots[0], [0, 1], "编号为零的技能正确写入")


func test_green_supplement_persists() -> void:
	var catalog: GameplayData = AssetCatalog.load_gameplay_catalog()
	var before: Dictionary = Story.initial_progress(0, 2)
	before.inventory = {"7017": 2}
	var after: Dictionary = before.duplicate(true)
	assert_true(Menu.use_item(after, catalog, 7017, -1).consumed, "绿色道具首次消耗")
	assert_true(after.parameter[Story.AUTO_EXPERIENCE_BONUS_KEY], "永久效果写入存档参数")
	var saved: Dictionary = JSON.parse_string(JSON.stringify(after))
	assert_true(saved.parameter[Story.AUTO_EXPERIENCE_BONUS_KEY], "永久效果经过存档序列化保留")
	assert_true(Story.validate_progress(after, 0), "永久加成可通过存档校验")
	assert_false(Menu.use_item(after, catalog, 7017, -1).consumed, "重复使用不消耗")


func test_supplement_text_uses_active_translation() -> void:
	var previous_locale := TranslationServer.get_locale()
	var translation := Translation.new()
	translation.locale = "en"
	translation.add_message("game/item:hero_level_description", "Hero experience")
	translation.add_message("game/item:monster_level_description", "Monster experience")
	translation.add_message("game/item:rank_level_description", "Rank")
	translation.add_message("game/item:monster_enhancement_description", "Enhancement")
	translation.add_message("game/item:mastery_level_description", "Mastery")
	translation.add_message("game/item:menu_only", "Menu only")
	translation.add_message("game/item:hero_level_max", "Hero level maximum")
	TranslationServer.add_translation(translation)
	TranslationServer.set_locale("en")
	assert_eq(Menu.native_item_explanation(_item(ItemKind.Kind.CASH_ITEM, 17),
		func(_id: int) -> String: return "Automatic 100%% experience"),
		"Automatic 100% experience", "绿色说明使用原版记录并还原百分号")
	assert_eq(Menu.native_item_explanation(_item(ItemKind.Kind.CASH_ITEM, 24), Callable()),
		"Hero experience", "橙色说明使用当前语言")
	assert_eq(Menu.native_item_explanation(_item(ItemKind.Kind.CASH_ITEM, 25), Callable()),
		"Monster experience", "紫色说明使用当前语言")
	for entry in [[26, "Rank"], [27, "Enhancement"], [28, "Mastery"]]:
		assert_eq(Menu.native_item_explanation(_item(ItemKind.Kind.CASH_ITEM, entry[0]), Callable()),
			entry[1], "新道具说明使用当前语言")
	assert_eq(ItemEffect.apply({}, _item(ItemKind.Kind.CASH_ITEM, 24)).error,
		"Menu only", "使用错误使用当前语言")
	var progress: Dictionary = Story.initial_progress(0, 2)
	progress.parameter.level = 99
	progress.inventory = {"7024": 1}
	assert_eq(Menu.use_item(progress, AssetCatalog.load_gameplay_catalog(), 7024, -1).error,
		"Hero level maximum", "满级提示使用当前语言")
	TranslationServer.set_locale(previous_locale)
	TranslationServer.remove_translation(translation)


func test_level_icons_match_original_item_shape() -> void:
	var catalog: GameplayData = AssetCatalog.load_gameplay_catalog()
	var original: Image = AssetCatalog.item_icon(catalog.item(7018).icon).get_image()
	for id in [7024, 7025]:
		var icon: Image = AssetCatalog.item_icon(catalog.item(id).icon).get_image()
		assert_eq(icon.get_size(), original.get_size(), "与原道具图标尺寸一致")
		assert_true(_same_alpha(icon, original), "与原道具图标的透明轮廓一致")


func _same_alpha(icon: Image, original: Image) -> bool:
	for y in range(original.get_height()):
		for x in range(original.get_width()):
			if icon.get_pixel(x, y).a != original.get_pixel(x, y).a:
				return false
	return true


func _supplement_target(id: int) -> int:
	if id == 7027:
		return 0
	return -1


func test_green_supplement_icon_is_green() -> void:
	var catalog: GameplayData = AssetCatalog.load_gameplay_catalog()
	var icon: Image = AssetCatalog.item_icon(catalog.item(7017).icon).get_image()
	var color := icon.get_pixel(5, 9)
	assert_true(color.g > 0.7 and color.r < 0.2 and color.b < 0.4,
		"绿色爱之补充的瓶身应显示为绿色")


func test_supplement_icon_highlights_match_their_colors() -> void:
	var catalog: GameplayData = AssetCatalog.load_gameplay_catalog()
	for id in [7017, 7018, 7024, 7025, 7026, 7027, 7028]:
		var icon: Image = AssetCatalog.item_icon(catalog.item(id).icon).get_image()
		var main := icon.get_pixel(5, 9)
		for y in [12, 14]:
			var color := icon.get_pixel(5, y)
			var matches := false
			match id:
				7017:
					matches = color.g > color.r and color.g > color.b
				7018:
					matches = color.r > color.g and color.r > color.b
				7024:
					matches = color.r > color.g and color.g > color.b
				7025:
					matches = color.b > color.r and color.r > color.g
				7026:
					matches = color.r > color.b and color.g > color.b and absf(color.r - color.g) < 0.1
				7027:
					matches = color.g > color.r and color.b > color.r and absf(color.g - color.b) < 0.1
				7028:
					matches = color.b > color.g and color.g > color.r
			assert_true(matches, "道具 %d 的中间高光应与瓶身颜色一致" % id)
			assert_gt(color.r + color.g + color.b, main.r + main.g + main.b,
				"道具 %d 的中间高光应比瓶身更浅" % id)


## 无目标直用：`Ball_stdUse:123-127` 的守卫只在传了目标时才查「对象倒下」。
## 第 7 组 17：有目标且 hp=0 → TARGET_DOWN；没目标则开启永久加成。
func test_direct_use_skips_the_target_down_guard() -> void:
	var item := _item(ItemKind.Kind.CASH_ITEM, 17)
	item["parameter"] = {}
	var targeted: Dictionary = ItemEffect.apply({"hp": 0}, item)
	assert_eq(int(targeted.get("code", -1)), ItemEffect.Code.TARGET_DOWN,
		"传了目标且它倒着 → 目标倒下")
	var direct: Dictionary = ItemEffect.apply({}, item)
	assert_true(int(direct.get("code", ItemEffect.Code.TARGET_DOWN)) != ItemEffect.Code.TARGET_DOWN,
		"不传目标就不查倒下")
	assert_true(bool(direct.get("consumed", false)), "直接使用会消耗一件")
	# 第 7 组 18（经验加成）也是直用：没有精灵也要能生效并扣掉一件。
	var bonus := _item(ItemKind.Kind.CASH_ITEM, 18)
	bonus["parameter"] = {"moneyBalance": 0}
	var used: Dictionary = ItemEffect.apply({}, bonus)
	assert_true(bool(used.get("ok", false)) and bool(used.get("consumed", false)),
		"经验加成无目标也能用并消耗：%s" % str(used))

func test_direct_use_updates_shared_progress() -> void:
	var catalog: GameplayData = AssetCatalog.load_gameplay_catalog()
	for index in [9, 13]:
		var item_id: int = ItemKind.id_of(ItemKind.Kind.CASH_ITEM, index)
		var live := {"inventory": {str(item_id): 1}, "monsters": [], "monsterCapacity": 24,
			"itemCapacity": [99, 99, 99, 99, 99, 99], "parameter": {"moneyBalance": 0},
			"quests": QuestLog.empty_dict()}
		var seed := 424242
		assert_true(bool(Menu.use_item(live, catalog, item_id, -1, seed).get("ok", false)),
			"第 7 组 %d 无目标可用" % index)
		assert_false(live.inventory.has(str(item_id)))
class FakeStack extends Control:
	var last: Array = []

	func push(icon_frame: int, text: String) -> void:
		last.append([icon_frame, text])


## 原生 `Ball_stdAddEx` 入包后要推 fxt 478「%s获得」：随机球拿到的精灵必须出现在栈消息里。
## 随机球直用（不选目标）要真的入包：`SaveData.monsters` 每次新建数组，追加的那只必须写回
## `progress`，否则只有栈消息、背包里没有精灵（NET 买的随机球走同一条直用分支）。
func test_random_ball_adds_a_monster_to_the_live_progress() -> void:
	var catalog: GameplayData = AssetCatalog.load_gameplay_catalog()
	var item_id := ItemKind.id_of(ItemKind.Kind.CASH_ITEM, 9)
	var progress: Dictionary = Story.initial_progress(0, 2)
	progress["inventory"] = {str(item_id): 1}
	var before: int = progress["monsters"].size()
	var result: Dictionary = Menu.use_item(progress, catalog, item_id, -1, 424242)
	assert_true(bool(result.get("ok", false)), "随机球直用成功")
	assert_eq(progress["monsters"].size(), before + 1, "精灵真的进了背包")
	assert_eq(int(progress["monsters"].back()["species"]), int(result["generated_species"]),
		"入包的就是消息里报的那只")


func test_random_ball_rejects_invalid_quest_state_without_consuming_item() -> void:
	var progress: Dictionary = Story.initial_progress(0, 2)
	progress.inventory = {"7009": 1}
	progress.quests.slots = []
	var before := progress.duplicate(true)
	var result: Dictionary = Menu.use_item(progress, AssetCatalog.load_gameplay_catalog(), 7009, -1, 424242)
	assert_eq(result, {"status": RewardGrant.ItemStatus.ERROR}, "技术错误只回状态，不带画面文案")
	assert_eq(progress, before)
	assert_push_error("任务槽数据损坏，无法获得精灵")


func test_random_ball_pushes_a_stack_message() -> void:
	var catalog: GameplayData = AssetCatalog.load_gameplay_catalog()
	var progress: Dictionary = Story.initial_progress(0, 2)
	progress.inventory = {"7009": 1}
	progress.partyOrder = []
	var preview := Menu.use_item(progress.duplicate(true), catalog, 7009, -1, 424242)
	progress.quests.slots[QuestLog.SLOT_FIRST_NORMAL] = {
		"marker": QuestLog.CONTEXT_NPC, "npc": 1, "quest": 46,
		"goal_kind": QuestTable.GOAL_MONSTER, "goal_target": int(preview.generated_species),
		"goal_count": 3, "progress": 0}
	var stack := FakeStack.new()
	add_child_autofree(stack)
	var previous = MessageStack.active
	MessageStack.active = stack
	var used := Menu.use_item(progress, catalog, 7009, -1, 424242)
	assert_true(stack.last.is_empty(), "预演不发送提示")
	RewardGrant.present_effects(used.gain_effects)
	MessageStack.active = previous
	assert_eq(stack.last.size(), 3, "精灵获得和任务进度按顺序推送")
	assert_true(str(stack.last[0][1]).contains("获得"), "正文应含「获得」：" + str(stack.last[0][1]))
	assert_true(str(stack.last[2][1]).contains("1/"), "随机球也清点精灵任务")
	# `push_monster` 的属性参数是 0–5 的球图标下标；`MonsterDefinition.attribute_group` 是原生 1–6。
	var group := int(catalog.monster(int(used.generated_species)).attribute_group)
	assert_eq(int(stack.last[0][0]), AssetCatalog.ball_icon_frames()[group - 1],
		"图标是按属性号取的球帧（与捕获提示同一套）")

func test_random_books_push_the_obtained_book_message() -> void:
	var catalog: GameplayData = AssetCatalog.load_gameplay_catalog()
	var menu: Control = load("res://game/menu/screen/menu/menu.tscn").instantiate()
	add_child_autofree(menu)
	var stack := FakeStack.new()
	add_child_autofree(stack)
	for index in [13, 14]:
		var item_id := ItemKind.id_of(ItemKind.Kind.CASH_ITEM, index)
		var progress: Dictionary = Story.initial_progress(0, 2)
		progress["inventory"] = {str(item_id): 1}
		menu.bind(menu_fixture_story(progress), catalog, null)
		var apply_effects := func(result: Dictionary) -> void:
			RewardGrant.present_effects(result.gain_effects)
		menu.item_applied.connect(apply_effects)
		menu.set("_assets", AssetCatalog)
		stack.last.clear()
		var previous = MessageStack.active
		MessageStack.active = stack
		var used: bool = menu.use_selected_item()
		menu.item_applied.disconnect(apply_effects)
		MessageStack.active = previous
		assert_true(used and not progress["inventory"].has(str(item_id)),
			"随机技能书使用成功且扣除")
		assert_eq(stack.last.size(), 1, "只推一条获得消息")
		var book_id := int(progress["inventory"].keys()[0])
		var book: ItemDefinition = catalog.item(book_id)
		var expected_text := AssetCatalog.text_message(Msg.SOURCE, Msg.Id.ITEM_OBTAINED) % [
			RewardGrant.ITEM_GRADE_COLORS[index - 13],
			AssetCatalog.text_message("common/item_skill.dat", book.name_record), 1]
		assert_eq(stack.last, [[book.icon, expected_text]],
			"消息包含实际入包技能书的名称、数量、图标与品级色")


func test_full_book_bag_does_not_push_an_obtained_message() -> void:
	var progress: Dictionary = Story.initial_progress(0, 2)
	progress["inventory"] = {"7013": 1}
	progress["itemCapacity"] = [0, 0, 0, 0, 0, 0]
	var menu: Control = load("res://game/menu/screen/menu/menu.tscn").instantiate()
	add_child_autofree(menu)
	menu.bind(menu_fixture_story(progress), AssetCatalog.load_gameplay_catalog(), null)
	var stack := FakeStack.new()
	add_child_autofree(stack)
	var previous = MessageStack.active
	MessageStack.active = stack
	menu.use_selected_item()
	MessageStack.active = previous
	assert_eq(progress["inventory"], {"7013": 1}, "书袋满时不入包、不扣随机书")
	assert_eq(stack.last.size(), 1, "只推书袋已满提示，不伪造获得消息")
	assert_eq(str(stack.last[0][1]),
		AssetCatalog.text_message(Msg.SOURCE, Msg.Id.ITEM_SKILL_BOOK_STORAGE_FULL),
		"保留书袋已满提示")


## 忘却的咒语书（第 7 组 15）：直用类道具在菜单里也要按 Ball_stdUseEx 推 msg 500
## 「主人公能力值初始化.」，之前直用分支清掉 notice、什么都不推。
func test_ability_recovery_pushes_the_native_message() -> void:
	var progress: Dictionary = Story.initial_progress(0, 2)
	progress["parameter"]["development"]["points"] = 0
	progress["parameter"]["development"]["allocated"] = [1, 2, 3]
	progress["inventory"] = {"7015": 1}
	var menu: Control = load("res://game/menu/screen/menu/menu.tscn").instantiate()
	add_child_autofree(menu)
	menu.bind(menu_fixture_story(progress), AssetCatalog.load_gameplay_catalog(), null)
	var stack := FakeStack.new()
	add_child_autofree(stack)
	var previous = MessageStack.active
	MessageStack.active = stack
	var used: bool = menu.use_selected_item()
	MessageStack.active = previous
	assert_true(used, "忘却的咒语书能直接使用")
	assert_eq(stack.last.size(), 1, "推了一条栈消息")
	assert_true(str(stack.last[0][1]).contains("主人公能力值初始化"),
		"正文是原生 msg 500：" + str(stack.last[0][1]))
	assert_eq(int(progress["parameter"]["development"]["points"]), 6, "已分配点退回能力点")

## 专家的印章（第 7 组 16）：直用扣一件后要开原生 CHARACTER_SELECT_17，由宿主弹流派页。
func test_expert_seal_requests_mastery_page() -> void:
	var progress: Dictionary = Story.initial_progress(0, 2)
	progress["inventory"] = {"7016": 1}
	var catalog: GameplayData = AssetCatalog.load_gameplay_catalog()
	var menu: Control = load("res://game/menu/screen/menu/menu.tscn").instantiate()
	add_child_autofree(menu)
	menu.bind(menu_fixture_story(progress), catalog, null)
	var requested := [0]
	menu.mastery_change_requested.connect(func() -> void: requested[0] += 1)
	var used: bool = menu.use_selected_item()
	assert_true(used and requested[0] == 1, "使用印章后请求宿主开流派页")
	assert_false(progress["inventory"].has("7016"), "印章被扣掉")
	assert_false(menu.use_selected_item(), "道具耗尽时不能重复使用")
	assert_eq(requested[0], 1, "业务失败时不进入流派页")


## 精灵包扩容后继续用随机球拿第 21 只，上限使用存档里的运行时值。
func test_expanded_capacity_accepts_the_twenty_first_monster() -> void:
	var catalog: GameplayData = AssetCatalog.load_gameplay_catalog()
	var bag_id := ItemKind.id_of(ItemKind.Kind.CASH_ITEM, 8)
	var ball_id := ItemKind.id_of(ItemKind.Kind.CASH_ITEM, 9)
	var live: Dictionary = Story.initial_progress(0)
	live["monsterCapacity"] = SaveData.INITIAL_MONSTER_CAPACITY
	live["monsters"] = []
	for index in SaveData.INITIAL_MONSTER_CAPACITY:
		live["monsters"].append({"species": 49, "level": 5,
			"nativeArguments": [49, 5, 0, -1, 0], "nickname": index % 6,
			"hp": 5, "sp": 5})
	live["partyOrder"] = [0]
	live["inventory"] = {str(bag_id): 1, str(ball_id): 1}
	for operation: Dictionary in [
			{"kind": "use", "item_id": bag_id, "member": -1, "seed": 1},
			{"kind": "use", "item_id": ball_id, "member": -1, "seed": 2}]:
		var result: Dictionary = Menu.use_item(live, catalog, int(operation["item_id"]), -1,
			int(operation["seed"]))
		assert_true(bool(result.get("ok", false)) and Story.validate_progress(live, 0),
			"第 %d 号道具的改动可保存" % int(operation["item_id"]))
	assert_eq([live["monsters"].size(), int(live["monsterCapacity"])], [21, 40],
		"精灵包扩容后第 21 只精灵真的进包")
