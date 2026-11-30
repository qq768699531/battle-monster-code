extends "res://tests/unit/gut_case.gd"

## 存档槽选中弹跳是卡片场景里的时间轴（`bounce`），脚本只负责「现在播」。
## 这条用例守住三件事：没有跑回脚本计时、位移落在 `Bounce` 包装节点上、末帧回原位。

const CardScene = preload("res://game/prime/slots/slot_card/slot_card.tscn")


func test_card_owns_the_bounce_timeline() -> void:
	var card: Node = CardScene.instantiate()
	var player: AnimationPlayer = card.get_node_or_null("AnimationPlayer")
	assert_not_null(player, "卡片自带 AnimationPlayer")
	assert_true(player.has_animation(&"bounce"), "时间轴名字是 bounce")
	assert_true(card.get_node_or_null("Bounce") is Node2D, "位移有独立的包装节点")
	var empty: Node = card.get_node_or_null("Bounce/Empty")
	assert_not_null(empty, "卡片内容挂在 Bounce 下")
	card.free()


func test_bounce_keys_hop_and_return_to_rest() -> void:
	var card: Node = CardScene.instantiate()
	var animation: Animation = card.get_node("AnimationPlayer").get_animation(&"bounce")
	assert_almost_eq(animation.length, 0.2, 0.0001, "四个 50 ms 的步长")
	assert_eq(animation.get_track_count(), 1, "只动一个属性")
	assert_eq(String(animation.track_get_path(0)), "Bounce:position", "位移作用在包装节点上")
	assert_eq(animation.track_get_key_count(0), 4, "四帧：+1、−1、+1、回原位")
	assert_eq(animation.track_get_key_value(0, 0), Vector2(0, 1))
	assert_eq(animation.track_get_key_value(0, 1), Vector2(0, -1))
	assert_eq(animation.track_get_key_value(0, 2), Vector2(0, 1))
	assert_eq(animation.track_get_key_value(0, 3), Vector2.ZERO, "末帧回到原位")
	card.free()
