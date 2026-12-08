class_name CurrencyAmount
extends Panel
## 金币数量通用控件：蓝色底板 + 左侧金币图标 + 右侧数字。
##
## 页面只声明 `length`／`height` 和位置，不再自己算图标/数字的 offset；图标固定左对齐、
## 数字固定右对齐，两者都按控件高度内部垂直居中。
##
## 金额只有两种形态，页面不要再去摸 `Number`／`Unknown` 子节点：
## - `present(value)`：确定金额（商店价格、费用）——小号数字，按原生的三位分组写法；
## - `present_balance(value)`：金币总量——`value` 为空表示存档没记余额，改画 `Unknown` 的 `--` 占位。

const AtlasNumber = preload("res://engine/ui/atlas_number/atlas_number.gd")

## 余额缺失时的占位与提示（道具页／战斗背包／装备页原本各写一份）。
const UNKNOWN_TEXT := "--"
const UNKNOWN_TOOLTIP := "当前进度未记录金币余额"
## 原生金币数字按三位用 `.` 分组（`1234567` → `1.234.567`）。
const GROUP_SIZE := 3
const GROUP_SEPARATOR := "."

@export var length := 92.0:
	set(value):
		length = value
		if is_node_ready():
			_apply_layout()
@export var height := 7.0:
	set(value):
		height = value
		if is_node_ready():
			_apply_layout()
## 图标贴图与两处像素微调：页面在根节点声明自己的图标／对齐，不写 `Icon`／`Number` 内部节点。
@export var icon_texture: Texture2D:
	set(value):
		icon_texture = value
		if is_node_ready():
			_icon.texture = value
@export var icon_offset := Vector2i.ZERO:
	set(value):
		icon_offset = value
		if is_node_ready():
			_apply_layout()
@export var number_offset := Vector2i.ZERO:
	set(value):
		number_offset = value
		if is_node_ready():
			_apply_layout()

@onready var _icon: TextureRect = $Icon
@onready var _number: AtlasNumber = $Number
@onready var _unknown: AtlasNumber = $Unknown


func _ready() -> void:
	if icon_texture != null:
		_icon.texture = icon_texture
	_apply_layout()


func _apply_layout() -> void:
	size = Vector2(length, height)
	_icon.position = Vector2(3.0, floorf((height - _icon.size.y) * 0.5)) + Vector2(icon_offset)
	_number.position = Vector2(10.0, floorf((height - _number.size.y) * 0.5)) + Vector2(number_offset)
	_number.size = Vector2(maxf(0.0, length - 13.0), _number.size.y)


## 已知金额：只画小号数字。
func present(value: int) -> void:
	_number.visible = true
	_unknown.visible = false
	_number.present(grouped(value))


## 金币总量：`value` 为空（或不是数值）表示存档没有余额，画 `--` 占位。
func present_balance(value: Variant) -> void:
	var known: bool = value is int or value is float
	_number.visible = known
	_unknown.visible = not known
	tooltip_text = UNKNOWN_TOOLTIP
	if known:
		tooltip_text = ""
		_number.present(grouped(int(value)))
	else:
		_unknown.present(UNKNOWN_TEXT)


## 原生金币数字的三位分组写法（`1234567` → `1.234.567`）。
static func grouped(value: int) -> String:
	var digits := str(absi(value))
	var groups := PackedStringArray()
	while digits.length() > GROUP_SIZE:
		groups.insert(0, digits.right(GROUP_SIZE))
		digits = digits.left(digits.length() - GROUP_SIZE)
	groups.insert(0, digits)
	var sign := ""
	if value < 0:
		sign = "-"
	return sign + GROUP_SEPARATOR.join(groups)
