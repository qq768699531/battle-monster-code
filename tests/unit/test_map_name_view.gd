extends "res://tests/unit/gut_case.gd"

const ViewScene = preload("res://game/field/map/map_name_view/map_name_view.tscn")
const MapNameView = preload("res://game/field/map/map_name_view/map_name_view.gd")


func test_scroll_motion_interpolates_and_holds() -> void:
	var view := ViewScene.instantiate()
	add_child_autofree(view)
	var animation: Animation = view._animation.get_animation(&"reveal")
	var track := animation.find_track(^"Bounds/Roll:anchor_top", Animation.TYPE_VALUE)
	assert_eq(animation.value_track_get_update_mode(track), Animation.UPDATE_CONTINUOUS)
	assert_almost_eq(float(animation.value_track_interpolate(track, 0.025)), 0.3, 0.001)
	assert_almost_eq(float(animation.value_track_interpolate(track, 1.0)), 0.0, 0.001)


func test_warp_restarts_while_reveal_is_playing() -> void:
	var view := ViewScene.instantiate()
	add_child_autofree(view)
	view._animation.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	view.present("风之城", MapNameView.Source.WARP)
	view._animation.advance(1.0)
	view.present("风之城", MapNameView.Source.WARP)
	assert_almost_eq(view._animation.current_animation_position, 0.0, 0.001)
	assert_true(view.visible)


func test_host_can_pause_and_resume_reveal() -> void:
	var view := ViewScene.instantiate()
	add_child_autofree(view)
	view.present("风之城", MapNameView.Source.WARP)
	view.set_animation_active(false)
	var paused_at: float = view._animation.current_animation_position
	await get_tree().create_timer(0.1).timeout
	assert_almost_eq(view._animation.current_animation_position, paused_at, 0.001)
	view.set_animation_active(true)
	await get_tree().create_timer(0.1).timeout
	assert_true(view._animation.current_animation_position > paused_at)


func test_warp_initializes_while_host_is_paused() -> void:
	var view := ViewScene.instantiate()
	add_child_autofree(view)
	view.set_animation_active(false)
	view.present("风之城", MapNameView.Source.WARP)
	assert_true(view.visible)
	assert_almost_eq(view._animation.current_animation_position, 0.0, 0.001)


func test_warp_banner_pauses_during_battle_and_expires_after_return() -> void:
	var field := Node2D.new()
	add_child_autofree(field)
	var view := ViewScene.instantiate()
	field.add_child(view)
	var battle := Node2D.new()
	field.add_child(battle)
	BigScenes.enter_field(field)
	view.present("风之城", MapNameView.Source.WARP)
	await get_tree().create_timer(0.1).timeout
	BigScenes.enter_battle(battle)
	var paused_at: float = view._animation.current_animation_position
	var duration: float = view._animation.get_animation(&"reveal").length
	await get_tree().create_timer(duration + 0.1).timeout
	assert_almost_eq(view._animation.current_animation_position, paused_at, 0.001,
		"传送后进入战斗，隐藏的横幅不能在后台播完")
	BigScenes.enter_field(field)
	await get_tree().create_timer(duration + 0.1).timeout
	assert_false(view.visible, "战斗返回后，横幅继续播放并正常消失")
	BigScenes.enter_menu()


func test_name_is_clipped_and_centered_during_open_and_close() -> void:
	var view := ViewScene.instantiate()
	add_child_autofree(view)
	var roll: Control = view.get_node("Bounds/Roll")
	var text: Label = roll.get_node("Text")
	view.present("地图名称", MapNameView.Source.WARP)
	assert_true(roll.clip_contents)
	for time in [0.025, 0.075, 2.425, 2.475, 2.525]:
		view._animation.seek(time, true)
		assert_true(text.visible)
		assert_almost_eq(text.get_global_rect().get_center().y,
			roll.get_global_rect().get_center().y, 0.01)


func test_map_name_visibility_and_replay_follow_source() -> void:
	var viewport := SubViewport.new()
	viewport.size = Vector2i(400, 240)
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	get_tree().root.add_child(viewport)
	var view: Control = ViewScene.instantiate()
	viewport.add_child(view)
	var text: Label = view.get_node("Bounds/Roll/Text")
	view.present("风之城\n城门", MapNameView.Source.WARP)
	assert_true(view.visible and text.text == "风之城 城门",
		"native name strip opens and normalizes line breaks")
	view._animation.advance(3.0)
	assert_true(not view.visible, "all native display frames finish without looping")
	# 同图传送：原生 `Map_warpProc:54` 在 `GameCanvas_mapLOAD` 之后无条件
	# `Game_msgInit(1, MapData.reserved_0x10)`，名字没变也要重播。
	view.present("风之城\n城门", MapNameView.Source.WARP)
	assert_true(view.visible and text.text == "风之城 城门", "同图传送：同名也重播")
	view._animation.advance(3.0)
	# 剧情 opcode 14 载入的仍是当前地图时不换图，不重播。
	view.present("风之城\n城门", MapNameView.Source.STORY)
	assert_true(not view.visible, "剧情载入当前图不重播")
	view.present("基连神殿1", MapNameView.Source.WARP)
	assert_true(view.visible and text.text == "基连神殿1", "换到另一张图才重新播名称")
	view.present(null, MapNameView.Source.STORY)
	assert_true(not view.visible and text.text.is_empty(),
		"unavailable names never become a fabricated map ID")
	viewport.free()
