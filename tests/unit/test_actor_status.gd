extends "res://tests/unit/gut_case.gd"

## 战斗状态图标：石化（槽 6）与中毒（槽 27–29）在 actor 上显隐。

const ActorScene = preload("res://game/battle/combat/actor/actor.tscn")


func test_petrify_and_poison_icons_follow_statuses() -> void:
	var actor_like: Control = ActorScene.instantiate()
	add_child_autofree(actor_like)
	var ball := {"direction": 0, "hp": 10, "statuses": {
		6: {"stacks": 1, "remaining": 3},
		27: {"stacks": 1, "remaining": 3},
	}}
	actor_like.present(ball, {})
	assert_true(actor_like.get_node("Statuses/Petrify").visible, "石化图标可见")
	assert_true(actor_like.get_node("Statuses/Poison").visible, "中毒图标可见")
	ball["statuses"] = {}
	actor_like.present(ball, {})
	assert_false(actor_like.get_node("Statuses/Petrify").visible, "清掉状态后图标收起")
