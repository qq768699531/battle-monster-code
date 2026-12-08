extends Control
const WindowTransition = preload("res://engine/ui/window_transition/window_transition.gd")
const Footer = preload("res://engine/ui/window_footer/window_footer.gd")

@onready var window: Control = $Window
@onready var body: Control = $Body

## 原生 `Game_Book_Skill`（GAME_STATE_BOOK_SKILL）：228×227 窗口。
##
## 依据：
## * `Game_Book_Skill_init`：开窗 + 技能书条数（`Item_passiveCount`）。
## * `Menu_skill_DrawBookList`：标题「图鉴」、副标题 `JC_fxt2Return(166)`「[技能书]」居中、
##   格框 (x+8, y+43, 212, 132)、6×4 个 30×30 格子（步距 32，起点 (x+11, y+46)）、
##   右侧 124 高的滚动条、下方 32 高的详情（NO. + 品级色的 `[ 名称 ]` + 白色说明）。
## * `Game_Book_Skill_mKeyPressed`：四方向按 6 的倍数取模移动、CLR 回图鉴目录，OK 无动作。
## 技能书不是分类表，168 条正好 7 页，所以格子里不会出现 X 帧。

signal back_requested
signal selected(item_id: int)

const Book = preload("res://game/menu/book/book_model/book_model.gd")
const TextLayout = preload("res://engine/ui/native_text_layout/native_text_layout.gd")
const SlotFrame = preload("res://game/menu/party/slot_frame/slot_frame.gd")
const SlotFrames = preload("res://game/menu/party/slot_frames/slot_frames.gd")
const SlotGrade = preload("res://game/menu/party/slot_grade/slot_grade.gd")
const ScrollText = preload("res://engine/ui/scroll_text/scroll_text.tscn")
const SKILL_TEXT_SOURCE := "common/item_skill.dat"
const CELL_COLUMNS := 6
const CELL_ROWS := 4
## 无品级／越界品级落到默认调色板 `#C6`，即品级 0 的白
## （`Item_stdGradeINDEX@0x812C8` 越界返回空串，`Item_stdGradeRGB@0x81318` 越界返回 `0xFFFFFF`）。
const WHITE_GRADE_INDEX := 0

var cursor := 0
var scroll := 0

var _assets: Node
var _catalog: GameplayData
var _knowledge: Dictionary = {}
var _messages: Dictionary = {}
var _cell_frames: Array[Texture2D] = []
var _count := 0
var _desc_width := 0.0
var _desc_scroll: Node2D


func _ready() -> void:
	window.set_content(body)
	var footer: Array[Node] = [
		%AcceptHit, %BackHit,
	]
	window.set_body_children(body, footer)
	_desc_scroll = ScrollText.instantiate()
	%Detail/DescClip.add_child(_desc_scroll)
	%Grid.focused.connect(_on_slot_focused)
	%Grid.activated.connect(_on_slot_activated)
	%AcceptHit.pressed.connect(_accept)
	%BackHit.pressed.connect(_back)


func present(assets: Node, catalog: GameplayData, knowledge: Dictionary) -> void:
	_assets = assets
	_catalog = catalog
	_knowledge = knowledge
	_messages = assets.text_messages(SKILL_TEXT_SOURCE)
	_count = mini(catalog.passives.size(), Book.SKILL_SLOTS)
	_load_frames()
	window.set_title(assets.text_message(Msg.SOURCE, Msg.Id.BOOK_TITLE))
	%Subtitle.text = assets.text_message(Msg.SOURCE, Msg.Id.BOOK_SKILL_SUBTITLE)
	if not window.configure_footer(assets, WindowTransition.FooterSlot.LEFT, Footer.Glyph.OK) or \
			not window.configure_footer(assets, WindowTransition.FooterSlot.RIGHT, Footer.Glyph.BACK):
		push_error("Book window footer sprites are unavailable.")
		return
	window.set_footer_visible(WindowTransition.FooterSlot.LEFT, true)
	window.set_footer_visible(WindowTransition.FooterSlot.RIGHT, true)
	cursor = 0
	scroll = 0
	_render()
	show()
	window.open_window()


func handle_key(key: String) -> bool:
	if window.is_transitioning():
		return true
	match key:
		"Escape", "Backspace":
			_back()
		"ArrowUp":
			_step(-CELL_COLUMNS)
		"ArrowDown":
			_step(CELL_COLUMNS)
		"ArrowLeft":
			_step(-1)
		"ArrowRight":
			_step(1)
		"Enter", "Space":
			_accept()
		_:
			return false
	return true


func _back() -> void:
	back_requested.emit()


func _select_slot(index: int) -> void:
	cursor = index
	_render()


func _step(delta: int) -> void:
	cursor = Book.step_skill_cursor(cursor, delta, _count)
	scroll = Book.skill_scroll(cursor, scroll)
	_render()


func _load_frames() -> void:
	# 格底四帧（`Menu_winDrawIcon16`）与其它页面共用 `assets/ui/slot/` 的同一份切片。
	_cell_frames = SlotFrames.frames()


func _render() -> void:
	var slots := Book.skill_cursor_slots(_count)
	%Grid.cell_frames = _cell_frames
	%Grid.set_rows(CELL_ROWS)
	%Grid.focus_enabled = true
	var entries: Array = []
	for index in range(_count):
		if Book.contains(_knowledge, Book.BOOK_SKILLS, index):
			entries.append(index)
		else:
			entries.append(null)
	%Grid.bind(entries, slots, _describe_slot)
	%Grid.set_cursor(cursor)
	_render_detail()


func _on_slot_focused(index: int) -> void:
	cursor = index
	_render()


func _on_slot_activated(index: int) -> void:
	_on_slot_focused(index)
	_accept()


func _accept() -> void:
	if cursor < 0 or cursor >= _count or not Book.contains(_knowledge, Book.BOOK_SKILLS, cursor):
		return
	var item_id := ItemKind.id_of(ItemKind.Kind.SKILL_BOOK, cursor)
	if _catalog.item(item_id) != null:
		selected.emit(item_id)


func _describe_slot(index: int, _slot: int) -> Dictionary:
	if index >= _count or not Book.contains(_knowledge, Book.BOOK_SKILLS, index):
		return {}
	var record: ItemDefinition = _catalog.item(ItemKind.id_of(ItemKind.Kind.SKILL_BOOK, index))
	if record == null:
		return {}
	var icon: Variant = _assets.item_icon(int(record.icon))
	var grade: Variant = null
	if record.grade_index in range(SlotGrade.ITEM_GRADE_RGB.size()):
		grade = SlotGrade.ITEM_GRADE_RGB[record.grade_index]
	return {
		"icon": icon,
		"grade": grade,
	}


func _render_detail() -> void:
	var detail: Control = %Detail
	var found := cursor < _count and Book.contains(_knowledge, Book.BOOK_SKILLS, cursor)
	var number := 0
	if found:
		number = cursor + 1
	detail.get_node("Number").present("%03d" % number)
	var record: ItemDefinition = null
	var name := ""
	if found:
		record = _catalog.item(ItemKind.id_of(ItemKind.Kind.SKILL_BOOK, cursor))
		name = str(_messages.get("item_skill.group.%d.name" % cursor, ""))
	# 说明取道具记录自己的正文（与 `menu/items.gd` 的书籍结果行同一入口）；记录没有说明槽时
	# 原生 `Menu_skill_DrawBookList` 也不画这一行，所以留空而不是回落其它来源。
	var description := ""
	if found and record != null and not record.result_description_record.is_empty():
		description = str(_messages.get(record.result_description_record, ""))
	var name_label: Control = detail.get_node("Name")
	var name_text := ""
	if not name.is_empty():
		name_text = "[ %s ]" % name
	name_label.text = name_text
	_paint_line(name_label, name_label.text, _grade_color(record))
	var label: Control = detail.get_node("DescClip/Desc")
	label.text = description
	_desc_width = 0.0
	label.position.x = 0.0
	_desc_scroll.configure(label, null, 0.0, %Detail/DescClip.size.x, 40.0)
	if description.is_empty():
		return
	var layout := _paint_line(label, description, SlotGrade.ITEM_GRADE_RGB[WHITE_GRADE_INDEX])
	if layout.is_empty():
		return
	_desc_width = 0.0
	if not layout.lines.is_empty():
		_desc_width = layout.lines[0].width
	_desc_scroll.configure(label, null, _desc_width, %Detail/DescClip.size.x, 40.0)


## 品级 → 文字颜色：`Item_stdGradeINDEX@0x812C8` 只在品级 0..3 返回 `#C6..#C9`，
## 其余（含没有记录）返回空串，落到默认调色板 `#C6`（白）。颜色表直接复用格框描边那张
## `SlotGrade.ITEM_GRADE_RGB`（`Item_stdGradeRGB` 的 `CSWTCH.125[0..3]`），不另起一份。
func _grade_color(record: ItemDefinition) -> Color:
	var grade := WHITE_GRADE_INDEX
	if record != null:
		grade = record.grade_index
	if grade < 0 or grade >= SlotGrade.ITEM_GRADE_RGB.size():
		grade = WHITE_GRADE_INDEX
	return SlotGrade.ITEM_GRADE_RGB[grade]


## 用内联色标把一行正文染成 `color`，再由 `NativeLabel.set_line` 逐字形上色
## （与 `book_monster.gd` 的 ACTIVE SKILL 同一做法）。调用方先把 `text` 写进标签，
## 空正文只清掉上一次的行数据。
func _paint_line(label: Control, text: String, color: Color) -> Dictionary:
	if text.is_empty():
		return {}
	var markup := "[color=#%s]%s[/color]" % [color.to_html(false), text]
	var layout := TextLayout.layout(markup, label.theme.default_font,
		label.theme.default_font_size)
	if not layout.error.is_empty():
		push_error(layout.error)
		return {}
	label.set_line(layout.lines[0])
	return layout
