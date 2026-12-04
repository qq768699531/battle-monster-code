extends Control
## Three icon/atlas-number columns. Column backgrounds and number alignment belong to the scene.

@onready var _frame: Control = $Frame
@onready var _icons: Array[TextureRect] = [$FirstIcon, $SecondIcon, $ThirdIcon]
@onready var _values: Array[Control] = [$FirstValue, $SecondValue, $ThirdValue]
@onready var identity_label: Control = $Identity


func set_icons(icons: Array[Texture2D]) -> void:
	for index in _icons.size():
		_icons[index].texture = icons[index]


func present(values: Array[String], selected: bool) -> void:
	set_identity("")
	_frame.selected = selected
	for index in _values.size():
		_values[index].present(values[index])


func set_identity(text: String) -> void:
	identity_label.text = text
	identity_label.visible = not text.is_empty()
	_icons[2].visible = text.is_empty()
	_values[2].visible = text.is_empty()
