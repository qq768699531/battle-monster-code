extends Control
const WindowTransition = preload("res://engine/ui/window_transition/window_transition.gd")
const Footer = preload("res://engine/ui/window_footer/window_footer.gd")

@onready var window: Control = $Window

@onready var body: Control = $Body
@onready var _cards: Array[Button] = [$Body/Option0, $Body/Option1]

## 原生 `Game_Book_List`（GAME_STATE_BOOK_LIST）：228×208 窗口、标题「图鉴」，
## 两个 118×20 选项「精灵」／「技能书」。
##
## 依据：`Game_Book_List_init`（把选项数 2 与开窗计数 1 写进 GameData）、
## `Game_Book_List_mPaint` → `Game_Menu_List_Draw`（窗口 228×208、
## 按钮 x = (宽-118)/2、行距 (高-36)/(n+1)、选中边框 0x7AD0FA／未选中 0x196485、填充 0xE1B2F）、
## `Game_Book_List_mKeyPressed`（上／下在两个选项间切换，OK 进图鉴，
## CLR 回地图）。

signal page_requested(page: int)
signal back_requested

## `JC_fxt2Return(98)`／`(99)`：精灵／技能书。
const PAGE_MESSAGES := [Msg.Id.BOOK_MONSTER_PAGE, Msg.Id.BOOK_SKILL_PAGE]
const SELECTED_BORDER := Color("#7ad7ff")
const BORDER := Color("#196485")

var selected := 0

var _assets: Node


func _ready() -> void:
	window.set_content(body)
	var footer: Array[Node] = [
		%AcceptHit, %BackHit,
	]
	window.set_body_children(body, footer)
	for index in range(PAGE_MESSAGES.size()):
		var card: Button = _cards[index]
		card.pressed.connect(_select.bind(index))
	%AcceptHit.pressed.connect(_confirm)
	%BackHit.pressed.connect(func(): back_requested.emit())


func present(assets: Node) -> void:
	_assets = assets
	window.set_title(assets.text_message(Msg.SOURCE, Msg.Id.BOOK_TITLE))
	if not window.configure_footer(assets, WindowTransition.FooterSlot.LEFT, Footer.Glyph.OK) or \
			not window.configure_footer(assets, WindowTransition.FooterSlot.RIGHT, Footer.Glyph.BACK):
		push_error("Book window footer sprites are unavailable.")
		return
	window.set_footer_visible(WindowTransition.FooterSlot.LEFT, true)
	window.set_footer_visible(WindowTransition.FooterSlot.RIGHT, true)
	selected = 0
	_render()
	show()
	window.open_window()


func handle_key(key: String) -> bool:
	if window.is_transitioning():
		return true
	match key:
		"ArrowUp", "ArrowDown":
			selected = 1 - selected
			_render()
		"Enter", "Space":
			_confirm()
		"Escape", "Backspace":
			back_requested.emit()
		_:
			return false
	return true


func _confirm() -> void:
	page_requested.emit(selected)


func _select(index: int) -> void:
	if window.is_transitioning():
		return
	if index == selected:
		_confirm()
		return
	selected = index
	_render()


func _render() -> void:
	for index in range(PAGE_MESSAGES.size()):
		var card: Button = _cards[index]
		card.present(_assets.text_message(Msg.SOURCE, PAGE_MESSAGES[index]), index == selected)
