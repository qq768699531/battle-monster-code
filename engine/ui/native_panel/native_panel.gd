@tool
extends "res://engine/ui/pixel_border/pixel_border.gd"
## 通用像素面板：多层描边由 border_colors 表达，内层填充 bg_color。

# 非空时逐层替代 border_color，层数即数组长度（如对话框的黑·黑·灰三层描边）。
@export var border_colors: PackedColorArray = []:
	set(value):
		border_colors = value
		_refresh_background()
		queue_redraw()


func _init() -> void:
	bg_color = Color("#0E1B2F")


func _draw() -> void:
	var rect := Rect2i(Vector2i.ZERO, Vector2i(size))
	var rings := border_width
	if not border_colors.is_empty():
		rings = border_colors.size()
	for inset in range(rings):
		var ring_rect := Rect2i(Vector2i(inset, inset), rect.size - Vector2i(2 * inset, 2 * inset))
		var color := border_color
		if not border_colors.is_empty():
			color = border_colors[inset]
		draw_outline(ring_rect, color, 1)


func _background_inset() -> int:
	if not border_colors.is_empty():
		return border_colors.size()
	return border_width
