@tool
extends Control
## Engine UI frame with one-pixel clipped corners and an optional inner fill.

@export var bg_color := Color.TRANSPARENT:
	set(value):
		bg_color = value
		_refresh_background()
@export var border_color := Color("#196485"):
	set(value):
		border_color = value
		queue_redraw()
@export_range(0, 8, 1) var border_width := 1:
	set(value):
		border_width = value
		_refresh_background()
		queue_redraw()

@onready var _background: ColorRect = $Background


func _ready() -> void:
	_refresh_background()


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED:
		_refresh_background()


func _draw() -> void:
	draw_outline(Rect2i(Vector2i.ZERO, Vector2i(size)), border_color, border_width)


func _refresh_background() -> void:
	if not is_node_ready():
		return
	var fill_rect := background_rect(Rect2(Vector2.ZERO, size), _background_inset())
	_background.color = bg_color
	_background.position = fill_rect.position
	_background.size = fill_rect.size


func _background_inset() -> int:
	return border_width


func draw_outline(rect: Rect2i, color: Color, width: int) -> void:
	for segment in outline_segments(rect, width):
		draw_rect(segment, color)


static func background_rect(rect: Rect2, inset: int) -> Rect2:
	var fill_size := rect.size - Vector2(inset * 2, inset * 2)
	return Rect2(
		rect.position + Vector2(inset, inset),
		Vector2(maxf(fill_size.x, 0.0), maxf(fill_size.y, 0.0))
	)


static func outline_segments(rect: Rect2i, width: int) -> Array[Rect2i]:
	var segments: Array[Rect2i] = []
	for inset in range(width):
		if rect.size.x <= 2 * inset or rect.size.y <= 2 * inset:
			break
		var ring := Rect2i(
			rect.position + Vector2i(inset, inset),
			rect.size - Vector2i(2 * inset, 2 * inset)
		)
		if ring.size.x < 3 or ring.size.y < 3:
			segments.append(ring)
			continue
		segments.append(Rect2i(ring.position + Vector2i(1, 0), Vector2i(ring.size.x - 2, 1)))
		segments.append(Rect2i(ring.position.x + 1, ring.end.y - 1, ring.size.x - 2, 1))
		segments.append(Rect2i(ring.position + Vector2i(0, 1), Vector2i(1, ring.size.y - 2)))
		segments.append(Rect2i(ring.end.x - 1, ring.position.y + 1, 1, ring.size.y - 2))
	return segments
