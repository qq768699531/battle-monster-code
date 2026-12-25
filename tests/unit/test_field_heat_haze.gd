extends "res://tests/unit/gut_case.gd"

const FieldScene = preload("res://game/field/runtime/field_runtime/field_runtime.tscn")
const FieldRuntime = preload("res://game/field/runtime/field_runtime/field_runtime.gd")
const Story = preload("res://game/field/runtime/story_runtime/story.gd")
const WorldResources = preload("res://game/field/world_resources/world_resources.gd")


class Slot extends RefCounted:
	var progress: Dictionary

	func load_slot(_slot: int) -> Dictionary:
		return {"status": "ready", "progress": progress.duplicate(true)}


func test_map_switch_updates_haze_without_losing_story_filter() -> void:
	var resources: WorldResources = WorldResources.new()
	assert_true(resources.initialize(AssetCatalog))
	var slot: Slot = Slot.new()
	slot.progress = Story.initial_progress(0, 2)
	Story.place_hero(slot.progress, 30, Vector2i(3, 2))
	slot.progress.eventId = 65535
	var field: FieldRuntime = FieldScene.instantiate() as FieldRuntime
	add_child_autofree(field)
	assert_true(field.start_slot(slot, 0, resources, AssetCatalog))
	assert_true(field._heat_haze_enabled, "沙漠地图启用热浪")
	assert_not_null(field._world_view.material)
	field._apply_map_filter({"mode": 1})
	assert_true(field._apply_map_effect({"mapId": 29, "map": resources.map(29)}))
	assert_false(field._heat_haze_enabled, "其他地图停用热浪")
	assert_eq(field._world_filter.get_shader_parameter("mode"), 1, "剧情滤镜保持生效")
	assert_false(field._world_filter.get_shader_parameter("heat_haze"))
	field._apply_map_filter({"mode": 0})
	assert_null(field._world_view.material, "没有效果时不运行材质")
	assert_true(field._apply_map_effect({"mapId": 67, "map": resources.map(67)}))
	assert_true(field._heat_haze_enabled, "切回其他沙漠地图恢复热浪")


func test_haze_only_applies_to_world_view() -> void:
	var field: FieldRuntime = FieldScene.instantiate() as FieldRuntime
	add_child_autofree(field)
	field._set_heat_haze(true)
	assert_true(field._world_view.texture is ViewportTexture)
	assert_same(field._world_view.texture, field._world_viewport.get_texture())
	assert_eq(field._world_view.mouse_filter, Control.MOUSE_FILTER_IGNORE)
	assert_null(field._hero_summary.material, "角色状态界面不参与扭曲")
	assert_null(field._minimap.material, "小地图不参与扭曲")
	assert_gt(field._hero_summary.z_index, field._world_view.z_index)


func test_haze_animation_uses_scene_clock_and_is_instance_local() -> void:
	var field: FieldRuntime = FieldScene.instantiate() as FieldRuntime
	var other: FieldRuntime = FieldScene.instantiate() as FieldRuntime
	add_child_autofree(field)
	add_child_autofree(other)
	field._set_heat_haze(true)
	field._heat_haze_animation.advance(0.625)
	assert_almost_eq(float(field._world_filter.get_shader_parameter("heat_phase")), 0.25, 0.001)
	assert_almost_eq(float(other._world_filter.get_shader_parameter("heat_phase")), 0.0, 0.001)
	field._set_heat_haze(true)
	assert_true(field._heat_haze_animation.is_playing())
	field._heat_haze_animation.advance(0.125)
	assert_almost_eq(float(field._world_filter.get_shader_parameter("heat_phase")), 0.3, 0.001)
	field._heat_haze_animation.advance(2.5)
	assert_almost_eq(float(field._world_filter.get_shader_parameter("heat_phase")), 0.3, 0.001)
	field._apply_map_filter({"mode": 1})
	field._set_heat_haze(false)
	assert_false(field._heat_haze_animation.is_playing())
	assert_eq(field._world_filter.get_shader_parameter("mode"), 1)
	field._set_heat_haze(true)
	field._heat_haze_animation.advance(0.625)
	assert_almost_eq(float(field._world_filter.get_shader_parameter("heat_phase")), 0.25, 0.001)
