extends "res://tests/unit/gut_case.gd"

## 左/中/右三个通用页脚组件：枚举只换图标文本，样式不变。

const Left = preload("res://engine/ui/window_footer/footer_left.tscn")
const Right = preload("res://engine/ui/window_footer/footer_right.tscn")
const Middle = preload("res://engine/ui/window_footer/footer_middle.tscn")


func _present(scene: PackedScene, text: int) -> Control:
	var footer: Control = scene.instantiate()
	add_child_autofree(footer)
	assert_true(footer.configure_option(AssetCatalog, text), "页脚素材可载入")
	return footer


func test_left_middle_right_use_glyph_enum() -> void:
	var left := _present(Left, 0)      # OK
	var right := _present(Right, 1)    # BACK
	var middle := _present(Middle, 5)  # MIX
	assert_true(left.get_node("Accept").visible, "左组件用左帧")
	assert_true(right.get_node("Back").visible, "右组件用右帧")
	assert_true(middle.get_node("Middle").visible, "中组件用中帧")
	for footer in [left, right, middle]:
		var variant: Node2D = footer.get_node(
			"Accept" if footer == left else "Back" if footer == right else "Middle")
		assert_true(variant.get_node("Icon").texture != null, "枚举图标已设置")
	assert_eq(middle.get_node("Middle/Frame").texture.get_size(), Vector2(52, 12),
		"中格帧尺寸固定写在场景里")
	var icon := middle.get_node("Middle/Icon") as TextureRect
	assert_eq(icon.stretch_mode, TextureRect.STRETCH_KEEP_CENTERED,
		"MIX 图标固定居中，不拉伸")
	assert_eq(icon.texture.get_size(), Vector2(24, 8), "MIX 图标保持原尺寸")
	assert_eq(icon.size, Vector2(24, 8), "图标矩形按实际字形尺寸计算")


func test_glyphs_remain_centered_when_width_changes() -> void:
	for scene: PackedScene in [Left, Right, Middle]:
		var footer := _present(scene, 6)
		var frames: Array[TextureRect] = [footer.accept_frame, footer.back_frame, footer.middle_frame]
		var icons: Array[TextureRect] = [footer.accept_icon, footer.back_icon, footer.middle_icon]
		var frame := frames[footer.preset_kind]
		var icon := icons[footer.preset_kind]
		for glyph in [6, 5, 0]:
			assert_true(footer.configure_option(AssetCatalog, glyph))
			assert_true(icon.get_rect().get_center().distance_to(frame.get_rect().get_center()) <= 0.5,
				"ENCHANT、MIX 和 OK 均按各自宽度在底框内像素对齐居中")
			assert_true(frame.get_rect().encloses(icon.get_rect()), "字形不越过按钮底框")
