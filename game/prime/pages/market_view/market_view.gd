extends Node2D
## 精灵市场主页（原生 `Online_Auction_List_mPaint`）：窗口 228×208 居中于 (86,16)，
## 标题 279 在 (200,27)，三个入口 280／281／282 是窗口内 x=55、y=53/96/139 的 118×20 按钮
## （原生 `Game_Menu_List_Draw` 的步距 43）。本页只画菜单，OK 后的去向由 `market_runtime` 决定；
## 其余五页各自的窗口与绘制在自己的目录里。

const UI = preload("res://game/prime/ui/layout/layout.gd")
const WindowTransition = preload("res://engine/ui/window_transition/window_transition.gd")
const Footer = preload("res://engine/ui/window_footer/window_footer.gd")
const BUTTON_COUNT := 3
const SCENE_PATH := "res://game/prime/pages/market_view/market_view.tscn"

var last_error := ""
var _catalog: Object
@onready var _bounds: Control = $Bounds
@onready var _body_clip: Control = $Bounds/BodyClip
@onready var _buttons: VBoxContainer = $Bounds/BodyClip/Body/Buttons
## 交易入口按钮（原生 `JC_fxt2Return(280 + 序号)`：出售／购买／出售精灵）。
const BUTTON_IDS: Array[int] = [Msg.Id.MARKET_SELL, Msg.Id.MARKET_BUY, Msg.Id.MARKET_SELL_MONSTER]


func _ready() -> void:
	$Frame.set_content(_bounds)
	$Frame.set_body_content(_body_clip)
	_body_clip.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


func _text(id: int) -> String:
	return _catalog.text_message(Msg.SOURCE, id)


func configure(catalog: Object) -> bool:
	_catalog = catalog
	if not $Frame.configure_footer(catalog, WindowTransition.FooterSlot.LEFT, Footer.Glyph.OK) or \
			not $Frame.configure_footer(catalog, WindowTransition.FooterSlot.RIGHT, Footer.Glyph.BACK):
		last_error = "Market footer sprites are unavailable."
		push_error(last_error)
		return false
	return true


static func geometry() -> Dictionary:
	return UI.scene_geometry(SCENE_PATH)


func layout_geometry() -> Dictionary:
	var bounds: Control
	var buttons: VBoxContainer
	if is_node_ready():
		bounds = _bounds
		buttons = _buttons
	else:
		bounds = $Bounds
		buttons = $Bounds/BodyClip/Body/Buttons
	var result := UI.menu_geometry(bounds, buttons, [])
	result.footers = [$Frame.footer_rect(WindowTransition.FooterSlot.LEFT),
		$Frame.footer_rect(WindowTransition.FooterSlot.RIGHT)]
	return result


static func regions(paint: Dictionary) -> Array[Dictionary]:
	if int(paint.get("network_market_page", 0)) != 0:
		return []
	var data: Dictionary = paint.get("network_market_geometry", geometry())
	return UI.menu_regions(data, int(paint.get("network_market_selected", 0)),
		int(paint.get("window_state", UI.WINDOW_PHASE.HIDDEN)))


func presentation_window() -> Control:
	return $Frame


func present(paint: Dictionary) -> void:
	var state := int(paint.get("window_state", UI.WINDOW_PHASE.HIDDEN))
	visible = paint.scene == 15 and paint.get("network_market_open", false) and \
		int(paint.get("network_market_page", 0)) == 0 and not paint.get("network_detail", false) and \
		state not in [UI.WINDOW_PHASE.HIDDEN, UI.WINDOW_PHASE.CLOSED]
	if not visible:
		return
	modulate.a = $Frame.present_player_phase(state, false, self)
	$Frame.set_title(_text(Msg.Id.MARKET_TITLE))
	_buttons.visible = true
	var selected := int(paint.get("network_market_selected", 0))
	for index in range(BUTTON_COUNT):
		var button = _buttons.get_child(index)
		button.caption = _text(BUTTON_IDS[index])
		button.selected = index == selected
	$Frame.set_footer_visible(WindowTransition.FooterSlot.LEFT, true)
	$Frame.set_footer_visible(WindowTransition.FooterSlot.RIGHT, true)
