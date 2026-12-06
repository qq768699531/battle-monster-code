extends Control
## 裁剪的怪物动画；位置由宿主提供，非活动时停在首帧。

const Direction = preload("res://engine/anim/sprite_direction/sprite_direction.gd")

@onready var animation: Node2D = $Animation


func present(identity: String, anchor: Vector2, active: bool = true, grayscale: bool = false) -> bool:
	animation.position = anchor
	if not animation.present(identity, 0, Direction.MIRRORED):
		push_error(animation.last_error)
		return false
	animation.set_running(active, not active)
	animation.set_grayscale(grayscale)
	return true


func clear() -> void:
	animation.clear()
