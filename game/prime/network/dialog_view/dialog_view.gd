extends Node2D
## Prime 对话框页面。

const UI = preload("res://game/prime/ui/layout/layout.gd")
## 页面提供自定义正文和按钮类型；窗口仍统一处理布局、动画与点击。
var message_override := ""
var single_button := false
var _catalog: Object
@onready var modal: Node2D = $Modal
@onready var warning: Node2D = $Warning


func set_message_override(text: String, single: bool) -> void:
	message_override = text
	single_button = single


func presentation_state() -> Dictionary:
	return {"modal": $Modal.presentation_phase(), "warning": $Warning.presentation_phase()}


func advance_presentations(delta: float) -> void:
	if $Modal.visible:
		$Modal.advance_transition(delta)
	if $Warning.visible:
		$Warning.advance_transition(delta)
## 警告框正文（原生 `Prime_Warning_*`）：下标 2–7 对应 `warning_kind`。
const WARNING_IDS: Array[int] = [0, 0, Msg.Id.PARTY_REQUIRED, Msg.Id.WARNING_BALL_STORAGE_FULL,
	Msg.Id.WARNING_CANNOT_BUY, Msg.Id.WARNING_ITEM_STORAGE_FULL, Msg.Id.WARNING_GXG_UNSUPPORTED,
	Msg.Id.WARNING_VERSION_SUPPORTED]


func configure(catalog: Object) -> bool:
	_catalog = catalog
	return true


func _text(id: int) -> String:
	return _catalog.text_message(Msg.SOURCE, id)


func _modal_text(paint: Dictionary) -> String:
	if not message_override.is_empty():
		return message_override
	if int(paint.get("mail_modal_action", 0)) != 0:
		return str(paint.get("mail_modal_text", ""))
	var battle_modal: int = int(paint.get("network_battle_modal", 0))
	if battle_modal != 0:
		return _text(battle_modal)
	# 未知岛的三个确认（324 进岛／317 加喜欢／318 删喜欢）走同一扇模态，正文由消息 id 给出。
	var market_modal: int = int(paint.get("network_market_modal", 0))
	if market_modal != 0:
		return _text(market_modal)
	var island_modal: int = int(paint.get("network_island_modal", 0))

	if island_modal != 0:
		return _text(island_modal)
	if paint.scene in [16, 17]:
		return _text(Msg.Id.NETWORK_CONNECT_PROMPT)
	# `slot_substate` 是存档页的键，网络页等其它场景的 paint 里没有它（以前用属性访问会直接报错）。
	if int(paint.get("slot_substate", 0)) == 1:
		return _text(Msg.Id.MODAL_DELETE_SAVE)
	return _text(Msg.Id.MODAL_DELETE_DONE)


func modal_layout(paint: Dictionary) -> Dictionary:
	var island_modal: int = int(paint.get("network_island_modal", 0))
	var custom_modal: bool = island_modal != 0 or int(paint.get("network_market_modal", 0)) != 0 \
		or int(paint.get("network_battle_modal", 0)) != 0 or int(paint.get("mail_modal_action", 0)) != 0
	var width: int
	if not custom_modal and paint.scene in [16, 17]:
		width = $Modal.get_meta("network_width")
	else:
		width = $Modal.get_meta("default_width")
	return $Modal.measure(UI.wrap_text(_modal_text(paint), $Modal.text_width(width), UI.UI_FONT), width)


func _single_button(paint: Dictionary) -> bool:
	if not message_override.is_empty():
		return single_button
	return paint.scene == 11 and int(paint.get("slot_substate", 0)) == 2


func _modal_regions(paint: Dictionary) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if paint.modal_state != 4:
		return result
	var layout := modal_layout(paint)
	var single: bool = _single_button(paint)
	var rects: Array[Rect2i] = $Modal.button_rects(layout, single)
	for index in range(rects.size()):
		var key: int = TouchCode.Pad.RIGHT
		if single or index == paint.modal_selection:
			key = TouchCode.Key.OK
		elif index == 0:
			key = TouchCode.Pad.LEFT
		result.append(UI._region(key, rects[index]))
	return result


func warning_layout(paint: Dictionary) -> Dictionary:
	var kind := int(paint.warning_kind)
	var text: String
	if kind == 1:
		text = str(paint.warning_text)
	else:
		text = _text(WARNING_IDS[kind])
	var width: int
	if kind == 6:
		width = $Warning.get_meta("wide_width")
	else:
		width = $Warning.get_meta("default_width")
	return $Warning.measure(UI.wrap_text(text, $Warning.text_width(width), UI.UI_FONT), width)


func apply_requests(requests: Dictionary, paint: Dictionary) -> void:
	if requests.has("modal"):
		if requests.modal > 0:
			var single: bool = _single_button(paint)
			modal.open_message(modal_layout(paint), requests.modal, single, paint.modal_selection)
		else:
			modal.finish_message(requests.modal)
	if requests.has("warning"):
		if requests.warning > 0:
			warning.open_message(warning_layout(paint), requests.warning, true, 0)
		else:
			warning.finish_message(requests.warning)
	visible = modal.visible or warning.visible


func present(paint: Dictionary) -> void:
	if modal.visible and paint.has("modal_selection"):
		modal.present_selection(paint.modal_selection)


## 模态框或警告框开着时盖住整页：宿主据此决定命中区与整层可见性。
func overlay_active(paint: Dictionary) -> bool:
	return paint.get("modal_state", 0) != 0 or paint.get("warning_kind", 0) != 0


## 警告框优先，而且会清空页面命中区；模态框整体替换页面命中区（原生 `Prime_Modal_*`）。
func regions(paint: Dictionary) -> Array[Dictionary]:
	if paint.get("warning_kind", 0) != 0:
		var result: Array[Dictionary] = []
		if paint.warning_state == 4:
			var layout := warning_layout(paint)
			result.append(UI._region(TouchCode.Key.OK, $Warning.button_rects(layout, true)[0]))
		return result
	if paint.get("modal_state", 0) != 0:
		return _modal_regions(paint)
	return []
