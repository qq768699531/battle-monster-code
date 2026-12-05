extends Node2D
## 标题主菜单展示层。提示文字的延迟与呼吸均由场景播放器持有。

@onready var prompt: Sprite2D = $Prompt
@onready var _player: AnimationPlayer = $AnimationPlayer
var _prompt_active := false


func _ready() -> void:
	hide()


func present(paint: Dictionary) -> void:
	visible = paint.scene == 10
	var active: bool = visible and not paint.menu_open
	$Version.visible = visible and paint.menu_open
	if active == _prompt_active:
		return
	_prompt_active = active
	if active:
		_player.play(&"prompt_intro")
	else:
		_player.stop()
		prompt.hide()


func _on_animation_finished(animation: StringName) -> void:
	if animation == &"prompt_intro" and _prompt_active:
		_player.play(&"prompt_loop")
