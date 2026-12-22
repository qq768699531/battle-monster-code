extends Control
## 物品栏外框统一显示当前数量与容量，右侧金币栏可由页面开关。

@export var show_right_content := true:
	set(value):
		show_right_content = value
		if is_node_ready():
			_right_content.visible = value

@onready var _count: Control = $Count
@onready var _right_content: CurrencyAmount = $Money


func _ready() -> void:
	_count.present("0/0")
	_right_content.visible = show_right_content


func present_count(current: int, maximum: int) -> void:
	_count.present("%d/%d" % [current, maximum])


func present_balance(value: Variant) -> void:
	_right_content.present_balance(value)
