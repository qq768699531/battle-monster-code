extends "res://tests/unit/gut_case.gd"

const PerformanceHostScript = preload(
	"res://game/field/runtime/story_performance_host/story_performance_host.gd")
const PerformanceHostFixture: PackedScene = preload(
	"res://tests/unit/story_performance_host_fixture.tscn")
const TimelineHostScene: PackedScene = preload(
	"res://game/field/runtime/story_performance_host/story_performance_host.tscn")


func test_parallel_scene_tracks_share_one_timeline() -> void:
	var host: PerformanceHostScript = PerformanceHostFixture.instantiate() as PerformanceHostScript
	add_child_autofree(host)
	var visibility: Array[Dictionary] = []
	var fades: Array[Dictionary] = []
	var finished: Array[int] = []
	host.actor_visibility_changed.connect(
		func(effect_id: int, actor_id: int, visible: bool) -> void:
			visibility.append({"effect_id": effect_id, "actor_id": actor_id, "visible": visible}))
	host.fade_changed.connect(func(effect_id: int, color: int, alpha: float) -> void:
		fades.append({"effect_id": effect_id, "color": color, "alpha": alpha}))
	host.segment_finished.connect(func(effect_id: int) -> void:
		finished.append(effect_id))
	assert_true(host.play_segment(&"parallel_tracks", 900))
	for frame in range(30):
		await get_tree().process_frame
		if not finished.is_empty():
			break
	assert_eq(visibility.size(), 1)
	assert_eq(int(visibility[0]["actor_id"]), 3)
	assert_false(bool(visibility[0]["visible"]))
	assert_eq(fades.size(), 1)
	assert_eq(int(fades[0]["color"]), 0)
	assert_almost_eq(float(fades[0]["alpha"]), 0.5, 0.001)
	assert_eq(host.camera_offset(), Vector2(8, 9))
	assert_eq(finished, [900], "片段完成信号使用场景效果编号")


func test_native_wait_timeline_pauses_and_cancels_with_bound_effect() -> void:
	var host: PerformanceHostScript = TimelineHostScene.instantiate() as PerformanceHostScript
	add_child_autofree(host)
	var covers: Array[Dictionary] = []
	var finished: Array[int] = []
	host.cover_changed.connect(func(effect_id: int, color: int, enabled: bool) -> void:
		covers.append({"effect_id": effect_id, "color": color, "enabled": enabled}))
	host.segment_finished.connect(func(effect_id: int) -> void:
		finished.append(effect_id))
	host.set_active(false)
	assert_true(host.play_segment(&"wait_frames_004", 901, {
		"kind": "wait",
		"cover_enabled": true,
		"color": 0xffffff,
	}))
	assert_eq(covers, [{"effect_id": 901, "color": 0xffffff, "enabled": true}])
	for _frame in range(5):
		await get_tree().process_frame
	assert_true(finished.is_empty(), "暂停时 AnimationPlayer 不完成等待")
	assert_true(host.cancel_segment(901))
	assert_eq(covers[-1], {"effect_id": 901, "color": 0xffffff, "enabled": false})
	host.set_active(true)
	assert_true(host.play_segment(&"wait_frames_001", 902, {
		"kind": "wait",
		"cover_enabled": false,
		"color": 0,
	}))
	for _frame in range(120):
		await get_tree().process_frame
		if not finished.is_empty():
			break
	assert_eq(finished, [902], "场景动画结束信号放行当前效果编号")
