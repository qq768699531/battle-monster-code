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

## 睡眠（10/11）、气绝（2/4/5）、变身（24/26）的图标走 b_effect 的 14／3／34。
func test_sleep_faint_and_transform_have_icons() -> void:
	var actor_like: Control = ActorScene.instantiate()
	add_child_autofree(actor_like)
	var ball := {"direction": 0, "hp": 10, "statuses": {
		10: {"stacks": 1, "remaining": 3},
		2: {"stacks": 1, "remaining": 3},
		24: {"stacks": 1, "remaining": 3},
	}}
	actor_like.present(ball, {})
	assert_eq(_visible_icons(actor_like), 3, "睡眠／气绝／变身各一枚图标")
	assert_eq([int(StatusEffect.ICONS[10]), int(StatusEffect.ICONS[2]), int(StatusEffect.ICONS[24])],
		[14, 3, 34], "图标动作与 Param_dmg2SKILL 的 case 对应")

## 原生 `Param_activeDraw` 用对象当前坐标画状态图标（已经含 `procPosition` 的逐帧位移），
## y 轴固定 +20；所以图标要跟 `Pose` 的位移走，不能钉在槽位上。
func test_icons_follow_the_pose_shift() -> void:
	var actor_like: Control = ActorScene.instantiate()
	add_child_autofree(actor_like)
	var ball := {"direction": 0, "hp": 10, "statuses": {33: {"stacks": 1, "remaining": 17}}}
	actor_like.get_node("Pose").position = Vector2(-5, 0)
	actor_like.present(ball, {})
	assert_eq(actor_like.get_node("Statuses").position, Vector2(-5, 20),
		"图标随位移横移，y 仍是原生的 +20")
