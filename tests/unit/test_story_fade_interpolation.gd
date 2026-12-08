extends "res://tests/unit/gut_case.gd"

const StoryEvents = preload("res://game/field/runtime/story_runtime/story_events.gd")
const StoryInstructions = preload("res://game/field/runtime/story_runtime/story_instructions.gd")


class TimedStory extends RefCounted:
	var _pending := {"kind": "time"}
	var _remaining := 0.025
	var _timed: Array[Dictionary] = [
		{"kind": "fade", "data": {"color": 0xffffff, "alpha": 1.0}},
		{"kind": "fade", "data": {"color": 0xffffff, "alpha": 0.8}},
	]


class FadeEvents extends RefCounted:
	var steps: Array[Dictionary] = []

	func _schedule(next_steps: Array[Dictionary]) -> void:
		steps = next_steps


class FadeStory extends RefCounted:
	var _events := FadeEvents.new()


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


func test_flash_fades_using_the_event_clock_without_advancing_it() -> void:
	var story := TimedStory.new()
	var events := StoryEvents.new(story)
	assert_almost_eq(events.timed_fade_alpha(), 0.9, 0.001)
	assert_eq(story._remaining, 0.025, "插值不推进事件")
	story._timed[1].data.color = 0
	assert_eq(events.timed_fade_alpha(), -1.0, "不同颜色之间保持离散切换")
	events.release()


func test_fade_modes_preserve_colors_and_endpoints() -> void:
	var story := FadeStory.new()
	var instructions := StoryInstructions.new(story)
	var endpoints := [[0.0, 0.0], [0.0, 1.0], [0.0, 1.0],
		[1.0, 0.0], [1.0, 0.0], [1.0, 1.0]]
	for mode in range(6):
		assert_true(instructions._op_fade([mode]))
		var steps: Array[Dictionary] = story._events.steps
		assert_eq(steps.size(), 9)
		assert_eq([steps[0].data.alpha, steps[8].data.alpha], endpoints[mode])
		var expected_color := 0
		if mode in [2, 4]:
			expected_color = 0xffffff
		assert_eq(steps[0].data.color, expected_color)
		assert_eq(steps[8].final, {"kind": "fade", "data": {"color": 0, "alpha": 0.0}})
	assert_false(instructions._op_fade([-1]))
	assert_push_error("未确认淡入淡出模式")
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
