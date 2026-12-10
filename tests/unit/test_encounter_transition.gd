extends "res://tests/unit/gut_case.gd"

const Scene = preload("res://game/battle/presentation/battle_transition/encounter_transition.tscn")
const TitleScene = preload("res://game/field/runtime/title/title.tscn")


func test_snapshot_presentation_does_not_complete_capture() -> void:
	var view := Scene.instantiate()
	add_child_autofree(view)
	watch_signals(view)
	var image := Image.create(400, 240, false, Image.FORMAT_RGBA8)
	view._present_snapshot(image, Vector2(200, 120))
	assert_signal_not_emitted(view, "captured")
	view.start(image, Vector2(200, 120))
	assert_signal_emit_count(view, "captured", 1)


func test_capture_excludes_transition_and_starts_animation() -> void:
	var view := Scene.instantiate()
	add_child_autofree(view)
	watch_signals(view)
	view.capture(Vector2(200, 120))
	assert_false(view.visible, "抓帧时不能包含转场自身")
	for frame in range(10):
		if view.visible:
			break
		await get_tree().process_frame
	assert_true(view.visible, "抓帧完成后显示转场")
	assert_signal_emit_count(view, "captured", 1)
	assert_not_null(view.snapshot.texture)
	assert_eq(view.timeline.current_animation, "encounter")


func test_encounter_interpolates_between_native_samples() -> void:
	var view := Scene.instantiate()
	add_child_autofree(view)
	view.start(Image.create(400, 240, false, Image.FORMAT_RGBA8), Vector2(200, 120))
	view.timeline.advance(0.025)
	assert_almost_eq(float(view.snapshot.material.get_shader_parameter("zoom")), 0.125, 0.001,
		"缩放在采样点之间连续变化")
	view.timeline.advance(0.2)
	assert_almost_eq(view.shade.color.a, 0.375, 0.001, "渐黑在采样点之间连续变化")
	assert_false(view.hero_visual.visible, "原有显隐时机不变")


func test_title_motion_interpolates_between_samples() -> void:
	var state := TitleScene.get_state()
	var player_index := state.get_node_count() - 1
	var libraries: Dictionary = state.get_node_property_value(player_index, 0)
	var library: AnimationLibrary = libraries[&""]
	var animation := library.get_animation(&"action_005")
	var positions := {
		"Frame003:transform": -141.0,
		"Frame004:transform": 17.0,
	}
	for path: String in positions:
		var track := animation.find_track(NodePath(path), Animation.TYPE_VALUE)
		assert_eq(animation.value_track_get_update_mode(track), Animation.UPDATE_CONTINUOUS)
		var transform: Transform2D = animation.value_track_interpolate(track, 0.075)
		assert_almost_eq(transform.origin.x, positions[path], 0.001, path)
	var fade := animation.find_track(^"Frame007:modulate", Animation.TYPE_VALUE)
	assert_eq(animation.value_track_get_update_mode(fade), Animation.UPDATE_CONTINUOUS)
	var color: Color = animation.value_track_interpolate(fade, 0.275)
	assert_almost_eq(color.a, 0.34375, 0.001, "艺术字淡入连续变化")


func test_title_word_renders_without_seams_at_scaled_sizes() -> void:
	var atlas: Image = (load("res://game/prime/startup/loading/loading.webp") as Texture2D).get_image()
	var reference := Image.create(162, 49, false, Image.FORMAT_RGBA8)
	reference.blit_rect(atlas, Rect2i(154, 36, 154, 36), Vector2i(4, 0))
	reference.blit_rect(atlas, Rect2i(308, 36, 30, 11), Vector2i(0, 36))
	reference.blit_rect(atlas, Rect2i(0, 72, 35, 13), Vector2i(127, 36))
	var reference_texture := ImageTexture.create_from_image(reference)
	var screens: Array[SubViewport] = []
	var cases := [[1.0, 0.0], [1.25, 0.25], [1.5, 0.5], [2.0, 0.0]]
	for test_case: Array in cases:
		var factor: float = test_case[0]
		var phase: float = test_case[1]
		var actual := _title_render_viewport()
		var title := TitleScene.instantiate() as Node2D
		actual.add_child(title)
		title.position = Vector2(200, 120) * factor + Vector2.ONE * phase
		title.scale = Vector2.ONE * factor
		var player := title.get_child(-1) as AnimationPlayer
		player.play(&"action_005")
		player.seek(0.1, true)
		player.pause()
		screens.append(actual)
		var expected := _title_render_viewport()
		var sprite := Sprite2D.new()
		sprite.texture = reference_texture
		sprite.centered = false
		sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		sprite.position = Vector2(179, 109) * factor + Vector2.ONE * phase
		sprite.scale = Vector2.ONE * factor
		expected.add_child(sprite)
		screens.append(expected)
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	for index in cases.size():
		var factor: float = cases[index][0]
		var phase: float = cases[index][1]
		var rect := Rect2i(
			Vector2i(floori(179 * factor + phase), ceili(109 * factor + phase)),
			Vector2i(ceili(341 * factor + phase) - floori(179 * factor + phase),
				floori(158 * factor + phase) - ceili(109 * factor + phase)))
		var actual := screens[index * 2].get_texture().get_image().get_region(rect)
		var expected := screens[index * 2 + 1].get_texture().get_image().get_region(rect)
		assert_true(actual.get_data() == expected.get_data(), "缩放 %.2f 时图标像素与无缝参考一致" % factor)


func _title_render_viewport() -> SubViewport:
	var screen := SubViewport.new()
	screen.size = Vector2i(700, 340)
	screen.transparent_bg = true
	screen.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child_autofree(screen)
	return screen


func test_ready_moves_and_fades_linearly() -> void:
	var view := Scene.instantiate()
	add_child_autofree(view)
	view.timeline.play(&"ready")
	view.timeline.advance(0.075)
	assert_almost_eq(view.hero_visual.position.x, 375.0, 0.001, "主角退场连续右移")
	assert_almost_eq(view.runner.position.x, 375.0, 0.001, "图案同步连续右移")
	assert_almost_eq(view.modulate.a, 0.625, 0.001, "退场同步连续淡出")
	view.timeline.advance(0.125)
	assert_almost_eq(view.modulate.a, 0.0, 0.001, "保持原有淡出终点")


func test_battle_handoff_keeps_two_stage_timing() -> void:
	var view := Scene.instantiate()
	add_child_autofree(view)
	watch_signals(view)
	view.start(Image.create(400, 240, false, Image.FORMAT_RGBA8), Vector2(200, 120))
	view.timeline.advance(0.749)
	assert_signal_not_emitted(view, "battle_ready", "准备动画结束前不开战")
	assert_signal_emit_count(view, "effect_requested", 1, "音效只触发一次")
	view.timeline.advance(0.002)
	assert_signal_emit_count(view, "battle_ready", 1, "准备动画结束时交接战斗")
	assert_signal_not_emitted(view, "completed", "战斗交接后仍需淡出")
	view.timeline.advance(0.249)
	assert_signal_not_emitted(view, "completed", "淡出时长保持不变")
	view.timeline.advance(0.002)
	assert_signal_emit_count(view, "completed", 1, "淡出结束后只完成一次")
