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


func test_linear_blackout_holds_cover_until_reveal() -> void:
	var host: PerformanceHostScript = TimelineHostScene.instantiate() as PerformanceHostScript
	add_child_autofree(host)
	host._animation_player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	var peaks: Array[float] = []
	var finished: Array[int] = []
	host.screen_covered.connect(func(_id: int, _color: int) -> void: peaks.append(host.fade_alpha))
	host.segment_finished.connect(func(id: int) -> void: finished.append(id))
	assert_true(host.play_segment(&"fade_in", 903,
		{"kind": "fade", "start_alpha": 0.0, "final_alpha": 1.0}))
	host._animation_player.advance(0.1)
	assert_almost_eq(host.fade_alpha, 0.25, 0.001)
	host._animation_player.advance(0.1)
	assert_almost_eq(host.fade_alpha, 0.5, 0.001)
	assert_true(peaks.is_empty(), "没有完全遮盖前不能通知场景换人")
	host._animation_player.advance(0.21)
	assert_eq(peaks, [1.0], "峰值事件必须对应实际完全遮盖")
	host._animation_player.advance(0.1)
	await get_tree().process_frame
	assert_eq(finished, [903])
	assert_eq(host.fade_alpha, 1.0, "剧情恢复执行时仍须保持遮盖")
	assert_true(host.play_segment(&"fade_out", 904,
		{"kind": "fade", "start_alpha": 1.0, "final_alpha": 0.0}))
	host._animation_player.advance(0.1)
	assert_almost_eq(host.fade_alpha, 0.75, 0.001)
	host._animation_player.advance(0.1)
	assert_almost_eq(host.fade_alpha, 0.5, 0.001)
	host._animation_player.advance(0.31)
	await get_tree().process_frame
	assert_eq(host.fade_alpha, 0.0)
	assert_eq(finished, [903, 904])


func test_covered_wait_retains_cover_until_next_segment_takes_over() -> void:
	var host: PerformanceHostScript = TimelineHostScene.instantiate() as PerformanceHostScript
	add_child_autofree(host)
	host._animation_player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	var covers: Array[bool] = []
	host.cover_changed.connect(func(_id: int, _color: int, enabled: bool) -> void:
		covers.append(enabled))
	assert_true(host.play_segment(&"wait_frames_001", 907,
		{"kind": "wait", "cover_enabled": true, "color": 0}))
	host._animation_player.advance(1.0)
	assert_eq(covers, [true], "等待结束后，后继剧情尚未接手时仍保持遮罩")
	await get_tree().process_frame
	assert_true(host.play_segment(&"fade_out", 908,
		{"kind": "fade", "start_alpha": 1.0, "final_alpha": 0.0}))
	assert_eq(host.fade_alpha, 1.0, "揭幕接手时必须先完全遮盖")
	assert_eq(covers, [true, false], "揭幕接手后立即撤去等待遮罩")
	host.release_completed_cover(907)
	assert_eq(covers, [true, false], "旧完成回调不能再次改变新片段的遮罩")


func test_completed_covered_wait_releases_when_no_next_cover() -> void:
	var host: PerformanceHostScript = TimelineHostScene.instantiate() as PerformanceHostScript
	add_child_autofree(host)
	host._animation_player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	var covers: Array[bool] = []
	host.cover_changed.connect(func(_id: int, _color: int, enabled: bool) -> void:
		covers.append(enabled))
	assert_true(host.play_segment(&"wait_frames_001", 909,
		{"kind": "wait", "cover_enabled": true, "color": 0}))
	host._animation_player.advance(1.0)
	await get_tree().process_frame
	host.release_completed_cover(909)
	assert_eq(covers, [true, false], "短暂遮罩在后续记录处理后立即解除")


func test_flash_peak_and_linear_decay_survive_pause_and_cancel() -> void:
	var host: PerformanceHostScript = TimelineHostScene.instantiate() as PerformanceHostScript
	add_child_autofree(host)
	host._animation_player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	var peaks: Array[Dictionary] = []
	var finished: Array[int] = []
	host.screen_covered.connect(func(id: int, color: int) -> void:
		peaks.append({"id": id, "color": color, "alpha": host.fade_alpha}))
	host.segment_finished.connect(func(id: int) -> void: finished.append(id))
	assert_true(host.play_segment(&"flash", 905,
		{"kind": "flash", "color": 0xffffff, "start_alpha": 1.0}))
	host._animation_player.advance(0.0)
	assert_eq(peaks, [{"id": 905, "color": 0xffffff, "alpha": 1.0}])
	host._animation_player.advance(0.0625)
	assert_almost_eq(host.fade_alpha, 0.75, 0.001)
	host._animation_player.advance(0.0625)
	assert_almost_eq(host.fade_alpha, 0.5, 0.001)
	host.set_active(false)
	for _frame in range(3):
		await get_tree().process_frame
	assert_almost_eq(host.fade_alpha, 0.5, 0.001)
	host.notify_actor_visibility(3, false)
	assert_true(host.cancel_segment(905))
	assert_eq(host.fade_alpha, 0.0)
	var visibility: Array[int] = []
	host.actor_visibility_changed.connect(func(id: int, _actor: int, _visible: bool) -> void:
		visibility.append(id))
	host.set_active(true)
	assert_true(host.play_segment(&"flash", 906,
		{"kind": "flash", "color": 0xffffff, "start_alpha": 1.0}))
	host._animation_player.advance(0.31)
	await get_tree().process_frame
	assert_eq(host.fade_alpha, 0.0)
	assert_eq(finished, [906], "取消的旧片段不能放行新剧情")
	assert_true(visibility.is_empty(), "取消后旧可见性回调不得影响新片段")
	assert_eq(peaks.size(), 2, "每次闪光只通知一次峰值")
