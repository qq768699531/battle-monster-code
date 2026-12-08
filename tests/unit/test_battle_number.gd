extends "res://tests/unit/gut_case.gd"

const NumberScene = preload("res://game/battle/presentation/damage_number/damage_number.tscn")


func test_all_number_kinds_fade_in_and_out_with_scene_animation() -> void:
	var number: Control = NumberScene.instantiate()
	add_child_autofree(number)
	for kind: StringName in [&"damage", &"critical", &"heal", &"miss"]:
		number.present(Vector2(100, 80), 12, kind)
		assert_eq(number.digits.glyphs[0].modulate.a, 0.0)
		number.animation_player.advance(0.025)
		assert_almost_eq(number.digits.glyphs[0].modulate.a, 0.5, 0.001)
		number.animation_player.advance(0.225)
		assert_eq(number.modulate.a, 1.0)
		number.animation_player.advance(0.15)
		assert_almost_eq(number.modulate.a, 0.32, 0.001)
		number.animation_player.advance(0.101)
		assert_eq(number.modulate.a, 0.0)
		assert_false(number.visible)


func test_reused_slot_restarts_fade_and_hides_unused_glyphs() -> void:
	var number: Control = NumberScene.instantiate()
	add_child_autofree(number)
	number.present(Vector2.ZERO, 0, &"miss")
	number.animation_player.advance(0.4)
	number.present(Vector2(80, 60), 9, &"heal")
	assert_true(number.visible)
	assert_eq(number.digits.glyphs[0].modulate.a, 0.0)
	assert_eq(number.digit_count, 1)
	assert_eq(number.digits.glyphs[0].texture,
		AssetCatalog.load_sprite("obj/b_number/frame-029"))
	for index in range(1, number.digits.glyphs.size()):
		assert_false(number.digits.glyphs[index].visible)
	number.animation_player.advance(0.05)
	assert_eq(number.digits.glyphs[0].modulate.a, 1.0)


func test_glyph_component_uses_continuous_staggered_motion() -> void:
	var number: Control = NumberScene.instantiate()
	add_child_autofree(number)
	for kind: StringName in [&"damage", &"critical", &"heal", &"miss"]:
		number.present(Vector2.ZERO, 12, kind)
		var glyphs: Array[Sprite2D] = number.digits.glyphs
		var advance := 12
		if kind == &"critical":
			advance = 18
		assert_eq(glyphs[0].position, Vector2(-advance * number.digit_count / 2, -39))
		assert_false(glyphs[1].visible)
		number.animation_player.advance(0.025)
		assert_almost_eq(glyphs[0].position.y, -45.5, 0.001,
			"帧间位置连续变化，不再取整数帧的上升表")
		number.animation_player.advance(0.05)
		assert_true(glyphs[1].visible)
		assert_almost_eq(glyphs[1].position.y, -45.5, 0.001)
		assert_almost_eq(glyphs[1].modulate.a, 0.5, 0.001,
			"后续字形也各自平滑淡入，而不是突然出现")
