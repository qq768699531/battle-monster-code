extends "res://tests/unit/gut_case.gd"


func test_fixed_view_size() -> void:
	assert_eq(ViewLayout.design_size(), Vector2(400, 240))
	assert_eq(ViewLayout.logical_size(), ViewLayout.design_size())
	assert_eq(get_window().content_scale_aspect, Window.CONTENT_SCALE_ASPECT_KEEP)


func test_positioning_preserves_alignment_parameters() -> void:
	var rect := Rect2(10, 20, 600, 360)
	assert_eq(ViewLayout.aligned_offset(rect, Vector2(0, 0)), Vector2(10, 20))
	assert_eq(ViewLayout.aligned_offset(rect, Vector2(0.5, 0.5)), Vector2(110, 80))
	assert_eq(ViewLayout.corner_offset(rect, Vector2(300, 180)), Vector2(210, 140))
	assert_eq(ViewLayout.corner_offset(rect, Vector2(100, 50)), Vector2(10, 20))


func test_coordinate_conversion() -> void:
	var content := Node2D.new()
	content.position = Vector2(5, 6)
	add_child_autofree(content)
	var child := Node2D.new()
	child.position = Vector2(12, 34)
	content.add_child(child)
	var point := Vector2(25, 30)
	var viewport_point := ViewLayout.local_to_viewport(child, point)
	assert_eq(ViewLayout.viewport_to_local(child, viewport_point), point)
	assert_eq(ViewLayout.visible_rect_in(content).size, ViewLayout.logical_size())
