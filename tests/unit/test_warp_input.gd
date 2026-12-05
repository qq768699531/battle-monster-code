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
