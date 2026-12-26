extends Control
## 战斗场上单个出战单位的绘制与姿态。目标光标不在这里：它在 `field.tscn` 的 `$Cursor` 这一独立层，
## 见 `field.gd::_place_target_cursor()`。

var _hit_revision := 0
var _status_stacks: Dictionary = {}
var _status_nodes: Dictionary = {}
var _slot_zero: Node2D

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
	return horizontal.position + battle_pose.idle_return_shift(ball)


func present(ball: Dictionary, pose: Dictionary) -> void:
	visible = true
	var statuses: Dictionary = ball.get("statuses", {})
	# Param_activeDraw 的 0x82001 只处理待机、控制和死亡。死亡由墓碑接管；
	# 内容动作播放时仍占用待机姿势，content_skill 键同时标记普攻和技能。
	status_icons.visible = int(pose.get("action", AniAction.Clip.IDLE)) == AniAction.Clip.IDLE and \
		not pose.has("content_skill") and ball.get("hp") != null and int(ball.hp) > 0
	var controlled := status_icons.visible and StatusEffect.uses_control_pose(statuses)
	battle_pose.monster.set_running(not controlled)
	battle_pose.visible = not pose.is_empty()
	if not pose.is_empty():
		var revision := int(pose.get("revision", 0))
		var action := int(pose.action)
		var looped: bool = (ball.hp == null or ball.hp > 0) and bool(pose.get("looped", true))
		var restart := revision != _hit_revision
		if controlled:
			action = AniAction.Clip.CONTROLLED
			looped = true
			restart = false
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
	if _slot_zero != null and ball.hp != null and int(ball.hp) <= 0:
		_slot_zero.hide()


## Param_activeDraw 最先画槽 0。净化和减速共享它，重新写入时覆盖未播完的动作。
func play_status_flash(action: int) -> void:
	if _slot_zero == null:
		_slot_zero = _add_icon()
		status_icons.move_child(_slot_zero, 0)
		_slot_zero.animation_finished.connect(_slot_zero.hide)
	_play_icon(_slot_zero, action)


## Param_activeSet 每次施加都重新播放入场，已结束的同名动作只定位首帧不会继续播放。
func _play_icon(icon: Node2D, action: int) -> void:
	icon.show()
	if icon.present("obj/b_effect", action, 0, false):
		icon.restart()


func _add_icon() -> Node2D:
	var icon: Node2D = StatusIconScene.instantiate()
	status_icons.add_child(icon)
	icon.position = Vector2(-36, 0)
	icon.hide()
	return icon


## 按当前状态表重建图标：只画 `StatusEffect.ICONS` 里已取证的槽；
## Param_activeDraw 在同一锚点按槽号升序画，与施加先后无关。
## 动画结束走原版后继／循环表，一次性动画只在状态新施加时重播，不因隐藏而重播。
func _present_statuses(ball: Dictionary) -> void:
	var statuses: Dictionary = ball.get("statuses", {})
	var wanted: Array[int] = []
	for code: int in statuses:
		if StatusEffect.ICONS.has(code):
			wanted.append(code)
	wanted.sort()
	for code: int in _status_nodes.keys():
		if not wanted.has(code):
			var stale: Node2D = _status_nodes[code]
			if is_instance_valid(stale):
				stale.visible = false
				stale.queue_free()
			_status_nodes.erase(code)
			_status_stacks.erase(code)
	for layer in wanted.size():
		var code := wanted[layer]
		var node: Node2D = _status_nodes.get(code)
		if node == null or not is_instance_valid(node):
			node = _add_icon()
			node.animation_finished.connect(_status_started.bind(node, int(StatusEffect.ICONS[code])))
			_status_nodes[code] = node
		var order := layer + int(_slot_zero != null)
		if node.get_index() != order:
			status_icons.move_child(node, order)
		_present_status(node, ball, code, int(StatusEffect.ICONS[code]))


func _present_status(effect: Node2D, ball: Dictionary, code: int, action: int) -> void:
	var active: bool = ball.get("statuses", {}).has(code) and ball.hp != null and ball.hp > 0
	if not active:
		effect.visible = false
		return
	if _status_stacks.get(code, 0) != ball.statuses[code].stacks:
		_play_icon(effect, action)
		_status_stacks[code] = ball.statuses[code].stacks


func _status_started(effect: Node2D, action: int) -> void:
	if effect.visible:
		if StatusEffect.ICON_NEXT_ACTIONS.has(action):
			var next := action + 1
			effect.present("obj/b_effect", next, int(effect.playback_state().direction),
				StatusEffect.ICON_LOOP_ACTIONS.has(next))
		else:
			effect.visible = false
