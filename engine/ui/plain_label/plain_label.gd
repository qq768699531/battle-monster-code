@tool
extends Control
## 单行文字（不逐字形排版的简化版）。

const TextLayout = preload("res://engine/ui/native_text_layout/native_text_layout.gd")
const UI_THEME = preload("res://engine/ui/native_label/ui_theme.tres")
@export var text := "":
	set(value):
		text = value
		queue_redraw()
@export var color := Color.WHITE:
	set(value):
		color = value
		queue_redraw()
@export var anchor := 0:
	set(value):
		anchor = value
		queue_redraw()
@export var outlined := false:
	set(value):
		outlined = value
		queue_redraw()


func _draw() -> void:
	var font: Font = UI_THEME.default_font
	var font_size: int = UI_THEME.default_font_size
	var at := TextLayout.single_line_position(
		font, text, Vector2.ZERO, anchor, font_size, TextLayout.TEXT_CELL_HEIGHT)
	if outlined:
		draw_string_outline(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1,
			font_size, 1, Color.BLACK)
	draw_string(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, color)
