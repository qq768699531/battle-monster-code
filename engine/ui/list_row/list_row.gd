@tool
extends Button
## 列表型窗口的行按钮：通用件。
##
## 宽高由 `row_width`／`row_height` 参数给出，选中态只换边框和字色：
## 边框取设置页单行（`settings_row` 的 `Panel`）的样式——`native_panel`、2px 描边、
## 选中 `#7AD0FA`、常态 `#195573`；`caption` 为空时只画边框（设置页那种把内容放在行外的用法）。
##
## 可配置边框颜色和选中外框，供不同列表复用；空文字时行内容由页面组合。

const BORDER := Color("#195573")
const SELECTED_BORDER := Color("#7AD0FA")

@export var row_width := 118:
	set(value):
		row_width = value
		_apply()
@export var row_height := 20:
	set(value):
		row_height = value
		_apply()
@export var caption := "":
	set(value):
		caption = value
		_refresh()
@export var selected := false:
	set(value):
		selected = value
		_refresh()
## 常态／选中态的边框粗细：设置行与选项行都是 2；存档格常态 1、选中 2。
@export var idle_border_width := 2:
	set(value):
		idle_border_width = value
		_refresh()
@export var selected_border_width := 2:
	set(value):
		selected_border_width = value
		_refresh()
@export var idle_border_color := BORDER:
	set(value):
		idle_border_color = value
		_refresh()
@export var selected_border_color := SELECTED_BORDER:
	set(value):
		selected_border_color = value
		_refresh()
@export var selected_outer_border := false:
	set(value):
		selected_outer_border = value
		_refresh()
@export var background_color := Color("#0E1B2F"):
	set(value):
		background_color = value
		_refresh()
@export var selected_background := Color("#0E1B2F"):
	set(value):
		selected_background = value
		_refresh()


func _ready() -> void:
	_apply()
	_refresh()


## 列表行的唯一入口：文字 + 是否选中。文字为空时只画边框。
func present(text: String, is_selected: bool) -> void:
	caption = text
	selected = is_selected


func _apply() -> void:
	custom_minimum_size = Vector2(row_width, row_height)
	# 挂在 Control 下由锚点／偏移决定尺寸；挂在 Node2D 下才按参数撑开。
	if get_parent() != null and not get_parent() is Control:
		size = Vector2(row_width, row_height)
	_refresh()


func _refresh() -> void:
	var label := get_node_or_null("Label") as Control
	if label != null:
		label.text = caption
		label.visible = not caption.is_empty()
		if selected:
			label.color = Color.WHITE
		else:
			label.color = idle_border_color
	var panel := get_node_or_null("Panel") as Control
	if panel != null:
		if selected:
			panel.border_width = selected_border_width
			panel.border_color = selected_border_color
			panel.background_color = selected_background
		else:
			panel.border_width = idle_border_width
			panel.border_color = idle_border_color
			panel.background_color = background_color
	var outer_border := get_node_or_null("OuterBorder") as Control
	if outer_border != null:
		outer_border.visible = selected and selected_outer_border
		outer_border.border_color = selected_border_color
