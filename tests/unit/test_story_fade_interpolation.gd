extends "res://tests/unit/gut_case.gd"

const StoryEvents = preload("res://game/field/runtime/story_runtime/story_events.gd")


class TimedStory extends RefCounted:
	var _pending := {"kind": "time"}
	var _remaining := 0.025
	var _timed: Array[Dictionary] = [
		{"kind": "fade", "data": {"color": 0xffffff, "alpha": 1.0}},
		{"kind": "fade", "data": {"color": 0xffffff, "alpha": 0.8}},
	]


func test_flash_fades_using_the_event_clock_without_advancing_it() -> void:
	var story := TimedStory.new()
	var events := StoryEvents.new(story)
	assert_almost_eq(events.timed_fade_alpha(), 0.9, 0.001)
	assert_eq(story._remaining, 0.025, "插值不推进事件")
	story._timed[1].data.color = 0
	assert_eq(events.timed_fade_alpha(), -1.0, "不同颜色之间保持离散切换")
	events.release()
