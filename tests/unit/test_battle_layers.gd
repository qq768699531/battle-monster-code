extends "res://tests/unit/gut_case.gd"

## 战斗一次性表现层的绘制次序：`field.tscn` 的兄弟顺序就是绘制序。
## - `Effects`／`Hits`（分身、命中迸发）排在 `Actors` 之后：特效要压在精灵之上；
## - `Popups`（伤害数字）还要排在背景 `Foreground`／`Top` 之后：原版数字和战斗对象一同走
##   `Battle_objDraw()`，会被前景／顶层层盖住，这里上提到这两层之上，任何贴图都吃不掉数字。
##
## 文件名的 `zz_probe_blend` 是旧探针留下的（沙箱不允许删除／改名），内容已换成这些次序断言。

const FIELD_SCENE := "res://game/battle/field/field.tscn"


func _sibling_order() -> Dictionary:
	var state: SceneState = (load(FIELD_SCENE) as PackedScene).get_state()
	var order: Dictionary = { }
	for index in range(state.get_node_count()):
		order[String(state.get_node_name(index))] = index
	return order


func test_hit_effects_draw_after_actors() -> void:
	var order := _sibling_order()
	assert_gt(int(order["Effects"]), int(order["Actors"]), "分身排在 Actors 之后")
	assert_gt(int(order["Hits"]), int(order["Actors"]), "命中迸发排在 Actors 之后")


func test_damage_numbers_draw_above_the_backdrop_layers() -> void:
	var order := _sibling_order()
	assert_gt(int(order["Popups"]), int(order["Foreground"]), "伤害数字排在背景前景层之后")
	assert_gt(int(order["Popups"]), int(order["Top"]), "伤害数字排在背景顶层层之后")
