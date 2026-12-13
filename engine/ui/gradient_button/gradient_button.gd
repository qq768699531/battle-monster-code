@tool
extends Button
## 可变宽高的渐变按钮：边框按固定像素绘制，内部渐变随控件尺寸铺满。

@export var selected_border: StyleBoxFlat
@export var normal_border: StyleBoxFlat
@export var selected_fill: GradientTexture2D
@export var normal_fill: GradientTexture2D

@onready var _border: Panel = $Border
@onready var _fill: TextureRect = $Fill


func _ready() -> void:
	_apply_selection(button_pressed)


func set_selected(value: bool) -> void:
	set_pressed_no_signal(value)
	_apply_selection(value)


func _on_toggled(value: bool) -> void:
	_apply_selection(value)


func _apply_selection(value: bool) -> void:
	if not is_node_ready():
		return
	if value:
		_border.add_theme_stylebox_override("panel", selected_border)
		_fill.texture = selected_fill
	else:
		_border.add_theme_stylebox_override("panel", normal_border)
		_fill.texture = normal_fill
