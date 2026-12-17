extends "res://tests/unit/gut_case.gd"

const MessageStack = preload("res://engine/ui/message_stack/message_stack.gd")
const RewardGrant = preload("res://game/rewards/reward_grant/reward_grant.gd")
const QuestNotice = preload("res://game/field/quests/quest_notice/quest_notice.gd")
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
	var background: ColorRect = entry._background
	assert_eq(player.callback_mode_process, AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_IDLE,
		"场景动画由引擎时间自动推进")
	assert_almost_eq(entry.modulate.a, 0.0, 0.001)
	assert_almost_eq(background.color.a * entry.modulate.a, 0.0, 0.001)
	stack.advance(0.0125)
	assert_almost_eq(background.color.a * entry.modulate.a * 255.0, 13.75, 0.001)
	assert_almost_eq(entry.modulate.a * 255.0, 15.9375, 0.001)
	stack.advance(0.0375)
	assert_almost_eq(stack.slot_at(0).remaining_seconds, 3.95, 0.001)
	assert_almost_eq(background.color.a * entry.modulate.a / (220.0 / 255.0),
		entry.modulate.a, 0.001, "文字与底板同时淡入")
	stack.advance(3.925)
	assert_almost_eq(stack.slot_at(0).remaining_seconds, 0.025, 0.001)
	assert_almost_eq(background.color.a * entry.modulate.a * 255.0, 36.6667, 0.001)
	assert_almost_eq(entry.modulate.a * 255.0, 42.5, 0.001)
	player.pause()
	var paused_y: float = entry.position.y
	await get_tree().process_frame
	assert_almost_eq(stack.slot_at(0).remaining_seconds, 0.025, 0.001, "暂停播放器同时暂停寿命")
	assert_almost_eq(entry.position.y, paused_y, 0.001, "暂停播放器同时暂停位移")
	assert_almost_eq(entry.modulate.a * 255.0, 42.5, 0.001, "暂停播放器同时暂停淡出")
	player.play()
	stack.advance(0.025)
	assert_eq(stack.count(), 0, "插值不能延长消息寿命")
	assert_false(entry.visible, "结束事件隐藏条目")


func test_message_movement_is_continuous_during_fade_and_new_push() -> void:
	var stack: CanvasLayer = StackScene.instantiate()
	stack.message_position = Vector2(30, 100)
	add_child_autofree(stack)
	stack.set_process(false)
	stack.push(-1, "first")
	var entry: Control = stack._entries[0]
	assert_almost_eq(entry.position.y, 15.0, 0.001, "空间足够时从完整消息的入场位置开始")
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
	assert_almost_eq(entry.modulate.a, 0.0, 0.001, "复用槽位重新从透明开始")
	stack.advance(0.05)
	assert_almost_eq(entry.modulate.a, 0.25, 0.001, "复用槽位重新播放线性淡入")


func test_configured_position_moves_active_entries_without_restarting_them() -> void:
	var stack: CanvasLayer = StackScene.instantiate()
	add_child_autofree(stack)
	stack.push(-1, "first")
	stack.push(-1, "second")
	stack.advance(0.1)
	var before: Dictionary = stack.slot_at(0)
	stack.message_position = Vector2(30, 100)
	assert_eq(stack._entries_layer.position, Vector2(30, 100))
	assert_eq(stack.slot_at(0), before, "切换位置不重启生命周期或改变消息顺序")
	assert_eq(stack.slot_at(1).text, "second")


func _missing_red_pixels(image: Image, origin: Vector2i, size: Vector2i, minimum: float) -> int:
	var missing := 0
	for y in range(size.y):
		for x in range(size.x):
			if image.get_pixel(origin.x + x, origin.y + y).r < minimum:
				missing += 1
	return missing


func test_icons_are_not_clipped_while_entering_or_at_rest() -> void:
	var viewport := SubViewport.new()
	viewport.size = Vector2i(400, 240)
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child_autofree(viewport)
	var stack: CanvasLayer = StackScene.instantiate()
	stack.message_position = Vector2(30, 100)
	viewport.add_child(stack)
	stack.set_process(false)
	for frame in [0, QuestNotice.QUEST_ICON]:
		stack.clear_all()
		var actual_icon: Texture2D = AssetCatalog.item_icon(frame)
		var icon_size := Vector2i(actual_icon.get_size())
		var image := Image.create(icon_size.x, icon_size.y, false, Image.FORMAT_RGBA8)
		image.fill(Color.RED)
		stack._icons[frame] = ImageTexture.create_from_image(image)
		stack.push(frame, "test")
		var entry: Control = stack._entries[(stack._head + MessageStack.SLOT_COUNT - 1) % MessageStack.SLOT_COUNT]
		stack.advance(0.04)
		entry._animation.pause()
		entry._movement.pause()
		await RenderingServer.frame_post_draw
		await RenderingServer.frame_post_draw
		var entering := viewport.get_texture().get_image()
		var origin: Vector2 = stack.message_position + entry.position + Vector2(10, 5) - (Vector2(icon_size) * 0.5).floor()
		var missing := _missing_red_pixels(entering, Vector2i(roundi(origin.x), roundi(origin.y)), icon_size, 0.15)
		assert_eq(missing, 0, "入场时完整图标均可见：%s" % icon_size)
		entry._animation.play()
		entry._movement.play()
		stack.advance(0.16)
		entry._animation.pause()
		entry._movement.pause()
		await RenderingServer.frame_post_draw
		await RenderingServer.frame_post_draw
		var settled := viewport.get_texture().get_image()
		origin = stack.message_position + entry.position + Vector2(10, 5) - (Vector2(icon_size) * 0.5).floor()
		missing = _missing_red_pixels(settled, Vector2i(origin), icon_size, 0.9)
		assert_eq(missing, 0, "停稳时完整图标均可见：%s" % icon_size)
		assert_eq(entry._label.global_position.x, stack.message_position.x + MessageStack.ICON_INDENT,
			"带图标的正文保持原有缩进")
		assert_almost_eq(entry._icon.modulate.a, 1.0, 0.001,
			"图标透明度由整条消息的 life 动画统一控制")
		var icon_background_width: float = entry._background.size.x
		stack.message_position = Vector2(40, 110)
		await get_tree().process_frame
		assert_eq(entry._icon.global_position, entry.global_position, "改变位置时图标跟随条目")
		stack.clear_all()
		assert_false(entry._icon.is_visible_in_tree(), "清空条目时图标一同隐藏")
		stack.message_position = Vector2(30, 100)
		stack.push(-1, "test")
		var text_entry: Control = stack._entries[(stack._head + MessageStack.SLOT_COUNT - 1) % MessageStack.SLOT_COUNT]
		assert_eq(icon_background_width - text_entry._background.size.x, float(MessageStack.ICON_INDENT),
			"文字缩进和底板宽度保持不变")


func test_native_text_preserves_colors_and_literal_brackets() -> void:
	var viewport := SubViewport.new()
	viewport.size = Vector2i(400, 240)
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child_autofree(viewport)
	var stack: CanvasLayer = StackScene.instantiate()
	stack.message_position = Vector2(30, 100)
	viewport.add_child(stack)
	stack.push(-1, "#C5AV黄#C0白[3/5]")
	stack.advance(0.2)
	var entry: Control = stack._entries[0]
	entry._animation.pause()
	entry._movement.pause()
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	assert_eq(entry._label.get_parsed_text(), "AV黄白[3/5]", "颜色控制码不显示，方括号保持原文")
	assert_eq(entry._label.global_position.x, 30.0, "无图标时正文不缩进")
	assert_lte(float(entry._label.get_content_width()), entry._label.size.x,
		"正文不被文本节点宽度截断")
	var image := viewport.get_texture().get_image()
	var yellow := 0
	var white := 0
	for y in range(98, 112):
		for x in range(30, 120):
			var pixel := image.get_pixel(x, y)
			if not (pixel.r > 0.8 and pixel.g > 0.8):
				continue
			if pixel.b < 0.2:
				yellow += 1
			elif pixel.b > 0.8:
				white += 1
	assert_gt(yellow, 0, "高亮段以黄色绘制")
	assert_gt(white, 0, "普通段以白色绘制")


func test_message_enters_as_a_complete_visible_unit() -> void:
	var viewport := SubViewport.new()
	viewport.size = Vector2i(400, 240)
	viewport.transparent_bg = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child_autofree(viewport)
	var stack: CanvasLayer = StackScene.instantiate()
	viewport.add_child(stack)
	var source_icon: Texture2D = AssetCatalog.item_icon(QuestNotice.QUEST_ICON)
	var icon_size := Vector2i(source_icon.get_size())
	var icon_image := Image.create(icon_size.x, icon_size.y, false, Image.FORMAT_RGBA8)
	icon_image.fill(Color.RED)
	stack._icons[QuestNotice.QUEST_ICON] = ImageTexture.create_from_image(icon_image)
	stack.push(QuestNotice.QUEST_ICON, "#C5AV黄[3/5]")
	var entry: Control = stack._entries[0]
	assert_eq(entry.position.y, 5.0, "入场起点保留完整图标在视口内")
	var frames: Array[Image] = []
	var text_origins: Array[Vector2i] = []
	var previous_y := entry.position.y
	for step: float in [0.04, 0.08, 0.08]:
		stack.advance(step)
		entry._animation.pause()
		entry._movement.pause()
		await RenderingServer.frame_post_draw
		await RenderingServer.frame_post_draw
		var image := viewport.get_texture().get_image()
		frames.append(image)
		var origin := Vector2i(entry._label.global_position)
		text_origins.append(origin)
		assert_lt(entry.position.y, previous_y, "完整消息连续上移")
		previous_y = entry.position.y
		_assert_entry_pixels(image, entry, icon_size)
		entry._animation.play()
		entry._movement.play()
	var yellow_pixels := 0
	var missing_text := 0
	for y in range(10):
		for x in range(int(entry._label.size.x)):
			var settled := frames[2].get_pixel(text_origins[2].x + x, text_origins[2].y + y)
			if not (settled.r > 0.8 and settled.g > 0.8 and settled.b < 0.2):
				continue
			yellow_pixels += 1
			missing_text += _missing_glyph_samples(frames, text_origins, x, y)
	assert_gt(yellow_pixels, 0, "最终正文存在黄色字形")
	assert_eq(missing_text, 0, "入场期间正文的全部字形像素均存在")


func _assert_entry_pixels(image: Image, entry: Control, icon_size: Vector2i) -> void:
	var background_origin := Vector2i(entry._background.global_position)
	var missing_background := 0
	for y in range(int(entry._background.size.y)):
		for x in range(int(entry._background.size.x)):
			if image.get_pixel(background_origin.x + x, background_origin.y + y).a < 0.02:
				missing_background += 1
	assert_eq(missing_background, 0, "入场时完整底板始终可见")
	var icon_origin := Vector2i(entry._icon.global_position + entry._icon.offset)
	var missing_icon := 0
	for y in range(icon_size.y):
		for x in range(icon_size.x):
			var pixel := image.get_pixel(icon_origin.x + x, icon_origin.y + y)
			if pixel.r < 0.1 or pixel.r <= pixel.g:
				missing_icon += 1
	assert_eq(missing_icon, 0, "入场时完整图标始终可见")


func _missing_glyph_samples(frames: Array[Image], origins: Array[Vector2i], x: int, y: int) -> int:
	var missing := 0
	for index in [0, 1]:
		var entering := frames[index].get_pixel(origins[index].x + x, origins[index].y + y)
		if entering.r < 0.1 or entering.g < 0.1 or entering.b > 0.2:
			missing += 1
	return missing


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
	RewardGrant.push_item(item.id)
	var expected := AssetCatalog.text_message(Msg.SOURCE, Msg.Id.ITEM_OBTAINED) % [
		RewardGrant.ITEM_GRADE_COLORS[item.grade_index],
		AssetCatalog.text_message("common/item_basic.dat", item.name_record), 1]
	assert_eq(_stack.pushed, [[item.icon, expected]],
		"普通物品由编号解析文本、图标与品级色，默认数量为一")


func test_unknown_item_is_reported_without_pushing_a_message() -> void:
	var pushed := RewardGrant.push_item(-1)
	assert_push_error("消息提示栈：道具 -1 不存在")
	assert_false(pushed, "不存在的物品明确报错")
	assert_true(_stack.pushed.is_empty(), "不伪造获得消息")


func test_skill_mix_message_uses_rarity_and_restores_white() -> void:
	var markup = preload("res://engine/ui/native_text_markup/native_text_markup.gd")
	for item_id in [4000, 4001, 4002]:
		var book: ItemDefinition = AssetCatalog.load_gameplay_catalog().item(item_id)
		assert_true(RewardGrant.push_item_mix(item_id), "技能合成提示已入栈")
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
	assert_true(RewardGrant.push_item(item.id))
	assert_true(str(_stack.pushed.back()[1]).contains("Basic item"))
	assert_true(RewardGrant.push_item(book.id))
	assert_true(str(_stack.pushed.back()[1]).contains("Skill book"))
	assert_true(RewardGrant.push_item_mix(book.id))
	assert_true(str(_stack.pushed.back()[1]).contains("Skill book"))
	TranslationServer.set_locale(previous_locale)
	TranslationServer.remove_translation(translation)


## 奖励和任务按各自的固定格式入栈，混合推送时保留顺序。
func test_typed_entries_build_the_fixed_styles() -> void:
	var book: ItemDefinition = AssetCatalog.load_gameplay_catalog().item(4001)
	RewardGrant.push_item(book.id, 3)
	assert_eq(_stack.pushed.size(), 1, "一条获得提示")
	assert_eq(int(_stack.pushed[0][0]), book.icon, "图标帧从物品编号解析")
	assert_eq(String(_stack.pushed[0][1]),
		AssetCatalog.text_message(Msg.SOURCE, Msg.Id.ITEM_OBTAINED) %
			[RewardGrant.ITEM_GRADE_COLORS[book.grade_index],
				AssetCatalog.text_message("common/item_skill.dat", book.name_record), 3],
		"正文按 fxt 416 的固定格式拼")

	RewardGrant.push_monster("毛球兽", 1, 2, 4)
	assert_eq(int(_stack.pushed[1][0]), AssetCatalog.ball_icon_frames()[4], "精灵图标按属性查表")
	assert_eq(String(_stack.pushed[1][1]),
		RewardGrant.MONSTER_GRADE_COLORS[1] +
		AssetCatalog.text_message(Msg.SOURCE, Msg.Id.NICKNAME_PREFIX + 2) + " " +
		(AssetCatalog.text_message(Msg.SOURCE, Msg.Id.MONSTER_OBTAINED) % "毛球兽"),
		"精灵提示 = 品级色 + 性格前缀 + 名称获得")

	QuestNotice.push_quest("测试任务", Msg.Id.QUEST_ACCEPT_SUFFIX)
	assert_eq(int(_stack.pushed[2][0]), QuestNotice.QUEST_ICON, "任务提示图标固定")
	assert_eq(String(_stack.pushed[2][1]),
		QuestNotice.HIGHLIGHT + "测试任务" +
		AssetCatalog.text_message(Msg.SOURCE, Msg.Id.QUEST_ACCEPT_SUFFIX), "标题高亮 + 后缀")

	QuestNotice.push_progress("测试任务", "0/5")
	assert_eq(_stack.pushed.size(), 5, "进度提示是标题 + 目标两行")
	assert_eq(_stack.pushed[3][1], QuestNotice.HIGHLIGHT + "测试任务", "标题行")
	assert_eq(_stack.pushed[4][1], "%s[0/5]" % QuestNotice.HIGHLIGHT, "目标行带方括号")
