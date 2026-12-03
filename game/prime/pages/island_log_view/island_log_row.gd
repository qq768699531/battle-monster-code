extends Control
## 未知岛 - 访问记录的一行（原生 `Online_Unknown_Log_DrawItem@0x5CF80`）。
##
## 原生一行从左到右：头像格 + 等级（2 位补零）、时钟图标 + `%02d/%02d` 与
## `%02d:%02d:%02d`（同一右端 x=81）、账号格与账号名、计数图标 + 一个整数（右端 x=199）。
## 时间戳是 Unix 秒，原生用 `localtime` 拆成月／日与时:分:秒。
## 头像／时钟／电话／计数四个 `ui_battle` 图标靠 19 项宽度表在图集里取片，宽度表不在快照里，
## 所以这里只画数值与账号名，槽位与原生一致。

## 行边框：选中 0x06CAE9，未选中 0x196485（与喜欢列表同一套）。
const SELECTED_COLOR := Color(0.0235294, 0.792157, 0.913725)
const NORMAL_COLOR := Color(0.0980392, 0.392157, 0.521569)

const IslandId = preload("res://game/prime/network/island_id/island_id.gd")

@onready var _frame: Control = $Frame
@onready var _level: Control = $Level
@onready var _date: Control = $Date
@onready var _clock: Control = $Clock
@onready var _identity: Control = $Identity
@onready var _visits: Control = $Visits


## `entry` 是一条访问记录：id／display_name／level／visits／my_visits／at（Unix 秒）。
func present(entry: Dictionary, selected: bool) -> void:
	_frame.border_color = SELECTED_COLOR if selected else NORMAL_COLOR
	_level.text = "%02d" % maxi(0, int(entry.get("level", 0)))
	_identity.text = IslandId.masked(str(entry.get("id", "")))
	_visits.text = _number(entry.get("visits", -1))
	var moment := _moment(entry.get("at", 0))
	_date.text = "%02d/%02d" % [int(moment[1]), int(moment[2])]
	_clock.text = "%02d:%02d:%02d" % [int(moment[3]), int(moment[4]), int(moment[5])]


## Unix 秒 → 本地时区的 [年, 月, 日, 时, 分, 秒]；`Time.get_datetime_dict_from_unix_time`
## 给的是 UTC，所以先补上系统时区偏移（原生用的是 `localtime`）。
static func _moment(timestamp: Variant) -> Array:
	var seconds := int(timestamp) if timestamp is int and int(timestamp) > 0 else 0
	var offset: int = Time.get_time_zone_from_system().bias * 60
	var moment := Time.get_datetime_dict_from_unix_time(seconds + offset)
	return [int(moment.year), int(moment.month), int(moment.day), int(moment.hour),
		int(moment.minute), int(moment.second)]


static func _number(value: Variant) -> String:
	return str(int(value)) if value is int and int(value) >= 0 else "--"
