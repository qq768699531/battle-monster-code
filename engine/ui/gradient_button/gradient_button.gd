@tool
extends Button
## 可变宽高的渐变按钮：默认尺寸与列表按钮一致，边框按固定像素绘制。

const NativeLabel = preload("res://engine/ui/native_label/native_label.gd")

@export var button_size: Vector2 = Vector2(49, 22):
	set(value):
		button_size = value
		if is_node_ready():
			_apply_size()
@export var caption: String = "":
	set(value):
		caption = value
		if is_node_ready():
			_caption.text = caption
@export var selected_fill: GradientTexture2D
@export var normal_fill: GradientTexture2D

@onready var _caption: NativeLabel = $Caption


func _ready() -> void:
	_apply_size()
	_caption.text = caption


func set_selected(value: bool) -> void:
	set_pressed_no_signal(value)
	queue_redraw()


func _apply_size() -> void:
	custom_minimum_size = button_size
	size = button_size


func _draw() -> void:
	var width: float = size.x
	var height: float = size.y
	if width <= 0.0 or height <= 0.0:
		return
	var top: Color = Color8(210, 210, 210)
	var bottom: Color = Color8(157, 157, 157)
	var bottom_edge: Color = Color8(162, 162, 162)
	var inner_top: Color = Color8(141, 141, 141)
	var inner_bottom: Color = Color8(98, 98, 98)
	var fill: GradientTexture2D = normal_fill
	if button_pressed:
		top = Color8(165, 224, 255)
		bottom = Color8(109, 149, 206)
		bottom_edge = Color8(116, 154, 209)
		inner_top = Color8(87, 129, 195)
		inner_bottom = Color8(38, 79, 158)
		fill = selected_fill
	if width < 6.0 or height < 6.0:
		draw_rect(Rect2(Vector2.ZERO, size), top)
		return
	var half: float = floorf(height / 2.0)
	draw_rect(Rect2(1, 0, width - 2, 1), top)
	draw_rect(Rect2(0, 1, width, half - 1), top)
	draw_rect(Rect2(0, half, width, height - half - 2), bottom)
	draw_rect(Rect2(0, height - 2, width, 1), bottom_edge)
	draw_rect(Rect2(1, height - 1, width - 2, 1), bottom_edge)
	draw_rect(Rect2(2, 2, width - 4, half - 2), inner_top)
	draw_rect(Rect2(2, half, width - 4, height - half - 2), inner_bottom)
	draw_texture_rect(fill, Rect2(3, 3, width - 6, height - 6), false)
