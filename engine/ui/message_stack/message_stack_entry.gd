extends Control
## 单条消息的 life 场景动画同时驱动年龄、淡入淡出和结束事件。

signal life_finished

const TextMarkup = preload("res://engine/ui/native_text_markup/native_text_markup.gd")
const UI_THEME = preload("res://engine/ui/native_label/ui_theme.tres")
const ICON_INDENT := 21
const ICON_ANCHOR := Vector2(10, 5)
const TEXT_CELL_HEIGHT := 10

var _text := ""
var _icon: Texture2D
var _has_icon := false
var age_frame := 0.0
@onready var _background: ColorRect = $Background
@onready var _animation: AnimationPlayer = $AnimationPlayer


func present(text: String, icon: Texture2D, has_icon: bool) -> void:
	_text = text
	_icon = icon
	_has_icon = has_icon
	var font: Font = UI_THEME.default_font
	var font_size: int = UI_THEME.default_font_size
	var background_width := _text_width(TextMarkup.visible_text(text), font, font_size)
	if has_icon:
		background_width += ICON_INDENT
	_background.size.x = background_width + 4.0
	show()
	_animation.stop()
	_animation.play("life")
	_animation.advance(0.0)
	queue_redraw()


func advance(seconds: float) -> void:
	_animation.advance(seconds)


func _on_animation_finished(animation_name: StringName) -> void:
	if animation_name == &"life":
		life_finished.emit()


func dismiss() -> void:
	_animation.stop()
	hide()


func _draw() -> void:
	var font: Font = UI_THEME.default_font
	var font_size: int = UI_THEME.default_font_size
	if _icon != null:
		var origin := ICON_ANCHOR - (_icon.get_size() * 0.5).floor()
		draw_texture_rect(_icon, Rect2(origin, _icon.get_size()), false)
	var cursor_x := 0.0
	if _has_icon:
		cursor_x = float(ICON_INDENT)
	var line := TextLine.new()
	line.add_string("A", font, font_size)
	var baseline := ceilf((TEXT_CELL_HEIGHT - line.get_size().y) / 2.0) + line.get_line_ascent()
	for segment: Dictionary in TextMarkup.segments(_text):
		var chunk := String(segment.text)
		draw_string(font, Vector2(cursor_x, baseline), chunk,
			HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, TextMarkup.rgb_color(int(segment.rgb)))
		cursor_x += _text_width(chunk, font, font_size)


static func _text_width(text: String, font: Font, font_size: int) -> float:
	if text.is_empty():
		return 0.0
	var line := TextLine.new()
	line.add_string(text, font, font_size)
	return line.get_size().x
