extends "res://tests/unit/gut_case.gd"

const ChatView = preload("res://game/field/dialogue/chat_view/chat_view.gd")
const CHAT_SCENE = preload("res://game/field/dialogue/chat_view/chat_view.tscn")
const MessageText = preload("res://engine/ui/message_stack/message_stack.gd")


## 立绘入场的位置和透明度轨道必须连续插值；仅设置线性插值而使用离散更新仍会跳帧。
func test_portrait_entry_interpolates_position_and_opacity() -> void:
	var view: Control = CHAT_SCENE.instantiate()
	add_child_autofree(view)
	var player: AnimationPlayer = view.get_node("PortraitEntry")
	var clip: Animation = player.get_animation(&"enter")
	assert_eq(clip.track_get_interpolation_type(2), Animation.INTERPOLATION_LINEAR, "透明度播放入场用线性")
	assert_eq(clip.track_get_interpolation_type(1), Animation.INTERPOLATION_LINEAR, "位移也线性")
	assert_eq(clip.value_track_get_update_mode(2), Animation.UPDATE_CONTINUOUS,
		"透明度轨道连续取值，不能停在每个关键帧")
	assert_eq(clip.value_track_get_update_mode(1), Animation.UPDATE_CONTINUOUS,
		"位移轨道同样连续")
	var layers: Node2D = view.get_node("PortraitLayers")
	var offset: Marker2D = view.get_node("PortraitEntryOffset")
	player.play(&"enter")
	player.advance(0.12)
	# 两个关键帧之间取样，确认透明度和位置都不是停在上一帧的离散值。
	var middle := layers.modulate.a
	assert_true(middle > 0.26 and middle < 0.50, "中段透明度按时间插值（%f）" % middle)
	assert_true(offset.position.x > -48.0 and offset.position.x < -32.0,
		"中段位移按时间插值（%f）" % offset.position.x)
	player.advance(0.2)
	assert_almost_eq(layers.modulate.a, 1.0, 0.01, "播完不透明")


func test_portrait_exit_fades_and_moves_out() -> void:
	var view: Control = CHAT_SCENE.instantiate()
	add_child_autofree(view)
	var player: AnimationPlayer = view.get_node("PortraitEntry")
	var clip: Animation = player.get_animation(&"exit")
	assert_not_null(clip, "有 exit 剪辑")
	var layers: Node2D = view.get_node("PortraitLayers")
	var offset: Node2D = view.get_node("PortraitEntryOffset")
	player.play(&"enter")
	player.advance(1.0)
	player.play(&"exit")
	player.advance(0.1)
	assert_true(layers.modulate.a < 0.9, "中段已经在变透明（%f）" % layers.modulate.a)
	player.advance(0.2)
	assert_almost_eq(layers.modulate.a, 0.0, 0.02, "播完完全透明")
	assert_almost_eq(offset.position.x, -16.0, 0.5, "同时向左退 16px")


func test_heroine_portraits_use_shared_blink_animation() -> void:
	var view: ChatView = CHAT_SCENE.instantiate()
	add_child_autofree(view)
	view.configure(AssetCatalog)
	for portrait_id: int in [2, 3]:
		view.present_record({"portrait_id": portrait_id, "portrait_animation_1based": 1,
			"flags": 0, "text": "对话"}, "说话人", portrait_id)
		view.advance(0.56)
		var before: int = view._portrait.visible_sprites().size()
		view.advance(0.1)
		var blinking: int = view._portrait.visible_sprites().size()
		view.advance(0.1)
		var after: int = view._portrait.visible_sprites().size()
		assert_eq([before, blinking, after], [1, 2, 1], "对话立绘 %d 通过共同动画播放眨眼" % portrait_id)
	view.present_record({"portrait_id": 2, "portrait_animation_1based": 255,
		"flags": 0, "text": "对话"}, "说话人", 255)
	assert_eq(view._portrait.current_action(), 0, "缺失动作沿用对话立绘的默认动作")


func test_native_absent_portrait_uses_full_width_without_warning() -> void:
	var view: ChatView = CHAT_SCENE.instantiate()
	add_child_autofree(view)
	view.configure(AssetCatalog)
	for portrait_id: int in [7, 11, 13, 51]:
		view.present_record({"portrait_id": portrait_id, "portrait_animation_1based": 1,
			"flags": 0, "text": "对话"}, "说话人")
		assert_true(not view._portrait_loaded
			and view._text_label.size.x == 384.0,
			"未提供的立绘 %d 不报错，正文使用无立绘布局" % portrait_id)


func test_unregistered_portrait_reports_error() -> void:
	var view: ChatView = CHAT_SCENE.instantiate()
	add_child_autofree(view)
	view.configure(AssetCatalog)
	view.present_record({"portrait_id": 900, "portrait_animation_1based": 1,
		"flags": 0, "text": "对话"}, "说话人")
	assert_push_error("Native portrait animation is not registered: face/fc900.")
	assert_false(view._portrait_loaded)


func test_typing_uses_scene_progress_and_pauses_with_its_player() -> void:
	var view: ChatView = CHAT_SCENE.instantiate()
	add_child_autofree(view)
	view.configure(AssetCatalog)
	view.present_record({"portrait_id": 999, "portrait_animation_1based": 1,
		"flags": 0, "text": "甲乙丙丁"}, "说话人")
	view.advance(0.05)
	assert_eq(view._visible_characters, 2, "一帧按原生节奏显示两个字")
	view._entry_player.pause()
	view.advance(1.0)
	assert_eq(view._visible_characters, 2, "暂停播放器后脚本不能继续显字")
	view._entry_player.play(&"text_character")
	view.advance(0.15)
	assert_true(view.is_text_page_complete(), "同一片段同时驱动显字与末尾收敛")


func test_reveal_and_page_changes_do_not_interrupt_portrait_entry() -> void:
	var view: ChatView = CHAT_SCENE.instantiate()
	add_child_autofree(view)
	view.configure(AssetCatalog)
	view.present_record({"portrait_id": 1, "portrait_animation_1based": 1,
		"flags": 0, "text": "第一行\n第二行\n第三行\n第四行"}, "说话人")
	view.advance(0.12)
	view.reveal_text_page()
	view.advance(0.2)
	assert_true(view.is_text_page_complete(), "入场结束不能清掉已经快显的正文")
	view.present_record({"portrait_id": 2, "portrait_animation_1based": 1,
		"flags": 0, "text": "第一行\n第二行\n第三行\n第四行"}, "说话人", 1)
	view.advance(0.12)
	view.reveal_text_page()
	assert_true(view.advance_text_page())
	assert_eq(view._entry_player.assigned_animation, &"enter", "入场期间翻页只更新正文状态")
	view.advance(0.2)
	view.advance(0.05)
	assert_true(view._text_label.is_visible_in_tree() and view._visible_characters == 2,
		"立绘完成入场后，下一页正常逐字显示：phase=%d chars=%d visible=%s clip=%s" %
		[view._entry_frame, view._visible_characters, view._text_label.is_visible_in_tree(),
		view._entry_player.assigned_animation])


func test_right_portrait_exit_keeps_its_side_and_can_be_interrupted() -> void:
	var view: ChatView = CHAT_SCENE.instantiate()
	add_child_autofree(view)
	view.configure(AssetCatalog)
	var record := {"portrait_id": 1, "portrait_animation_1based": 1,
		"flags": 1, "text": "对话"}
	view.present_record(record, "说话人")
	view.advance(0.32)
	var home := view.portrait_layers.position
	view.clear_dialogue()
	view.advance(0.1)
	assert_almost_eq(view.portrait_layers.position.x, home.x + 8.0, 0.01,
		"右侧立绘沿右侧退场，不跳到左侧")
	view.present_record(record, "说话人", 1)
	view.advance(0.05)
	assert_false(view._exiting, "新记录中断旧退场")
	assert_eq(view._visible_characters, 2, "新记录仍正常逐字显示")


func test_record_presents_text_and_routes_touch() -> void:
	var catalog: Node = get_tree().root.get_node("AssetCatalog")
	var view := CHAT_SCENE.instantiate() as ChatView
	get_tree().root.add_child(view)
	view.configure(catalog)
	view.present_record({"portrait_id": 1, "portrait_animation_1based": 1,
		"flags": 0, "text": "对话文本"}, "说话人")
	assert_true(view.visible and view._text_label.get_parsed_text() == "对话文本" and
		view._speaker_label.text == "说话人" and view.get_node("Window/Left").visible,
		"presenting a record composes the native left frame with speaker and body text")
	var typing := not view.is_text_page_complete()
	# 原生 `Evt_chtPROC:14-15` 每帧把 `visible_byte_limit_bits` 加 4（2 个双字节字形），
	# 帧间隔 50 ms（`EFC_thrPLAY:3-5`）→ 0.025 s/字。
	assert_almost_eq(view._entry_player.get_animation(&"text_character").length, 0.025, 0.0001,
		"one character is revealed per 4 bytes of a 50 ms native frame")
	view.reveal_text_page()
	assert_true(typing and view.is_text_page_complete() and not view.advance_text_page(),
		"confirm reveals the current page without inventing an extra page")
	var pressed: Array = []
	view.key_touched.connect(func(key: int) -> void: pressed.append(key))
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	view._on_touch_input(click, view.get_node("BodyTouch"))
	view._on_touch_input(click, view.get_node("Exit"))
	assert_eq(pressed, [TouchCode.Key.OK, ChatView.TouchKey.EXIT],
		"对话窗的可点区域各报自己的键：正文区给 OK，退出键给 EXIT")
	view.queue_free()


## 原生 `#C`／`#P` 只是配色码（`JC_fntDrawText:265-274`、`JC_fntSetPALETTE:16-33`），
## 反斜杠 + n 是换行（`JC_fntGetSPACE:83-92`）：两者都不能留在正文里。
func test_body_control_codes_and_missing_text() -> void:
	var catalog: Node = get_tree().root.get_node("AssetCatalog")
	var view := CHAT_SCENE.instantiate() as ChatView
	get_tree().root.add_child(view)
	view.configure(catalog)
	view.present_record({"portrait_id": 1, "portrait_animation_1based": 1, "flags": 0,
		"text": "#P0F0第一行\\n#C5第二行"}, "说话人", 1)
	assert_eq(view._text_label.get_parsed_text(), "第一行\n第二行",
		"body control codes are consumed and backslash-n becomes a line break")
	assert_eq(ChatView.body_glyphs("#C5第二行")[0]["color"], MessageText.palette_color(5),
		"#C selects the palette entry instead of printing itself")
	view.present_record({"portrait_id": 1, "portrait_animation_1based": 1, "flags": 0},
		"说话人", 2)
	assert_true(view._text_label.get_parsed_text().is_empty(),
		"a record without body text stays empty instead of showing a placeholder")
	view.queue_free()
