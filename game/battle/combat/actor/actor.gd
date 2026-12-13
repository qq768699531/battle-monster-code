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

@onready var status_icons: Node2D = $Statuses
@onready var battle_pose: BattlePose = $Pose


func idle_return_shift(ball: Dictionary) -> Vector2:
	if _frozen:
		return battle_pose.position
	return battle_pose.idle_return_shift(ball)


func present(ball: Dictionary, pose: Dictionary) -> void:
	visible = true
	var statuses: Dictionary = ball.get("statuses", {})
	_frozen = ball.get("hp") != null and int(ball.hp) > 0 and \
		StatusEffect.FROZEN_CODES.any(func(code: int) -> bool: return statuses.has(code))
	if not _frozen:
		_frozen_pose_applied = false
	battle_pose.monster.set_running(not _frozen)
	$Pose.visible = not pose.is_empty()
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
		$Statuses.scale.x = -1.0
	else:
		$Statuses.scale.x = 1.0
	# 原生 `Param_activeDraw` 用对象**当前**坐标画状态图标（`Object_procDRAW` 传入的 a1／a2 已含
	# `Battle_Monster_procPosition` 的逐帧位移与受击回弹），所以图标要跟姿态的位移走，不能钉在槽位上。
	# y 轴留场景里的 20（原生 `Param_activeDraw` 的 `a2 + 20`）。
	$Statuses.position.x = $Pose.position.x
	_present_statuses(ball)


func sync_motion() -> void:
	$Statuses.position.x = $Pose.position.x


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