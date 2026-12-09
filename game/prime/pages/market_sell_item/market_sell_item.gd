extends Node2D
## 原生 `Online_Auction_Sell_Item_mPaint` 始终画 `Menu_Monster_DrawList`：
## 与邮箱共用完整精灵选择窗，输入售价也不隐藏后方的资料、技能与装备。
## `Online_Auction_Sell_Item_DrawInfo` 的 160×80 金币框居中叠加；
## 数字面板复用 `EFC_mainTouchDRAW` 的左侧圆键，右侧 OK／CLR 由触控面板提供。
## 输入命中区只交给 Prime 的 RegionButtons，本页组件不再接第二遍触摸。
## 售价框的开合交给通用窗口，完成信号经 PrimeView／entry 返回模型，不另设计时器。

signal price_transition_finished(opened: bool)

const UI = preload("res://game/prime/ui/layout/layout.gd")
const Common = preload("res://game/prime/pages/market_common/market_common.gd")
const TouchNumberPad = preload("res://engine/ui/touch_number_pad/touch_number_pad.gd")
const TouchControls = preload("res://game/field/runtime/touch_controls/touch_controls.gd")
const SCENE_PATH := "res://game/prime/pages/market_sell_item/market_sell_item.tscn"
const PAGE := 1
const SLOT_COUNT := 6
const EQUIPMENT_KEY := UI.PanelKey.MIDDLE

var last_error := ""
var _catalog: Object
@onready var picker: Control = $Picker
@onready var price_dialog: Control = $PriceDialog
@onready var number_pad: Node2D = $TouchNumberPad
@onready var touch_keys: Node2D = $TouchKeys


func _ready() -> void:
	touch_keys.set_interactive(false)


func configure(catalog: Object) -> bool:
	_catalog = catalog
	if not picker.configure(catalog):
		last_error = picker.last_error
		return false
	return true


static func geometry() -> Dictionary:
	return UI.scene_geometry(SCENE_PATH)


func layout_geometry() -> Dictionary:
	var result: Dictionary = $Picker.layout_geometry()
	result.merge($PriceDialog.layout_geometry())
	result["touch_keys"] = $TouchKeys.key_rects()
	result["pad_keys"] = $TouchKeys.key_rects(true)
	return result


static func regions(paint: Dictionary) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if paint.get("network_market_waiting", false) or \
			int(paint.get("window_state", UI.WINDOW_PHASE.HIDDEN)) != UI.WINDOW_PHASE.STABLE:
		return result
	if paint.get("network_market_sell_price_transitioning", false):
		return result
	var layout := geometry()
	var price_open := bool(paint.get("network_market_sell_price_open", false))
	var confirming := bool(paint.get("network_market_sell_confirming", false))
	var editing := bool(paint.get("network_market_sell_price_editing", false))
	if price_open:
		var selected := int(paint.get("network_market_sell_confirm", 0))
		var yes_key: int = TouchCode.Pad.LEFT
		var no_key: int = TouchCode.Pad.RIGHT
		if selected == 0:
			yes_key = TouchCode.Key.OK
		if selected == 1:
			no_key = TouchCode.Key.OK
		if confirming:
			result.append(UI._region(yes_key, layout.yes))
			result.append(UI._region(no_key, layout.no))
			result.append(UI._region(TouchCode.Pad.UP, layout.value))
		elif editing:
			var rects := TouchNumberPad.digit_rects()
			for index in range(rects.size()):
				result.append(UI._region(UI.NUMBER_PAD_DIGIT_0 + TouchNumberPad.DIGITS[index],
					rects[index]))
		else:
			result.append(UI._region(TouchCode.Key.OK, layout.value))
	else:
		var cursor := int(paint.get("network_market_sell_selected", 0))
		result.append_array(Common.grid_regions(layout.slots, cursor % SLOT_COUNT, SLOT_COUNT))
		result.append(UI._region(EQUIPMENT_KEY, layout.toggle))
	for key: int in layout.touch_keys:
		result.append(UI._region(key, layout.touch_keys[key]))
	if not price_open or not editing:
		for key: int in TouchControls.DIRECTIONS:
			result.append(UI._region(key, layout.pad_keys[key]))
	return result


func presentation_window() -> Control:
	return picker.presentation_window()


func present(paint: Dictionary) -> void:
	var state := int(paint.get("window_state", UI.WINDOW_PHASE.HIDDEN))
	visible = paint.scene == 15 and paint.get("network_market_open", false) and \
		int(paint.get("network_market_page", 0)) == PAGE and \
		not paint.get("network_detail", false) and state not in [UI.WINDOW_PHASE.HIDDEN, UI.WINDOW_PHASE.CLOSED]
	if not visible:
		return
	picker.present_player(paint.get("network_market_progress", {}),
		paint.get("network_market_sell_slots", []),
		int(paint.get("network_market_sell_selected", 0)),
		bool(paint.get("network_market_sell_equipment", false)),
		state, _catalog.text_message(Msg.SOURCE, Msg.Id.MARKET_SELL_TITLE))
	var price_open := bool(paint.get("network_market_sell_price_open", false))
	var confirming := bool(paint.get("network_market_sell_confirming", false))
	var content := state == UI.WINDOW_PHASE.STABLE
	if price_open:
		price_dialog.present(int(paint.get("network_market_sell_price", 0)), not confirming,
			int(paint.get("network_market_sell_confirm", 0)),
			_catalog.text_message(Msg.SOURCE, Msg.Id.MARKET_PRICE_PROMPT),
			_catalog.text_message(Msg.SOURCE, Msg.Id.MARKET_PRICE_LABEL), "G",
			_catalog.text_message(Msg.SOURCE, Msg.Id.ANSWER_YES),
			_catalog.text_message(Msg.SOURCE, Msg.Id.ANSWER_NO))
	if content and price_open and not paint.get("network_market_sell_price_closing", false):
		price_dialog.open_window()
	else:
		price_dialog.close_window()
	var transitioning := bool(paint.get("network_market_sell_price_transitioning", false))
	number_pad.visible = content and price_open and not confirming and not transitioning and \
		bool(paint.get("network_market_sell_price_editing", false))
	var cursor := int(paint.get("network_market_sell_price_cursor", 0))
	number_pad.set_cursor(cursor, number_pad.visible,
		int(paint.get("number_pad_pressed_digit", -1)), bool(paint.get("number_pad_digit_held", false)))
	var focused_key: int = 0
	var style: int = TouchControls.Style.NONE
	if not transitioning:
		if number_pad.visible:
			style = TouchControls.Mask.OK | TouchControls.Mask.BACK
		elif content:
			style = TouchControls.Style.PAD_KEYS
	if not number_pad.visible:
		focused_key = 0
	touch_keys.present(style, focused_key)


func _on_price_transition_finished(opened: bool) -> void:
	price_transition_finished.emit(opened)
