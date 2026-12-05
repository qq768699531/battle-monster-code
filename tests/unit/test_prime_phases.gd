extends "res://tests/unit/gut_case.gd"

const Context = preload("res://tests/unit/prime_presented_context.gd")
const Prime = preload("res://tests/unit/prime_presented_context.gd")
const StartupView = preload("res://game/prime/startup/startup_view/startup_view.tscn")

func test_window_phases_follow_scene_animation() -> void:
	var context: RefCounted = Context.new()
	context.scene = context.SETTINGS
	context.window_state = 1
	context.advance_phases(0.06)
	assert_eq(context.window_state, 2)
	context.advance_phases(0.10)
	assert_eq(context.window_state, 4)
	context.window_state = -1
	context.advance_phases(0.16)
	assert_eq(context.window_state, -4)


func test_new_request_survives_old_sample_and_hidden_window_restarts() -> void:
	var context := Context.new()
	context.scene = context.SETTINGS
	context.window_state = 1
	context.apply_presentation({"window": Vector2i(4, 4)})
	assert_eq(context.window_state, 1, "旧画面不能覆盖尚未呈现的新请求")
	context.advance_phases(0.06)
	context.view.hide()
	context.view.show()
	context.window_state = 1
	context.advance_phases(0.0)
	assert_eq(context.window_state, 1, "取消入场后重开仍从首关键帧开始")
	context.advance_phases(0.16)
	assert_eq(context.window_state, 4)


func test_save_slot_labels_draw_above_both_cards() -> void:
	var context := Context.new()
	context.scene = context.SAVE_SELECT
	context.window_state = 4
	context.present_view()
	var slots: Node2D = context.view._slots
	var names: Node2D = slots._names
	for index in range(2):
		var card: Node2D = slots._slot_details[index]
		var slot: Node2D = names.get_child(index)
		assert_eq(names.get_parent(), card.get_parent(), "标签和卡片共用正文裁剪区")
		assert_gt(names.get_index(), card.get_index(), "槽位标签必须画在卡片底板上方")
		for icon: TextureRect in slot.get_children():
			assert_not_null(icon.texture.atlas, "槽位文字与编号使用已加载的图集")
			assert_true(icon.is_visible_in_tree())
			assert_true((names.get_parent() as Control).get_global_rect().encloses(icon.get_global_rect()),
				"槽位图标应完整位于正文裁剪区")
	context.save_slot_selected = 1
	context.present_view()
	assert_eq([names.get_child(0).modulate.a, names.get_child(1).modulate.a], [0.5, 1.0])


func test_modal_and_warning_are_independent_and_cancelable() -> void:
	var context: RefCounted = Context.new()
	context.scene = context.SAVE_SELECT
	context.modal_state = 1
	context.warning_state = 1
	context.warning_kind = 1
	context.warning_text = "warning"
	context.present_view()
	context.view._dialogs.modal.advance_transition(0.11)
	context.apply_presentation(context.view.presentation_state())
	assert_eq(context.modal_state, 3)
	assert_eq(context.warning_state, 1)
	context.modal_state = 0
	context.present_view()
	context.view._dialogs.modal.advance_transition(0.2)
	context.apply_presentation(context.view.presentation_state())
	assert_eq(context.modal_state, 0)
	context.view._dialogs.warning.advance_transition(0.16)
	context.apply_presentation(context.view.presentation_state())
	assert_eq(context.warning_state, 4)


func test_welcome_requires_strictly_more_than_scene_duration() -> void:
	var context := Prime.new()
	context.start()
	context.tick(0.0)
	assert_eq(context.scene, Prime.NOT_MEM)
	var paint: Dictionary = context.tick(3.0).paint
	assert_almost_eq(paint.startup_progress, 1.0, 0.0001)
	assert_false(paint.startup_ready, "恰好三秒仍显示进度条")
	context.key_repeat(TouchCode.Key.OK, 1)
	context.tick(0.0)
	assert_eq(context.scene, Prime.NOT_MEM, "恰好三秒时确认键无效")
	context.key_repeat(TouchCode.Key.OK, 1)
	context.tick(0.001)
	assert_eq(context.scene, Prime.NET_DSP, "超过三秒才能开始存储检查")


func test_welcome_accepts_a_tick_crossing_the_boundary() -> void:
	var context := Prime.new()
	context.start()
	context.tick(0.0)
	context.tick(2.99)
	context.key_repeat(TouchCode.Key.OK, 1)
	context.tick(0.02)
	assert_eq(context.scene, Prime.NET_DSP)


func test_welcome_view_uses_scene_progress_and_ready_event() -> void:
	var context := Prime.new()
	var view = StartupView.instantiate()
	add_child_autofree(view)
	assert_true(view.configure(AssetCatalog))
	context.start()
	context.tick(0.0)
	var paint: Dictionary = context.tick(1.5).paint
	assert_almost_eq(paint.startup_progress, 0.5, 0.001)
	view.present(paint)
	view.advance_welcome(1.5)
	assert_true(view.regions(paint).is_empty())
	paint = context.tick(1.501).paint
	view.advance_welcome(1.501)
	view.present(paint)
	assert_eq(view.regions(paint).size(), 1)
