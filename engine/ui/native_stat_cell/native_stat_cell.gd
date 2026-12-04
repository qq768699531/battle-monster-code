extends Control

## 战斗数值格组件：数值 + 单位文字。由 `battle_stat_row` 通过方法配置，
## 页面不再往实例内部加 `Number`/`Unit`。

@onready var number: Control = $Number
@onready var unit: Control = $Unit


func set_value(text: String) -> void:
	number.text = text


func set_unit(text: String, color := Color("#94dd61")) -> void:
	unit.text = text
	unit.color = color
	unit.visible = not text.is_empty()


## 数字区宽度由行组件按需要调（排名行要放四位数）；不改 `Number` 内部布局。
func set_number_width(width: float) -> void:
	number.offset_right = width
