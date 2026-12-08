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


func test_warp_pulse_uses_scene_frames() -> void:
	var view := _view()
	view.pulse_player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	view.pulse_player.play(&"pulse")
	view.pulse_player.advance(0.4)
	assert_eq(view.pulse, 127.0)
	view.pulse_player.advance(0.4)
	assert_eq(view.pulse, 0.0)


func test_host_can_pause_and_resume_warp_pulse() -> void:
	var view := _view()
	view.pulse_player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_IDLE
	view.pulse_player.play(&"pulse")
	view.set_pulse_active(false)
	var paused_at := view.pulse_player.current_animation_position
	await get_tree().create_timer(0.1).timeout
	assert_almost_eq(view.pulse_player.current_animation_position, paused_at, 0.001)
	view.set_pulse_active(true)
	await get_tree().create_timer(0.1).timeout
	assert_true(view.pulse_player.current_animation_position > paused_at)


func test_pulse_reset_applies_while_host_is_paused() -> void:
	var view := _view()
	view.pulse_player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	view.pulse_player.play(&"pulse")
	view.pulse_player.advance(0.4)
	view.set_pulse_active(false)
	view.set_map({"terrain": {"width_tiles": 1, "height_tiles": 1, "cell_flags": [[0]]},
		"info": {"map_group": 0, "warps": []}})
	assert_eq(view.pulse, 0.0)
	assert_false(view.pulse_player.active)


func test_walkable_pixels_keep_in_place_blur_order() -> void:
	var pixels := PackedInt32Array([0, 0, 0, 0])
	Minimap._fill_walkable_terrain(pixels, {"cell_flags": [[0]]}, 2, 2)
	assert_eq(pixels, PackedInt32Array([0xffff, 0xffff, 0xffff, 0xffff]))
	for y in range(1, -1, -1):
		for x in range(1, -1, -1):
			pixels[y * 2 + x] = Minimap._blur_pixel(pixels, x, y, 2, 2)
	assert_eq(pixels, PackedInt32Array([25388, 29614, 31727, 35953]))


func test_revisited_terrain_is_reused_and_changes_are_visible() -> void:
	var view := _view()
	var first := {"terrain": {"width_tiles": 1, "height_tiles": 1, "cell_flags": [[0]]},
		"info": {"map_group": 0, "warps": []}}
	var second := {"terrain": {"width_tiles": 1, "height_tiles": 1, "cell_flags": [[1]]},
		"info": {"map_group": 0, "warps": []}}
	view.set_map(first)
	var original := view.terrain_view.texture
	view.set_map(second)
	view.set_map(first)
	assert_same(view.terrain_view.texture, original, "往返同一地形应复用贴图")
	first.terrain.cell_flags[0][0] = 1
	view.set_map(first)
	assert_ne(view.terrain_view.texture.get_image().get_pixel(0, 0),
		original.get_image().get_pixel(0, 0), "原地修改地形不能显示旧贴图")
