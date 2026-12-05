extends "res://tests/unit/gut_case.gd"

const WheelScene = preload("res://game/battle/presentation/b_icon2/b_icon2.tscn")
const WHEEL_CLIPS := [
	&"action_000_command_idle",
	&"action_001_command_select_attack",
	&"action_002_command_select_skill",
	&"action_003_command_select_guard",
	&"action_004_command_select_flee",
	&"action_005_command_select_item",
]


func test_wheel_motion_is_continuous_between_samples() -> void:
	var state := WheelScene.get_state()
	var player := state.get_node_count() - 1
	var library: AnimationLibrary
	for property in state.get_node_property_count(player):
		if state.get_node_property_name(player, property) == &"libraries":
			var libraries: Dictionary = state.get_node_property_value(player, property)
			library = libraries[&""]
	assert_not_null(library)
	for clip: StringName in WHEEL_CLIPS:
		var animation := library.get_animation(clip)
		for track in animation.get_track_count():
			var path := String(animation.track_get_path(track))
			if path.ends_with(":transform") and path != "Layer010:transform" \
					and animation.track_get_key_count(track) > 1:
				assert_eq(animation.value_track_get_update_mode(track), Animation.UPDATE_CONTINUOUS, path)
				assert_eq(animation.track_get_interpolation_type(track), Animation.INTERPOLATION_LINEAR, path)
	var intro := library.get_animation(WHEEL_CLIPS[0])
	var texture := intro.find_track(^"Layer001:texture", Animation.TYPE_VALUE)
	assert_eq(intro.value_track_get_update_mode(texture), Animation.UPDATE_DISCRETE)
	var center := Vector2(-11, -11)
	var radius := 29.0
	var angle_end := -PI / 2.0
	var angle_start := angle_end - PI
	for index in range(4):
		var background := intro.find_track(NodePath("Layer%03d:transform" % (index * 2)), Animation.TYPE_VALUE)
		var icon := intro.find_track(NodePath("Layer%03d:transform" % (index * 2 + 1)), Animation.TYPE_VALUE)
		var previous_radius := 0.0
		var previous_direction := Vector2.from_angle(angle_start + index * PI / 2.0)
		var first_turn := 0.0
		var overshoot := 0.0
		var return_turn := 0.0
		for sample in range(1, 241):
			var time := 0.3 * float(sample) / 240.0
			var progress := time / 0.3
			var eased_radius := (1.0 - cos(PI * progress)) / 2.0
			var bg_transform: Transform2D = intro.value_track_interpolate(background, time)
			var icon_transform: Transform2D = intro.value_track_interpolate(icon, time)
			assert_true((icon_transform.origin - bg_transform.origin).distance_to(Vector2(4, 4)) < 0.001,
				"按钮图标必须始终跟随背景")
			var radial := bg_transform.origin - center
			assert_gte(radial.length() + 0.001, previous_radius, "半径不能回缩")
			assert_almost_eq(radial.length(), radius * eased_radius, 0.06, "半径应按正弦缓动扩大")
			var angle: float
			if time <= 0.2:
				angle = lerpf(angle_start, angle_end, (1.0 - cos(PI * time / 0.2)) / 2.0)
			elif time <= 0.25:
				angle = lerpf(angle_end, angle_end + PI / 4.0,
					(1.0 - cos(PI * (time - 0.2) / 0.05)) / 2.0)
			else:
				angle = lerpf(angle_end + PI / 4.0, angle_end,
					(1.0 - cos(PI * (time - 0.25) / 0.05)) / 2.0)
			angle += index * PI / 2.0
			var expected := center + Vector2(cos(angle), sin(angle)) * radius * eased_radius
			assert_true(bg_transform.origin.distance_to(expected) < 0.06, "按钮必须沿渐扩圆弧移动")
			var direction := radial.normalized()
			var angle_step := previous_direction.angle_to(direction)
			if sample <= 160:
				first_turn += angle_step
			elif sample <= 200:
				overshoot += angle_step
			else:
				return_turn += angle_step
			previous_direction = direction
			previous_radius = radial.length()
		assert_almost_eq(first_turn, PI, 0.001, "先旋转半圈")
		assert_almost_eq(overshoot, PI / 4.0, 0.001, "继续旋转八分之一圈")
		assert_almost_eq(return_turn, -PI / 4.0, 0.001, "回转八分之一圈")
	var guard := library.get_animation(WHEEL_CLIPS[3])
	for layer in [0, 2, 4, 6]:
		var motion := guard.find_track(NodePath("Layer%03d:transform" % layer), Animation.TYPE_VALUE)
		var start: Transform2D = guard.value_track_interpolate(motion, 0.1)
		var middle: Transform2D = guard.value_track_interpolate(motion, 0.125)
		var end: Transform2D = guard.value_track_interpolate(motion, 0.15)
		assert_eq(middle.origin, start.origin, "未选中按钮不能跟随别的图层移动")
		assert_eq(end.origin, start.origin, "图层换序不能让按钮瞬移")
		var icon := guard.find_track(NodePath("Layer%03d:texture" % (layer + 1)), Animation.TYPE_VALUE)
		assert_eq(guard.track_get_key_count(icon), 1, "图标身份在动画中保持不变")
	var selected := guard.find_track(^"Layer008:transform", Animation.TYPE_VALUE)
	var selected_end: Transform2D = guard.value_track_interpolate(selected, 0.15)
	assert_eq(selected_end.origin, Vector2(-11, -41), "被选中的防御按钮仍停留在上方")


func test_selection_effect_flips_without_rotating_between_frames() -> void:
	var wheel := WheelScene.instantiate()
	add_child_autofree(wheel)
	var player: AnimationPlayer = wheel.get_node("AnimationPlayer")
	var effect: Sprite2D = wheel.get_node("Layer010")
	for clip in WHEEL_CLIPS.slice(1):
		player.play(clip)
		player.advance(0.05)
		assert_eq(effect.transform.x, Vector2.RIGHT)
		player.advance(0.025)
		assert_eq(effect.transform.x, Vector2.RIGHT, "翻转帧之前不能出现中间旋转")
		player.advance(0.025)
		assert_true(effect.transform.x.is_equal_approx(Vector2.LEFT), "按原帧切换翻转")


func test_wheel_options_fade_in_and_selection_resets_alpha() -> void:
	var wheel := WheelScene.instantiate()
	add_child_autofree(wheel)
	var player: AnimationPlayer = wheel.get_node("AnimationPlayer")
	player.play(WHEEL_CLIPS[0])
	player.advance(0.025)
	for index in range(4):
		var background: Sprite2D = wheel.get_node("Layer%03d" % (index * 2))
		var icon: Sprite2D = wheel.get_node("Layer%03d" % (index * 2 + 1))
		assert_not_null(background.texture)
		assert_not_null(icon.texture)
		assert_almost_eq(background.modulate.a, 0.025 / 0.2, 0.001)
		assert_almost_eq(icon.modulate.a, 0.025 / 0.2, 0.001)
	player.advance(0.125)
	for index in range(4):
		var background: Sprite2D = wheel.get_node("Layer%03d" % (index * 2))
		var icon: Sprite2D = wheel.get_node("Layer%03d" % (index * 2 + 1))
		assert_almost_eq(background.modulate.a, 0.75, 0.001)
		assert_almost_eq(icon.modulate.a, 0.75, 0.001)
	player.advance(0.05)
	for index in range(4):
		var background: Sprite2D = wheel.get_node("Layer%03d" % (index * 2))
		var icon: Sprite2D = wheel.get_node("Layer%03d" % (index * 2 + 1))
		assert_almost_eq(background.modulate.a, 1.0, 0.001, "回摆开始前完全显示")
		assert_almost_eq(icon.modulate.a, 1.0, 0.001, "回摆开始前完全显示")
	player.advance(0.085)
	for index in range(4):
		var background: Sprite2D = wheel.get_node("Layer%03d" % (index * 2))
		var icon: Sprite2D = wheel.get_node("Layer%03d" % (index * 2 + 1))
		assert_almost_eq(background.modulate.a, 1.0, 0.001)
		assert_almost_eq(icon.modulate.a, 1.0, 0.001)
	player.play(WHEEL_CLIPS[1])
	player.advance(0.0)
	for index in range(8):
		var layer: Sprite2D = wheel.get_node("Layer%03d" % index)
		assert_almost_eq(layer.modulate.a, 1.0, 0.001, "切换动作时透明度必须复位")
