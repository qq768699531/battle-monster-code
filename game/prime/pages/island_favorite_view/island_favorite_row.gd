extends Control
## 未知岛 - 喜欢列表的一行（原生 `Online_Unknown_Favorite_DrawItem@0x5C821`）。
##
## 原生这一行从左到右是：等级底板（+32 的经验点数经 `Param_stdSET` 折算的等级，两位补零）、
## 账号名，然后两个计数：`+40`（My访问次数）右端 x=150、`+36`（总访问次数）右端 x=195。
## 三个数字前面各有一个 `ui_battle` 图标（id 2／9／14），那套图标靠 19 项宽度表在图集里取片，
## 宽度表不在反编译快照里，所以这里只画数值与账号名，槽位与原生一致。

## 行边框：选中 0x06CAE9（原生选中态两层描边），未选中 0x196485。
const SELECTED_COLOR := Color(0.0235294, 0.792157, 0.913725)
const NORMAL_COLOR := Color(0.0980392, 0.392157, 0.521569)

const IslandId = preload("res://game/prime/network/island_id/island_id.gd")

@onready var _frame: Control = $Frame
@onready var _level: Control = $Level
@onready var _identity: Control = $Identity
@onready var _visits: Control = $Visits
@onready var _total_visits: Control = $TotalVisits


## `entry` 是本地服务的一条喜欢记录（id／display_name／level／visits／my_visits）。
func present(entry: Dictionary, selected: bool) -> void:
	_frame.border_color = SELECTED_COLOR if selected else NORMAL_COLOR
	_level.text = "%02d" % maxi(0, int(entry.get("level", 0)))
	_identity.text = IslandId.masked(str(entry.get("id", "")))
	_visits.text = _number(entry.get("my_visits", -1))
	_total_visits.text = _number(entry.get("visits", -1))


static func _number(value: Variant) -> String:
	return str(int(value)) if value is int and int(value) >= 0 else "--"
