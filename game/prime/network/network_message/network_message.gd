extends Node2D
## 网络页的提示消息框。

const UI = preload("res://game/prime/ui/layout/layout.gd")
const C = preload("res://game/prime/data/runtime_constants/runtime_constants.gd")
const NetworkView = preload("res://game/prime/network/network_view/network_view.gd")
var _catalog: Object
@export var center := Vector2.ZERO
@export var waiting_padding := 0
@export var complete_padding := 0


func measure(lines: Array, waiting: bool) -> Dictionary:
	var width := int($Content.size.x)
	var height: int = $Content/Lines.line_step() * lines.size() + (waiting_padding if waiting else complete_padding)
	return {"rect": Rect2i(Vector2i(center - Vector2(width, height) / 2), Vector2i(width, height)), "lines": lines}


func text_width() -> int:
	return UI.content_text_width($Content.size.x, $Content/Lines)


func okay_rect(layout: Dictionary) -> Rect2i:
	return UI.control_rect($Content/Okay, layout.rect)


func configure(catalog: Object) -> void:
	_catalog = catalog


## 网络页的提示浮层入口：可见性与版式都在这里，宿主只负责转发 paint。
func present_page(paint: Dictionary) -> void:
	var show: bool = int(paint.get("scene", -1)) == C.NETWORK and (
		paint.get("network_entry_request", false) or
		paint.get("network_result", {}).get("entry_error", false) or
		(paint.get("network_battle_zone", false) and not paint.get("network_detail", false) and
			paint.get("network_request_pending", false)))
	visible = show
	if show:
		present(paint, NetworkView.network_message_layout(paint),
			_catalog.text_message(Msg.SOURCE, Msg.Id.CONFIRM_OK))


func present(paint: Dictionary, layout: Dictionary, ok_text: String) -> void:
	var state: int = paint.window_state
	var waiting: bool = paint.get("network_request_pending", false)
	modulate.a = UI.phase_alpha(state)
	var animated := UI.window_rect(layout.rect, state, int($Content.get_meta("title_height")))
	$Panel.position = animated.position
	$Panel.size = animated.size
	$Content.position = layout.rect.position
	$Content.size = layout.rect.size
	$Content.visible = state in UI.BODY_PHASES
	var rich: Array = layout.lines
	var lines: Array = []
	for line: Dictionary in rich:
		lines.append(line.text)
	$Content/Lines.present(lines, rich)
	$Content/Divider.visible = not waiting
	$Content/Okay.visible = not waiting
	$Content/Okay.present(ok_text, true)
