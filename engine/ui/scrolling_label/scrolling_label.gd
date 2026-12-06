extends Control
## 原生彩色单行文字；超出裁剪宽度时由 ScrollText 的动画时钟循环滚动。

const TextLayout = preload("res://engine/ui/native_text_layout/native_text_layout.gd")
const UI_THEME = preload("res://engine/ui/native_label/ui_theme.tres")

@export var default_color := Color.WHITE:
	set(value):
		if default_color == value:
			return
		default_color = value
		if is_node_ready():
			line = {}
			present(text)
@export var scroll_gap := 20.0:
	set(value):
		if scroll_gap == value:
			return
		scroll_gap = value
		if is_node_ready():
			_configure_scroll()

var text := ""
var line: Dictionary = {}
@onready var text_view: Control = $Text
@onready var repeat_view: Control = $Repeat
@onready var scroll: Node2D = $Scroll


func present(value: String) -> void:
	if value == text and not line.is_empty():
		return
	var layout: Dictionary = {}
	var error := ""
	if value.contains("\n") or value.contains("\r"):
		error = "自动滚动文字只支持单行"
	else:
		layout = TextLayout.layout(value, UI_THEME.default_font, UI_THEME.default_font_size,
			0.0, false, default_color)
		error = layout.error
	if not error.is_empty():
		push_error(error)
		text = value
		line = {}
		for label: Control in [text_view, repeat_view]:
			label.text = ""
			label.set_line({})
		scroll.configure(text_view, repeat_view, 0.0, size.x, scroll_gap)
		return
	text = value
	line = layout.lines[0]
	for label: Control in [text_view, repeat_view]:
		label.text = value
		label.set_line(line)
	_configure_scroll()


func _configure_scroll() -> void:
	if not is_node_ready() or line.is_empty():
		return
	scroll.configure(text_view, repeat_view, float(line.width), size.x, scroll_gap)
