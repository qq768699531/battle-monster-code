extends "res://tests/unit/gut_case.gd"

const Story = preload("res://game/field/runtime/story_runtime/story.gd")
const StoryBattle = preload("res://game/field/runtime/story_battle/story_battle.gd")

class WarpField:
	extends "res://game/field/runtime/field_runtime/field_runtime.gd"

	var hero := {"id": 0, "action": FieldAction.Hero.IDLE}
	var interactions := 0

	func _actor(_id: int) -> Dictionary:
		return hero

	func _sync_actors() -> void:
		pass

	func _refresh() -> void:
		pass

	func interact_npc() -> bool:
		interactions += 1
		return true


class ContactField extends WarpField:
	var entered: Dictionary = {}
	var cancelled: Array[int] = []

	func _enter_warp(warp: Dictionary) -> bool:
		entered = warp
		return true

	func _cancel_field_motion(effect_id: int, _commit_position: bool = true) -> void:
		cancelled.append(effect_id)


func test_warp_blocks_keyboard_and_touch_until_arrival_finishes() -> void:
	var field := WarpField.new()
	field.story = Story.new(null, Story.initial_progress(0, 2), StoryBattle)
	field.story.map = {"info": {"map_group": 0}}
	field._begin_pending_warp(1, 2, 3)
	field.press(KEY_ENTER)
	field._press_field_key(TouchCode.Key.OK)
	assert_eq(field.interactions, 0, "离开动画期间不响应交互")
	assert_eq(field._field_touch_style(), 0, "离开动画期间隐藏野外按键")

	field._pending_warp = {}
	field.hero.action = FieldAction.Hero.ARRIVE
	field.press(KEY_ENTER)
	field._press_field_key(TouchCode.Key.OK)
	assert_eq(field.interactions, 0, "换图后落地动画期间不响应交互")
	assert_eq(field._field_touch_style(), 0, "落地动画期间隐藏野外按键")

	field._on_actor_animation_finished(0)
	field.press(KEY_ENTER)
	field._press_field_key(TouchCode.Key.OK)
	assert_eq(field.interactions, 2, "落地动画结束后恢复交互")
	assert_ne(field._field_touch_style(), 0, "落地动画结束后恢复野外按键")
	field.story.dispose()
	field.free()


func test_warp_contact_picks_nearest_overlap_once_per_contact() -> void:
	var field: ContactField = ContactField.new()
	field.story = Story.new(null, Story.initial_progress(0, 2), StoryBattle)
	field.story.map = {"id": 0, "info": {"warps": [
		{"tile_x": 3, "tile_y": 1},
		{"tile_x": 2, "tile_y": 2},
	]}}
	const MOTION: int = 7
	field._motions[MOTION] = {"actor": field.hero, "kind": "manual"}
	field.hero.x = 2.2
	field.hero.y = 1.1
	field._walk_tile = Vector2i(2, 1)
	field._follow_walk_tile(field.hero, MOTION)
	assert_true(field.entered.is_empty(), "物理位置回调内不直接传送")
	await wait_process_frames(2)
	assert_eq(field.entered, {"tile_x": 3, "tile_y": 1}, "相交多个传送格时选择距离最近者")
	assert_eq(field.cancelled, [MOTION], "传送成功后才结束这次移动")
	field.entered = {}
	field._follow_walk_tile(field.hero, MOTION)
	await wait_process_frames(2)
	assert_true(field.entered.is_empty(), "同一次接触不重复触发")
	field.hero.x = 1.0
	field.hero.y = 1.0
	field._walk_tile = Vector2i(1, 1)
	field._follow_walk_tile(field.hero, MOTION)
	await wait_process_frames(2)
	assert_true(field.entered.is_empty(), "没有相交时不能触发传送")
	field.hero.x = 2.2
	field._walk_tile = Vector2i(2, 1)
	field._follow_walk_tile(field.hero, MOTION)
	await wait_process_frames(2)
	assert_eq(field.entered, {"tile_x": 3, "tile_y": 1},
		"被挡住但仍接触传送格时仍检查传送")
	field.story.dispose()
	field.free()
