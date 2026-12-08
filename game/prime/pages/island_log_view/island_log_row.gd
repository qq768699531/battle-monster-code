extends Control
## 未知岛 - 访问记录的一行（原生 `Online_Unknown_Log_DrawItem@0x5CF80`）。
##
## 原生一行从左到右：LV、DATE（月／日与时分秒）、PHONE、EXP 图标及数字。
## 时间戳是 Unix 秒，原生用 `localtime` 拆成月／日与时:分:秒。
## 布局与数字绘制归通用 icon_detail_row；此处只绑定本地服务记录。
## 最后一列沿用本地服务的 visits 字段，不据 EXP 图标推断原生记录字段的含义。

const IslandId = preload("res://game/prime/network/island_id/island_id.gd")

@export var icons: Array[Texture2D]
@onready var row: Control = $Row


func _ready() -> void:
	row.set_icons(icons)


## `entry` 是一条访问记录：id／display_name／level／visits／my_visits／at（Unix 秒）。
func present(entry: Dictionary, selected: bool) -> void:
	var moment := _moment(entry.get("at", 0))
	var values: Array[String] = [
		"%02d" % maxi(0, int(entry.get("level", 0))),
		"%02d:%02d:%02d" % [int(moment[3]), int(moment[4]), int(moment[5])],
		IslandId.masked(str(entry.get("id", ""))),
		_number(entry.get("visits", -1)),
	]
	row.present_details(values, "%02d/%02d" % [int(moment[1]), int(moment[2])], selected)


## Unix 秒 → 本地时区的 [年, 月, 日, 时, 分, 秒]；`Time.get_datetime_dict_from_unix_time`
## 给的是 UTC，所以先补上系统时区偏移（原生用的是 `localtime`）。
static func _moment(timestamp: Variant) -> Array:
	var seconds := 0
	if timestamp is int and int(timestamp) > 0:
		seconds = int(timestamp)
	var offset: int = Time.get_time_zone_from_system().bias * 60
	var moment := Time.get_datetime_dict_from_unix_time(seconds + offset)
	return [int(moment.year), int(moment.month), int(moment.day), int(moment.hour),
		int(moment.minute), int(moment.second)]


static func _number(value: Variant) -> String:
	if value is int and int(value) >= 0:
		return str(int(value))
	return "--"
