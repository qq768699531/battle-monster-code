extends "res://tests/unit/gut_case.gd"

## 立绘底板特效：页面用 `animation` / `paused` 选动作并停在首帧。
## 「停」必须是 `speed_scale = 0` 的播放态：用 `pause()` 会在首次推进前停住，动画一帧都没应用，
## 节点停在 tscn 默认值（双层加色绘制，立绘框里会变成一团亮斑）。

const EffectScene = preload("res://game/menu/status/status_portrait/status_portrait_effect.tscn")


func test_paused_action_applies_first_frame() -> void:
	var effect: Node2D = EffectScene.instantiate()
	effect.animation = "action_001"
	effect.paused = true
	add_child_autofree(effect)
	for index in range(3):
		await get_tree().process_frame
	var player: AnimationPlayer = effect.get_node("AnimationPlayer")
	assert_eq([player.current_animation, player.speed_scale], [&"action_001", 0.0],
		"停在首帧：仍处于播放态、速度 0")
	assert_false(effect.get_node("Layer001").visible, "action_001 只留一层（默认双层是 action_000 的）")
