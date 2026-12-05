extends "res://engine/ui/icon_detail_row/icon_detail_row.gd"
## Detail row whose trailing column contains two icons instead of a numeric value.

@onready var _result: TextureRect = $ResultIcon


func present_result(values: Array[String], detail: String, mode: Texture2D,
		result: Texture2D, selected: bool) -> void:
	present_details(values, detail, selected)
	_icons[3].texture = mode
	_result.texture = result
	_result.visible = result != null
