extends "res://tests/unit/gut_case.gd"

## 墓碑时机：原生 `Battle_Monster_procNext` 在攻击动作收尾那一帧就把 hp 0 的对象换成墓碑，
## 所以行动结束（`finished`）时必须清掉「延后换墓碑」的标记；留着会一直画本体，直到下一手开始。

const BattleAction = preload("res://game/battle/presentation/battle_action/battle_action.gd")
const SCENE := preload("res://game/battle/presentation/battle_action/battle_action.tscn")


func test_action_end_reveals_the_grave() -> void:
	var action: Node = SCENE.instantiate()
	add_child_autofree(action)
	action.graves[2] = true
	assert_true(action.graves.has(2), "前提：命中帧先把 2 号标成延后换墓碑")
	action.finish()
	assert_false(action.graves.has(2), "行动播完必须立刻换墓碑，不能拖到下一手")


## 反向约束：运行期间（未 finish）标记要保留，否则命中帧就换墓碑了。
func test_grave_stays_deferred_until_the_action_ends() -> void:
	var action: Node = SCENE.instantiate()
	add_child_autofree(action)
	action.graves[2] = true
	action.clear_effects()
	assert_true(action.graves.has(2), "行动没播完就不能提前换墓碑")


func test_healing_hit_updates_display_without_damage_pose() -> void:
	var action: Node = SCENE.instantiate()
	add_child_autofree(action)
	var display := [{"hp": 50, "max_hp": 100, "speed": 10, "direction": 1}]
	action.reset_poses(display)
	action.play([{"actor": 0, "action": 0, "frame": 0,
		"hits": [{"target": 0, "damage": -20, "critical": false}]}], display, [{}])
	assert_eq(int(display[0].hp), 70)
	assert_eq(int(action.popups[0].damage), -20)
	assert_eq(int(action.poses[0].action), 0, "治疗不播放受击姿态")
