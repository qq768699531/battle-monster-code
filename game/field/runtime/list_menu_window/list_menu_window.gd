extends "res://game/field/runtime/field_window/field_window.gd"

## `Game_Menu_List_Draw` 那一族竖排卡片菜单的共用部分：公会列表（`Field_Guild_List`，状态 6）、
## 精灵管理所（`Game_Monster_List`，状态 21）、商店列表（`Field_Item_List`，状态 12）。
##
## 三页的原生绘制都是同一套：`mPaint` → `Game_Menu_List_Draw` 逐行画 118×20 的框，
## 未选中框与字同色、选中框换成亮色而字写白。公会／商店共用标准上下移动与确认键；
## 怪物管理所保留自己的方向键和无开合锁行为。行表来源、行数与确认落点由子页决定。

## `JC_grpSetRGB(0x196485)`：未选中框与字色，也是 `Menu_Item_DrawList` 的外框色。
const BORDER := Color("#196485")
## `JC_grpSetRGB(0x7AD0FA)`：选中框色（选中行的字写白色）。
const SELECTED_BORDER := Color("#7ad0fa")

## `FieldData+0x14`／`GameData.transition_parameter_bits` 的那一个游标。
var cursor := 0

var _assets: Node
var _cards: Array[Button] = []


func _ready() -> void:
	super()
	var index := 0
	while body.has_node("Option%d" % index):
		var card := body.get_node("Option%d" % index) as Button
		_cards.append(card)
		window.set_body_content(card)
		index += 1


## 本页的行文案（`msg` 记录号，顺序即 `Content/Option0` 起的卡片）。
func row_messages() -> Array:
	return []


## 子页实现：−5／点当前行要做的事（进下一页、或原生瞬时关页）。
func _confirm() -> void:
	pass


## 输入前置守卫：默认关页中与开合动画中都不接输入。
## `Game_Monster_List` 的 `mRun` 是空壳、没有开合锁定，那一页覆盖成只看关页标志。
func _accepts_input() -> bool:
	return not _closing and not window.is_transitioning()


func handle_key(key: String) -> bool:
	if not _accepts_input():
		return true
	match key:
		"ArrowUp":
			_move(-1)
		"ArrowDown":
			_move(1)
		"Enter", "Space":
			_confirm()
		"Escape", "Backspace":
			close()
		_:
			return false
	return true


func _card(index: int) -> Button:
	return _cards[index]


func _select(index: int) -> void:
	if not _accepts_input():
		return
	if index == cursor:
		_confirm()
		return
	cursor = index
	_render()


## −1／−2：游标按行数循环（原生的 `(游标 ± 1) % 条数`）。
func _move(step: int) -> void:
	var count := row_messages().size()
	if count == 0:
		return
	cursor = posmod(cursor + step, count)
	_render()


func _render() -> void:
	var messages := row_messages()
	for index in range(messages.size()):
		var card := _card(index)
		var chosen: bool = index == cursor
		card.present(_assets.text_message(Msg.SOURCE, messages[index]), chosen)
