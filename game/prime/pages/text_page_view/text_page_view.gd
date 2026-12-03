extends Node2D
## 帮助/说明分页展示层。

const UI = preload("res://game/prime/ui/layout/layout.gd")
const C = preload("res://game/prime/data/runtime_constants/runtime_constants.gd")
signal navigation_key(key: String)
var _catalog: Object
var _navigation_enabled := false
var last_error := ""
@onready var window: Control = $Frame
@onready var _frame_rect := UI.box4_window_frame(window.window_size)
@onready var _title_origin: Vector2 = $Title.position


func configure(catalog: Object) -> bool:
	_catalog = catalog
	if not $PageNumber.configure(catalog) or not $PreviousArrow.configure(catalog) or \
			not $NextArrow.configure(catalog) or not $Back.configure_option(catalog, 1):
		last_error = "Prime page navigation sprites are unavailable."
		push_error(last_error)
		return false
	return true


static func page_regions(paint: Dictionary) -> Array[Dictionary]:
	var navigation = load("res://game/prime/ui/page_navigation/page_navigation.tscn").instantiate()
	var result: Array[Dictionary] = navigation.regions(paint, Rect2i(268, 211, 42, 12))
	navigation.free()
	return result


## 帮助页控件自己处理触控，不再创建重复的命中区按钮。
func regions(_paint: Dictionary) -> Array[Dictionary]:
	return []


static func page_scroll_origin(scene: int) -> Vector2i:
	var navigation = load("res://game/prime/ui/page_navigation/page_navigation.tscn").instantiate()
	var origin: Vector2i = UI.control_rect(navigation.get_node("MethodScroll" if scene == C.METHOD else "InfoScroll")).position
	navigation.free()
	return origin


func present(paint: Dictionary) -> void:
	var state: int = paint.get("window_state", 0)
	visible = paint.scene == C.METHOD and state not in [-4, 0]
	_navigation_enabled = visible and paint.modal_state == 0 and state in UI.BODY_PHASES
	if not visible:
		return
	var rect := UI.box4_window_rect(_frame_rect, state)
	modulate.a = UI.phase_alpha(state)
	window.phase = state
	$Title.position = _title_origin + Vector2(0, rect.position.y - _frame_rect.position.y)
	$Title.text = _catalog.text_message(Msg.SOURCE, Msg.Id.HELP_TITLE)
	$Body.visible = state in UI.BODY_PHASES
	$PreviousArrow.visible = $Body.visible
	$NextArrow.visible = $Body.visible
	$Back.visible = state == 4
	$BackHit.visible = state == 4
	$Scroll.visible = $Body.visible and paint.page.lines.size() > 12
	$PageNumber.visible = $Body.visible and paint.page_count > 1
	if $Body.visible:
		$Body.present(paint)
		$PageNumber.present("%d/%d" % [paint.page_index + 1, paint.page_count])
		if $Scroll.visible:
			$Scroll.set_page(paint.page_scroll, paint.page.lines.size() - 12 + 1)


func _page_step(step: int) -> void:
	if _navigation_enabled:
		navigation_key.emit("ArrowLeft" if step < 0 else "ArrowRight")


func _scroll_step(step: int) -> void:
	if _navigation_enabled:
		navigation_key.emit("ArrowUp" if step < 0 else "ArrowDown")


func _back() -> void:
	if _navigation_enabled:
		navigation_key.emit("Escape")
