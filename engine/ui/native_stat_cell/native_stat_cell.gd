extends Control

## 战斗数值格组件：数值 + 单位文字。由 `battle_stat_row` 通过方法配置，
## 页面不再往实例内部加 `Number`/`Unit`。


func set_value(text: String) -> void:
	$Number.text = text


func set_unit(text: String) -> void:
	$Unit.text = text
