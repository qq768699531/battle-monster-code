extends Node2D
## 说明/信息页。

const UI = preload("res://game/prime/ui/layout/layout.gd")
const C = preload("res://game/prime/data/runtime_constants/runtime_constants.gd")
var _catalog: Object
var last_error := ""
@onready var _title: Control = $Title
@onready var _body: Node2D = $Body
@onready var _navigation: Node2D = $Navigation
@onready var _back: Control = $Back


func _ready() -> void:
	for node: CanvasItem in [_title, _body, _navigation, _back]:
		$Frame.set_content(node)
	$Frame.set_body_content(_body)
	$Frame.set_body_content(_navigation)


func configure(catalog: Object) -> bool:
	_catalog = catalog
	if not _navigation.configure(catalog) or not _back.configure_option(catalog, 1):
		last_error = "Prime information navigation sprites are unavailable."
		push_error(last_error)
		return false
	return true


func live_regions(paint: Dictionary) -> Array[Dictionary]:
	return _navigation.regions(paint, Rect2i(_back.get_global_rect()))


## 支持页自己的命中区（上一页、下一页、返回）。
func regions(paint: Dictionary) -> Array[Dictionary]:
	if not visible or int(paint.get("scene", -1)) != C.INFO:
		return []
	return live_regions(paint)


func presentation_window() -> Control:
	return $Frame


func present(paint: Dictionary) -> void:
	var state: int = paint.get("window_state", UI.WINDOW_PHASE.HIDDEN)
	visible = paint.scene == C.INFO and state not in [UI.WINDOW_PHASE.CLOSED, UI.WINDOW_PHASE.HIDDEN]
	if not visible:
		return
	modulate.a = $Frame.present_player_phase(state, false, self)
	_title.text = _catalog.text_message(Msg.SOURCE, Msg.Id.SUPPORT_TITLE)
	_body.present(paint)
	_navigation.present(paint)
