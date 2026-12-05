extends Node2D
## 提示正文区。
@onready var _heading_origin: Vector2 = $Heading.position
@onready var _separator_rect := Rect2i($Separator.position, $Separator.size)


func present(paint: Dictionary, rect: Rect2, base: Rect2i) -> void:
	$Heading.text = paint.notice.heading
	$Heading.position = _heading_origin + rect.position - Vector2(base.position)
	$Separator.position = Vector2(_separator_rect.position) + rect.position - Vector2(base.position)
	$Separator.size.x = _separator_rect.size.x + rect.size.x - base.size.x
	$Lines.present(paint.notice.lines, paint.notice.get("rich_lines", []))
