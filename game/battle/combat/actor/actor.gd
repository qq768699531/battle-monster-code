extends Control
## 战斗场上单个出战单位的绘制与姿态。目标光标不在这里：它在 `field.tscn` 的 `$Cursor` 这一独立层，
## 见 `field.gd::_place_target_cursor()`。

var _hit_revision := 0
var _status_stacks: Dictionary = {}
var _status_nodes: Dictionary = {}
var _frozen := false
var _frozen_pose_applied := false

const StatusIconScene = preload("res://engine/anim/monster_animation/monster_animation.tscn")
const BattlePose = preload("res://game/battle/presentation/pose/pose.gd")

@onready var horizontal: Node2D = $Horizontal
@onready var status_icons: Node2D = $Horizontal/Statuses
@onready var battle_pose: BattlePose = $Horizontal/Pose

## `Param_activeDraw` 的图标跟随对象横移，纵向固定在槽位 +20。
## 动画轨道仍写一个向量；两轴各只有一个场景坐标，没有图标位置副本。
var motion_offset: Vector2:
	get:
		return Vector2(horizontal.position.x, battle_pose.position.y)
	set(value):
		horizontal.position.x = value.x
		battle_pose.position.y = value.y


func idle_return_shift(ball: Dictionary) -> Vector2:
	if _frozen:
		return motion_offset
	return horizontal.position + battle_pose.idle_return_shift(ball)


func present(ball: Dictionary, pose: Dictionary) -> void:
	visible = true
	var statuses: Dictionary = ball.get("statuses", {})
	var was_frozen := _frozen
	_frozen = ball.get("hp") != null and int(ball.hp) > 0 and \
		StatusEffect.FROZEN_CODES.any(func(code: int) -> bool: return statuses.has(code))
	# Android GLES 上受击定格帧的像素对齐材质可能整层透明。
	# 只在定格期间用 Sprite2D 原生采样，冰晶仍走独立的 b_effect 动画。
	if was_frozen != _frozen and OS.has_feature("android"):
		battle_pose.monster.pixel_aligned_sampling = not _frozen
	if not _frozen:
		_frozen_pose_applied = false
	battle_pose.monster.set_running(not _frozen)
	battle_pose.visible = not pose.is_empty()
	if not pose.is_empty():
		var revision := int(pose.get("revision", 0))
		var action := int(pose.action)
		var looped: bool = (ball.hp == null or ball.hp > 0) and bool(pose.get("looped", true))
		var restart := revision != _hit_revision
		if _frozen:
			action = AniAction.Clip.DAMAGED
			looped = true
			restart = not _frozen_pose_applied
			_frozen_pose_applied = true
		else:
			_hit_revision = revision
		# 需要跨循环的动作由步骤声明；最后一遍不循环，避免切待机之前提前回卷首帧。
		# 待机与受击未声明 looped，仍沿用其持续播放约定。
		battle_pose.present(ball, action, 1.0, looped, restart)
	if int(ball.direction) == 1:
		status_icons.scale.x = -1.0
	else:
		status_icons.scale.x = 1.0
	_present_statuses(ball)


## 按当前状态表重建图标：只画 `StatusEffect.ICONS` 里已取证的槽；
## 位置与原生 `Param_activeDraw` 一样都放在同一锚点，后插入的（槽号大的）盖在前面的上面。
## 动画结束走原版后继／循环表，一次性动画只在状态新施加时重播，不因隐藏而重播。
func _present_statuses(ball: Dictionary) -> void:
	var statuses: Dictionary = ball.get("statuses", {})
	var wanted: Array[int] = []
	for code: int in statuses:
		if StatusEffect.ICONS.has(code):
			wanted.append(code)
	wanted.sort()
	for code: int in _status_nodes.keys().duplicate():
		if not wanted.has(code):
			var stale: Node2D = _status_nodes[code]
			if is_instance_valid(stale):
				stale.visible = false
				stale.queue_free()
			_status_nodes.erase(code)
			_status_stacks.erase(code)
	for code: int in wanted:
		var node: Node2D = _status_nodes.get(code)
		if node == null or not is_instance_valid(node):
			node = StatusIconScene.instantiate()
			status_icons.add_child(node)
			node.position = Vector2(-36, 0)
			node.visible = false
			node.animation_finished.connect(_status_started.bind(node, int(StatusEffect.ICONS[code])))
			_status_nodes[code] = node
		_present_status(node, ball, code, int(StatusEffect.ICONS[code]))


func _present_status(effect: Node2D, ball: Dictionary, code: int, action: int) -> void:
	var active: bool = ball.get("statuses", {}).has(code) and ball.hp != null and ball.hp > 0
	if not active:
		effect.visible = false
		return
	if _status_stacks.get(code, 0) != ball.statuses[code].stacks:
		effect.restore_playback({"identity": "obj/b_effect", "action": action,
			"direction": 0, "looped": false, "time": 0.0})
		effect.visible = true
		_status_stacks[code] = ball.statuses[code].stacks


func _status_started(effect: Node2D, action: int) -> void:
	if effect.visible:
		if StatusEffect.ICON_NEXT_ACTIONS.has(action):
			var next := action + 1
			effect.present("obj/b_effect", next, int(effect.playback_state().direction),
				StatusEffect.ICON_LOOP_ACTIONS.has(next))
		else:
			effect.visible = false
