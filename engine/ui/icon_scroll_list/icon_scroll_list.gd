extends Control
## Shared framed icon list: clipped rows, selected-row scrolling and scrollbar geometry.
## Pages translate hit regions into their own actions; this component owns no game state or input keys.

enum Hit { ROW, UP, DOWN }

@export var row_scene: PackedScene
@export var icons: Array[Texture2D]
@export var row_size := Vector2i(189, 24)
@export var row_gap := 2
@export var visible_rows := 6
@export var footer_height := 0

var first_visible := 0
var rows: Array[Control] = []
@onready var _container: VBoxContainer = $Content/RowsClip/Rows
@onready var _scrollbar: Control = $Content/Scrollbar


func present(values: Array, selected: int, highlight := true) -> void:
	_apply_footer()
	first_visible = first_row(values.size(), selected)
	_container.add_theme_constant_override("separation", row_gap)
	while rows.size() < mini(visible_rows, values.size()):
		var row: Control = row_scene.instantiate()
		row.custom_minimum_size = row_size
		_container.add_child(row)
		if not icons.is_empty():
			row.set_icons(icons)
		rows.append(row)
	for index in rows.size():
		var row := rows[index]
		row.visible = index < mini(visible_rows, values.size())
		if row.visible:
			row.present(values[first_visible + index], highlight and first_visible + index == selected)
	_scrollbar.set_page(selected, values.size())


func first_row(count: int, selected: int) -> int:
	return clampi(selected - visible_rows + 1, 0, maxi(0, count - visible_rows))


func row_rect(index: int) -> Rect2i:
	var clip: Control = $Content/RowsClip
	var container: VBoxContainer = $Content/RowsClip/Rows
	var origin := Vector2i(position + clip.position + container.position)
	return Rect2i(origin + Vector2i(0, index * (row_size.y + row_gap)), row_size)


func hit_regions(count: int, selected: int) -> Array[Dictionary]:
	_apply_footer()
	var result: Array[Dictionary] = []
	var first := first_row(count, selected)
	for index in mini(visible_rows, count):
		result.append({"kind": Hit.ROW, "index": first + index, "rect": row_rect(index)})
	if count > 0:
		var scrollbar: Control = $Content/Scrollbar
		var origin := Vector2i(position + scrollbar.position)
		var arrows: Array[Rect2i] = scrollbar.arrow_rects()
		result.append({"kind": Hit.UP, "rect": Rect2i(origin + arrows[0].position, arrows[0].size)})
		result.append({"kind": Hit.DOWN, "rect": Rect2i(origin + arrows[1].position, arrows[1].size)})
	return result


func _apply_footer() -> void:
	$Content.offset_bottom = -footer_height
