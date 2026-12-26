extends Control
## 战斗姿态与动作播放的封装。`Object_drawSPRITE` 在槽 24–26 生效时改画青蛙，
## 不改物种或数值；`Object_drawCOPY` 在替身缺少请求动作时回退到待机。
## 回槽时将 ANI 首个可见图层（地面阴影）的横向锚点差移交给场地位移，
## 避免攻击／技能图层的整体平移在切待机时丢失；不按整段 bounds 对齐（其中含技能特效）。
## 光柱在 ANI 的 AnimationPlayer 更新后采样同一显示帧，并与该帧端点色带的实际矩形衔接；
## 不另设时钟，也不按物种添加坐标补偿。战斗步骤只提供跨循环的计数与整段绘制资源。

const MonsterAnimation = preload("res://engine/anim/monster_animation/monster_animation.gd")
const Battle = preload("res://game/battle/combat/battle.gd")
const BeamEffect = preload("res://engine/anim/beam_effect/beam_effect.gd")

@export var actor_scale := 1.0

@onready var monster: MonsterAnimation = $Monster
@onready var beam_effect: BeamEffect = $Beam

var _beam_frames: Dictionary = {}
var _beam_origin := Vector2.ZERO
var _beam_to_left := false
var _beam_viewport_width := 0.0
var _beam_counter := 0


func present_beams(frames: Dictionary, origin: Vector2, to_left: bool,
		viewport_width: float, counter: int = 0) -> void:
	_beam_frames = frames
	_beam_origin = origin
	_beam_to_left = to_left
	_beam_viewport_width = viewport_width
	_beam_counter = counter
	_refresh_beams()


func set_shadow_visible(value: bool) -> void:
	monster.set_shadow_visible(value)


func _process(_delta: float) -> void:
	if is_visible_in_tree() and not _beam_frames.is_empty():
		_refresh_beams()


func _refresh_beams() -> void:
	var profiles: Array = []
	var endcaps: Array[Rect2] = []
	if not _beam_frames.is_empty():
		var count := monster.frame_count(int(monster.playback_state().action))
		var frame := monster.frame_index()
		var cycle := floori(float(_beam_counter) / count)
		# 战斗步骤可能已跨循环，ANI 的末帧却还没回卷（浮点关键帧边界）。
		if frame > _beam_counter % count:
			cycle = maxi(0, cycle - 1)
		profiles = _beam_frames.get(str(cycle * count + frame), [])
		var local := get_global_transform().affine_inverse()
		for sprite: Sprite2D in monster.visible_sprites():
			endcaps.append(local * sprite.global_transform * sprite.get_rect())
	beam_effect.present(profiles, _beam_origin, _beam_to_left, _beam_viewport_width, endcaps)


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
	var path: String
	if transformed:
		path = StatusEffect.TRANSFORM_IDENTITY
	elif ball.has("presentation_identity"):
		path = String(ball["presentation_identity"])
	else:
		path = MonsterAnimation.battle_identity_for(int(ball.species), Battle.is_awakened(ball))
	# Battle_Frog_procAction 总是返回 0，Object_drawCOPY 按替身帧数循环。
	if transformed:
		action = AniAction.Clip.IDLE
		looped = true
	if monster.present(path, action, int(ball.direction), looped) and restart:
		var resolved_action := int(monster.playback_state().action)
		monster.restore_playback({"identity": path, "direction": int(ball.direction),
			"action": resolved_action, "looped": looped, "time": 0.0})
