extends Node2D
## 地图/战斗单位的绘制体：持有一个 monster_animation 子节点（摆在本场景里）。
##
## 子节点在 `.tscn` 里就位，信号在 `_ready()` 接一次：`present()` 每次换图/换动作都会调用，
## 把创建或连接写在那里，第二次就会重复触发（曾经在商店页踩过同一类问题）。
## 「没有动画」用 `_active` 表示（子节点隐藏），不再靠把节点建了又删。

const ANIMATION_SCENE = preload("res://engine/anim/monster_animation/monster_animation.tscn")

## 非循环动作播完（转发 `monster_animation.animation_finished`）。循环片段**不发**这个信号：
## Godot 4 的 AnimationPlayer 只在非循环片段到达末帧时才发 `animation_finished`，所以循环位由
## 调用方按 `art` 的结束模式给，不能拿这个信号当「一圈结束」。
signal animation_finished

## 当前是否有动画在画（对应以前「`_monster` 是否建过」）。
var _active := false

@onready var _monster: Node2D = $Monster


func _ready() -> void:
	_monster.set_manual(true)
	_monster.animation_finished.connect(func() -> void: animation_finished.emit())
	_monster.visible = false


func clear_layers() -> void:
	_active = false
	_monster.visible = false


func present(art: Dictionary, looped: bool, report: Callable,
		preserve_phase: bool = false) -> Dictionary:
	if art.is_empty():
		clear_layers()
		return {}
	_monster.visible = true
	_active = true
	if not _monster.present(art.path, int(art.action), int(art.direction), looped,
			preserve_phase, int(art.get("fallback", -1))):
		report.call(_monster.last_error)
		return {}
	return {"path": art.path, "action": _monster.playback_state().action,
		"direction": art.direction, "bounds": _monster.bounds(), "frame": _monster.frame_index(),
		"frames": _monster.frame_count(_monster.playback_state().action)}


func set_monster_running(value: bool) -> void:
	if _active:
		_monster.set_running(value)


## 从第一帧重播当前动作（同一条 `present` 请求会被去重，采集两遍动作用这个）。
func replay() -> bool:
	if _active:
		return _monster.replay()
	return false


func advance(delta: float) -> void:
	if _active:
		_monster.advance(delta)


func advance_motion(distance: float) -> void:
	if _active:
		_monster.advance_motion(distance)


func frame_index() -> int:
	if _active:
		return _monster.frame_index()
	return 0
