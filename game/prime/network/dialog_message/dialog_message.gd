extends Node2D
## 通用消息框：标题、分页正文与确认按钮，尺寸随内容变化。

const UI = preload("res://game/prime/ui/layout/layout.gd")
@export var center := Vector2.ZERO
@export var vertical_padding := 0
signal phase_changed(value: int)
var phase := 0:
	set(value):
		phase = value
		if is_node_ready() and not _layout.is_empty():
			_render_layout()
			phase_changed.emit(value)
var _requested_phase := 0
var _layout: Dictionary = {}
@onready var transition_player: AnimationPlayer = $AnimationPlayer


func presentation_phase() -> Vector2i:
	return Vector2i(phase, _requested_phase)


func dismiss() -> void:
	transition_player.stop(true)
	_requested_phase = 0
	phase = 0
	hide()


func advance_transition(delta: float) -> void:
	if transition_player.is_playing():
		transition_player.advance(delta)


func _transition_finished(animation: StringName) -> void:
	phase = 4 if animation == &"open" else -4


func _render_layout() -> void:
	var rect: Rect2i = _layout.rect
	var animated := UI.window_rect(rect, phase, int($Content.get_meta("title_height")))
	$Panel.position = animated.position
	$Panel.size = animated.size
	$Panel.visible = phase not in [0, -4]
	modulate.a = UI.phase_alpha(phase)
	$Content.visible = phase in [-1, 2, 3, 4]


func text_width(width: int) -> int:
	return UI.content_text_width(width, $Content/Lines)


func measure(lines: Array, width: int) -> Dictionary:
	var height: int = $Content/Lines.line_step() * lines.size() + vertical_padding
	var rect := Rect2i(Vector2i(center - Vector2(width, height) / 2), Vector2i(width, height))
	return {"rect": rect, "lines": lines, "divider": rect.end.y + int($Content/Divider.offset_top)}


func button_rects(layout: Dictionary, single: bool) -> Array[Rect2i]:
	var actions := UI.control_rect($Content/Actions, layout.rect)
	var result: Array[Rect2i] = []
	var buttons := [$Content/Actions/Single/Confirm] if single else [
		$Content/Actions/Pair/Left, $Content/Actions/Pair/Right]
	for button: Control in buttons:
		result.append(UI.control_rect(button, actions))
	return result


func present(layout: Dictionary, state: int, labels: Array, selected: int) -> void:
	_layout = layout
	var rect: Rect2i = layout.rect
	$Content.position = rect.position
	$Content.size = rect.size
	if state != _requested_phase:
		_requested_phase = state
		if state in [1, -1]:
			transition_player.stop()
			transition_player.play(&"open" if state == 1 else &"close")
			transition_player.advance(0.0)
		elif not transition_player.is_playing() or state in [0, -4]:
			transition_player.stop(true)
			phase = state
	_render_layout()
	$Content/Lines.present(layout.lines)
	var single := labels.size() == 1
	$Content/Actions/Single.visible = single
	$Content/Actions/Pair.visible = not single
	if single:
		$Content/Actions/Single/Confirm.present(labels[0], selected == 0)
	else:
		$Content/Actions/Pair/Left.present(labels[0], selected == 0)
		$Content/Actions/Pair/Right.present(labels[1], selected == 1)
