extends Node2D
## 原生 EFC_mainTouchDRAW 的数字面板：圆键与 30×30 命中区共用中心坐标。

signal digit_pressed(digit: int)

@export var interactive := false

const BUTTON = preload("res://engine/ui/touch_button/touch_button.tscn")
const SHEET = preload("res://engine/ui/touch_button/touch_button.webp")
const DIGITS = preload("res://engine/input/virtual_number_pad.gd").DIGITS
const ICONS := [
	Rect2(185, 74, 16, 18), Rect2(0, 111, 8, 18), Rect2(37, 111, 16, 18),
	Rect2(74, 111, 16, 18), Rect2(111, 111, 16, 18), Rect2(148, 111, 16, 18),
	Rect2(185, 111, 16, 18), Rect2(0, 148, 16, 18), Rect2(37, 148, 16, 18),
	Rect2(74, 148, 16, 18),
]

var _buttons: Array[Control] = []


static func digit_rects(height: int = 240) -> Array[Rect2i]:
	var result: Array[Rect2i] = []
	for index in range(DIGITS.size()):
		var center: Vector2i
		if index == 9:
			center = Vector2i(50, height - 64)
		else:
			center = Vector2i(17 + (index % 3) * 33, height - 163 + int(index / 3) * 33)
		result.append(Rect2i(center - Vector2i(15, 15), Vector2i(30, 30)))
	return result


func _ready() -> void:
	var rects := digit_rects()
	for index in range(DIGITS.size()):
		var digit: int = DIGITS[index]
		var icon := AtlasTexture.new()
		icon.atlas = SHEET
		icon.region = ICONS[digit]
		var button := BUTTON.instantiate() as Control
		button.mouse_filter = Control.MOUSE_FILTER_IGNORE
		button.icon_texture = icon
		button.icon_offset = -icon.region.size / 2.0
		if interactive:
			var hit := Control.new()
			hit.position = Vector2(rects[index].position)
			hit.size = Vector2(rects[index].size)
			hit.mouse_filter = Control.MOUSE_FILTER_STOP
			hit.gui_input.connect(_digit_input.bind(digit))
			add_child(hit)
			button.position = Vector2(-5, -5)
			hit.add_child(button)
		else:
			button.position = Vector2(rects[index].position) - Vector2(5, 5)
			add_child(button)
		_buttons.append(button)


func _digit_input(event: InputEvent, digit: int) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and \
			event.device != InputEvent.DEVICE_ID_EMULATION and event.pressed:
		digit_pressed.emit(digit)
	elif event is InputEventScreenTouch and event.pressed and not event.canceled:
		digit_pressed.emit(digit)


func set_cursor(index: int, active: bool, pressed_digit := -1, held := false) -> void:
	for button_index in range(_buttons.size()):
		var pressed: bool = active and (DIGITS[button_index] == pressed_digit or
			(held and button_index == index))
		_buttons[button_index].set_bright(active and button_index == index and not pressed)
		_buttons[button_index].set_pressed(pressed)
