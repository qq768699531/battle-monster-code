extends Node2D
## 立绘底板特效：播哪条动画、要不要停在首帧，由页面在实例根上声明。

@export var animation := "action_000"
@export var paused := false

@onready var _player: AnimationPlayer = $AnimationPlayer


func _ready() -> void:
	if _player.has_animation(animation):
		_player.play(animation)
	if paused:
		_player.pause()
