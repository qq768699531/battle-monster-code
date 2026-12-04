extends "res://engine/ui/icon_value_row/icon_value_row.gd"
## Four-column icon/number row with a second value beside the second heading.

@onready var _detail: Control = $DetailValue


func present_details(values: Array[String], detail: String, selected: bool) -> void:
	present(values, selected)
	_detail.present(detail)
