extends Control
## 战斗姿态与动作播放的封装。`Object_drawSPRITE` 在槽 24–26 生效时改画青蛙，
## 不改物种或数值；`Object_drawCOPY` 在替身缺少请求动作时回退到待机。

const MonsterAnimation = preload("res://engine/anim/monster_animation/monster_animation.gd")

@export var actor_scale := 1.0

@onready var monster: Node2D = $Monster


func present(ball: Dictionary, action: int, alpha: float, looped: bool = false,
		restart: bool = false) -> void:
	monster.scale = Vector2.ONE * actor_scale
	monster.modulate.a = alpha
	var transformed := StatusEffect.TRANSFORM_CODES.any(
		func(code: int) -> bool: return ball.get("statuses", {}).has(code))
	var path := StatusEffect.TRANSFORM_IDENTITY if transformed else \
		MonsterAnimation.battle_identity(int(ball.species))
	if monster.present(path, action, int(ball.direction), looped, false,
			0 if transformed else -1) and restart:
		var resolved_action := int(monster.playback_state().action)
		monster.restore_playback({"identity": path, "direction": int(ball.direction),
			"action": resolved_action, "looped": looped, "time": 0.0})
