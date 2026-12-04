extends CanvasLayer
## Only the most recently used input device controls visibility.

@onready var _label: Label = $Bar/Label
@onready var _bar: Control = $Bar

var _using_gamepad := false


func observe(event: InputEvent) -> void:
	if event is InputEventJoypadButton and event.pressed:
		_using_gamepad = true
	elif (event is InputEventKey or event is InputEventMouseButton or
			event is InputEventScreenTouch) and event.pressed:
		_using_gamepad = false
	_bar.visible = _using_gamepad


func present(text: String) -> void:
	if _label.text != text:
		_label.text = text
