extends "res://tests/unit/gut_case.gd"

const MessageStack = preload("res://engine/ui/message_stack/message_stack.gd")
const Msg = preload("res://engine/ui/msg/msg.gd")
const StackScene = preload("res://engine/ui/message_stack/message_stack.tscn")


class FakeStack extends Control:
	var pushed: Array = []

	func push(icon_frame: int, text: String) -> void:
		pushed.append([icon_frame, text])


var _stack: Control


func before_each() -> void:
	super()
	_stack = FakeStack.new()
	add_child_autofree(_stack)
	MessageStack.active = _stack


func after_each() -> void:
	MessageStack.active = null
	super()


func test_message_fades_interpolate_on_the_existing_frame_clock() -> void:
	var stack: CanvasLayer = StackScene.instantiate()
	add_child_autofree(stack)
	stack.set_process(false)
	stack.push(-1, "test")
	var entry: Control = stack._entries[0]
	var player: AnimationPlayer = entry._animation
	var background: Control = entry._background
	assert_eq(player.callback_mode_process, AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_IDLE,
		"场景动画由引擎时间自动推进")
	assert_almost_eq(entry.self_modulate.a, 0.0, 0.001)
	assert_almost_eq(background.modulate.a, 0.0, 0.001)
	stack.advance(0.0125)
	assert_almost_eq(background.modulate.a * 255.0, 13.75, 0.001)
	assert_almost_eq(entry.self_modulate.a * 255.0, 15.9375, 0.001)
	stack.advance(0.0375)
	assert_almost_eq(stack.slot_at(0).remaining_seconds, 3.95, 0.001)
	assert_almost_eq(background.modulate.a / (220.0 / 255.0),
		entry.self_modulate.a, 0.001, "文字与底板同时淡入")
	stack.advance(3.925)
	assert_almost_eq(stack.slot_at(0).remaining_seconds, 0.025, 0.001)
	assert_almost_eq(background.modulate.a * 255.0, 22.0, 0.001)
	assert_almost_eq(entry.self_modulate.a * 255.0, 42.5, 0.001)
	player.pause()
	var paused_y: float = entry.position.y
	await get_tree().process_frame
	assert_almost_eq(stack.slot_at(0).remaining_seconds, 0.025, 0.001, "暂停播放器同时暂停寿命")
	assert_almost_eq(entry.position.y, paused_y, 0.001, "暂停播放器同时暂停位移")
	assert_almost_eq(entry.self_modulate.a * 255.0, 42.5, 0.001, "暂停播放器同时暂停淡出")
	player.play()
	stack.advance(0.025)
	assert_eq(stack.count(), 0, "插值不能延长消息寿命")
	assert_false(entry.visible, "结束事件隐藏条目")


func test_message_movement_is_continuous_during_fade_and_new_push() -> void:
	var stack: CanvasLayer = StackScene.instantiate()
	add_child_autofree(stack)
	stack.set_process(false)
	stack.push(-1, "first")
	var entry: Control = stack._entries[0]
	assert_almost_eq(entry.position.y, 15.0, 0.001, "新消息从裁剪区域下方进入")
	stack.advance(0.025)
	var before: float = entry.position.y
	assert_lt(before, 15.0)
	stack.push(-1, "second")
	assert_almost_eq(entry.position.y, before, 0.001,
		"新消息入栈时旧消息不能跳动")
	stack.advance(0.05)
	assert_lt(entry.position.y, before, "旧消息向新位置连续移动")
	assert_eq(stack.slot_at(0).target_y, -15)
	entry._movement.pause()
	var paused_y: float = entry.position.y
	await get_tree().process_frame
	assert_almost_eq(entry.position.y, paused_y, 0.001, "暂停时位置保持不变")
	entry._movement.play()
	stack.advance(0.15)
	assert_almost_eq(entry.position.y, -15.0, 0.001, "场景动画结束时到达目标")


func test_reusing_a_slot_restarts_its_scene_fade() -> void:
	var stack: CanvasLayer = StackScene.instantiate()
	add_child_autofree(stack)
	stack.set_process(false)
	stack.push(-1, "first")
	var entry: Control = stack._entries[0]
	stack.advance(0.1)
	for index in MessageStack.SLOT_COUNT:
		stack.push(-1, "replacement %d" % index)
	assert_almost_eq(entry.self_modulate.a, 0.0, 0.001, "复用槽位重新从透明开始")
	stack.advance(0.05)
	assert_almost_eq(entry.self_modulate.a, 0.25, 0.001, "复用槽位重新播放线性淡入")


func test_configured_position_moves_active_entries_without_restarting_them() -> void:
	var stack: CanvasLayer = StackScene.instantiate()
	add_child_autofree(stack)
	stack.push(-1, "first")
	stack.push(-1, "second")
	stack.advance(0.1)
	var before: Dictionary = stack.slot_at(0)
	stack.message_position = Vector2(30, 100)
	assert_eq(stack._entries_layer.position, Vector2(30, 100))
	assert_eq(stack._clip.offset_bottom, 112.0)
	assert_eq(stack.slot_at(0), before, "切换位置不重启生命周期或改变消息顺序")
	assert_eq(stack.slot_at(1).text, "second")


func test_each_entry_finishes_on_its_own_scene_lifetime() -> void:
	var stack: CanvasLayer = StackScene.instantiate()
	add_child_autofree(stack)
	stack.set_process(false)
	stack.push(-1, "first")
	stack.advance(2.0)
	stack.push(-1, "second")
	stack.advance(2.0)
	assert_eq(stack.count(), 1)
	assert_eq(stack.slot_at(0).text, "second")
	assert_almost_eq(stack.slot_at(0).remaining_seconds, 2.0, 0.001)
	stack.advance(2.0)
	assert_eq(stack.count(), 0)


func test_item_id_resolves_basic_text_and_defaults_to_one() -> void:
	var item: ItemDefinition = AssetCatalog.load_gameplay_catalog().item(1003)
	MessageStack.push_item(item.id)
	var expected := AssetCatalog.text_message(Msg.SOURCE, Msg.Id.ITEM_OBTAINED) % [
		MessageStack.ITEM_GRADE_COLORS[item.grade_index],
		AssetCatalog.text_message("common/item_basic.dat", item.name_record), 1]
	assert_eq(_stack.pushed, [[item.icon, expected]],
		"普通物品由编号解析文本、图标与品级色，默认数量为一")


func test_unknown_item_is_reported_without_pushing_a_message() -> void:
	var pushed := MessageStack.push_item(-1)
	assert_push_error("消息提示栈：道具 -1 不存在")
	assert_false(pushed, "不存在的物品明确报错")
	assert_true(_stack.pushed.is_empty(), "不伪造获得消息")


func test_skill_mix_message_uses_rarity_and_restores_white() -> void:
	var markup = preload("res://engine/ui/native_text_markup/native_text_markup.gd")
	for item_id in [4000, 4001, 4002]:
		var book: ItemDefinition = AssetCatalog.load_gameplay_catalog().item(item_id)
		assert_true(MessageStack.push_item_mix(item_id), "技能合成提示已入栈")
		var text: String = _stack.pushed.back()[1]
		var segments: Array = markup.segments(text)
		assert_eq(int(_stack.pushed.back()[0]), -1, "合成提示没有图标")
		assert_eq(int(segments[0].rgb), int(markup.PALETTE_RGB[6 + book.grade_index]),
			"技能名使用书的稀有度颜色")
		assert_eq(int(segments.back().rgb), int(markup.PALETTE_RGB[0]), "结果文字恢复白色")
		assert_true(markup.visible_text(text).contains("合成完毕"), "提示包含合成结果")


func test_item_messages_use_active_language_for_both_sources() -> void:
	var catalog: GameplayData = AssetCatalog.load_gameplay_catalog()
	var item: ItemDefinition = catalog.item(1003)
	var book: ItemDefinition = catalog.item(4001)
	var previous_locale := TranslationServer.get_locale()
	var translation := Translation.new()
	translation.locale = "en"
	translation.add_message("common/item_basic.dat:" + item.name_record, "Basic item")
	translation.add_message("common/item_skill.dat:" + book.name_record, "Skill book")
	translation.add_message("%s:%s" % [Msg.SOURCE, Msg.Id.ITEM_OBTAINED], "%s%s x%d")
	translation.add_message("%s:%s" % [Msg.SOURCE, Msg.Id.ITEM_MIX_DONE], "%s%s%s")
	TranslationServer.add_translation(translation)
	TranslationServer.set_locale("en")
	assert_true(MessageStack.push_item(item.id))
	assert_true(str(_stack.pushed.back()[1]).contains("Basic item"))
	assert_true(MessageStack.push_item(book.id))
	assert_true(str(_stack.pushed.back()[1]).contains("Skill book"))
	assert_true(MessageStack.push_item_mix(book.id))
	assert_true(str(_stack.pushed.back()[1]).contains("Skill book"))
	TranslationServer.set_locale(previous_locale)
	TranslationServer.remove_translation(translation)


## 提示的形态是固定的：调用方只给类型和数据，图标／高亮色／格式都由 `message_stack` 拼。
func test_typed_entries_build_the_fixed_styles() -> void:
	var book: ItemDefinition = AssetCatalog.load_gameplay_catalog().item(4001)
	MessageStack.push_item(book.id, 3)
	assert_eq(_stack.pushed.size(), 1, "一条获得提示")
	assert_eq(int(_stack.pushed[0][0]), book.icon, "图标帧从物品编号解析")
	assert_eq(String(_stack.pushed[0][1]),
		AssetCatalog.text_message(Msg.SOURCE, Msg.Id.ITEM_OBTAINED) %
			[MessageStack.ITEM_GRADE_COLORS[book.grade_index],
				AssetCatalog.text_message("common/item_skill.dat", book.name_record), 3],
		"正文按 fxt 416 的固定格式拼")

	MessageStack.push_monster("毛球兽", 1, 2, 4)
	assert_eq(int(_stack.pushed[1][0]), AssetCatalog.ball_icon_frames()[4], "精灵图标按属性查表")
	assert_eq(String(_stack.pushed[1][1]),
		MessageStack.GRADE_COLORS[1] +
		AssetCatalog.text_message(Msg.SOURCE, Msg.Id.NICKNAME_PREFIX + 2) + " " +
		(AssetCatalog.text_message(Msg.SOURCE, Msg.Id.MONSTER_OBTAINED) % "毛球兽"),
		"精灵提示 = 品级色 + 性格前缀 + 名称获得")

	MessageStack.push_quest("测试任务", Msg.Id.QUEST_ACCEPT_SUFFIX)
	assert_eq(int(_stack.pushed[2][0]), MessageStack.QUEST_ICON, "任务提示图标固定")
	assert_eq(String(_stack.pushed[2][1]),
		MessageStack.HIGHLIGHT + "测试任务" +
		AssetCatalog.text_message(Msg.SOURCE, Msg.Id.QUEST_ACCEPT_SUFFIX), "标题高亮 + 后缀")

	MessageStack.push_quest_progress("测试任务", "0/5")
	assert_eq(_stack.pushed.size(), 5, "进度提示是标题 + 目标两行")
	assert_eq(_stack.pushed[3][1], MessageStack.HIGHLIGHT + "测试任务", "标题行")
	assert_eq(_stack.pushed[4][1], "%s[0/5]" % MessageStack.HIGHLIGHT, "目标行带方括号")
