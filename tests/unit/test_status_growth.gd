extends "res://tests/unit/gut_case.gd"

const StatusGrowthScene = preload("res://game/menu/status/status_growth/status_growth.tscn")
const PixelBorderScript = preload("res://engine/ui/pixel_border/pixel_border.gd")


func test_experience_fill_keeps_its_width_inside_shared_pixel_border() -> void:
	var growth: Control = StatusGrowthScene.instantiate()
	add_child_autofree(growth)
	growth.set_fill(27.5)
	var fill: ColorRect = growth.find_child("Fill", false, false)
	assert_eq(fill.position, Vector2(18, 5))
	assert_eq(fill.size, Vector2(27.5, 3))
	var bar: Control = growth.find_child("Bar", false, false)
	var border: Control = bar.find_child("InsetPixelBorder", false, false)
	assert_eq(border.get_script(), PixelBorderScript)
	assert_eq(bar.position, Vector2(16, 3))
	assert_eq(bar.size, Vector2(59, 7))
	assert_eq(border.get("bg_color"), Color(0.027451, 0.0588235, 0.105882, 1))
	assert_eq(border.get("border_color"), Color(0.0980392, 0.392157, 0.521569, 1))
	assert_false(border.get("inset_corners"), "经验条使用不内缩角的共享 PixelBorder")
