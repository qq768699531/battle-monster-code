@tool
extends Control
## Matches the original list_row panel: clipped outer corners plus four inner
## corner pixels per ring. The clipped fill must not overwrite those pixels.
## `inset_corners = false` preserves square corners for rectangular gauges.

@export var bg_color := Color.TRANSPARENT:
	set(value):
		bg_color = value
		queue_redraw()
@export var border_color := Color("#196485"):
	set(value):
		border_color = value
		queue_redraw()
@export var border_colors: PackedColorArray = []:
	set(value):
		border_colors = value
		queue_redraw()
@export_range(0, 8, 1) var border_width := 1:
	set(value):
		border_width = value
		queue_redraw()
@export var inset_corners := true:
	set(value):
		inset_corners = value
		queue_redraw()

func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED:
		queue_redraw()


func _draw() -> void:
	var rect := Rect2i(Vector2i.ZERO, Vector2i(size))
	var rings := _background_inset()
	for inset in range(rings):
		var ring := Rect2i(Vector2i.ONE * inset, rect.size - Vector2i.ONE * inset * 2)
		draw_outline(ring, _ring_color(inset), 1, inset_corners)
	draw_background(rect, rings, inset_corners)


func _ring_color(inset: int) -> Color:
	if not border_colors.is_empty():
		return border_colors[inset]
	return border_color


func _background_inset() -> int:
	if not border_colors.is_empty():
		return border_colors.size()
	return border_width


func draw_outline(rect: Rect2i, color: Color, width: int, inset_corners: bool) -> void:
	for segment in outline_segments(rect, width, inset_corners):
		draw_rect(segment, color)


func draw_background(rect: Rect2i, inset: int, inset_corners: bool) -> void:
	var fill_rect := Rect2i(background_rect(Rect2(rect), inset))
	for segment in background_segments(fill_rect, inset_corners):
		draw_rect(segment, bg_color)


static func background_segments(rect: Rect2i, inset_corners: bool = true) -> Array[Rect2i]:
	if rect.size.x <= 0 or rect.size.y <= 0:
		return []
	if not inset_corners or rect.size.x < 3 or rect.size.y < 3:
		return [rect]
	return [
		Rect2i(rect.position + Vector2i(1, 0), Vector2i(rect.size.x - 2, 1)),
		Rect2i(rect.position.x + 1, rect.end.y - 1, rect.size.x - 2, 1),
		Rect2i(rect.position + Vector2i(0, 1), Vector2i(rect.size.x, rect.size.y - 2)),
	]


static func background_rect(rect: Rect2, inset: int) -> Rect2:
	var fill_size := rect.size - Vector2(inset * 2, inset * 2)
	return Rect2(
		rect.position + Vector2(inset, inset),
		Vector2(maxf(fill_size.x, 0.0), maxf(fill_size.y, 0.0))
	)


static func outline_segments(
		rect: Rect2i, width: int, inset_corners: bool = true
) -> Array[Rect2i]:
	var segments: Array[Rect2i] = []
	for inset in range(width):
		if rect.size.x <= 2 * inset or rect.size.y <= 2 * inset:
			break
		var ring := Rect2i(
			rect.position + Vector2i(inset, inset),
			rect.size - Vector2i(2 * inset, 2 * inset)
		)
		if not inset_corners:
			segments.append(Rect2i(ring.position, Vector2i(ring.size.x, 1)))
			if ring.size.y > 1:
				segments.append(Rect2i(ring.position.x, ring.end.y - 1, ring.size.x, 1))
			if ring.size.y <= 2:
				continue
			segments.append(Rect2i(ring.position.x, ring.position.y + 1, 1, ring.size.y - 2))
			if ring.size.x > 1:
				segments.append(Rect2i(ring.end.x - 1, ring.position.y + 1, 1, ring.size.y - 2))
			continue
		if ring.size.x < 3 or ring.size.y < 3:
			segments.append(ring)
			continue
		segments.append(Rect2i(ring.position + Vector2i(1, 0), Vector2i(ring.size.x - 2, 1)))
		segments.append(Rect2i(ring.position.x + 1, ring.end.y - 1, ring.size.x - 2, 1))
		segments.append(Rect2i(ring.position + Vector2i(0, 1), Vector2i(1, ring.size.y - 2)))
		segments.append(Rect2i(ring.end.x - 1, ring.position.y + 1, 1, ring.size.y - 2))
		for corner in [
			Vector2i(1, 1), Vector2i(ring.size.x - 2, 1),
			Vector2i(1, ring.size.y - 2), ring.size - Vector2i(2, 2),
		]:
			segments.append(Rect2i(ring.position + corner, Vector2i.ONE))
	return segments
