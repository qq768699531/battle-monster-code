extends Control
## 单条消息的 life 场景动画同时驱动年龄、淡入淡出和结束事件。

signal life_finished

const TextMarkup = preload("res://engine/ui/native_text_markup/native_text_markup.gd")
const TextLayout = preload("res://engine/ui/native_text_layout/native_text_layout.gd")
const UI_THEME = preload("res://engine/ui/native_label/ui_theme.tres")
const ICON_INDENT := 21
const ICON_ANCHOR := Vector2(10, 5)
const TEXT_CELL_HEIGHT := 10

var _text := ""
var _icon: Texture2D
var _has_icon := false
@onready var _background: ColorRect = $Background
@onready var _animation: AnimationPlayer = $AnimationPlayer
@onready var _movement: AnimationPlayer = $MovePlayer


func _ready() -> void:
	var library := _movement.get_animation_library(&"").duplicate(true) as AnimationLibrary
	_movement.remove_animation_library(&"")
	_movement.add_animation_library(&"", library)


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


func _on_animation_finished(animation_name: StringName) -> void:
	if animation_name == &"life":
		life_finished.emit()


func dismiss() -> void:
	_animation.stop()
	_movement.stop(true)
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
	var baseline := ceilf((TEXT_CELL_HEIGHT - font.get_height(font_size)) / 2.0) + font.get_ascent(font_size)
	for segment: Dictionary in TextMarkup.segments(_text):
		var chunk := String(segment.text)
		var color := TextMarkup.rgb_color(int(segment.rgb))
		for index in range(chunk.length()):
			var character := chunk[index]
			var codepoint := character.unicode_at(0)
			draw_char(font, Vector2(cursor_x, baseline), character, font_size, color)
			cursor_x += font.get_char_size(codepoint, font_size).x


static func _text_width(text: String, font: Font, font_size: int) -> float:
	if text.is_empty():
		return 0.0
	return TextLayout.single_line_width(font, text, font_size)
