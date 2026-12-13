extends "res://tests/unit/gut_case.gd"

const ButtonScene = preload("res://engine/ui/gradient_button/gradient_button.tscn")
const GradientButton = preload("res://engine/ui/gradient_button/gradient_button.gd")


func test_default_state_and_silent_selection_redraw() -> void:
	var viewport: SubViewport = SubViewport.new()
	viewport.size = Vector2i(100, 40)
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child_autofree(viewport)
	var button: GradientButton = ButtonScene.instantiate()
	viewport.add_child(button)
	assert_eq(button.size, Vector2(49, 22))
	assert_eq(button.custom_minimum_size, Vector2(49, 22))
	assert_eq(button.focus_mode, Control.FOCUS_NONE)
	await RenderingServer.frame_post_draw
	var normal: Image = viewport.get_texture().get_image()
	button.set_pressed_no_signal(true)
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var selected: Image = viewport.get_texture().get_image()
	var before: Color = normal.get_pixel(10, 5)
	var after: Color = selected.get_pixel(10, 5)
	assert_almost_eq(before.r, before.b, 0.02, "未选中为灰色")
	assert_gt(after.b - after.r, 0.2, "无信号切换仍重绘选中颜色")


func test_configured_dimensions_caption_focus_and_click() -> void:
	var viewport: SubViewport = SubViewport.new()
	viewport.size = Vector2i(160, 80)
	viewport.handle_input_locally = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child_autofree(viewport)
	var button: GradientButton = ButtonScene.instantiate()
	button.button_size = Vector2(100, 23)
	viewport.add_child(button)
	assert_eq(button.size, Vector2(100, 23))
	button.button_size = Vector2(120, 35)
	assert_eq(button.size, Vector2(120, 35))
	assert_eq(button.custom_minimum_size, Vector2(120, 35))
	await RenderingServer.frame_post_draw
	var before: PackedByteArray = viewport.get_texture().get_image().get_data()
	button.caption = "选择"
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	assert_ne(viewport.get_texture().get_image().get_data(), before, "更新文字会重绘")
	button.focus_mode = Control.FOCUS_ALL
	button.grab_focus()
	assert_eq(viewport.gui_get_focus_owner(), button)
	var presses: Array[bool] = []
	button.pressed.connect(func() -> void: presses.append(true))
	var event: InputEventMouseButton = InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.position = Vector2(30, 15)
	event.pressed = true
	viewport.push_input(event, true)
	event = InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.position = Vector2(30, 15)
	event.pressed = false
	viewport.push_input(event, true)
	await get_tree().process_frame
	assert_eq(presses.size(), 1)
	assert_true(button.button_pressed)
