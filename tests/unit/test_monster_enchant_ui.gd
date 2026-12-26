extends "res://tests/unit/gut_case.gd"

const EnchantScene = preload("res://game/field/monsters/monster_enchant/monster_enchant.tscn")
const ItemKind = preload("res://engine/data/item_kind/item_kind.gd")


class FakeStory extends RefCounted:
	var progress: Dictionary

	func consume_items(items: Dictionary[int, int]) -> bool:
		var inventory: Dictionary = progress["inventory"]
		for item_id: int in items:
			if int(inventory.get(str(item_id), 0)) < items[item_id]:
				return false
		for item_id: int in items:
			consume_item(item_id, items[item_id])
		return true

	func consume_item(item_id: int, quantity: int) -> bool:
		var key := str(item_id)
		var inventory: Dictionary = progress["inventory"]
		if int(inventory.get(key, 0)) < quantity:
			return false
		inventory[key] = int(inventory[key]) - quantity
		return true


func _view() -> Control:
	var monster := {"species": 1, "level": 2, "brainCurrent": 0, "brainLimit": 99,
		"nickname": 0, "nativeArguments": [1, 5, 0, -1, 0]}
	var story := FakeStory.new()
	var species: MonsterDefinition = AssetCatalog.load_gameplay_catalog().monster(1)
	var item_id := MonsterGrowth.attribute_enhancer_id(species, AssetCatalog.default_enhancer_item_indexes())
	story.progress = {"monsters": [monster], "inventory": {str(item_id): 2, "7000": 1},
		"partyOrder": [0], "monsterCapacity": 40, "itemCapacity": [99, 99, 99, 99, 99, 99],
		"parameter": {"moneyBalance": 200, "development": {}}}
	var view: Control = EnchantScene.instantiate()
	add_child_autofree(view)
	view.present(story, AssetCatalog)
	view.stop_transition()
	return view


func test_info_strip_regions() -> void:
	var view := _view()
	var level: AtlasTexture = view._label_slice(view.InfoLabel.LEVEL)
	var brain: AtlasTexture = view._label_slice(view.InfoLabel.BRAIN)
	var rarity: AtlasTexture = view._rarity_slice(5)
	assert_eq([level.atlas, level.region], [AssetCatalog.load_window_frame(7), Rect2(0, 0, 29, 5)])
	assert_eq([brain.atlas, brain.region], [AssetCatalog.load_window_frame(7), Rect2(0, 30, 29, 5)])
	assert_eq([rarity.atlas, rarity.region], [AssetCatalog.load_window_frame(4), Rect2(268, 0, 29, 10)])


func test_enchant_consumes_material_and_updates_party_monster() -> void:
	var view := _view()
	var monster: Dictionary = view._story.progress["monsters"][0]
	var species: MonsterDefinition = AssetCatalog.load_gameplay_catalog().monster(1)
	var item_id := MonsterGrowth.attribute_enhancer_id(species, AssetCatalog.default_enhancer_item_indexes())
	watch_signals(view)
	view._press_enchant()
	assert_eq(view.sub_state, view.Phase.CONFIRM)
	view.choice = view.Choice.RUN
	view._confirm()
	assert_eq(view.sub_state, view.Phase.RUNNING)
	view._resolve()
	assert_eq(monster["brainCurrent"], 1)
	assert_eq(view._story.progress["inventory"][str(item_id)], 1)
	assert_eq(view._story.progress["parameter"]["moneyBalance"], 100)
	assert_signal_emitted(view, "completed")
	assert_eq(get_signal_parameters(view, "effect_requested"), [121])
	assert_eq(view.result_name.horizontal_alignment, HORIZONTAL_ALIGNMENT_LEFT)
	assert_eq(view.result_effect.playback_state()["action"], 1, "成功爆点与合成共用动作 1")
	var home: Vector2 = view.position
	view._shake_player.advance(0.035)
	assert_ne(view.position, home, "成功时播放合成的震屏")
	assert_true(view._result_player.is_playing(), "结果圆环使用合成页共用动画")
	view.handle_key("Escape")
	assert_false(view._result_player.is_playing(), "提前返回时停止结果动画")
	assert_eq(view.position, home, "提前返回时震屏立即复位")


func test_portrait_uses_the_recorded_awakened_state() -> void:
	var view := _view()
	var monster: Dictionary = view._story.progress["monsters"][0]
	monster["species"] = 13
	monster["nativeArguments"] = [13, 5, 1, -1, 0]
	view._refresh_lower()
	var portrait: Node2D = view.get_node("%Portrait")
	assert_eq(portrait.playback_state().identity, "mon2/m_b_013_2")
	monster["nativeArguments"][2] = 0
	view._refresh_lower()
	assert_eq(portrait.playback_state().identity, "mon2/m_b_013_1")


func test_enchant_rechecks_resources_before_settlement() -> void:
	var view := _view()
	watch_signals(view)
	view._press_enchant()
	view.choice = view.Choice.RUN
	view._confirm()
	view._story.progress["parameter"]["moneyBalance"] = 0
	var before: Dictionary = view._story.progress.duplicate(true)
	view._resolve()
	assert_eq(view._story.progress, before)
	assert_eq(view.sub_state, view.Phase.CONFIRM)
	assert_signal_not_emitted(view, "effect_requested")
	assert_push_error("强化结算时金币或强化剂不足，未执行强化。")


func test_super_enhancer_and_orb_are_selected_and_consumed() -> void:
	var view := _view()
	var inventory: Dictionary = view._story.progress["inventory"]
	inventory["7019"] = 1
	var monster: Dictionary = view._story.progress["monsters"][0]
	monster["brainCurrent"] = 3
	view._press_enchant()
	view._confirm()
	view._select_item(view._items.find(7019))
	view._select_item(view._items.find(7000))
	assert_true(view.selected_super)
	assert_eq(view.orb_index, 0)
	view.handle_key("Escape")
	view.choice = view.Choice.RUN
	view._confirm()
	view._resolve()
	assert_eq(monster["brainCurrent"], 4)
	assert_eq(inventory["7019"], 0)
	assert_eq(inventory["7000"], 0)
	assert_eq(view._story.progress["parameter"]["moneyBalance"], 100)


func test_failed_enchant_requests_failure_sound() -> void:
	var view := _view()
	var monster: Dictionary = view._story.progress["monsters"][0]
	monster["brainCurrent"] = 100
	monster["brainLimit"] = 101
	var species: MonsterDefinition = AssetCatalog.load_gameplay_catalog().monster(1)
	var item_id := MonsterGrowth.attribute_enhancer_id(species, AssetCatalog.default_enhancer_item_indexes())
	view._story.progress["inventory"][str(item_id)] = 101
	watch_signals(view)
	view._press_enchant()
	view.choice = view.Choice.RUN
	view._confirm()
	view.random_roll = func() -> int: return 99
	view._resolve()
	assert_eq(view.sub_state, view.Phase.FAILED)
	assert_eq(get_signal_parameters(view, "effect_requested"), [120])
	assert_eq(view.result_effect.playback_state()["action"], 34, "失败爆点与合成共用动作 34")
	assert_false(view._shake_player.is_playing(), "失败时不触发成功震屏")
	view._result_player.advance(0.5)
	var portrait: Node2D = view.get_node("%Portrait")
	assert_almost_eq(view.ring.global_position.x - view.global_position.x, 142.0, 0.01)
	assert_almost_eq(portrait.global_position.x - view.global_position.x, 142.0, 0.01)


func test_result_sound_resources_are_available() -> void:
	assert_not_null(AssetCatalog.load_audio(120))
	assert_not_null(AssetCatalog.load_audio(121))


func test_confirmation_footer_routes_accept_and_back() -> void:
	var view := _view()
	watch_signals(view)
	watch_signals(view.window)
	var middle: int = view.window.FooterSlot.MIDDLE
	assert_true(view.window.footer_available(middle))
	_tap_footer(view.window, middle, true)
	assert_signal_emit_count(view.window, "footer_pressed", 1)
	assert_eq(view.sub_state, view.Phase.CONFIRM)
	assert_false(view.window.footer_available(middle))
	for slot in [view.window.FooterSlot.LEFT, view.window.FooterSlot.RIGHT]:
		assert_true(view.window.footer_available(slot))
	_tap_footer(view.window, view.window.FooterSlot.LEFT)
	assert_eq(view.sub_state, view.Phase.ITEM)
	assert_false(view.window.footer_available(middle))
	assert_false(view.window.footer_available(view.window.FooterSlot.LEFT))
	assert_false(view.window.footer_available(view.window.FooterSlot.RIGHT))
	view.handle_key("Escape")
	assert_eq(view.sub_state, view.Phase.CONFIRM)
	assert_true(view.window.footer_available(view.window.FooterSlot.RIGHT))
	_tap_footer(view.window, view.window.FooterSlot.RIGHT, true)
	assert_eq(view.sub_state, view.Phase.MONSTER)
	assert_signal_not_emitted(view, "effect_requested")
	assert_true(view.window.footer_available(middle))
	assert_false(view.window.footer_available(view.window.FooterSlot.LEFT))
	assert_false(view.window.footer_available(view.window.FooterSlot.RIGHT))
	view.handle_key("Enter")
	view.handle_key("ArrowDown")
	_tap_footer(view.window, view.window.FooterSlot.LEFT)
	assert_eq(view.sub_state, view.Phase.RUNNING)
	assert_false(view.window.footer_available(view.window.FooterSlot.LEFT))
	assert_false(view.window.footer_available(view.window.FooterSlot.RIGHT))


func test_result_footer_buttons_return_to_monster_selection() -> void:
	var view := _view()
	var left: int = view.window.FooterSlot.LEFT
	var right: int = view.window.FooterSlot.RIGHT
	assert_false(view.window.footer_available(left))
	assert_false(view.window.footer_available(right))
	for phase in [view.Phase.FAILED, view.Phase.SUCCEEDED]:
		for slot: int in [left, right]:
			view.sub_state = phase
			view._refresh()
			assert_true(view.window.footer_available(left))
			assert_true(view.window.footer_available(right))
			_tap_footer(view.window, slot, slot == right)
			assert_eq(view.sub_state, view.Phase.MONSTER, "结果页两按钮均回精灵选择")
			assert_false(view.window.footer_available(left))
			assert_false(view.window.footer_available(right))


func test_repeated_screen_shake_returns_to_original_position() -> void:
	var view := _view()
	var home := Vector2(7, 11)
	view.position = home
	view._shake_screen()
	view._shake_player.advance(0.035)
	assert_ne(view.position, home)
	view._shake_screen()
	view._shake_player.advance(0.3)
	assert_eq(view.position, home, "中途重播震屏结束后仍回原基准")


func test_shared_result_animation_moves_ring_and_portrait_together() -> void:
	var view := _view()
	var ring := Sprite2D.new()
	var portrait := Node2D.new()
	var outcome := Control.new()
	view.add_child(ring)
	view.add_child(portrait)
	view.add_child(outcome)
	view._animate_result(ring, portrait, outcome, 142.0)
	var player: AnimationPlayer = view._result_player
	player.advance(0.28)
	assert_almost_eq(ring.position.x, 171.0, 0.1)
	assert_almost_eq(portrait.position.x, ring.position.x, 0.01)
	player.advance(0.3)
	assert_almost_eq(ring.position.x, 142.0, 0.01)


func test_enchant_motion_stays_in_page_coordinates() -> void:
	var view := _view()
	var portrait: Node2D = view.get_node("%Portrait")
	assert_almost_eq(view.ring.global_position.x - view.global_position.x, 142.0, 0.01)
	assert_almost_eq(portrait.global_position.x - view.global_position.x, 142.0, 0.01)
	view._press_enchant()
	view.choice = view.Choice.RUN
	view._confirm()
	view.run_player.advance(0.2)
	assert_almost_eq(view.ring.global_position.x - view.global_position.x, 171.0, 0.01)
	assert_almost_eq(portrait.global_position.x - view.global_position.x, 171.0, 0.01)
	view.run_player.advance(0.2)
	assert_almost_eq(view.ring.global_position.x - view.global_position.x, 200.0, 0.01)
	assert_almost_eq(portrait.global_position.x - view.global_position.x, 200.0, 0.01)
	view._resolve()
	assert_almost_eq(view.ring.global_position.x - view.global_position.x, 200.0, 0.01)
	assert_almost_eq(portrait.global_position.x - view.global_position.x, 200.0, 0.01)
	view._result_player.advance(0.5)
	assert_almost_eq(view.ring.global_position.x - view.global_position.x, 142.0, 0.01)
	assert_almost_eq(portrait.global_position.x - view.global_position.x, 142.0, 0.01)
	view.handle_key("Escape")
	assert_almost_eq(view.ring.global_position.x - view.global_position.x, 142.0, 0.01)
	assert_almost_eq(portrait.global_position.x - view.global_position.x, 142.0, 0.01)


func test_material_slots_and_selected_orb_use_native_positions() -> void:
	var view := _view()
	view._press_enchant()
	view._confirm()
	assert_eq(view.primary_material.position, Vector2(205, 140))
	assert_eq(view.secondary_material.position, Vector2(205, 175))
	assert_eq(view.secondary_material.frame_view.texture.region, Rect2(0, 0, 30, 30),
		"未选宝珠时是普通空槽，不是带 X 的禁用格")
	view._select_item(view._items.find(7000))
	var cell: ItemCell = view.item_grid.cell(0)
	assert_true(cell.selection_marker.visible)
	assert_eq(cell.selection_marker.position, Vector2(2, 2), "角标相对单元格向右下各偏移 2px")


func test_orb_picker_keeps_owned_quantity_when_selected() -> void:
	var view := _view()
	view._story.progress["inventory"]["7000"] = 3
	view._press_enchant()
	view._confirm()
	var slot: int = view._items.find(7000)
	assert_eq(view._describe_item(7000, slot).get("quantity"), 3, "宝珠格传入背包持有数")
	view._select_item(slot)
	assert_eq(view._describe_item(7000, slot).get("quantity"), 3, "选中宝珠不扣减显示数量")
	view._story.progress["inventory"]["7000"] = 2
	view._refresh_item_cells()
	assert_eq(view._describe_item(7000, slot).get("quantity"), 2, "刷新后同步最新持有数")


func test_item_picker_encloses_grid_and_description_with_pixel_borders() -> void:
	var view := _view()
	view._press_enchant()
	view._confirm()
	for panel: Control in [view.item_panel, view.item_description]:
		var borders := panel.find_children("*", "Control", false, false).filter(
			func(child: Node) -> bool:
				return child.get_script() == preload("res://engine/ui/pixel_border/pixel_border.gd"))
		assert_eq(borders.size(), 1, "外框和说明区各使用一个像素边框")
		var border: Control = borders[0]
		assert_true(border.visible and border.size == panel.size)
	var frame: Rect2 = view.item_panel.get_rect()
	assert_true(frame.encloses(view.item_grid.get_rect())
		and frame.encloses(view.item_description.get_rect()),
		"物品栏和说明均位于同一外框内")


func test_super_enhancer_description_fits_item_picker() -> void:
	var view := _view()
	view._story.progress["inventory"]["7019"] = 1
	view._press_enchant()
	view._confirm()
	view._on_item_focused(view._items.find(7019))
	await get_tree().process_frame
	var description: Control = view.item_description
	assert_eq(description.position.y, 77.0, "标题和正文应整体靠近物品栏")
	var lines: Array = description.lines.get_children().filter(func(line: Control) -> bool:
		return line.visible)
	assert_eq(lines.size(), 2, "超级强化剂说明应分为两行")
	if lines.size() == 2:
		assert_true(description.get_global_rect().encloses(lines[0].get_global_rect())
			and description.get_global_rect().encloses(lines[1].get_global_rect()),
			"两行说明都应完整显示在描述框内")
		assert_gte(lines[1].get_global_rect().position.y, lines[0].get_global_rect().end.y,
			"两行说明不能重叠")


func test_confirmation_button_borders_follow_choice() -> void:
	var view := _view()
	view._press_enchant()
	for button: Button in [view.item_button, view.run_button]:
		assert_eq(button.size, Vector2(112, 18))
		assert_eq([button.idle_border_width, button.selected_border_width], [1, 1])
		assert_eq([button.idle_border_color, button.selected_border_color],
			[Color("#186385"), Color("#74D2FB")])
	assert_eq([view.item_button.selected, view.run_button.selected], [true, false])
	view.handle_key("ArrowDown")
	assert_eq([view.item_button.selected, view.run_button.selected], [false, true])


func test_confirmation_labels_and_amounts_match_native_layout() -> void:
	var view := _view()
	view._press_enchant()
	assert_eq([view.percent_label.color, view.fee_label.color],
		[Color("#FFFFAA"), Color("#FFFFAA")], "仅标签文字为原版淡黄色")
	assert_eq(view.percent_amount.get_rect(), Rect2(131, 104, 40, 7),
		"概率数字右上锚点为 (171, 104)")
	assert_eq(view.fee_amount.get_rect(), Rect2(249, 103, 44, 9),
		"费用框顶边为 103，内部图标和数字由通用控件居中")


func test_ring_rotates_during_enchant_and_resets_before_repeating() -> void:
	var view := _view()
	view._press_enchant()
	view.choice = view.Choice.RUN
	view._confirm()
	view.run_player.advance(0.3)
	assert_almost_eq(view.ring.rotation, TAU * 0.3 / 1.25, 0.001)
	view.run_player.advance(0.95)
	assert_eq(view.sub_state, view.Phase.SUCCEEDED, "时间轴播完才结算")
	view.handle_key("Escape")
	assert_eq(view.ring.rotation, 0.0, "结果页返回后圆环复位")
	view._story.progress["inventory"][str(MonsterGrowth.attribute_enhancer_id(
		AssetCatalog.load_gameplay_catalog().monster(1), AssetCatalog.default_enhancer_item_indexes()))] = 2
	view._press_enchant()
	view.choice = view.Choice.RUN
	view._confirm()
	view.run_player.advance(0.3)
	assert_almost_eq(view.ring.rotation, TAU * 0.3 / 1.25, 0.001, "再次强化仍从头旋转")


class NoticeCollector:
	extends Control

	var messages: Array[String] = []

	func push(_icon: int, text: String) -> void:
		messages.append(text)


func test_m086_no_target_to_enchant() -> void:
	var view := _view()
	var story := FakeStory.new()
	story.progress = {"monsters": [], "inventory": {}, "partyOrder": [],
		"monsterCapacity":20, "itemCapacity":[1,1,1,1,1,1], "parameter":{"moneyBalance":100}}
	view.present(story, AssetCatalog)
	view.stop_transition()
	view.handle_key("Enter")
	assert_eq(view.sub_state, view.Phase.MONSTER)
	assert_eq(story.progress.parameter.moneyBalance, 100)
	assert_eq(view.success_percent(), 0)


func test_m087_m090_material_and_fee_guard() -> void:
	var stack := preload("res://engine/ui/message_stack/message_stack.gd")
	var previous: Node = stack.active
	var collector := NoticeCollector.new()
	add_child_autofree(collector)
	stack.active = collector
	for v in [[99,true], [100,false], [100,true]]:
		var view := _view()
		view._story.progress.parameter.moneyBalance = v[0]
		if not v[1]:
			view._story.progress.inventory.clear()
			assert_eq(view.success_percent(), 100)
		view.handle_key("Enter")
		view.handle_key("ArrowDown")
		view.handle_key("Enter")
		if v[0] == 99:
			assert_eq(collector.messages, [stack.resolve(Msg.SOURCE, 79)])
		assert_eq(view.sub_state, view.Phase.RUNNING if v == [100,true] else view.Phase.CONFIRM)
		if not v[1]:
			view._story.progress.monsters[0].species = -1
			assert_eq(view.success_percent(), 0)
	stack.active = previous


func test_m098_enchant_consumes_required_items() -> void:
	var directory := "user://native-enchant-%d-%d" % [OS.get_process_id(), Time.get_ticks_usec()]
	var store := preload("res://engine/data/save_store/save_store.gd").new(directory,
		Callable(StoryRuntime, "initial_progress"), Callable(StoryRuntime, "validate_progress"),
		Callable(StoryRuntime, "save_summary"))
	assert_eq(store.check_storage(), OK)
	var species := AssetCatalog.load_gameplay_catalog().monster(1)
	var primary := MonsterGrowth.attribute_enhancer_id(species, AssetCatalog.default_enhancer_item_indexes())
	for roll in [89, 90]:
		var view := _view()
		var progress := StoryRuntime.initial_progress(0, 0)
		progress.monsters = [{"species":1, "level":2, "nickname":0, "brainCurrent":20,
			"brainLimit":99, "nativeArguments":[1,2,0,-1,0]}]
		progress.parameter.moneyBalance = 150
		progress.inventory = {str(primary):25, "7000":2}
		var story := StoryRuntime.new(null, progress,
			preload("res://game/field/runtime/story_battle/story_battle.gd"))
		view.present(story, AssetCatalog)
		view.stop_transition()
		var rolls := [99, roll]
		view.random_roll = func() -> int: return rolls.pop_front()
		for key in ["Enter", "Enter", "Enter", "Escape", "ArrowDown", "Enter"]:
			view.handle_key(key)
		assert_eq(view.sub_state, view.Phase.RUNNING)
		view.run_player.advance(5.0)
		assert_eq(view.orb_index, -1)
		assert_false(view.selected_super)
		assert_eq(store.save(0, story.progress), OK)
		var saved: Dictionary = store.load_slot(0).progress
		assert_eq(saved.parameter.moneyBalance, 50)
		assert_eq(saved.inventory, {str(primary):4, "7000":1})
		var member: Dictionary = saved.monsters[0]
		assert_eq([member.brainCurrent, member.brainLimit], [21,99] if roll == 89 else [20,20])
		story.dispose()
	_cleanup(directory)


func test_m089_special_enhancer_consumes_one_at_level_four() -> void:
	var view := _view()
	var progress: Dictionary = view._story.progress
	progress.monsters[0].brainCurrent = 4
	progress.inventory = {"7019":1}
	for key in ["Enter", "Enter", "Enter", "Escape", "ArrowDown", "Enter"]:
		view.handle_key(key)
	assert_true(view.selected_super)
	assert_eq(view.sub_state, view.Phase.RUNNING)
	view.run_player.advance(5.0)
	assert_eq(progress.inventory.get("7019", 0), 0)
	assert_eq(progress.parameter.moneyBalance, 100)
