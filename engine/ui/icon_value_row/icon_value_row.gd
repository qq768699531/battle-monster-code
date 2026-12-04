extends Control
## Four-column list row with sprite headings and atlas-number values.

@onready var _frame: Control = $Frame
@onready var _icons: Array[TextureRect] = [$LevelIcon, $IdentityIcon, $FirstIcon, $SecondIcon]
@onready var _values: Array[Control] = [$LevelValue, $IdentityValue, $FirstValue, $SecondValue]


func set_icons(icons: Array[Texture2D]) -> void:
	for index in _icons.size():
		_icons[index].texture = icons[index]


func present(values: Array[String], selected: bool) -> void:
	_frame.selected = selected
	for index in _values.size():
		_values[index].present(values[index])
