extends Control
## 战斗数值行组合件。

@export var heading_id := 0
@export var left_key := ""
@export var right_key := ""
## 单位与右列数字区宽度：页面在行根节点声明（排名行要「位」与更宽的数字区）。
@export var left_unit := ""
@export var right_unit := ""
@export var right_number_width := 0.0


func _ready() -> void:
	$Left.set_unit(left_unit)
	$Right.set_unit(right_unit)
	if right_number_width > 0.0:
		$Right.set_number_width(right_number_width)


func present(headings: Dictionary, stats: Dictionary) -> void:
	get_node("Heading").set_line(headings[heading_id])
	for column in ["Left", "Right"]:
		var value: Variant = stats.get(left_key if column == "Left" else right_key)
		get_node(column).set_value("--" if value == null else str(value))
