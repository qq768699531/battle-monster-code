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
	assert_eq(_visible_icons(actor_like), 2, "石化与中毒图标都画出来")
	ball["statuses"] = {}
	actor_like.present(ball, {})
	assert_eq(_visible_icons(actor_like), 0, "清掉状态后图标收起")


func _visible_icons(actor_like: Control) -> int:
	var count := 0
	for child: Node in actor_like.get_node("Statuses").get_children():
		if child is CanvasItem and child.visible:
			count += 1
	return count
