extends Button
## 列表行按钮：118×20、1px 切角填充，只保留内缩 1px 的内框。

const BORDER := Color("#196485")
const SELECTED_BORDER := Color("#7ad0fa")

@onready var _border: Panel = $Border
@onready var _label: Control = $Label


func present(text: String, selected: bool) -> void:
	_label.text = text
	_label.color = Color.WHITE if selected else BORDER
	_border.modulate = SELECTED_BORDER if selected else BORDER
