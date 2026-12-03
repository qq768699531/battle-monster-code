extends "res://tests/unit/gut_case.gd"

const MinimapScene = preload("res://game/field/map/minimap/minimap.tscn")
const Minimap = preload("res://game/field/map/minimap/minimap.gd")


func _view() -> Minimap:
	var view: Minimap = MinimapScene.instantiate()
	add_child_autofree(view)
	view.slide.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	view.present([], {}, Vector2(100, 60))
	return view


func test_reversing_slide_restarts_at_current_position() -> void:
	var view := _view()
	var right_edge := view.bounds.position.x
	view.present([], {}, Vector2(300, 60))
	view.slide.advance(0.15)
	var turn_position := view.bounds.position.x
	view.present([], {}, Vector2(100, 60))
	view.slide.advance(0.0)
	assert_almost_eq(view.bounds.position.x, turn_position, 0.001,
		"反向时保留当前位置，不套用上一段动画的进度")
	view.slide.advance(0.05)
	assert_almost_eq(view.bounds.position.x, lerpf(turn_position, right_edge, 0.5), 0.001,
		"反向后的首个原生帧只移动剩余距离的一半")
	view.slide.advance(0.35)
	assert_almost_eq(view.bounds.position.x, right_edge, 0.001)


func test_presenting_same_target_keeps_slide_progress() -> void:
	var view := _view()
	view.present([], {}, Vector2(300, 60))
	view.slide.advance(0.15)
	view.present([], {}, Vector2(300, 60))
	assert_almost_eq(view.slide.current_animation_position, 0.15, 0.001,
		"每帧同步同一目标不应重启动画")
	view.slide.advance(0.25)
	assert_almost_eq(view.bounds.position.x, 110.0, 0.001)
