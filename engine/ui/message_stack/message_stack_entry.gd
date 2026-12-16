extends Control
## 单条消息的 life 场景动画同时驱动年龄、淡入淡出和结束事件。
## 图标、正文和底板组成完整条目，共享场景动画的位移与淡入淡出。

signal life_finished

const TextMarkup = preload("res://engine/ui/native_text_markup/native_text_markup.gd")
const TextLayout = preload("res://engine/ui/native_text_layout/native_text_layout.gd")
const UI_THEME = preload("res://engine/ui/native_label/ui_theme.tres")
const ICON_INDENT := 21
const ICON_ANCHOR := Vector2(10, 5)

@onready var _background: ColorRect = $Background
@onready var _icon: Sprite2D = $Icon
@onready var _icon_gap: Control = $TextLine/IconGap
@onready var _label: RichTextLabel = $TextLine/Text
@onready var _animation: AnimationPlayer = $AnimationPlayer
@onready var _movement: AnimationPlayer = $MovePlayer


func _ready() -> void:
	var library := _movement.get_animation_library(&"").duplicate(true) as AnimationLibrary
	_movement.remove_animation_library(&"")
	_movement.add_animation_library(&"", library)


func present(text: String, icon: Texture2D, has_icon: bool) -> void:
	_icon.texture = icon
	if icon != null:
		_icon.offset = ICON_ANCHOR - (icon.get_size() * 0.5).floor()
	_icon_gap.visible = has_icon
	var font: Font = UI_THEME.default_font
	var font_size: int = UI_THEME.default_font_size
	var text_width := _text_width(TextMarkup.visible_text(text), font, font_size)
	_label.custom_minimum_size.x = text_width
	_label.clear()
	for segment: Dictionary in TextMarkup.segments(text):
		_label.push_color(TextMarkup.rgb_color(int(segment.rgb)))
		_label.add_text(String(segment.text))
		_label.pop()
	var background_width := text_width
	if has_icon:
		background_width += ICON_INDENT
	_background.size.x = background_width + 4.0
	show()
	_animation.stop()
	_animation.play("life")
	_animation.advance(0.0)


func advance(seconds: float) -> void:
	_movement.advance(seconds)
	_animation.advance(seconds)


func move_to(target: float) -> void:
	var start := position.y
	var clip := _movement.get_animation(&"move")
	for key in clip.track_get_key_count(0):
		var weight: float = clip.track_get_key_value(0, key)
		clip.track_set_key_value(1, key, lerpf(start, target, weight))
	_movement.stop(true)
	_movement.play(&"move")
	_movement.advance(0.0)


func remaining_time() -> float:
	return _animation.current_animation_length - _animation.current_animation_position


func bottom_extent() -> float:
	var bottom := _background.position.y + _background.size.y
	if _icon.texture != null:
		bottom = maxf(bottom, _icon.offset.y + _icon.texture.get_height())
	return bottom


func _on_animation_finished(animation_name: StringName) -> void:
	if animation_name == &"life":
		life_finished.emit()


func dismiss() -> void:
	_animation.stop()
	_movement.stop(true)
	hide()


static func _text_width(text: String, font: Font, font_size: int) -> float:
	if text.is_empty():
		return 0.0
	return TextLayout.single_line_width(font, text, font_size)
