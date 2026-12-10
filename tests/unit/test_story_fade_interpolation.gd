extends "res://tests/unit/gut_case.gd"

const StoryInstructions = preload("res://game/field/runtime/story_runtime/story_instructions.gd")


class FadeEvents extends RefCounted:
	var animation := StringName()
	var data: Dictionary = {}

	func _schedule(next_animation: StringName, next_data: Dictionary) -> void:
		animation = next_animation
		data = next_data


class FadeStory extends RefCounted:
	var _events := FadeEvents.new()

	func _emit(_kind: String, _data: Dictionary) -> int:
		return 17


class NarrationEvents extends RefCounted:
	var pending := {}

	func _gate(kind: String, id: int) -> void:
		pending = {"kind": kind, "id": id}


class NarrationStory extends RefCounted:
	var progress := {"eventId": 2}
	var _events := NarrationEvents.new()
	var dialogue := {"groups": [{"records": [{"text": "line"}]}]}
	var effect := {}

	func _load(_method: String, _source: String) -> Dictionary:
		return dialogue

	func _emit(kind: String, data: Dictionary) -> int:
		effect = {"kind": kind, "data": data}
		return 7


func test_fade_modes_bind_named_scene_tracks_and_cleanup_state() -> void:
	var story := FadeStory.new()
	var instructions := StoryInstructions.new(story)
	var animations: Array[StringName] = [&"fade_zero", &"fade_in", &"fade_in",
		&"fade_out", &"fade_out", &"fade_hold"]
	var start_alphas := [0.0, 0.0, 0.0, 1.0, 1.0, 1.0]
	var final_alphas := [0.0, 1.0, 1.0, 0.0, 0.0, 1.0]
	for mode in range(6):
		assert_true(instructions._op_fade([mode]))
		assert_eq(story._events.animation, animations[mode])
		var expected_color := 0
		if mode in [2, 4]:
			expected_color = 0xffffff
		assert_eq(story._events.data, {
			"kind": "fade",
			"color": expected_color,
			"start_alpha": start_alphas[mode],
			"final_alpha": final_alphas[mode],
		})
	assert_false(instructions._op_fade([-1]))
	assert_push_error("未确认淡入淡出模式")
	instructions.release()


func test_wait_and_screen_effects_select_scene_timeline_tracks() -> void:
	var story := FadeStory.new()
	var instructions := StoryInstructions.new(story)
	assert_true(instructions._op_wait([4, 0, 2]))
	assert_eq(story._events.animation, &"wait_frames_004")
	assert_eq(story._events.data, {"kind": "wait", "cover_enabled": true, "color": 0xffffff})
	assert_true(instructions._op_wait([0, 3, 0]))
	assert_eq(story._events.animation, &"wait_seconds_003")
	assert_eq(story._events.data, {"kind": "wait", "cover_enabled": false, "color": 0})
	assert_false(instructions._op_wait([256, 0, 0]))
	assert_push_error("原等待帧数超出场景时间轴支持范围")
	assert_true(instructions._op_screen_effect([4, 6, 0]))
	assert_eq(story._events.animation, &"shake")
	assert_eq(story._events.data, {"kind": "shake", "amplitude": 6.0})
	assert_true(instructions._op_screen_effect([3, 0, 0]))
	assert_eq(story._events.animation, &"flash")
	assert_eq(story._events.data, {
		"kind": "flash",
		"color": 0xffffff,
		"start_alpha": 1.0,
	})
	instructions.release()


func test_narration_gates_valid_records_and_rejects_missing_group() -> void:
	var story := NarrationStory.new()
	var instructions := StoryInstructions.new(story)
	assert_true(instructions._op_narration([0, 3]))
	assert_eq(story.effect.data.records, [{"text": "line"}])
	assert_eq(story._events.pending, {"kind": "narration", "id": 7})
	assert_false(instructions._op_narration([1, 3]))
	assert_push_error("CHT 组不存在或为空")
	instructions.release()
