extends Control
## 战斗数值行组合件。

@export var heading_id := 0
@export var left_key := ""
@export var right_key := ""
## 单位取原生 DrawInfo 的消息 252／254／255；排名右列没有单位。
@export var left_unit_id := Msg.Id.BATTLE_ZONE_WIN_UNIT
@export var right_unit_id := Msg.Id.BATTLE_ZONE_LOSS_UNIT
@export var right_number_width := 0.0

@onready var heading: Control = $Heading
@onready var left_cell: Control = $Left
@onready var right_cell: Control = $Right


func _ready() -> void:
	if right_number_width > 0.0:
		right_cell.set_number_width(right_number_width)


func configure_units(units: Dictionary) -> void:
	left_cell.set_unit(units[left_unit_id])
	var unit: Variant = ""
	if right_unit_id != 0:
		unit = units[right_unit_id]
	right_cell.set_unit(unit, Color("#fdc217"))


func present(headings: Dictionary, stats: Dictionary) -> void:
	heading.set_line(headings[heading_id])
	var left_value: Variant = stats.get(left_key)
	var right_value: Variant = stats.get(right_key)
	left_cell.set_value(_value_text(left_value))
	right_cell.set_value(_value_text(right_value))


func _value_text(value: Variant) -> String:
	if value == null:
		return "--"
	return str(value)
