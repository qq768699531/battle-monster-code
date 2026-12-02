extends Control
## 原生标题文字（带标题配色 shader）。

const Layout = preload("res://game/prime/ui/layout/layout.gd")
const TextLayout = preload("res://engine/ui/native_text_layout/native_text_layout.gd")
var text := "":
	set(value):
		text = value
		queue_redraw()


func _draw() -> void:
	draw_string(Layout.UI_FONT, TextLayout.single_line_position(
		Layout.UI_FONT, text, Vector2.ZERO, 17, Layout.FONT_SIZE, Layout.TEXT_CELL_HEIGHT),
		text, HORIZONTAL_ALIGNMENT_LEFT, -1, Layout.FONT_SIZE, Color.WHITE)
