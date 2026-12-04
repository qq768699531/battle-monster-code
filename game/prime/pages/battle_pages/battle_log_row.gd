extends Control
## Online_Basic_DrawLogData: rank, local date/time, masked identity and mode/result.
## Legacy local records without a rank/identity/date retain placeholders, not invented history.

const BattlePages = preload("res://game/prime/pages/battle_pages/battle_pages.gd")
const Runtime = preload("res://game/prime/title/battle_zone_runtime/battle_zone_runtime.gd")

@export var icons: Array[Texture2D]
@export var ranked_icon: Texture2D
@export var friendly_icon: Texture2D
@export var loss_icon: Texture2D
@onready var _row: Control = $Row


func _ready() -> void:
	_row.set_icons(icons)


func present(entry: Dictionary, selected: bool) -> void:
	var values := BattlePages.score_values(entry)
	var date := "--/--"
	var clock := "--:--:--"
	var timestamp: Variant = Runtime._battle_integer(entry.get("at"))
	if timestamp != null and timestamp > 0:
		var offset: int = Time.get_time_zone_from_system().bias * 60
		var moment := Time.get_datetime_dict_from_unix_time(timestamp + offset)
		date = "%02d/%02d" % [moment.month, moment.day]
		clock = "%02d:%02d:%02d" % [moment.hour, moment.minute, moment.second]
	var result: String = entry.get("result", "")
	var mode: String = entry.get("mode", "")
	var record_values: Array[String] = [values[0], clock, values[2], ""]
	_row.present_result(record_values, date,
		friendly_icon if mode == "friendly" else ranked_icon,
		loss_icon if result == "loss" else null,
		{"win": "WIN", "draw": "DRAW"}.get(result, "--"), selected)
