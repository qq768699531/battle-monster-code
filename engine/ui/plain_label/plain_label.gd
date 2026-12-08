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
	var cursor_x := at.x
	for index in range(text.length()):
		var character := text[index]
		var codepoint := character.unicode_at(0)
		var glyph_at := Vector2(cursor_x, at.y)
		if outlined:
			draw_char_outline(font, glyph_at, character, font_size, 1, Color.BLACK)
		draw_char(font, glyph_at, character, font_size, color)
		cursor_x += font.get_char_size(codepoint, font_size).x
