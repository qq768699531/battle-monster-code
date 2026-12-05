extends Node2D
## 说明/信息页。

const UI = preload("res://game/prime/ui/layout/layout.gd")
const C = preload("res://game/prime/data/runtime_constants/runtime_constants.gd")
const WindowTransition = preload("res://engine/ui/window_transition/window_transition.gd")
const Footer = preload("res://engine/ui/window_footer/window_footer.gd")
var _catalog: Object
var last_error := ""
@onready var _body: Node2D = $Body
@onready var _navigation: Node2D = $Navigation


func _ready() -> void:
	for node: CanvasItem in [_body, _navigation]:
		$Frame.set_content(node)
	$Frame.set_body_content(_body)
	$Frame.set_body_content(_navigation)


func configure(catalog: Object) -> bool:
	_catalog = catalog
	if not _navigation.configure(catalog) or not $Frame.configure_footer(
			catalog, WindowTransition.FooterSlot.RIGHT, Footer.Glyph.BACK):
		last_error = "Prime information navigation sprites are unavailable."
		push_error(last_error)
		return false
	$Frame.set_footer_visible(WindowTransition.FooterSlot.RIGHT, true)
	return true


func live_regions(paint: Dictionary) -> Array[Dictionary]:
	return _navigation.regions(paint, $Frame.footer_rect(WindowTransition.FooterSlot.RIGHT))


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
	$Frame.set_title(_catalog.text_message(Msg.SOURCE, Msg.Id.SUPPORT_TITLE))
	_body.present(paint)
	_navigation.present(paint)
