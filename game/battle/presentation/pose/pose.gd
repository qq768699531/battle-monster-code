extends Control
## 战斗姿态与动作播放的封装。`Object_drawSPRITE` 在槽 24–26 生效时改画青蛙，
## 不改物种或数值；`Object_drawCOPY` 在替身缺少请求动作时回退到待机。
## 回槽时将 ANI 首个可见图层（地面阴影）的横向锚点差移交给场地位移，
## 避免攻击／技能图层的整体平移在切待机时丢失；不按整段 bounds 对齐（其中含技能特效）。

const MonsterAnimation = preload("res://engine/anim/monster_animation/monster_animation.gd")

@export var actor_scale := 1.0

@onready var monster: Node2D = $Monster


func idle_return_shift(ball: Dictionary) -> Vector2:
	var action := int(monster.playback_state().action)
	if (ball.hp != null and int(ball.hp) <= 0) \
			or action not in [AniAction.Clip.ATTACK, AniAction.Clip.SKILL,
				AniAction.Clip.CLONE_A, AniAction.Clip.CLONE_B]:
		return position
	var layers: Array[Sprite2D] = monster.visible_sprites()
	# 完全不可见的动作段没有需要衔接的画面锚点。
	if layers.is_empty():
		return position
	var before := _layer_anchor(layers[0])
	present(ball, AniAction.Clip.IDLE, 1.0, true)
	layers = monster.visible_sprites()
	var after := _layer_anchor(layers[0])
	return position + get_transform().basis_xform(Vector2(before.x - after.x, 0.0))


func _layer_anchor(layer: Sprite2D) -> Vector2:
	return get_global_transform().affine_inverse() * layer.global_transform \
		* layer.get_rect().get_center()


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
