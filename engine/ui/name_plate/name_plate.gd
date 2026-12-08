extends Control

## 名字条由宿主的对象时钟推进场景动画，名字与图标只在展开完成后出现。

const UI_THEME = preload("res://engine/ui/native_label/ui_theme.tres")
const TextLayout = preload("res://engine/ui/native_text_layout/native_text_layout.gd")

@onready var _animation: AnimationPlayer = $AnimationPlayer
var _wanted := false
var _text := ""
var _icon: Texture2D
var _has_icon := false
var geometry_phase := 1.0:
	set(value):
		geometry_phase = value
		if is_node_ready():
			_apply_geometry()


func present(wanted: bool, text: String, icon: Texture2D, has_icon := false) -> void:
	_text = text
	_icon = icon
	_has_icon = has_icon or icon != null
	if wanted != _wanted:
		_wanted = wanted
		show()
		if wanted:
			_animation.play(&"open")
		else:
			_animation.play(&"close")
		_animation.advance(0.0)
	_apply_geometry()


func advance(delta: float) -> void:
	_animation.advance(delta)


func clear() -> void:
	_animation.stop()
	_wanted = false
	hide()


func _finished(animation: StringName) -> void:
	if animation == &"close" and not _wanted:
		hide()


func _apply_geometry() -> void:
	var text_width := 0
	if not _text.is_empty() and UI_THEME.default_font != null:
		text_width = ceili(TextLayout.single_line_width(UI_THEME.default_font, _text,
			UI_THEME.default_font_size))
	var icon_width := 0
	var name_offset := 0.0
	if _has_icon:
		icon_width = 20
		name_offset = 10.0
	var width := maxi(24, text_width + 10 + icon_width)
	var height: float
	if geometry_phase < 3.0:
		height = lerpf(16.0, 12.0, clampf(geometry_phase - 2.0, 0.0, 1.0))
	else:
		height = lerpf(12.0, 24.0, clampf(geometry_phase - 3.0, 0.0, 1.0))
	var top := 3.0 - height / 2.0
	size = Vector2(width, height)
	position = Vector2(-width / 2.0, top)
	queue_redraw()
	$Name.text = _text
	$Name.size = Vector2(width, 10)
	$Name.position = Vector2(name_offset, 7.0)
	$Name.visible = geometry_phase >= 4.0
	$Icon.texture = _icon
	$Icon.visible = geometry_phase >= 4.0 and _icon != null
