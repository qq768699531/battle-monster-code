extends Node2D
## Prime 对话框页面。

const UI = preload("res://game/prime/ui/layout/layout.gd")
var _catalog: Object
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
	if paint.scene in [16, 17]:
		return _text(Msg.Id.NETWORK_CONNECT_PROMPT)
	return _text(Msg.Id.MODAL_DELETE_SAVE if paint.slot_substate == 1 else Msg.Id.MODAL_DELETE_DONE)


func modal_layout(paint: Dictionary) -> Dictionary:
	var width: int = $Modal.get_meta("network_width") if paint.scene in [16, 17] else $Modal.get_meta("default_width")
	return $Modal.measure(UI.wrap_text(_modal_text(paint), $Modal.text_width(width), UI.UI_FONT), width)


func _modal_regions(paint: Dictionary) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if paint.modal_state not in [-1, 2, 3, 4]:
		return result
	var layout := modal_layout(paint)
	var single: bool = paint.scene == 11 and paint.slot_substate == 2
	var rects: Array[Rect2i] = $Modal.button_rects(layout, single)
	for index in range(rects.size()):
		result.append(UI._region(TouchCode.Key.OK if single or index == paint.modal_selection else (TouchCode.Pad.LEFT if index == 0 else TouchCode.Pad.RIGHT), rects[index]))
	return result


func warning_layout(paint: Dictionary) -> Dictionary:
	var kind := int(paint.warning_kind)
	var text := str(paint.warning_text) if kind == 1 else _text(WARNING_IDS[kind])
	var width: int = $Warning.get_meta("wide_width") if kind == 6 else $Warning.get_meta("default_width")
	return $Warning.measure(UI.wrap_text(text, $Warning.text_width(width), UI.UI_FONT), width)


func present(paint: Dictionary) -> void:
	var modal_state: int = paint.get("modal_state", 0)
	$Modal.visible = modal_state != 0 and modal_state != -4
	if $Modal.visible:
		var single: bool = paint.scene == 11 and paint.slot_substate == 2
		var labels := [_text(Msg.Id.CONFIRM_OK)] if single else [_text(Msg.Id.ANSWER_YES), _text(Msg.Id.ANSWER_NO)]
		$Modal.present(modal_layout(paint), modal_state, labels, 0 if single else int(paint.modal_selection))
	$Warning.visible = paint.get("warning_kind", 0) != 0
	if $Warning.visible:
		$Warning.present(warning_layout(paint), int(paint.warning_state), [_text(Msg.Id.CONFIRM_OK)], 0)
	visible = $Modal.visible or $Warning.visible


## 模态框或警告框开着时盖住整页：宿主据此决定命中区与整层可见性。
func overlay_active(paint: Dictionary) -> bool:
	return paint.get("modal_state", 0) != 0 or paint.get("warning_kind", 0) != 0


## 警告框优先，而且会清空页面命中区；模态框整体替换页面命中区（原生 `Prime_Modal_*`）。
func regions(paint: Dictionary) -> Array[Dictionary]:
	if paint.get("warning_kind", 0) != 0:
		var result: Array[Dictionary] = []
		if paint.warning_state in [-1, 2, 3, 4]:
			var layout := warning_layout(paint)
			result.append(UI._region(TouchCode.Key.OK, $Warning.button_rects(layout, true)[0]))
		return result
	if paint.get("modal_state", 0) != 0:
		return _modal_regions(paint)
	return []
