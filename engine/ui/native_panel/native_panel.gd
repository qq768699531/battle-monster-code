@tool
extends "res://engine/ui/pixel_border/pixel_border.gd"
## 通用像素面板：多层描边由 border_colors 表达，内层填充 bg_color。

# 非空时逐层替代 border_color，层数即数组长度（如对话框的黑·黑·灰三层描边）。
@export var border_colors: PackedColorArray = []:
	set(value):
		border_colors = value
		queue_redraw()


func _init() -> void:
	bg_color = Color("#0E1B2F")


func _ring_color(inset: int) -> Color:
	if not border_colors.is_empty():
		return border_colors[inset]
	return border_color


func _background_inset() -> int:
	if not border_colors.is_empty():
		return border_colors.size()
	return border_width
