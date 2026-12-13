extends "res://tests/unit/gut_case.gd"

const ChoiceScene = preload("res://game/field/runtime/story_choice/story_choice.tscn")
const GradientButtonScene = preload("res://engine/ui/gradient_button/gradient_button.tscn")
const GradientButton = preload("res://engine/ui/gradient_button/gradient_button.gd")
const FieldScene = preload("res://game/field/runtime/field_runtime/field_runtime.tscn")
const FieldRuntime = preload("res://game/field/runtime/field_runtime/field_runtime.gd")
const Story = preload("res://game/field/runtime/story_runtime/story.gd")
const WorldResources = preload("res://game/field/world_resources/world_resources.gd")

class Slot extends RefCounted:
	var progress: Dictionary
	var saved: Dictionary

	func load_slot(_slot: int) -> Dictionary:
		return {"status": "ready", "progress": progress.duplicate(true)}

	func save(_slot: int, state: Dictionary) -> int:
		saved = state.duplicate(true)
		return OK


func _key(code: Key) -> InputEventKey:
	var event: InputEventKey = InputEventKey.new()
	event.physical_keycode = code
	event.pressed = true
	return event


func _joy(button: JoyButton) -> InputEventJoypadButton:
	var event: InputEventJoypadButton = InputEventJoypadButton.new()
	event.button_index = button
	event.pressed = true
	return event


func _chromatic_pixels(image: Image, area: Rect2i) -> int:
	var count: int = 0
	for y: int in range(area.position.y, area.end.y):
		for x: int in range(area.position.x, area.end.x):
			var pixel: Color = image.get_pixel(x, y)
			if maxf(pixel.r, maxf(pixel.g, pixel.b)) - minf(pixel.r, minf(pixel.g, pixel.b)) > 0.18:
				count += 1
	return count


func _observe_blink(viewport: SubViewport, selected_area: Rect2i, idle_area: Rect2i) -> Array[bool]:
	await RenderingServer.frame_post_draw
	var initial: Image = viewport.get_texture().get_image()
	var selected_pixels: PackedByteArray = initial.get_region(selected_area).get_data()
	var idle_pixels: PackedByteArray = initial.get_region(idle_area).get_data()
	var selected_changed: bool = false
	var idle_changed: bool = false
	for _sample: int in range(45):
		await wait_seconds(0.04)
		await RenderingServer.frame_post_draw
		var current: Image = viewport.get_texture().get_image()
		selected_changed = selected_changed or current.get_region(selected_area).get_data() != selected_pixels
		idle_changed = idle_changed or current.get_region(idle_area).get_data() != idle_pixels
	return [selected_changed, idle_changed]


func test_keyboard_and_gamepad_route_to_choice() -> void:
	var view: Control = ChoiceScene.instantiate()
	add_child_autofree(view)
	var selected: Array[int] = []
	view.chosen.connect(func(index: int) -> void: selected.append(index))
	view.present()
	await wait_seconds(0.5)
	assert_eq(view.selected(), 0, "默认选择第一位")
	view.handle_key(GameKeys.keycode_of(_key(KEY_RIGHT)))
	assert_eq(view.selected(), 1)
	view.handle_key(GameKeys.keycode_of(_joy(JOY_BUTTON_DPAD_LEFT)))
	assert_eq(view.selected(), 0)
	view.handle_key(GameKeys.keycode_of(_joy(JOY_BUTTON_A)))
	await wait_seconds(0.5)
	assert_eq(selected, [0], "关闭窗口后仅提交一次")


func test_gradient_button_resizes_with_fixed_border() -> void:
	var viewport: SubViewport = SubViewport.new()
	viewport.size = Vector2i(300, 80)
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child_autofree(viewport)
	var small: GradientButton = GradientButtonScene.instantiate()
	var wide: GradientButton = GradientButtonScene.instantiate()
	var tall: GradientButton = GradientButtonScene.instantiate()
	viewport.add_child(small)
	viewport.add_child(wide)
	viewport.add_child(tall)
	small.position = Vector2(10, 10)
	small.size = Vector2(100, 18)
	wide.position = Vector2(120, 10)
	wide.size = Vector2(160, 18)
	tall.position = Vector2(10, 40)
	tall.size = Vector2(100, 30)
	small.set_selected(true)
	wide.set_selected(true)
	tall.set_selected(true)
	await RenderingServer.frame_post_draw
	var image: Image = viewport.get_texture().get_image()
	assert_eq(image.get_pixel(10, 15), image.get_pixel(120, 15), "加宽时保持相同边框")
	assert_eq(image.get_pixel(10, 15), image.get_pixel(10, 45), "加高时保持相同边框")
	assert_eq(image.get_pixel(10, 15), image.get_pixel(11, 15), "边框厚度为两个像素")
	assert_ne(image.get_pixel(11, 15), image.get_pixel(12, 15), "边框不会随尺寸拉伸")
	assert_ne(image.get_pixel(11, 45), image.get_pixel(12, 45), "较大按钮保持同样的边框厚度")
	assert_ne(image.get_pixel(40, 14), image.get_pixel(40, 22), "按钮内部呈现纵向渐变")
	tall.set_selected(false)
	await RenderingServer.frame_post_draw
	image = viewport.get_texture().get_image()
	assert_gt(_chromatic_pixels(image, Rect2i(10, 10, 100, 18)), 100, "选中状态为蓝色")
	assert_lt(_chromatic_pixels(image, Rect2i(10, 40, 100, 30)), 50, "未选状态为灰色")
	var click: InputEventMouseButton = InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.position = Vector2(40, 18)
	click.pressed = true
	viewport.push_input(click, true)
	click = InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.position = Vector2(40, 18)
	click.pressed = false
	viewport.push_input(click, true)
	await get_tree().process_frame
	assert_false(small.button_pressed, "独立使用时点击切换按钮状态")


func test_touch_changes_selection_then_confirms() -> void:
	var viewport: SubViewport = SubViewport.new()
	viewport.size = Vector2i(400, 240)
	viewport.handle_input_locally = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child_autofree(viewport)
	var view: Control = ChoiceScene.instantiate()
	viewport.add_child(view)
	var selected: Array[int] = []
	view.chosen.connect(func(index: int) -> void: selected.append(index))
	view.present()
	await wait_seconds(0.5)
	await RenderingServer.frame_post_draw
	var first_image: Image = viewport.get_texture().get_image()
	assert_gt(_chromatic_pixels(first_image, Rect2i(96, 26, 101, 168)), 500, "选中肖像显示彩色")
	assert_lt(_chromatic_pixels(first_image, Rect2i(203, 26, 101, 168)), 50, "未选肖像显示灰色")
	assert_gt(_chromatic_pixels(first_image, Rect2i(95, 196, 100, 18)), 100, "选中按钮显示蓝色")
	assert_lt(_chromatic_pixels(first_image, Rect2i(203, 196, 100, 18)), 50, "未选按钮显示灰色")
	assert_gt(_chromatic_pixels(first_image, Rect2i(97, 215, 98, 4)), 100, "按钮延伸至原图对应的底部边界")
	var first_blink: Array[bool] = await _observe_blink(viewport, Rect2i(120, 83, 56, 26), Rect2i(217, 81, 52, 30))
	assert_eq(first_blink, [true, false], "第一位眨眼，未选中的第二位保持首帧")
	var point: Vector2 = Vector2(253, 205)
	for tap: int in range(2):
		var event: InputEventScreenTouch = InputEventScreenTouch.new()
		event.position = point
		event.pressed = true
		viewport.push_input(event, true)
		event = InputEventScreenTouch.new()
		event.position = point
		event.pressed = false
		viewport.push_input(event, true)
		await get_tree().process_frame
		if tap == 0:
			await RenderingServer.frame_post_draw
			var second_image: Image = viewport.get_texture().get_image()
			assert_lt(_chromatic_pixels(second_image, Rect2i(96, 26, 101, 168)), 50, "切换后第一位灰化")
			assert_gt(_chromatic_pixels(second_image, Rect2i(203, 26, 101, 168)), 500, "切换后第二位显示彩色")
			assert_lt(_chromatic_pixels(second_image, Rect2i(95, 196, 100, 18)), 50, "切换后第一按钮灰化")
			assert_gt(_chromatic_pixels(second_image, Rect2i(203, 196, 100, 18)), 100, "切换后第二按钮显示蓝色")
			var second_blink: Array[bool] = await _observe_blink(viewport, Rect2i(217, 81, 52, 30), Rect2i(120, 83, 56, 26))
			assert_eq(second_blink, [true, false], "第二位眨眼，未选中的第一位保持首帧")
	assert_eq(view.selected(), 1)
	await wait_seconds(0.5)
	assert_eq(selected, [1], "首次触碰选中，再次触碰确认")


func test_field_choice_saves_each_real_branch() -> void:
	var resources: WorldResources = WorldResources.new()
	assert_true(resources.initialize(AssetCatalog))
	for index: int in [0, 1]:
		var store: Slot = Slot.new()
		store.progress = Story.initial_progress(0, 2)
		Story.place_hero(store.progress, 95, Vector2i(16, 16))
		store.progress.eventId = 89
		store.progress.cursor = 37
		var field: FieldRuntime = FieldScene.instantiate() as FieldRuntime
		add_child_autofree(field)
		assert_true(field.start_slot(store, 0, resources, AssetCatalog))
		assert_false(field.story_choice.is_empty(), "剧情检查点须打开选择界面")
		if field.story_choice.is_empty():
			field.queue_free()
			await get_tree().process_frame
			continue
		await wait_seconds(0.5)
		if index == 1:
			assert_true(field.handle_key(_joy(JOY_BUTTON_DPAD_RIGHT)))
		assert_true(field.handle_key(_key(KEY_ENTER)))
		await wait_seconds(0.5)
		assert_eq(int(store.saved.get("eventId", -1)), 90 + index, "所选分支写入隔离存档")
		assert_eq(int(store.saved.get("cursor", -1)), 0, "保存分支入口而非后续执行位置")
		field.queue_free()
		await get_tree().process_frame
