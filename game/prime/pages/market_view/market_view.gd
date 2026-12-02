extends Node2D
## 精灵市场主页（原生 `Online_Auction_List_mPaint`）：窗口 228×208 居中于 (86,16)，
## 标题 279 在 (200,27)，三个入口 280／281／282 是窗口内 x=55、y=53/96/139 的 118×20 按钮
## （原生 `Game_Menu_List_Draw` 的步距 43）。本页只画菜单，OK 后的去向由 `market_runtime` 决定；
## 其余五页各自的窗口与绘制在自己的目录里。

const UI = preload("res://game/prime/ui/layout/layout.gd")
const BUTTON_COUNT := 3
const SCENE_PATH := "res://game/prime/pages/market_view/market_view.tscn"

var last_error := ""
var _catalog: Object
## 交易入口按钮（原生 `JC_fxt2Return(280 + 序号)`：出售／购买／出售精灵）。
const BUTTON_IDS: Array[int] = [Msg.Id.MARKET_SELL, Msg.Id.MARKET_BUY, Msg.Id.MARKET_SELL_MONSTER]
var _title_delta_y := 0


func _text(id: int) -> String:
	return _catalog.text_message(Msg.SOURCE, id)


func configure(catalog: Object) -> bool:
	_catalog = catalog
	if not $Bounds/Accept.configure_option(catalog, 0) or not $Bounds/Back.configure_option(catalog, 1):
		last_error = "Market footer sprites are unavailable."
		push_error(last_error)
		return false
	return true


static func geometry() -> Dictionary:
	return UI.scene_geometry(SCENE_PATH)


func layout_geometry() -> Dictionary:
	return UI.page_geometry(self)


static func regions(paint: Dictionary) -> Array[Dictionary]:
	if int(paint.get("network_market_page", 0)) != 0:
		return []
	var data: Dictionary = paint.get("network_market_geometry", geometry())
	return UI.menu_regions(data, int(paint.get("network_market_selected", 0)), int(paint.get("window_state", 0)))


func present(paint: Dictionary) -> void:
	var state := int(paint.get("window_state", 0))
	visible = paint.scene == 15 and paint.get("network_market_open", false) and \
		int(paint.get("network_market_page", 0)) == 0 and not paint.get("network_detail", false) and \
		state != -4
	if not visible:
		return
	var bounds: Control = $Bounds
	var normal := Rect2i(Vector2i(bounds.position), Vector2i(bounds.size))
	var rect := UI.box4_window_rect(normal, state)
	var delta := rect.position - normal.position
	$Frame.phase = state
	modulate.a = UI.phase_alpha(state)
	$Bounds/Title.text = _text(Msg.Id.MARKET_TITLE)
	_title_delta_y = UI.follow_window_title($Bounds/Title, delta.y, _title_delta_y)
	var BODY_PHASES: Array = UI.BODY_PHASES
	$Bounds/Buttons.visible = state in BODY_PHASES
	var selected := int(paint.get("network_market_selected", 0))
	for index in range(BUTTON_COUNT):
		var button = $Bounds/Buttons.get_child(index)
		button.caption = _text(BUTTON_IDS[index])
		button.selected = index == selected
	$Bounds/Accept.visible = state == 4
	$Bounds/Back.visible = state == 4
