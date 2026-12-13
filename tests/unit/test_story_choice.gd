extends "res://tests/unit/gut_case.gd"

const ChoiceScene = preload("res://game/field/runtime/story_choice/story_choice.tscn")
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
	var point: Vector2 = view.choice_rects()[1].get_center()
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
