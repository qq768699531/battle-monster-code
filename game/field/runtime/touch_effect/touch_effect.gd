extends Node2D
## 触控按下时的屏幕提亮效果（原生 `EFC_mainTouchDRAW` 的触环）。
## 使用原触环场景的 `feedback` 轨道，播放速度按当前原生帧间隔调整。

signal finished

@onready var player: AnimationPlayer = $Touch/AnimationPlayer


func start(interval_ms: int) -> void:
	show()
	set_interval(interval_ms)
	player.play(&"feedback")
	player.advance(0)


func set_interval(interval_ms: int) -> void:
	player.speed_scale = FramePacing.NATIVE_FRAME_SECONDS * 1000.0 / float(interval_ms)


func stop_effect() -> void:
	player.stop()
	hide()


func _on_animation_finished(animation: StringName) -> void:
	if animation == &"feedback":
		hide()
		finished.emit()
