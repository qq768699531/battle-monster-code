extends "res://tests/unit/gut_case.gd"

## 合成页 UI：选中切换／MIX 按钮／资料条。

const MixScene = preload("res://game/field/monsters/monster_mix/monster_mix.tscn")
const MonsterAcquisition = preload("res://game/monsters/monster_acquisition/monster_acquisition.gd")
const ItemKind = preload("res://engine/data/item_kind/item_kind.gd")
const SlotGrade = preload("res://game/menu/party/slot_grade/slot_grade.gd")
const SlotFilled = preload("res://engine/ui/window_frame/slot_filled.tres")
const MessageStack = preload("res://engine/ui/message_stack/message_stack.gd")
const Story = preload("res://game/field/runtime/story_runtime/story.gd")
const StoryBattle = preload("res://game/field/runtime/story_battle/story_battle.gd")


class FixtureProvider extends RefCounted:
	func load_gameplay() -> GameplayData:
		return AssetCatalog.load_gameplay_catalog()


class FixtureField extends "res://game/field/runtime/field_runtime/field_runtime.gd":
	var save_result := OK

	func _commit_save() -> int:
		return save_result


class FakeStack extends Control:
	var messages: Array[String] = []

	func push(_icon: int, text: String) -> void:
		messages.append(text)


func test_monster_change_reports_autosave_failure() -> void:
	var previous: Node = MessageStack.active
	var stack := FakeStack.new()
	MessageStack.active = stack
	var field := FixtureField.new()
	field.story = Story.new(FixtureProvider.new(), Story.initial_progress(0, 2), StoryBattle)
	field.save_result = ERR_FILE_CANT_WRITE
	field._monster_change_completed()
	assert_true("\n".join(stack.messages).contains("自动存档失败"), "合成写盘失败要提示")
	field.save_result = ERR_BUSY
	field._monster_change_completed()
	assert_true("\n".join(stack.messages).contains("不允许自动存档"), "强化被存档准入门阻止时要提示")
	assert_eq(stack.messages.size(), 2, "两次失败分别发送提示")
	field.story.dispose()
	field.free()
	MessageStack.active = previous
	stack.free()


func _view(count := 3, first_species := 1) -> Control:
	var monsters: Array = []
	for species in range(first_species, first_species + count):
		monsters.append({"species": species, "level": 2, "brainCurrent": 0,
			"brainLimit": 99, "nickname": 0,
			"nativeArguments": [species, 5, 0, -1, 0]})
	var story := Story.new(FixtureProvider.new(), Story.initial_progress(0, 2), StoryBattle)
	story.progress = {
		"monsters": monsters,
		"inventory": {"7004": 2},
		"partyOrder": [],
		"monsterCapacity": 20,
		"itemCapacity": [99, 99, 99, 99, 99, 99],
		"parameter": {"moneyBalance": 1867, "preferredMastery": 1, "development": {}},
		"quests": QuestLog.empty_dict(),
	}
	var view: Control = MixScene.instantiate()
	add_child_autofree(view)
	view.tree_exiting.connect(story.dispose)
	view.present(story, AssetCatalog)
	view.stop_transition()
	return view


func test_office_returns_to_selected_row_until_closed() -> void:
	var office := preload("res://game/field/monsters/monster_menu/monster_office.gd").new()
	var windows := Node2D.new()
	add_child_autofree(windows)
	var story := Story.new(FixtureProvider.new(), Story.initial_progress(0, 2), StoryBattle)
	office.open(windows, story, AssetCatalog)
	for action: String in ["mix", "enchant"]:
		office.view.selected.emit(action)
		office.view.closed.emit()
		assert_eq([office.view.cursor, windows.get_child_count()], [office.view.ACTIONS.find(action), 1])
	office.close()
	assert_no_new_orphans()
	assert_null(office.view)
	story.dispose()


func test_mix_rechecks_money_after_animation() -> void:
	var view := _view()
	view._select_monster(0)
	view._select_monster(1)
	view.sub_state = view.Phase.RUNNING
	view._story.progress.parameter.moneyBalance = 199
	var before: Dictionary = view._story.progress.duplicate(true)
	watch_signals(view)
	view._run_finished(&"run")
	assert_eq(view._story.progress, before)
	assert_signal_not_emitted(view, "completed")
	assert_signal_not_emitted(view, "effect_requested")


func test_native_zero_stone_quantity_restores_base_chance() -> void:
	var view := _view()
	var grade_two := -1
	for definition: MonsterDefinition in view._catalog().monsters:
		if definition.attribute_entry == 2:
			grade_two = definition.id
			break
	assert_gte(grade_two, 0)
	view.primary_index = 0
	view._story.progress.monsters[0].species = grade_two
	view._story.progress.monsters[0].nativeArguments[0] = grade_two
	view.stone_index = 5
	for sample in [[1, 88], [0, 40]]:
		view._story.progress.inventory = {"7005": sample[0], "6005": 1}
		assert_eq(view._percent(), sample[1])


func test_missing_stone_does_not_commit_candidate() -> void:
	var view := _view()
	view._select_monster(0)
	view._select_monster(1)
	view.stone_index = 4
	view.sub_state = view.Phase.RUNNING
	view._story.progress.inventory.clear()
	var before: Dictionary = view._story.progress.duplicate(true)
	watch_signals(view)
	view._run_finished(&"run")
	assert_push_error("合成石扣除失败")
	assert_eq(view._story.progress, before)
	assert_signal_not_emitted(view, "completed")
	assert_signal_not_emitted(view, "effect_requested")


func test_resolve_consumes_both_parents() -> void:
	var view := _view()
	view._story.progress.parameter.moneyBalance = 200
	view._story.progress.inventory = {"0007004": 2}
	view.stone_index = 4
	var before: int = view._story.progress["monsters"].size()
	view._select_monster(0)
	view._select_monster(1)
	view._resolve()
	assert_eq(view._story.progress.parameter.moneyBalance, 0)
	assert_eq(view._story.progress.inventory, {"0007004": 1})
	assert_eq(view._story.progress["monsters"].size(), before - 1,
		"合成消耗两只原精灵，只新增一只结果")


func test_resolve_shows_obtained_message_before_leaving_mix() -> void:
	var previous: Node = MessageStack.active
	var stack := FakeStack.new()
	MessageStack.active = stack
	var view := _view()
	var provider := FixtureProvider.new()
	var story := Story.new(provider, Story.initial_progress(0, 2), StoryBattle)
	story.progress["monsters"] = view._story.progress["monsters"]
	story.progress["partyOrder"] = []
	story.progress["parameter"]["moneyBalance"] = 1867
	var field := FixtureField.new()
	field.story = story
	field._assets = AssetCatalog
	field._resources = provider
	view.present(story, AssetCatalog)
	view.stop_transition()
	var messages_at_completion: Array[int] = []
	view.completed.connect(func() -> void: messages_at_completion.append(stack.messages.size()))
	view.completed.connect(field._monster_change_completed)
	view._select_monster(0)
	view._select_monster(1)
	view._resolve()
	var result: Dictionary = story.progress["monsters"].back()
	var definition := provider.load_gameplay().monster(int(result["species"]))
	var names: Dictionary = AssetCatalog.text_messages("common/item_mon.dat")
	var obtained: String = AssetCatalog.text_message(Msg.SOURCE, Msg.Id.MONSTER_OBTAINED) % \
		str(names[definition.name_record])
	var obtained_messages := stack.messages.filter(
		func(message: String) -> bool: return message.ends_with(obtained))
	assert_eq(obtained_messages.size(), 1, "合成完成时立即显示一条获得精灵消息：%s" % str(stack.messages))
	assert_eq(messages_at_completion, [stack.messages.size()], "入包时即已推送，不依赖合成页完成回调")
	assert_true(story.take_effects().is_empty(), "效果已消费，不应在返回野外后重复显示")
	story.dispose()
	field.free()
	MessageStack.active = previous
	stack.free()


func test_capture_monster_notifies_at_grant_and_not_on_failure() -> void:
	var previous: Node = MessageStack.active
	var stack := FakeStack.new()
	MessageStack.active = stack
	var story := Story.new(FixtureProvider.new(), Story.initial_progress(0, 2), StoryBattle)
	story.progress["partyOrder"] = []
	story.progress["quests"]["slots"][QuestLog.SLOT_FIRST_NORMAL] = {
		"marker": QuestLog.CONTEXT_NPC, "npc": 1, "quest": 46,
		"goal_kind": QuestTable.GOAL_MONSTER, "goal_target": 1, "goal_count": 3, "progress": 0}
	var record := {"species": 1, "nickname": 0, "nativeArguments": [1, 2, 0, -1, 0]}
	assert_eq(story.capture_monster(record), MonsterAcquisition.Outcome.OBTAINED)
	assert_eq(stack.messages.size(), 3, "成功入包立即发送获得及任务进度消息")
	story.progress["monsterCapacity"] = story.progress["monsters"].size()
	assert_eq(story.capture_monster(record), MonsterAcquisition.Outcome.BAG_FULL)
	assert_eq(stack.messages.size(), 3, "入包失败不发送获得消息")
	assert_true(story.take_effects().is_empty(), "获得消息不排入野外效果队列")
	story.dispose()
	MessageStack.active = previous
	stack.free()


func test_resolve_rejects_missing_parent_definition() -> void:
	var view := _view()
	view._select_monster(0)
	view._select_monster(1)
	var before: Dictionary = view._story.progress.duplicate(true)
	var catalog: GameplayData = AssetCatalog.load_gameplay_catalog()
	var definitions: Array[MonsterDefinition] = catalog.monsters.duplicate()
	catalog.monsters = catalog.monsters.filter(func(definition: MonsterDefinition) -> bool:
		return definition.id != 1)
	view._resolve()
	catalog.monsters = definitions
	assert_eq(view._story.progress, before, "物种定义缺失时不能消耗素材或生成虚构精灵")
	assert_push_error("合成精灵的物种定义不存在")


func test_resolve_rejects_corrupt_quests_before_consuming_parents() -> void:
	var view: Control = _view()
	view._select_monster(0)
	view._select_monster(1)
	view._story.progress["quests"] = {"slots": []}
	var before: Dictionary = view._story.progress.duplicate(true)
	view._resolve()
	assert_eq(view._story.progress, before, "入包数据损坏时不扣合成石、不删除原精灵")
	assert_push_error("任务槽数据损坏，无法获得精灵")


func test_resolve_rejects_undiscardable_parent_before_consuming_stone() -> void:
	var view: Control = _view()
	view._select_monster(0)
	view._select_monster(1)
	view.stone_index = 4
	view._story.progress["partyOrder"] = [1]
	var before: Dictionary = view._story.progress.duplicate(true)
	view._resolve()
	assert_eq(view._story.progress, before, "亲代无法移出时不扣合成石、不删除任何精灵")
	assert_push_error("合成亲代无法移出球袋")


func test_first_click_moves_cursor_second_click_selects() -> void:
	var view := _view()
	var grid: Control = view.get_node("Window/Bounds/Content/Layout/MonsterGrid")
	assert_eq([view.primary_portrait.visible, view.secondary_portrait.visible], [false, false])
	grid._on_cell_pressed(2)
	assert_eq([view.primary_portrait.visible, view.secondary_portrait.visible], [false, false])
	assert_true(view.primary_index == -1 and view.cursor == 2,
		"第一次点击只把光标移到该格")
	grid._on_cell_pressed(2)
	assert_true(view.primary_index == 2, "再次点击当前格才选中")


func test_each_monster_can_be_selected_or_cancelled_independently() -> void:
	var view := _view()
	view._select_monster(0)
	view._select_monster(1)
	view._select_monster(0)
	assert_true(view.primary_index == 1 and view.secondary_index == -1,
		"取消主位时副位提升为主位")
	assert_true(view.primary_portrait.visible,
		"还剩一只时继续预览")
	assert_false(view.window.footer_available(view.window.FooterSlot.MIDDLE), "只剩一只时 MIX 收起")
	view._select_monster(1)
	assert_true(view.primary_index == -1 and view.secondary_index == -1,
		"再取消最后一只")
	assert_false(view.primary_portrait.visible,
		"两只都取消后不再预览")


func test_selected_stone_shows_center_cell_and_marker() -> void:
	var view := _view()
	view.sub_state = 2
	var center: ItemCell = view.stone_cell
	view._refresh_stone_cell()
	assert_true(center.visible and center.frame_view.texture == SlotFilled,
		"没选时圆环中心是普通空栏位，不是带 X 的禁用格")
	view._select_stone(0)
	assert_true(view.stone_index >= 0, "选中合成石")
	assert_true(center.visible and center.icon_view.texture != null, "圆环中心显示合成石")
	assert_eq(center.frame_view.texture, SlotFilled, "选中后仍使用可用格底")
	var record: ItemDefinition = view._catalog().item(ItemKind.id_of(ItemKind.Kind.CASH_ITEM,
		view.stone_index))
	var material: ShaderMaterial = center.frame_view.material
	assert_true(bool(material.get_shader_parameter("grade_enabled")), "按道具品级画描边")
	assert_eq(material.get_shader_parameter("grade_color"),
		SlotGrade.of(int(record.grade_index), false), "描边色是道具品级色")
	# 原生 `Game_Monster_Mix_Draw` 的绘制序：先圆环、再已选石、最后两只立绘。
	assert_true(view.get_node("Window/Bounds/Content/Layout/Ring").get_index() < center.get_index()
		and center.get_index() < view.get_node("Window/Bounds/Content/Layout/Portraits").get_index(),
		"合成石格在圆环之上、两只立绘之下")
	var cell: Control = view.get_node("Window/Bounds/Content/Layout/Items/Grid").cell(0)
	assert_true(cell.selection_marker.visible and cell.selection_marker.texture != null,
		"选中格子左上角显示标记")
	view._select_stone(0)
	assert_eq(center.frame_view.texture, SlotFilled, "取消合成石后恢复普通空栏位")
	assert_false(bool(material.get_shader_parameter("grade_enabled")), "空栏位不保留道具品级边框")


func test_lucky_stone_touch_returns_to_confirm_and_applies_once() -> void:
	var view := _view(2, 53)
	for key in ["Enter", "ArrowRight", "Enter"]:
		view.handle_key(key)
	var viewport := view.get_viewport()
	_tap_footer(view.window, view.window.FooterSlot.MIDDLE, true)
	_tap_point(viewport, view.item_button.get_global_rect().get_center(), true)
	# Game_Monster_Mix_Draw 的合成石表从 (97, 46) 起，格距 32。点当前格选石，再确认空栏位。
	_tap_point(viewport, Vector2(112, 61), true)
	assert_eq(view.stone_index, 4, "第一格可选中「幸运的宝石」")
	_tap_point(viewport, Vector2(144, 61), true)
	_tap_point(viewport, Vector2(144, 61), true)
	assert_eq(view.sub_state, view.Phase.CONFIRM, "确认空栏位应保留选石并返回合成确认页")
	# 品级 2 基础概率 40%，选石后 68%，掷出 67 必须成功。
	view.random_roll = func() -> int: return 67
	_tap_point(viewport, view.run_button.get_global_rect().get_center(), true)
	view.run_player.advance(view.run_player.get_animation(&"run").length)
	assert_eq([view.sub_state, view._story.progress.inventory], [view.Phase.SUCCEEDED, {"7004": 1}])


func test_lucky_stone_stays_on_only_page_and_is_spent_on_failure() -> void:
	var view := _view(2, 53)
	view._story.progress.inventory = {"7005": 1, "7004": 1, "7003": 1}
	for key in ["Enter", "ArrowRight", "Enter", "Space", "Enter", "ArrowDown", "Enter", "Escape"]:
		view.handle_key(key)
	assert_eq(view.stone_index, 4, "两种合成石只占一页，向下翻页仍停在幸运的宝石上")
	# 同一对亲代掷出 68 应失败，结算仍消耗最后一颗幸运的宝石。
	view.random_roll = func() -> int: return 68
	view.handle_key("ArrowDown")
	view.handle_key("Enter")
	view.run_player.advance(view.run_player.get_animation(&"run").length)
	assert_eq(view.sub_state, view.Phase.FAILED)
	assert_eq(view._story.progress.inventory, {"7005": 1, "7003": 1})


func test_confirmation_footer_routes_accept_and_back() -> void:
	var view := _view()
	watch_signals(view)
	watch_signals(view.window)
	var middle: int = view.window.FooterSlot.MIDDLE
	assert_false(view.window.footer_available(middle))
	for key in ["Enter", "ArrowRight", "Enter"]:
		view.handle_key(key)
	assert_true(view.window.footer_available(middle))
	_tap_footer(view.window, middle, true)
	assert_signal_emit_count(view.window, "footer_pressed", 1)
	assert_eq(view.sub_state, view.Phase.CONFIRM)
	assert_false(view.window.footer_available(middle))
	for slot in [view.window.FooterSlot.LEFT, view.window.FooterSlot.RIGHT]:
		assert_true(view.window.footer_available(slot))
	_tap_footer(view.window, view.window.FooterSlot.LEFT)
	assert_eq(view.sub_state, view.Phase.STONE)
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
	view.handle_key("Space")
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


func test_process_effect_changes_and_result_info_is_visible() -> void:
	var view := _view()
	view.sub_state = 3
	view._refresh()
	var player: AnimationPlayer = view.get_node("RunPlayer")
	player.play("run")
	player.seek(0.4, true)
	assert_false(is_zero_approx(view.get_node("Window/Bounds/Content/Layout/Ring/Circle").rotation),
		"合成过程中圆环会转动")
	view.sub_state = 4
	view._refresh()
	assert_true(view.get_node("Window/Bounds/Content/Layout/Info").visible, "失败展示保留资料条")
	assert_true(view.get_node("Window/Bounds/Content/Layout/Info/Result").visible, "失败展示显示结果文本")
	view.sub_state = 5
	view._result_anim_started = false
	view._refresh()
	await wait_seconds(0.5)
	assert_true(view.get_node("Window/Bounds/Content/Layout/Ring/Circle").visible, "成功展示保留圆环")
	assert_eq(view.get_node("Window/Bounds/Content/Layout/Ring/Circle").position.x, 141.0, "结果圆环在左侧")
	assert_eq(view.get_node("Window/Bounds/Content/Layout/Portraits/Merged").position.x, 141.0, "结果精灵在圆环中心")
	assert_true(view.get_node("Window/Bounds/Content/Layout/Outcome/Level/Icon").texture != null, "结果 LEVEL 图标")
	assert_true(view.get_node("Window/Bounds/Content/Layout/Outcome/Brain/Icon").texture != null, "结果 BRAIN 图标")
	view._on_effect_finished()
	assert_false(view.get_node("Window/Bounds/Content/Layout/Portraits/Effect").visible, "爆点动画结束后隐藏")


func test_confirmation_button_borders_follow_choice() -> void:
	var view := _view()
	view._select_monster(0)
	view._select_monster(1)
	view._press_mix()
	for button: Button in [view.item_button, view.run_button]:
		assert_eq(button.size, Vector2(112, 18))
		assert_eq([button.idle_border_width, button.selected_border_width], [1, 1])
		assert_eq([button.idle_border_color, button.selected_border_color],
			[Color("#186385"), Color("#74D2FB")])
	assert_eq([view.item_button.selected, view.run_button.selected], [true, false])
	view.handle_key("ArrowDown")
	assert_eq([view.item_button.selected, view.run_button.selected], [false, true])


func test_selection_toggles_and_mix_button_needs_two() -> void:
	var view := _view()
	view._select_monster(0)
	assert_eq([view.primary_portrait.visible, view.secondary_portrait.visible], [true, false])
	assert_true(view.primary_index == 0 and view.secondary_index == -1, "第一次点选主位")
	assert_false(view.window.footer_available(view.window.FooterSlot.MIDDLE), "只选一只不出现 MIX")
	assert_eq(view.sub_state, 0, "选一只不进确认框")
	view._select_monster(1)
	assert_eq([view.primary_portrait.visible, view.secondary_portrait.visible], [true, true])
	assert_true(view.primary_index == 0 and view.secondary_index == 1, "第二只进副位")
	assert_eq(view.sub_state, 0, "两只选好仍停在列表")
	assert_true(view.window.footer_available(view.window.FooterSlot.MIDDLE), "两只都选好才出现 MIX")
	view._select_monster(2)
	assert_true(view.primary_index == 0 and view.secondary_index == 1, "第三只不再进入（最多两只）")
	view._select_monster(1)
	assert_true(view.secondary_index == -1, "再点副位取消副位")
	view._select_monster(0)
	assert_true(view.primary_index == -1 and view.secondary_index == -1, "再点主位取消（副位已空）")
	view._select_monster(0)
	view._select_monster(1)
	view._press_mix()
	assert_eq(view.sub_state, 1, "MIX 按钮才进确认框")
	var percent: Control = view.get_node("Window/Bounds/Content/Layout/Confirm/Percent")
	var pale := Color("#FFFFAA")
	assert_eq(view.get_node("Window/Bounds/Content/Layout/Confirm/PercentLabel").position.y, 102.0,
		"成功率标签还原到原高度")
	assert_eq(percent.position.y, 104.0, "成功率数字继续降低并居中")
	assert_eq(view.get_node("Window/Bounds/Content/Layout/Confirm/FeeLabel").position.y, 102.0,
		"费用标签还原到原高度")
	for node: Control in [view.get_node("Window/Bounds/Content/Layout/Confirm/PercentLabel"),
			view.get_node("Window/Bounds/Content/Layout/Confirm/FeeLabel")]:
		assert_eq(node.modulate, pale, "成功率/费用标签为淡黄色")
	assert_eq(percent.modulate, Color.WHITE, "成功率数字保持白色")
	assert_eq(percent.size.y, 7.0, "成功率数字控件高度 8→7")
	assert_eq(view.get_node("Window/Bounds/Content/Layout/Confirm/Fee").size.y, 7.0, "费用控件高度 8→7")
	var glyphs: Control = percent.get_node("Glyphs")
	assert_eq(glyphs.get_child_count(), 3, "成功率数字后画 % 号")


func test_info_bar_and_circle_are_present() -> void:
	var view := _view()
	var info := view.get_node("Window/Bounds/Content/Layout/Info")
	assert_true(info.get_node("Level/Icon").texture != null, "LEVEL 标签")
	assert_true(info.get_node("Brain/Icon").texture != null, "BRAIN 标签")
	assert_true(info.get_node("Rarity").visible and info.get_node("Rarity").texture != null,
		"品级条")
	assert_true(view.get_node("Window/Bounds/Content/Layout/Ring/Circle").texture != null, "合成机圆环")
	assert_true(view.get_node("Window/Bounds/Content/Layout/Items/Info/HeaderClip/SelectedItem").text != "", "合成石名称")
	assert_true(view.get_node("Window/Bounds/Content/Layout/Items/Info/Lines/Line0").text != "", "合成石描述")
	assert_eq(view.get_node("Window/Bounds/Content/Layout/Ring/Circle").position.y, 172.0,
		"合成机圆环在黑色预览区垂直居中")
	assert_true(view.get_node("Window/Bounds/Content/Layout/Ring/Circle").texture.get_size() == Vector2(88, 88))
	assert_true(view.get_node("Window/Bounds/Content/Layout/MonsterGrid").is_scrollbar_visible(), "一页也画滚动条（原生常显）")
	assert_true(view.get_node("Window/Bounds/Content/Layout/MonsterGrid").cell(5).visible,
		"空栏位也始终显示")


## 精灵表超过 6 只时按页显示，右侧用通用 `scrollbar` 组件。
func test_monster_list_pages_share_the_scrollbar() -> void:
	var view := _view(8)
	assert_true(view.get_node("Window/Bounds/Content/Layout/MonsterGrid").is_scrollbar_visible(), "8 只时滚动条可见")
	view.cursor = 6
	view._refresh()
	assert_eq(view.get_node("Window/Bounds/Content/Layout/MonsterGrid").cursor, 6, "游标到第 7 只时翻到第二页")
	assert_true(view.get_node("Window/Bounds/Content/Layout/MonsterGrid").cell(0).icon_view.texture != null,
		"第二页第一格画第 7 只")
	view._move_cursor(-1)
	assert_eq(view.get_node("Window/Bounds/Content/Layout/MonsterGrid").cursor, 11, "左移回同一行最后一格（空位也可选）")


func test_m104_m105_selection_and_equipment_warning() -> void:
	var view := _view()
	var previous: Node = MessageStack.active
	var stack := FakeStack.new()
	add_child_autofree(stack)
	MessageStack.active = stack
	view._story.progress.monsters[0].nativeArguments[3] = 0
	view.handle_key("Enter")
	assert_eq(stack.messages, [MessageStack.resolve(Msg.SOURCE, 118)])
	view.handle_key("ArrowRight")
	view.handle_key("Enter")
	assert_eq([view.primary_index, view.secondary_index], [0,1])
	view.handle_key("ArrowLeft")
	view.handle_key("Enter")
	assert_eq([view.primary_index, view.secondary_index], [1,-1])
	MessageStack.active = previous


func test_m103_highest_grade_cannot_enter_either_mix_slot() -> void:
	var view := _view()
	var story: Story = view._story
	var primary: Dictionary = story.progress.monsters[0]
	var definitions := AssetCatalog.load_gameplay_catalog().monsters
	var index := definitions.find_custom(func(entry): return entry.attribute_entry == 5)
	if index < 0:
		fail_test("缺少品级 5 的合成输入")
		return
	primary.species = definitions[index].id
	primary.nativeArguments[0] = primary.species
	view.present(story, AssetCatalog)
	view.stop_transition()
	var previous: Node = MessageStack.active
	var stack := FakeStack.new()
	add_child_autofree(stack)
	MessageStack.active = stack
	for key in ["Enter", "ArrowRight", "Enter", "ArrowLeft", "Enter", "0"]:
		view.handle_key(key)
	MessageStack.active = previous
	assert_eq([view.primary_index, view.secondary_index, view.sub_state], [1, -1, view.Phase.MONSTER])
	var refused := MessageStack.resolve(Msg.SOURCE, 117)
	assert_eq(stack.messages, [refused, refused])
	assert_false(story.commit_mix(0, 1, 7004, story.progress.monsters[1]))


func test_mix_rejects_different_rarity_even_at_equal_level() -> void:
	var view := _view()
	var story: Story = view._story
	var secondary: Dictionary = story.progress.monsters[1]
	secondary.species = 53
	secondary.nativeArguments[0] = secondary.species
	view.present(story, AssetCatalog)
	view.stop_transition()
	var previous := MessageStack.active
	var stack := FakeStack.new()
	add_child_autofree(stack)
	MessageStack.active = stack
	for key in ["Enter", "ArrowRight", "Enter", "0"]:
		view.handle_key(key)
	MessageStack.active = previous
	assert_eq([view.primary_index, view.secondary_index, view.sub_state], [0, -1, view.Phase.MONSTER])
	assert_eq(stack.messages, [MessageStack.resolve(Msg.SOURCE, 119)])
	assert_false(story.commit_mix(0, 1, 7004, secondary))


func test_m106_confirmation_checks_fee_before_mixing() -> void:
	var previous: Node = MessageStack.active
	var stack := FakeStack.new()
	add_child_autofree(stack)
	MessageStack.active = stack
	for money in [199,200]:
		stack.messages.clear()
		var view := _view()
		view._story.progress.parameter.moneyBalance = money
		for key in ["Enter","ArrowRight","Enter","Space","ArrowDown","Enter"]:
			view.handle_key(key)
		assert_eq(view.sub_state, view.Phase.CONFIRM if money == 199 else view.Phase.RUNNING)
		assert_eq(stack.messages, [MessageStack.resolve(Msg.SOURCE, 79)] if money == 199 else [])
	MessageStack.active = previous
