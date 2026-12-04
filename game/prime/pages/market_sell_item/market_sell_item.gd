extends Node2D
## 精灵市场 - 出售（原生 `Online_Auction_Sell_Item`）：窗口 228×214 居中于 (86,13)，标题 285。
##
## 6 格精灵条**复用**队伍页与道具目标窗同一个 `SlotGrid` + `party_ball`
## （原生 `Menu_Party_DrawList`／`Menu_Party_DrawBall`：球图标、品级描边、队伍／装备标记、
## 选中呼吸与滚动都由组件画）。本页只把 paint 里的槽位数据接给组件的绘制回调，
## 不再自己摆格子、查物种或画选中框。
##
## 价格对话框（原生 `Online_Auction_Sell_Item_DrawInfo`）：160×80 居中于 (120,80)，
## 283 是标题、284 是「出售价:」、数值框 + 右对齐数字 + 「G」、下方 是／否 两键。
## 页脚：浏览只有返回；输价只有返回（原生 mask 131106）；确认才有 OK ＋返回。
## 详情面板（原生 `Menu_Monster_Draw2`）只画 70×75 立绘与种族名——队伍页那份
## `status_monster` 要菜单宿主，未在这里硬凑。

const UI = preload("res://game/prime/ui/layout/layout.gd")
const Common = preload("res://game/prime/pages/market_common/market_common.gd")
const Footer = preload("res://engine/ui/window_footer/window_footer.gd")
const SlotGrade = preload("res://game/menu/party/slot_grade/slot_grade.gd")
const IdPad = preload("res://engine/ui/number_pad/number_pad.gd")
const TEMPLATE := preload("res://game/prime/pages/market_sell_item/market_sell_item.tscn")
const PAGE := 1
const SLOT_COUNT := 6

var last_error := ""
var _catalog: Object
var _names: Dictionary = {}
var _icons: Dictionary = {}
var _title_delta_y := 0
var _detail_portrait: Node2D
static var _scene_geometry: Dictionary = {}


func _ready() -> void:
	_detail_portrait = Common.attach($Bounds/PortraitClip)


func _text(id: int) -> String:
	return _catalog.text_message(Msg.SOURCE, id)


func configure(catalog: Object) -> bool:
	_catalog = catalog
	_names = catalog.text_messages("common/item_mon.dat")
	if not $Bounds/Accept.configure_option(catalog, Footer.Glyph.OK) or \
			not $Bounds/Back.configure_option(catalog, Footer.Glyph.BACK):
		last_error = "Market sell footer sprites are unavailable."
		push_error(last_error)
		return false
	$Bounds/Title.text = _text(Msg.Id.MARKET_SELL_TITLE)
	return true


static func geometry() -> Dictionary:
	if _scene_geometry.is_empty():
		var page: Node = TEMPLATE.instantiate()
		var bounds: Control = page.get_node("Bounds")
		var area := Rect2i(Vector2i(bounds.position), Vector2i(bounds.size))
		var slots: Array[Rect2i] = []
		for index in range(SLOT_COUNT):
			slots.append(Rect2i(area.position + Vector2i(12 + 32 * index, 27), Vector2i(30, 30)))
		var footers: Array[Rect2i] = []
		for footer: Control in [page.get_node("Bounds/Accept"), page.get_node("Bounds/Back")]:
			footers.append(UI.control_rect(footer, area))
		var dialog := Rect2i(area.position + Vector2i(34, 67), Vector2i(160, 80))
		_scene_geometry = {"panel": area, "slots": slots, "footers": footers, "dialog": dialog,
			"yes": Rect2i(dialog.position + Vector2i(20, 54), Vector2i(44, 16)),
			"no": Rect2i(dialog.position + Vector2i(96, 54), Vector2i(44, 16))}
		page.free()
	return _scene_geometry


## 命中区：格阵按「当前页的 6 格」映射（光标是全局下标，`SlotGrid` 每页一行 6 格）。
static func regions(paint: Dictionary) -> Array[Dictionary]:
	var data := geometry()
	var state := int(paint.get("window_state", 0))
	var result: Array[Dictionary] = []
	if paint.get("network_market_waiting", false) or state not in UI.BODY_PHASES:
		return result
	var price_open := bool(paint.get("network_market_sell_price_open", false))
	var confirming := bool(paint.get("network_market_sell_confirming", false))
	if confirming:
		var selected := int(paint.get("network_market_sell_confirm", 0))
		for index in range(2):
			var key: int = TouchCode.Key.OK if index == selected else \
				(TouchCode.Pad.LEFT if index == 0 else TouchCode.Pad.RIGHT)
			result.append(UI._region(key, data.yes if index == 0 else data.no))
	elif price_open:
		var origin: Vector2i = data.panel.position + Vector2i(34, 25)
		var rects: Array[Rect2i] = IdPad.cell_rects()
		for index in rects.size():
			var rect := Rect2i(origin + Vector2i(Vector2(rects[index].position) * 0.75),
				Vector2i(Vector2(rects[index].size) * 0.75))
			result.append(UI._region(UI.NUMBER_PAD_KEYS[index], rect))
	else:
		var cursor := int(paint.get("network_market_sell_selected", 0))
		result.append_array(Common.grid_regions(data.slots, cursor % SLOT_COUNT, SLOT_COUNT))
	if state == 4:
		if confirming:
			result.append(UI._region(TouchCode.Key.OK, data.footers[0]))
		result.append(UI._region(TouchCode.Key.BACK, data.footers[1]))
	return result


func present(paint: Dictionary) -> void:
	var state := int(paint.get("window_state", 0))
	visible = paint.scene == 15 and paint.get("network_market_open", false) and \
		int(paint.get("network_market_page", 0)) == PAGE and \
		not paint.get("network_detail", false) and state != -4
	if not visible:
		return
	var bounds: Control = $Bounds
	var normal := Rect2i(Vector2i(bounds.position), Vector2i(bounds.size))
	var rect := UI.box4_window_rect(normal, state)
	var delta := rect.position - normal.position
	$Frame.phase = state
	modulate.a = UI.phase_alpha(state)
	_title_delta_y = UI.follow_window_title($Bounds/Title, delta.y, _title_delta_y)
	var content := state in UI.BODY_PHASES
	var price_open := bool(paint.get("network_market_sell_price_open", false))
	var confirming := bool(paint.get("network_market_sell_confirming", false))
	var slots: Array = paint.get("network_market_sell_slots", [])
	var selected := clampi(int(paint.get("network_market_sell_selected", 0)),
		0, maxi(slots.size() - 1, 0))
	var browsing := content and not price_open
	$Bounds/Strip.visible = browsing
	$Bounds/PortraitPanel.visible = browsing
	$Bounds/PortraitClip.visible = browsing
	$Bounds/Name.visible = browsing
	$Bounds/IdPad.visible = content and price_open and not confirming
	if price_open and not confirming:
		$Bounds/IdPad.set_cursor(int(paint.get("network_market_sell_price_cursor", 0)))
	_present_slots(slots, selected, browsing)
	_present_detail(slots, selected)
	_present_dialog(paint, price_open, confirming, content)
	$Bounds/Accept.visible = state == 4 and confirming
	$Bounds/Back.visible = state == 4


## 精灵条：全部候选交给 `SlotGrid`，它按光标自己算窗口、选区与滚动条。
func _present_slots(slots: Array, selected: int, content: bool) -> void:
	var grid: Control = $Bounds/Grid
	grid.visible = content
	if not content:
		return
	grid.call("bind", slots, maxi(slots.size(), 1), _describe_slot)
	grid.call("set_cursor", selected)


func set_accept_visible(value: bool) -> void:
	$Bounds/Accept.visible = value


func set_title(value: String) -> void:
	$Bounds/Title.text = value


## `SlotGrid` 的绘制回调：球图标／品级色／队伍与装备标记都是状态机算好的字段。
func _describe_slot(entry: Variant, _index: int) -> Dictionary:
	if not entry is Dictionary:
		return {}
	var grade := int(entry.get("grade", -1))
	return {
		"icon": _icon(int(entry.get("icon_id", -1))),
		"grade": SlotGrade.BALL_GRADE_RGB[grade] \
			if grade in range(SlotGrade.BALL_GRADE_RGB.size()) else null,
		"marked": bool(entry.get("marked", false)),
		"equipped": bool(entry.get("equipped", false)),
	}


func _icon(icon_id: int) -> Texture2D:
	if icon_id < 0 or _catalog == null:
		return null
	if not _icons.has(icon_id):
		_icons[icon_id] = _catalog.item_icon(icon_id)
	return _icons[icon_id]


func _present_detail(slots: Array, selected: int) -> void:
	if selected >= slots.size():
		_detail_portrait.visible = false
		$Bounds/Name.text = ""
		return
	var species := int((slots[selected] as Dictionary).get("species", -1))
	Common.present_portrait(_detail_portrait, species, _catalog, Vector2.ZERO)
	# 详情立绘是持续播放的（原生 `Menu_detailDrawMonster` 自己推进帧，不是静帧）。
	_detail_portrait.set_running(true)
	$Bounds/Name.text = str(_names.get("item_mon.group.%d.name" % species, ""))


func _present_dialog(paint: Dictionary, price_open: bool, confirming: bool, content: bool) -> void:
	var dialog: Control = $Bounds/Dialog
	dialog.visible = content and price_open
	if not dialog.visible:
		return
	dialog.position = Vector2(34, 67 if confirming else 130)
	$Bounds/Dialog/Prompt.text = _text(Msg.Id.MARKET_PRICE_PROMPT)
	$Bounds/Dialog/Label.text = _text(Msg.Id.MARKET_PRICE_LABEL)
	$Bounds/Dialog/Value.text = str(int(paint.get("network_market_sell_price", 0)))
	$Bounds/Dialog/Unit.text = "G"
	$Bounds/Dialog/ValueBox.background_color = Color("#808080") if confirming else Color("#FF9200")
	$Bounds/Dialog/Value.color = Color.WHITE if confirming else Color.BLACK
	var choice := int(paint.get("network_market_sell_confirm", 0))
	$Bounds/Dialog/Yes.present(_text(Msg.Id.ANSWER_YES), choice == 0)
	$Bounds/Dialog/No.present(_text(Msg.Id.ANSWER_NO), choice == 1)
	$Bounds/Dialog/Yes.visible = confirming
	$Bounds/Dialog/No.visible = confirming
