extends "res://engine/ui/icon_detail_row/icon_detail_row.gd"
## Detail row whose trailing column contains two icons instead of a numeric value.

@onready var _result: TextureRect = $ResultIcon
@onready var _result_label: Control = $ResultLabel


func present_result(values: Array[String], detail: String, mode: Texture2D,
		result: Texture2D, result_text: String, selected: bool) -> void:
	present_details(values, detail, selected)
	_icons[3].texture = mode
	_result.texture = result
	_result.visible = result != null
	_result_label.text = result_text
	_result_label.visible = result == null
