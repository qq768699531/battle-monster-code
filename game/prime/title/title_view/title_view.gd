extends Node2D
## 标题主菜单展示层。提示文字的延迟与呼吸均由场景播放器持有。

const PrimeTitleRuntime = preload("res://game/prime/title/prime_title_runtime/prime_title_runtime.gd")
const PlainLabel = preload("res://engine/ui/plain_label/plain_label.gd")

@onready var version: PlainLabel = $Version
@onready var prompt: Sprite2D = $Prompt
@onready var _player: AnimationPlayer = $AnimationPlayer
var _prompt_active := false


func _ready() -> void:
	version.text = PrimeTitleRuntime.version_text()
	hide()


func present(paint: Dictionary) -> void:
	visible = paint.scene == 10
	var active: bool = visible and not paint.menu_open
	version.visible = visible and paint.menu_open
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
