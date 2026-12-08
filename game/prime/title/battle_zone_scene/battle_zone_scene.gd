@tool
extends Control
## 战斗区域首页：Online_Battle_Zone_DrawInfo 的 120×156 战绩面板与六个入口。
## 数值行的单位由消息 252／254／255 提供；正文窗与页脚由 notice_view 持有。

const UI_THEME = preload("res://engine/ui/native_label/ui_theme.tres")
const TextLayout = preload("res://engine/ui/native_text_layout/native_text_layout.gd")
const UI = preload("res://game/prime/ui/layout/layout.gd")
const BUTTON_COUNT := 6
const SCENE_PATH := "res://game/prime/title/battle_zone/battle_zone.tscn"

var last_error := ""
var _battle_headings: Dictionary = {}
var _catalog: Object
## 五个小标题（原生 `JC_fxt2Return(250／251／253／256／257)`）。
const HEADING_IDS: Array[int] = [Msg.Id.BATTLE_ZONE_MY_RANK, Msg.Id.BATTLE_ZONE_RANK_CHANGE,
	Msg.Id.BATTLE_ZONE_RANK_RECORD, Msg.Id.BATTLE_ZONE_FRIENDLY_RECORD,
	Msg.Id.BATTLE_ZONE_OFFLINE_RESULT]
## 六个入口按钮（原生 `JC_fxt2Return(258 + 序号)`）。
const BUTTON_IDS: Array[int] = [Msg.Id.BATTLE_ZONE_QUICK, Msg.Id.BATTLE_ZONE_RANKED,
	Msg.Id.BATTLE_ZONE_FRIENDLY, Msg.Id.BATTLE_ZONE_CHALLENGE, Msg.Id.BATTLE_ZONE_RANKING,
	Msg.Id.BATTLE_ZONE_RECORD]
static var _default_button_rects: Array[Rect2i] = []
@onready var statistics_panel: Control = $Bounds/Statistics/Panel
@onready var stat_rows: Array[Node] = $Bounds/Statistics/Rows.get_children()
@onready var _rows_container: VBoxContainer = $Bounds/Statistics/Rows
@onready var _heading: Control = $Bounds/Statistics/Heading
@onready var _buttons: VBoxContainer = $Bounds/Buttons
@onready var _bounds: Control = $Bounds
@onready var _frame_preview: Control = $FramePreview
@onready var _title_preview: Control = $TitlePreview


func _ready() -> void:
	var preview := Engine.is_editor_hint() or get_tree().current_scene == self
	_frame_preview.visible = preview
	_title_preview.visible = preview


func configure(catalog: Object) -> bool:
	_catalog = catalog
	for id: int in HEADING_IDS:
		var text: String = _catalog.text_message(Msg.SOURCE, id)
		if text.is_empty():
			last_error = "Battle-zone text is unavailable: %d" % id
			push_error(last_error)
			return false
		var layout := TextLayout.layout(text, UI_THEME.default_font,
			UI_THEME.default_font_size, 0, false, Color("#FFFFAD"))
		if not layout.error.is_empty():
			last_error = layout.error
			push_error(last_error)
			return false
		_battle_headings[id] = layout.lines[0]
	var units: Dictionary = {}
	for id: int in [Msg.Id.BATTLE_ZONE_RANK_UNIT, Msg.Id.BATTLE_ZONE_WIN_UNIT,
			Msg.Id.BATTLE_ZONE_LOSS_UNIT]:
		var text: String = _catalog.text_message(Msg.SOURCE, id)
		if text.is_empty():
			last_error = "Battle-zone unit is unavailable: %d" % id
			push_error(last_error)
			return false
		units[id] = text
	for row: Control in stat_rows:
		row.configure_units(units)
	return true


func attach_window(window: Control) -> void:
	_bounds.visible = false
	window.set_content(_bounds)
	window.set_body_content(_bounds)


func present(paint: Dictionary) -> void:
	var state: int = paint.get("window_state", UI.WINDOW_PHASE.HIDDEN)
	visible = paint.scene == 15 and paint.get("network_battle_zone", false) and \
		int(paint.get("network_battle_page", 0)) == 0 and \
		not paint.get("network_detail", false) and \
		state not in [UI.WINDOW_PHASE.HIDDEN, UI.WINDOW_PHASE.CLOSED]
	_bounds.visible = visible
	if not visible:
		return
	_buttons.notification(Container.NOTIFICATION_SORT_CHILDREN)
	_rows_container.notification(Container.NOTIFICATION_SORT_CHILDREN)
	_heading.set_line(_battle_headings[Msg.Id.BATTLE_ZONE_MY_RANK])
	for row: Control in stat_rows:
		row.present(_battle_headings, paint.get("network_battle_stats", {}))
	var buttons := _buttons.get_children()
	for index in range(buttons.size()):
		buttons[index].caption = _catalog.text_message(Msg.SOURCE, BUTTON_IDS[index])
		buttons[index].selected = index == int(paint.get("network_battle_selected", 0))


static func battle_zone_button_rect(index: int) -> Rect2i:
	if _default_button_rects.is_empty():
		var scene: PackedScene = load(SCENE_PATH)
		var page = scene.instantiate()
		_default_button_rects.assign(page.button_rects())
		page.free()
	return _default_button_rects[index]


func button_rects() -> Array[Rect2i]:
	var result: Array[Rect2i] = []
	var bounds: Control
	var buttons: VBoxContainer
	if is_inside_tree():
		bounds = _bounds
		buttons = _buttons
	else:
		bounds = $Bounds
		buttons = $Bounds/Buttons
	var y := 0.0
	for button: Control in buttons.get_children():
		if is_inside_tree():
			result.append(Rect2i(button.get_global_rect()))
		else:
			var minimum := button.get_combined_minimum_size()
			result.append(Rect2i(bounds.position + buttons.position + Vector2(0, y), Vector2(buttons.size.x, minimum.y)))
			y += minimum.y + buttons.get_theme_constant("separation")
	return result
