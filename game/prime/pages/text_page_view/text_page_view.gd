extends Node2D
## 帮助/说明分页展示层。

const UI = preload("res://game/prime/ui/layout/layout.gd")
const C = preload("res://game/prime/data/runtime_constants/runtime_constants.gd")
const WindowTransition = preload("res://engine/ui/window_transition/window_transition.gd")
const Footer = preload("res://engine/ui/window_footer/window_footer.gd")
signal navigation_key(key: String)
var _catalog: Object
var _navigation_enabled := false
var last_error := ""
@onready var window: Control = $Frame
@onready var _frame_rect := UI.box4_window_frame(window.window_size)
@onready var _body: Node2D = $Body
@onready var _previous: Control = $PreviousArrow
@onready var _next: Control = $NextArrow
@onready var _back_hit: Control = $BackHit
@onready var _scroll: Control = $Scroll
@onready var _page_number: Control = $PageNumber
var _back_hit_y := 0.0


func _ready() -> void:
	for node: CanvasItem in [_body, _previous, _next, _back_hit, _scroll, _page_number]:
		window.set_content(node)
	for node: CanvasItem in [_body, _previous, _next, _scroll, _page_number]:
		window.set_body_content(node)
	_back_hit_y = _back_hit.position.y


func configure(catalog: Object) -> bool:
	_catalog = catalog
	if not _page_number.configure(catalog) or not _previous.configure(catalog) or \
			not _next.configure(catalog) or not window.configure_footer(
				catalog, WindowTransition.FooterSlot.RIGHT, Footer.Glyph.BACK):
		last_error = "Prime page navigation sprites are unavailable."
		push_error(last_error)
		return false
	window.set_footer_visible(WindowTransition.FooterSlot.RIGHT, true)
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
	var scroll_name := "InfoScroll"
	if scene == C.METHOD:
		scroll_name = "MethodScroll"
	var origin: Vector2i = UI.control_rect(navigation.get_node(scroll_name)).position
	navigation.free()
	return origin


func presentation_window() -> Control:
	return window


func present(paint: Dictionary) -> void:
	var state: int = paint.get("window_state", UI.WINDOW_PHASE.HIDDEN)
	visible = paint.scene == C.METHOD and state not in [UI.WINDOW_PHASE.CLOSED, UI.WINDOW_PHASE.HIDDEN]
	_navigation_enabled = visible and paint.modal_state == 0 and state == UI.WINDOW_PHASE.STABLE
	if not visible:
		return
	modulate.a = window.present_player_phase(state, false, self)
	var rect: Rect2 = window.window_rect()
	window.set_title(_catalog.text_message(Msg.SOURCE, Msg.Id.HELP_TITLE))
	_back_hit.position.y = _back_hit_y + rect.size.y - _frame_rect.size.y
	_scroll.visible = paint.page.lines.size() > 12
	_page_number.visible = paint.page_count > 1
	_body.present(paint)
	_page_number.present("%d/%d" % [paint.page_index + 1, paint.page_count])
	if _scroll.visible:
		_scroll.set_page(paint.page_scroll, paint.page.lines.size() - 12 + 1)


func _page_step(step: int) -> void:
	if _navigation_enabled:
		if step < 0:
			navigation_key.emit("ArrowLeft")
		else:
			navigation_key.emit("ArrowRight")


func _scroll_step(step: int) -> void:
	if _navigation_enabled:
		if step < 0:
			navigation_key.emit("ArrowUp")
		else:
			navigation_key.emit("ArrowDown")


func _back() -> void:
	if _navigation_enabled:
		navigation_key.emit("Escape")
