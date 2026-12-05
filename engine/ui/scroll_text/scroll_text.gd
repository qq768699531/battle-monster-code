extends Node2D
## 延迟与滚动由场景播放器驱动；宽度只决定循环速度与绘制位置。

const SCROLL_SPEED := 40.0

var _text: Control
var _repeat: Control
var _span := 0.0
var _scrolling := false
@onready var player: AnimationPlayer = $AnimationPlayer

@export_range(0.0, 1.0) var progress := 0.0:
	set(value):
		progress = value
		if _text != null:
			_text.position.x = -floorf(_span * value)
			if _repeat != null:
				_repeat.position.x = _text.position.x + _span


func configure(text: Control, repeat: Control, width: float, clip_width: float, gap: float) -> void:
	_text = text
	_repeat = repeat
	_span = width + gap
	_scrolling = width > clip_width
	player.stop()
	progress = 0.0
	if _repeat != null:
		_repeat.visible = _scrolling
	if _scrolling:
		player.speed_scale = 1.0
		player.play(&"delay")
		if not is_visible_in_tree():
			player.pause()


func _on_animation_finished(animation: StringName) -> void:
	if animation == &"delay" and _scrolling:
		player.speed_scale = SCROLL_SPEED / _span
		player.play(&"scroll")


func _on_visibility_changed() -> void:
	if not is_node_ready() or not _scrolling:
		return
	if is_visible_in_tree():
		player.play()
	else:
		player.pause()
