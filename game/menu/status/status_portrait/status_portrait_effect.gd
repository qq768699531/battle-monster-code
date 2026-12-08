extends Node2D
## 立绘底板特效：播哪条动画、要不要停在首帧，由页面在实例根上声明。

@export var animation := "action_000"
@export var paused := false

@onready var _player: AnimationPlayer = $AnimationPlayer


func _ready() -> void:
	if not _player.has_animation(animation):
		return
	# 「停在首帧」用 `speed_scale = 0`，不能用 `pause()`：暂停发生在首次推进之前，
	# 动画一帧都没应用，节点会停在 tscn 里的默认值（双层 + 加色混合，画成一团亮斑）。
	if paused:
		_player.speed_scale = 0.0
	else:
		_player.speed_scale = 1.0
	_player.play(animation)
