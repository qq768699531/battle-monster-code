extends Node2D
## 通用立绘播放器：场景由上层注入，动画、朝向和灰化复用引擎动画播放器。

const AnimationView = preload("res://engine/anim/monster_animation/monster_animation.gd")

@onready var _animation: AnimationView = $Animation


func present(packed: PackedScene, action: int, direction: int, fallback: int = -1) -> bool:
	return _animation.present_scene(packed, action, direction, true, false, fallback)


func set_running(value: bool, reset_pose: bool = false) -> void:
	_animation.set_running(value, reset_pose)


func set_grayscale(value: bool) -> void:
	_animation.set_grayscale(value)


func set_manual(value: bool) -> void:
	_animation.set_manual(value)


func advance(delta: float) -> void:
	_animation.advance(delta)


func visible_sprites() -> Array[Sprite2D]:
	return _animation.visible_sprites()


func current_action() -> int:
	return int(_animation.playback_state().action)


func clear() -> void:
	_animation.clear()
