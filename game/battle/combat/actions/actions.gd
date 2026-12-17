extends Control
## 战斗指令窗口的展示与选择状态。
## 入场沿半径正弦缓动扩大的圆弧旋转半圈，再转过八分之一圈并回摆；选中动作仍按帧切换贴图与显隐。

signal command_finished
## 五向轮盘的入场动画（`obj/b_icon2` 的动作 0，7 帧 / 0.35 秒）播完。原生
## `Battle_Menu_mPaint` 的子状态 0 在这一刻调 `Battle_Menu_Auto`，AUTO／敌方 AI 因此
## 和玩家走同一套「轮盘入场 → 接受 → 退出 → 淡出」流程。
signal intro_finished

var buttons: Array[Button] = []
var _callbacks: Dictionary = {}
var _feedback := 0
## 退出动作播完后，由场景 FadePlayer 播放四个原生帧（0.2 秒）的轮盘淡出。
@onready var fade_player: AnimationPlayer = $FadePlayer
var _fading := false
var _retreat_template: Animation


func _ready() -> void:
	$Commands/Art/AnimationPlayer.animation_finished.connect(_command_animation_finished)
	var library := fade_player.get_animation_library(&"").duplicate(true) as AnimationLibrary
	fade_player.remove_animation_library(&"")
	fade_player.add_animation_library(&"", library)
	_retreat_template = fade_player.get_animation(&"retreat").duplicate() as Animation


func clear() -> void:
	_cancel_fade()
	_feedback = 0
	for button in buttons:
		var callback: Callable = _callbacks.get(button, Callable())
		if callback.is_valid() and button.pressed.is_connected(callback):
			button.pressed.disconnect(callback)
		button.hide()
	buttons.clear()
	_callbacks.clear()
	$Commands.hide()
	var animation: AnimationPlayer = $Commands/Art/AnimationPlayer
	animation.stop()
	animation.play(AniAction.clip_name(animation, AniAction.Icon.IDLE))
	animation.seek(0.0, true)
	animation.pause()


## 将场景中的后退关键帧绑定到本回合的对象，和指令轮盘同时开始。
func bind_retreat(targets: Dictionary, actor: int) -> void:
	var clip := fade_player.get_animation(&"retreat")
	for track in clip.get_track_count():
		var index := track + 3
		clip.track_set_enabled(track, targets.has(index))
		if not targets.has(index):
			continue
		var target: Control = targets[index]
		clip.track_set_path(track, NodePath("%s:motion_offset" % get_path_to(target)))
		var distance := 5.0
		if index == actor:
			distance = 1.0
		for key in clip.track_get_key_count(track):
			clip.track_set_key_value(track, key,
				Vector2(float(_retreat_template.track_get_key_value(track, key)) * distance, 0.0))
	fade_player.play(&"retreat")
	fade_player.advance(0.0)


func add_button(_x: float, text: String, callback: Callable, enabled := true) -> void:
	var names := {"攻击": "Commands/Attack", "技能": "Commands/Skill",
		"防御 ↑": "Commands/Guard", "逃跑": "Commands/Flee", "道具": "Commands/Item",
		"确认结果": "ConfirmResult", "返回标题": "ReturnTitle"}
	var button: Button = get_node(names[text])
	if button == $ReturnTitle:
		button.text = text
	if button.get_parent() == $Commands and not $Commands.visible:
		$Commands.show()
		var animation: AnimationPlayer = $Commands/Art/AnimationPlayer
		animation.stop()
		animation.play(AniAction.clip_name(animation, AniAction.Icon.IDLE))
		animation.advance(0.0)
	button.disabled = not enabled
	button.show()
	if callback.is_valid():
		button.pressed.connect(callback)
		_callbacks[button] = callback
	buttons.append(button)


func place_commands(at: Vector2) -> void:
	$Commands.position = Vector2(at.x, minf(at.y - 20, 150))


func is_intro_playing() -> bool:
	var animation: AnimationPlayer = $Commands/Art/AnimationPlayer
	return animation.is_playing() and AniAction.action_of_clip(animation.current_animation) == AniAction.Icon.IDLE


func select_command(action: String) -> void:
	_feedback = AniAction.COMMAND_ORDER.find(action) + 1
	for button: Button in buttons:
		button.disabled = true
	_play_feedback(_feedback)


## 指令序号 → 该指令的原生图标动作号；松开是按下 + `AniAction.COMMAND_PRESS_OFFSET`。
func _feedback_action(command: int, released: bool) -> int:
	if released:
		return command + AniAction.COMMAND_PRESS_OFFSET
	return command


func _play_feedback(command: int, released := false) -> void:
	var animation: AnimationPlayer = $Commands/Art/AnimationPlayer
	var action := _feedback_action(command, released)
	animation.play(AniAction.clip_name(animation, action))
	animation.advance(0.0)


func _command_animation_finished(name: StringName) -> void:
	if _feedback > 0:
		var played := AniAction.action_of_clip(name)
		if played == _feedback:
			_play_feedback(_feedback, true)
		elif played == _feedback_action(_feedback, true):
			_feedback = 0
			_fade_out()
	elif AniAction.action_of_clip(name) == AniAction.Icon.IDLE and $Commands.visible:
		var animation: AnimationPlayer = $Commands/Art/AnimationPlayer
		animation.seek(0.3, true)
		animation.pause()
		intro_finished.emit()


## 原生退出动画（6–10）把轮盘逐帧压黑；这里在它之后再补一段整块 `modulate.a` 淡出，
## 淡出结束才回报 `command_finished`，所以确认后不会直接跳走。
func _fade_out() -> void:
	if _fading:
		return
	_fading = true
	fade_player.play(&"fade")
	fade_player.advance(0.0)


func _fade_finished(animation: StringName) -> void:
	if animation != &"fade":
		return
	_fading = false
	$Commands.hide()
	$Commands.modulate.a = 1.0
	command_finished.emit()


## 中途清掉指令窗（换目标、逃跑、结束战斗）时终止淡出并复位透明度。
func _cancel_fade() -> void:
	fade_player.stop(true)
	_fading = false
	$Commands.modulate.a = 1.0
