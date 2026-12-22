extends "res://tests/unit/gut_case.gd"

const FieldCamera = preload("res://game/field/runtime/field_camera/field_camera.gd")
const FieldScene = preload("res://game/field/runtime/field_runtime/field_runtime.tscn")
const FieldRuntime = preload("res://game/field/runtime/field_runtime/field_runtime.gd")
const Story = preload("res://game/field/runtime/story_runtime/story.gd")
const WorldResources = preload("res://game/field/world_resources/world_resources.gd")


class Slot extends RefCounted:
	var progress: Dictionary

	func load_slot(_slot: int) -> Dictionary:
		return {"status": "ready", "progress": progress.duplicate(true)}


func test_follow_keeps_previous_center() -> void:
	var camera := FieldCamera.new()
	camera.initialized = true
	camera.center = Vector2(300, 250)
	var hero := {"x": 30, "y": 20, "direction": FieldAction.Facing.RIGHT,
		"lastDirection": FieldAction.Facing.RIGHT}
	camera.update(Vector2(1000, 1000), true, null, {}, hero, 0.05)
	assert_eq(camera.center, Vector2(359.5, 269.5), "一原生帧收敛四分之一")


func test_warp_retains_camera_until_follow_advances() -> void:
	var resources := WorldResources.new()
	assert_true(resources.initialize(AssetCatalog))
	var slot := Slot.new()
	slot.progress = Story.initial_progress(0, 2)
	Story.place_hero(slot.progress, 41, Vector2i(3, 2))
	slot.progress.eventId = 65535
	slot.progress.warpEnabled["42"] = true
	slot.progress.monsters = [{"species": 49, "level": 80,
		"nativeArguments": [49, 80, 0, -1, 0], "nickname": 0, "experience": 0}]
	slot.progress.partyOrder = [0]
	var field = FieldScene.instantiate()
	add_child_autofree(field)
	assert_true(field.start_slot(slot, 0, resources, AssetCatalog))
	field._camera.initialized = true
	field._camera.center = Vector2(300, 250)
	assert_true(field._enter_warp({"destination_map_id": 42,
		"destination_tile_x": 4, "destination_tile_y": 38}))
	assert_eq(field.story.progress.mapId, 42)
	assert_true(field._camera.initialized)
	assert_eq(field._camera.center, Vector2(300, 250), "载图不重置旧镜头位置")


func test_story_camera_follows_and_switches_without_losing_world_alignment() -> void:
	var resources: WorldResources = WorldResources.new()
	assert_true(resources.initialize(AssetCatalog))
	var slot: Slot = Slot.new()
	slot.progress = Story.initial_progress(0, 2)
	Story.place_hero(slot.progress, 41, Vector2i(3, 2))
	slot.progress.eventId = 65535
	var field: FieldRuntime = FieldScene.instantiate() as FieldRuntime
	add_child_autofree(field)
	assert_true(field.start_slot(slot, 0, resources, AssetCatalog))
	field.set_process(false)
	field._map_view.map_size_tiles = Vector2i(100, 100)
	field.story.progress.cursor = 1
	var hero: Dictionary = field._actor(0)
	hero.x = 35.0
	hero.y = 30.0
	field._camera.center = Vector2(300, 250)
	field._camera.initialized = true
	field._follow_story_actor({"actor": hero, "camera_mode": Story.CameraMode.PAN_FAST})
	field._position_camera()
	await wait_seconds(0.05)
	await wait_process_frames(2)
	field._position_camera()
	var first: Vector2 = field._camera.center
	assert_true(first.x > 300.0 and first.x < 568.0,
		"镜头连续接近而非瞬移：%s enabled=%s current=%s target=%s process=%s" %
		[first, field._story_camera.enabled, field._story_camera.is_current(),
		field._story_camera.position, field._story_camera.can_process()])
	hero.x = 40.0
	await wait_seconds(0.05)
	field._position_camera()
	await wait_seconds(0.05)
	field._position_camera()
	assert_true(field._camera.center.x > first.x and field._camera.center.x < 648.0,
		"目标移动后原生镜头继续跟随")
	field.set_focused(false)
	var paused: Vector2 = field._story_camera.get_screen_center_position()
	await wait_process_frames(6)
	assert_eq(field._story_camera.get_screen_center_position(), paused, "失焦时镜头不继续推进")
	field.set_focused(true)
	assert_eq(field._world_viewport.canvas_transform.origin,
		(Vector2(200, 120) - field._camera.center + field._shake).round())
	assert_eq(field._map_effect.position, -field._world_viewport.canvas_transform.origin)
	hero.x = 1000.0
	field._position_camera()
	assert_eq(field._story_camera.position.x, 1400.0, "跟随目标限制在地图边界内")
	await wait_process_frames(6)
	field._position_camera()
	assert_true(field._camera.center.x >= 200.0 and field._camera.center.x <= 1400.0,
		"平滑过程不越过地图边界")
	field._follow_story_actor({"actor": hero, "camera_mode": Story.CameraMode.INSTANT})
	field._position_camera()
	assert_false(field._story_camera.enabled)
	assert_eq(field._camera.center.x, 1400.0, "切换即时定位时解除平滑")
	field._follow_story_actor({"actor": hero, "camera_mode": Story.CameraMode.PAN_FAST})
	field._map_view.map_size_tiles = Vector2i(12, 10)
	field._position_camera()
	assert_true(field._camera.center.distance_to(Vector2(96, 80)) < 0.001,
		"小地图在两轴居中")
	field.story.progress.cursor = 0
	field._position_camera()
	assert_false(field._story_camera.enabled, "事件结束后释放原生跟随")


func test_story_camera_restarts_after_warp() -> void:
	var resources: WorldResources = WorldResources.new()
	assert_true(resources.initialize(AssetCatalog))
	var slot: Slot = Slot.new()
	slot.progress = Story.initial_progress(0, 2)
	Story.place_hero(slot.progress, 41, Vector2i(3, 2))
	slot.progress.eventId = 65535
	var field: FieldRuntime = FieldScene.instantiate() as FieldRuntime
	add_child_autofree(field)
	assert_true(field.start_slot(slot, 0, resources, AssetCatalog))
	field.story.progress.cursor = 1
	field._map_view.map_size_tiles = Vector2i(100, 100)
	var hero: Dictionary = field._actor(0)
	hero.x = 35.0
	hero.y = 30.0
	field._camera.center = Vector2(300, 250)
	field._camera.initialized = true
	field._follow_story_actor({"actor": hero, "camera_mode": Story.CameraMode.PAN_FAST})
	field._position_camera()
	await wait_process_frames(6)
	var before: Vector2 = field._story_camera.get_screen_center_position()
	assert_true(field.story._instructions._op_load_map([42, 0, 0, 0, 0]))
	assert_true(field.story._instructions._op_place_actor([0, 438, 0, 0, 0]))
	assert_true(field._drain_effects())
	assert_false(field._story_camera.enabled, "换图释放旧地图的平滑状态")
	assert_eq(field._camera.center, before, "换图保留换图前镜头位置")
	field._position_camera()
	assert_true(field._story_camera.enabled, "新地图重新绑定跟随目标")
	var target: Vector2 = FieldCamera.clamp_target(field._point(field._actor(0)),
		Vector2(field._map_view.map_size_tiles) * 16.0)
	assert_eq(field._story_camera.position, target, "换图后不沿用旧目的地")


func test_story_camera_pan_waits_for_physics_arrival() -> void:
	var advances: Array[float] = []
	for mode: Story.CameraMode in [Story.CameraMode.PAN_FAST, Story.CameraMode.PAN_SLOW]:
		var field: FieldRuntime = _camera_pan_field()
		field.story.progress.cursor = 1
		assert_true(field.story._instructions._op_camera([2525, mode, 0, 0, 0]))
		var id: int = int(field.story._pending.id)
		assert_true(field._drain_effects())
		assert_ne(field._camera_pan_actor.get_world_2d(), field._world_viewport.find_world_2d(),
			"镜头锚点不参与地图物件碰撞")
		for _frame: int in range(6):
			await get_tree().physics_frame
		field._position_camera()
		advances.append(field._camera.center.distance_to(Vector2(300, 250)))
		assert_eq(int(field.story._pending.id), id, "到位前不放行剧情")
		assert_true(field._camera.center != Vector2(300, 250), "物理引擎连续推进镜头")
		assert_eq(field._world_viewport.canvas_transform.origin,
			(Vector2(200, 120) - field._camera.center + field._shake).round())
		for _frame: int in range(240):
			if field._camera_pan_id < 0:
				break
			field._position_camera()
			await get_tree().physics_frame
		assert_eq(field._camera_pan_id, -1, "到位信号结束镜头移动")
		assert_true(field.story._pending.is_empty(), "到位后放行剧情")
		assert_eq(field._camera_pan_actor.position, Vector2(408, 408))
		field.queue_free()
		await get_tree().process_frame
	assert_gt(advances[0], advances[1], "快速镜头比慢速镜头移动更远")


func test_story_camera_pan_interrupt_does_not_complete_wait() -> void:
	var field: FieldRuntime = _camera_pan_field()
	field.story.progress.cursor = 1
	assert_true(field.story._instructions._op_camera([2525, Story.CameraMode.PAN_FAST, 0, 0, 0]))
	assert_true(field._drain_effects())
	for _frame: int in range(5):
		await get_tree().physics_frame
	field.set_focused(false)
	var paused: Vector2 = field._camera_pan_actor.position
	for _frame: int in range(5):
		await get_tree().physics_frame
	assert_eq(field._camera_pan_actor.position, paused, "失焦时物理镜头暂停")
	field.set_focused(true)
	var pan_id: int = field._camera_pan_id
	assert_false(field._follow_story_actor({"camera_mode": Story.CameraMode.PAN_FAST,
		"actor": {"id": 0}}))
	assert_push_error("角色跟随中断了剧情镜头")
	assert_eq(field._camera_pan_id, pan_id)
	assert_eq(field.story._pending.get("kind"), "camera", "中断保留等待，不伪造到位")


func test_story_camera_pan_clamps_destination() -> void:
	var field: FieldRuntime = _camera_pan_field()
	field.story.progress.cursor = 1
	field._camera.center = Vector2(1392, 248)
	assert_true(field.story._instructions._op_camera([99015, Story.CameraMode.PAN_FAST, 0, 0, 0]))
	assert_true(field._drain_effects())
	for _frame: int in range(30):
		if field._camera_pan_id < 0:
			break
		await get_tree().physics_frame
	assert_eq(field._camera_pan_id, -1)
	assert_eq(field._camera_pan_actor.position, Vector2(1400, 248), "到位点限制在地图边界内")


func test_queued_instant_focus_precedes_story_pan() -> void:
	var field: FieldRuntime = _camera_pan_field()
	field.story.progress.cursor = 1
	assert_true(field.story._instructions._op_camera([2020, Story.CameraMode.INSTANT, 0, 0, 0]))
	assert_true(field.story._instructions._op_camera([2525, Story.CameraMode.PAN_FAST, 0, 0, 0]))
	assert_true(field._drain_effects())
	assert_eq(field._camera_pan_actor.position, Vector2(328, 328),
		"同批次先执行即时定位，再从该位置开始平移")
	assert_eq(field.story._pending.get("kind"), "camera", "平移到位之前保留剧情等待")


func test_queued_follow_reset_does_not_skip_story_pan() -> void:
	var field: FieldRuntime = _camera_pan_field()
	field.story.progress.cursor = 1
	assert_true(field.story._instructions._op_camera([0, Story.CameraMode.FOLLOW, 0, 0, 0]))
	assert_true(field.story._instructions._op_camera([2525, Story.CameraMode.PAN_FAST, 0, 0, 0]))
	assert_true(field._drain_effects())
	assert_eq(field._camera_pan_actor.position, Vector2(300, 250),
		"同批次恢复跟随后，平移从当前镜头位置开始")


func test_story_camera_pan_world_is_not_shared_between_fields() -> void:
	var first: FieldRuntime = _camera_pan_field()
	var second: FieldRuntime = _camera_pan_field()
	assert_ne(first._camera_pan_actor.get_world_2d(), second._camera_pan_actor.get_world_2d(),
		"不同场景的镜头运动不共用碰撞世界")


func _camera_pan_field() -> FieldRuntime:
	var resources: WorldResources = WorldResources.new()
	assert_true(resources.initialize(AssetCatalog))
	var slot: Slot = Slot.new()
	slot.progress = Story.initial_progress(0, 2)
	Story.place_hero(slot.progress, 41, Vector2i(3, 2))
	slot.progress.eventId = 65535
	var field: FieldRuntime = FieldScene.instantiate()
	add_child_autofree(field)
	assert_true(field.start_slot(slot, 0, resources, AssetCatalog))
	field._map_view.map_size_tiles = Vector2i(100, 100)
	field._camera.center = Vector2(300, 250)
	field._camera.initialized = true
	return field


## Map_posCENTER:44–47，原生帧将两轴各移向目标四分之一，整数坐标不变才放行。
func test_world_camera_mode_four_rounds_each_step() -> void:
	var field := _camera_pan_field()
	field.story.progress.cursor = 1
	assert_true(field.story._instructions._op_camera([2525, Story.CameraMode.HALF_CONVERGE, 0, 0, 0]))
	assert_true(field._drain_effects())
	field._position_camera(FieldRuntime.CAMERA_FRAME_SECONDS)
	assert_eq(field._camera.center, Vector2(327, 289))
	assert_false(field.story._pending.is_empty())
	for i in 40:
		if field._camera_pan_id < 0:
			break
		field._position_camera(FieldRuntime.CAMERA_FRAME_SECONDS)
	assert_eq(field._camera_pan_id, -1)
	assert_true(field.story._pending.is_empty())
	assert_eq(field._camera.center, Vector2(405, 405))
