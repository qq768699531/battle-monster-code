extends "res://tests/unit/gut_case.gd"

const FieldCamera = preload("res://game/field/runtime/field_camera/field_camera.gd")
const FieldScene = preload("res://game/field/runtime/field_runtime/field_runtime.tscn")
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
