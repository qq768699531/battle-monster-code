extends CanvasLayer
## 全局手柄提示：页面提供当前动作文案，组件持有显示状态与滑动动画。
## 提示默认收起，仅手柄 VIEW/BACK 键切换；切到键鼠或触屏时收起。

@onready var _label: Label = $Bar/Label
@onready var _animation: AnimationPlayer = $AnimationPlayer

var _expanded := false


func _input(event: InputEvent) -> void:
	if observe(event):
		get_viewport().set_input_as_handled()


## 把切换键按下和松开都消费，避免传递到游戏页面。
## 主输入宿主也在消费页面输入前转发，保证已处理的键鼠事件仍能收起全局提示。
func observe(event: InputEvent) -> bool:
	if event is InputEventJoypadButton and InputMap.event_is_action(event, "game_toggle_hints"):
		if event.pressed:
			_set_expanded(not _expanded)
		return true
	if (event is InputEventKey or event is InputEventMouseButton or
			event is InputEventScreenTouch) and event.pressed:
		_set_expanded(false)
	return false


func _set_expanded(value: bool) -> void:
	if _expanded == value:
		return
	_expanded = value
	var position := 0.0
	if _animation.current_animation == &"slide":
		position = _animation.current_animation_position
	elif not value:
		position = _animation.get_animation(&"slide").length
	if value:
		_animation.play(&"slide")
	else:
		_animation.play_backwards(&"slide")
	_animation.seek(position, true)


func present(text: String) -> void:
	var hint := text + "  VIEW:提示"
	if _label.text != hint:
		_label.text = hint
