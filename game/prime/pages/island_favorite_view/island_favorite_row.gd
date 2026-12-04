extends Control
## 未知岛 - 喜欢列表的一行（原生 `Online_Unknown_Favorite_DrawItem@0x5C821`）。
##
## 将编号和访问次数绑定到共享的图标／数字行。

const IslandId = preload("res://game/prime/network/island_id/island_id.gd")

@export var icons: Array[Texture2D]
@onready var _row: Control = $Row


func _ready() -> void:
	_row.set_icons(icons)


## `entry` 是本地服务的一条喜欢记录（id／display_name／level／visits／my_visits）。
func present(entry: Dictionary, selected: bool) -> void:
	var values: Array[String] = [
		"%02d" % maxi(0, int(entry.get("level", 0))),
		IslandId.masked(str(entry.get("id", ""))),
		_number(entry.get("my_visits", -1)),
		_number(entry.get("visits", -1)),
	]
	_row.present(values, selected)


static func _number(value: Variant) -> String:
	return str(int(value)) if value is int and int(value) >= 0 else "--"
