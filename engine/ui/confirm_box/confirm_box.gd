extends Control
## Box2 提示框：共用原生 DrawSelect（是／否）、DrawOk（确定）与 DrawMessage（无按钮）的正文及窗框。
##
## **组合，不继承窗口**：本页根是普通 `Control`，窗框是子实例 `WindowFrame`（`window_transition.tscn`），
## 正文、点线与按键在场景声明的 `ContentClip/ConfirmBody`，裁剪区随窗口动画同步。
## 场景根是实例的「继承场景」在导出转二进制时会把继承来的子节点属性压回
## 默认值（见 `docs/PROGRESS.md` 的导出一节），所以本族不再用继承场景；窗口接口
## （`open_window`／`close_window`／`window_size`／`phase`／`transition_finished`…）由本页转发一次，
## 宿主仍把本页当窗口用。
##
## 页脚本继承本件，只传正文与形态；窗框开合、正文折行、点线与按键摆位、光标与落键都在这里：
## - 窗高：按绘制入口与折行数交给 `ConfirmLayout`，纯消息不留点线与按键区；
## - 正文：`TextLayout.wrap_text` 折行后交给 `text_line_list`，顶在 `(8, 11)`；
## - 确认形态的点线：正文末行下 5 px，`x + 4` 起、长 `宽 − 8`、1 px 高；
## - 按键：点线下 5 px、44×16，是／否分别居中于 `宽/4` 与 `3×宽/4`，确定键居中；
## - 落键：方向键换光标（`move_selection`），OK 把当前光标当答案（`accept`），CLR 在选择页等价「否」；
##   触控/鼠标按到非光标的那颗键只移光标，再按一次才确认（原生按光标分配触控键：选中那颗发 −5，另一颗发 −3／−4）。
## 独立消息经 `present_*` 排队：当前开窗播完后收窗，发出收窗结束信号后才绑定新正文并开窗。
## 同一消息的光标、数量和等待指示由专用更新接口处理，不经过换窗队列。显式关闭会取消待显示的消息。

## 选择页（是／否）的结果：`accepted` 为是。
signal chosen(accepted: bool)
## 确定页（单个确认键）的结果。
signal confirmed
## 触控/鼠标点到不在光标上的那颗键（或数量阶段的中性态）：只把光标移过去。
## 数量框用它在“光标还没进框”时切到是／否阶段；一般确认框直接忽略。
signal choice_focused(index: int)
## 开合动画播完：与 `WindowTransition.transition_finished` 同一件事，本页转发一次给宿主。
signal transition_finished(opened: bool)
## 相位变化：转发 `WindowTransition.phase_changed`。
signal phase_changed(phase: int)

const ConfirmLayout = preload("res://engine/ui/confirm_layout/confirm_layout.gd")
const DialogSequence = preload("res://engine/ui/dialog_sequence/dialog_sequence.gd")
## 正文控制码（`#C`／`#P`／`[color=…]`）的唯一解析处：通用对话框与消息栈、对话正文共用。
const TextMarkup = preload("res://engine/ui/native_text_markup/native_text_markup.gd")
const TextLayout = preload("res://engine/ui/native_text_layout/native_text_layout.gd")
const UI_THEME = preload("res://engine/ui/native_label/ui_theme.tres")
const WindowTransition = preload("res://engine/ui/window_transition/window_transition.gd")

## `DrawMessage` 只画正文，不接受确认或取消。
enum Form { OK, SELECT, MESSAGE }

## 窗宽：原生 `Menu_win_Box2_DrawSelect(&width__0, …)` 的 160；正文按 `宽 − 16` 折行。
@export var width := 160
## 提示上方还有一格内容（道具／数量／价格行，原生 `Field_Item_DrawSelect` 那三页）：
## 置 true 时正文顶固定 38、点线 53、按键 58（`ConfirmLayout.ITEM_SELECT_*`），窗高由页面自己给。
@export var header := false
## 带价格行时整套下移 12 px（`ConfirmLayout.ITEM_SELECT_PRICE_ROW`，买卖正文顶 50）。
@export var header_offset := 0

@onready var window: WindowTransition = $WindowFrame
@onready var _assets: Node = get_node("/root/AssetCatalog")
@onready var _content_clip: Control = $ContentClip
@onready var _content: Control = $ContentClip/ConfirmBody
@onready var _lines: Control = $ContentClip/ConfirmBody/Lines
@onready var _divider: Control = $ContentClip/ConfirmBody/Divider
@onready var _confirm: Button = $ContentClip/ConfirmBody/Confirm
@onready var _yes: Button = $ContentClip/ConfirmBody/Yes
@onready var _no: Button = $ContentClip/ConfirmBody/No


## 窗框尺寸：与 `WindowFrame.window_size` 同一个值（`_present` 按折行数重算窗高）。
var window_size: Vector2i:
	get:
		if window != null:
			return window.window_size
		return Vector2i.ZERO
	set(value):
		if window != null:
			window.window_size = value


## 开合相位：与 `WindowFrame.phase` 同一个值。
var phase: int:
	get:
		if window != null:
			return window.phase
		return WindowTransition.BoxPhase.STABLE
	set(value):
		if window != null:
			window.phase = value


## 窗框种类：确认框在 `_ready` 里固定成 `BOX2`，这里转发给只读的宿主／测试。
var kind: int:
	get:
		if window != null:
			return window.kind
		return WindowTransition.BoxKind.BOX2
	set(value):
		if window != null:
			window.kind = value

var _form := Form.OK
var _body := ""
var _selected := 1
var _neutral := false
var _sequence: DialogSequence
var _status_base := ""
## 宿主用 `set_content()` 挂进来的正文节点（没挂过是 null）。
var body: Control = null


func _ready() -> void:
	_sequence = DialogSequence.new(self, window, _apply_presentation, transition_finished.emit)
	window.kind = WindowTransition.BoxKind.BOX2
	window.content_follows_window = true
	# `WindowFrame._ready` 在父脚本之前跑，那时 `window_size` 还是场景默认（`ZERO`），`_normal_rect`
	# 会退回场景里的 `Bounds` 矩形；这里先把单行窗高落一次，让 Box2 的矩形从正确的基准算。
	window.window_size = ConfirmLayout.select_size(width, 1)
	_content.set_anchors_preset(Control.PRESET_TOP_LEFT, true)
	window.content_geometry_changed.connect(_sync_content_clip)
	window.content_opacity_changed.connect(_sync_content_clip)
	window.content_visibility_changed.connect(_sync_content_clip)
	_sync_content_clip()
	window.transition_finished.connect(_on_window_transition_finished)
	window.phase_changed.connect(func(value: int) -> void: phase_changed.emit(value))
	# 窗口接口在本页只转发一次，页内仍用同一个 `_transition_finished` 钩子（子类会覆盖它）。
	transition_finished.connect(_transition_finished)
	_confirm.pressed.connect(accept)
	_yes.pressed.connect(_choose.bind(true))
	_no.pressed.connect(_choose.bind(false))
	# 是/否只接鼠标/触控；键盘落键由页面（`handle_key`）决定，避免按钮抢走焦点后 Enter 被双触发。
	for button: Button in [_confirm, _yes, _no]:
		button.focus_mode = Control.FOCUS_NONE


func _sync_content_clip() -> void:
	var rect: Rect2 = window.window_rect()
	var inset := Vector2.ONE * WindowTransition.BOX2_BORDER_WIDTH
	_content_clip.position = rect.position + inset
	_content_clip.size = (rect.size - inset * 2.0).max(Vector2.ZERO)
	_content.position = -inset
	_content.size = rect.size
	_content_clip.modulate.a = window.content_alpha()
	_content_clip.visible = window.content_visible()


## 开窗：宿主可能把整页藏着（场景里 `visible = false`），窗口是子节点，先把本页显示出来。
func open_window() -> void:
	_sequence.open()


func close_window() -> void:
	_sequence.close()


func is_transitioning() -> bool:
	return window.is_transitioning()


func stop_transition() -> void:
	_sequence.cancel()
	window.stop_transition()
	if visible:
		_sequence.mark_active()


func is_replacing() -> bool:
	return _sequence.replacing()


## Prime 的相位请求同样登记生命周期，动画仍由窗口播放器持有。
func present_player_phase(state: int) -> void:
	if state in [WindowTransition.BoxPhase.HIDDEN, WindowTransition.BoxPhase.CLOSED]:
		_sequence.cancel()
	elif state > 0:
		_sequence.mark_active()
	if not is_replacing():
		window.present_player_phase(state)


## 宿主把自己的内容挂进窗框正文区（`item_select` 的数量／价格行就是这么挂的）。
## 挂进来的节点记在 `body` 上：宿主之后用这个引用，不用写穿过窗口子实例的路径。
func set_content(node: Control) -> void:
	body = node
	window.set_content(node)


func set_title(value: String) -> void:
	window.set_title(value)


func set_chrome_alpha(alpha: float) -> void:
	window.set_chrome_alpha(alpha)


func set_chrome_visible(value: bool) -> void:
	window.set_chrome_visible(value)


func _on_window_transition_finished(opened: bool) -> void:
	_sequence.transition_finished(opened)


## 原生 `Menu_win_Box2_DrawOk`：一段正文 + 点线 + 确定键。
func present_message(text: String) -> void:
	_request_presentation(text, Form.OK, 0)


## 原生 `Menu_win_Box2_DrawMessage`：纯正文，供网络连接、加载等尚未完成的操作使用。
func present_status(text: String, indicator: String = "") -> void:
	var displayed := text
	if not indicator.is_empty():
		displayed = "%s %s" % [text, indicator]
	_request_presentation(displayed, Form.MESSAGE, 0, false, text)


## 原生 `Menu_win_Box2_DrawSelect`：一段正文 + 点线 + 是／否。`selected` 默认落在「否」。
func present_select(text: String, selected: int = 1) -> void:
	_request_presentation(text, Form.SELECT, selected)


## 原生 `Field_Item_DrawSelect` 的数量相位：是／否两颗画出来但都不选中（光标还不在框里）。
func present_neutral(text: String) -> void:
	_request_presentation(text, Form.SELECT, 1, true)


## 等待动画只更新当前消息的文字，不请求独立提示框。
func set_status_indicator(indicator: String) -> void:
	if _form != Form.MESSAGE:
		push_error("Cannot update the indicator of a non-status dialog.")
		return
	_present("%s %s" % [_status_base, indicator], Form.MESSAGE, 0)


## 数量步骤和选择高亮属于同一个交互，不请求独立确认框。
func set_neutral_selection(neutral: bool, selected: int = 1) -> void:
	_neutral = neutral
	_selected = int(selected != 0)
	_refresh_choices()


func _request_presentation(text: String, form: Form, selected: int,
		neutral: bool = false, status_base: String = "") -> void:
	_sequence.present({"text": text, "form": form, "selected": selected, "width": width,
		"neutral": neutral, "status_base": status_base})


func _apply_presentation(content: Dictionary) -> void:
	width = int(content.width)
	_status_base = String(content.status_base)
	_present(String(content.text), int(content.form), int(content.selected))
	if bool(content.neutral):
		_neutral = true
		_refresh_choices()


## 方向盘左右换是／否（原生选择页只有两颗键：0 是、1 否）。
func move_selection(change: int) -> void:
	if _form != Form.SELECT or is_transitioning():
		return
	_selected = posmod(_selected + change, 2)
	_refresh_choices()


## 数量阶段（`Field_Item_DrawSelect` 的 n4 = 0）也显示是/否；这时光标还没进框，
## 点任意一颗只会把光标移进去（`choice_focused`），再点一次才确认。
func set_choices_enabled(enabled: bool) -> void:
	for button: Button in [_confirm, _yes, _no]:
		button.disabled = not enabled


## 外部宿主统一管理触控命中区时，不让内部按钮抢走同一份输入。
func set_choice_mouse_enabled(enabled: bool) -> void:
	for button: Button in [_confirm, _yes, _no]:
		if enabled:
			button.mouse_filter = Control.MOUSE_FILTER_STOP
		else:
			button.mouse_filter = Control.MOUSE_FILTER_IGNORE


## OK／触控确认：确定页直接回报，选择页把当前光标当答案。
func accept() -> void:
	if _form == Form.MESSAGE or is_transitioning():
		return
	if _form == Form.OK:
		confirmed.emit()
	else:
		chosen.emit(_selected == 0)


## CLR：选择页等价于「否」（原生 `Battle_Run_mKeyPressed` 的 answer = 0 走回 MENU）；
## 确定页与 OK 同义（`Battle_Run_mKeyPressed` 的子状态 1 把 CLR 和 OK 都当推进）。
func cancel() -> void:
	if _form == Form.MESSAGE or is_transitioning():
		return
	if _form == Form.SELECT:
		chosen.emit(false)
	else:
		confirmed.emit()


func form() -> Form:
	return _form


func body_text() -> String:
	return _body


## 正文行的水平对齐（原生数量框 `Field_Item_DrawSelect` 的提示行是居中，普通消息仍是左对齐）。
## 行节点由 `text_line_list` 按需创建，所以要在 `present_*` 之后调用。`Plain` 是
## `plain_label`（用 `anchor` + 绘制原点对齐，没有宽度自适应的 `horizontal_alignment`），
## 所以居中时把绘制原点挪到行宽的一半；富文本行才用 `native_label.horizontal_alignment`。
func set_body_alignment(alignment: int) -> void:
	var width := _lines.size.x
	var origin := 0.0
	if alignment == 1:
		origin = width * 0.5
	elif alignment == 2:
		origin = width
	for index in range(1, _lines.get_child_count()):
		var row: Control = _lines.get_child(index)
		_align_row(row, alignment, origin)


func _align_row(row: Control, alignment: int, origin: float) -> void:
	for path: String in ["Line/Normal/Plain", "Line/Indented/Plain"]:
		var label: Variant = row.get_node_or_null(path)
		if label == null:
			continue
		var plain := false
		for property: Dictionary in label.get_property_list():
			if property.name == "anchor":
				plain = true
				break
		if plain:
			label.set("anchor", alignment)
			label.position.x = origin
		else:
			label.horizontal_alignment = alignment


func selection() -> int:
	return _selected


## 按稳态窗口矩形提供按键命中区，供外部输入宿主使用。
func choice_rects(rect: Rect2i) -> Array[Rect2i]:
	var result: Array[Rect2i] = []
	var buttons: Array[Button] = []
	if _form == Form.OK:
		buttons.append(_confirm)
	else:
		buttons.assign([_yes, _no])
	for button: Button in buttons:
		var start := Vector2(rect.position) + Vector2(rect.size) * Vector2(
			button.anchor_left, button.anchor_top) + Vector2(button.offset_left, button.offset_top)
		var end := Vector2(rect.position) + Vector2(rect.size) * Vector2(
			button.anchor_right, button.anchor_bottom) + Vector2(button.offset_right, button.offset_bottom)
		result.append(Rect2i(Vector2i(start), Vector2i(end - start)))
	return result


## 宿主直接指定光标（原生各页的 cursor 与确认框共用同一个值）。
func set_selection(index: int) -> void:
	if _form != Form.SELECT:
		return
	_selected = int(index != 0)
	_refresh_choices()


## 仅在窗口未显示或旧窗完成收拢后绑定独立消息；同框状态更新使用专用接口。
func _present(text: String, form: Form, selected: int) -> void:
	_form = form
	_neutral = false
	_body = text
	_selected = int(selected != 0)
	var lines: Array[String] = TextLayout.wrap_text(text, width - ConfirmLayout.WRAP_INSET,
		UI_THEME.default_font, UI_THEME.default_font_size)
	# 带段色的行交给 `native_label` 画彩色字形，其余行走原来的 `Plain` 标签；两边都不再自己扫控制码。
	var plain_lines: Array[String] = []
	var rich_lines: Array = []
	for line: String in lines:
		plain_lines.append(TextMarkup.visible_text(line))
		if not line.contains(TextMarkup.COLOR_SPAN_OPEN_PREFIX):
			rich_lines.append({})
			continue
		var layout := TextLayout.layout(line, UI_THEME.default_font, UI_THEME.default_font_size, 0.0, false)
		if layout.has("lines") and not layout.lines.is_empty():
			rich_lines.append(layout.lines[0])
		else:
			rich_lines.append({})
	if not header:
		if form == Form.MESSAGE:
			window.window_size = ConfirmLayout.message_size(width, lines.size())
		else:
			window.window_size = ConfirmLayout.select_size(width, lines.size())
	_layout_body(lines.size())
	_lines.present(plain_lines, rich_lines)
	# `text_line_list` 的行原型最小宽度是 196（给正文页用），不归零会把 160 窗撑开、正文溢出。
	for index in range(1, _lines.get_child_count()):
		var row: Control = _lines.get_child(index)
		row.custom_minimum_size.x = 0.0
	_divider.visible = form != Form.MESSAGE
	_confirm.visible = form == Form.OK
	_yes.visible = form == Form.SELECT
	_no.visible = form == Form.SELECT
	if form == Form.OK:
		_confirm.get_node("Choice").present(_assets.text_message(Msg.SOURCE, Msg.Id.CONFIRM_OK), true)
	elif form == Form.SELECT:
		_refresh_choices()


## 正文、点线与按键的纵向摆位：三者都相对窗口顶边，行距 13 px 由 `ConfirmLayout` 给。
func _layout_body(lines: int) -> void:
	if header:
		# `Field_Item_DrawSelect:117-169`：正文顶 38、点线 53、按键 58，三处都是固定值，不随行数走。
		_lines.offset_left = float(ConfirmLayout.TEXT_INSET.x)
		_lines.offset_right = -float(ConfirmLayout.TEXT_INSET.x)
		_divider.offset_left = float(ConfirmLayout.RULE_INSET)
		_divider.offset_right = -float(ConfirmLayout.RULE_INSET)
		var top := ConfirmLayout.ITEM_SELECT_TEXT_TOP + header_offset
		_lines.offset_top = float(top)
		_lines.offset_bottom = float(top + ConfirmLayout.LINE_STEP * lines)
		_divider.offset_top = float(ConfirmLayout.ITEM_SELECT_RULE_TOP + header_offset)
		_divider.offset_bottom = float(ConfirmLayout.ITEM_SELECT_RULE_TOP + header_offset + ConfirmLayout.RULE_HEIGHT)
		for button: Button in [_confirm, _yes, _no]:
			button.offset_top = float(ConfirmLayout.ITEM_SELECT_CHOICE_TOP + header_offset)
			button.offset_bottom = float(ConfirmLayout.ITEM_SELECT_CHOICE_TOP + header_offset + ConfirmLayout.CHOICE_SIZE.y)
		return
	var text_bottom := ConfirmLayout.TEXT_INSET.y + ConfirmLayout.LINE_STEP * lines
	_lines.offset_left = float(ConfirmLayout.TEXT_INSET.x)
	_lines.offset_right = -float(ConfirmLayout.TEXT_INSET.x)
	_divider.offset_left = float(ConfirmLayout.RULE_INSET)
	_divider.offset_right = -float(ConfirmLayout.RULE_INSET)
	_lines.offset_top = float(ConfirmLayout.TEXT_INSET.y)
	_lines.offset_bottom = float(text_bottom)
	var rule_top := text_bottom + ConfirmLayout.RULE_GAP
	_divider.offset_top = float(rule_top)
	_divider.offset_bottom = float(rule_top + ConfirmLayout.RULE_HEIGHT)
	var choice_top := rule_top + ConfirmLayout.RULE_GAP
	for button: Button in [_confirm, _yes, _no]:
		button.offset_top = float(choice_top)
		button.offset_bottom = float(choice_top + ConfirmLayout.CHOICE_SIZE.y)


func _refresh_choices() -> void:
	_yes.get_node("Choice").present(_assets.text_message(Msg.SOURCE, Msg.Id.ANSWER_YES),
		not _neutral and _selected == 0)
	_no.get_node("Choice").present(_assets.text_message(Msg.SOURCE, Msg.Id.ANSWER_NO),
		not _neutral and _selected == 1)


## 触控/鼠标按下某一颗键：光标不在它上面时只把光标移过去（原生按光标分配触控键），
## 光标已经在的那颗才是确认；数量阶段的中性态（`_neutral`）同样先移光标。
func _choose(accepted: bool) -> void:
	if _form != Form.SELECT or is_transitioning():
		return
	var index := int(not accepted)
	if _neutral or index != _selected:
		_neutral = false
		_selected = index
		_refresh_choices()
		choice_focused.emit(index)
		return
	chosen.emit(accepted)


## 收窗动画播完（相位 −4）才真正隐藏：页面收窗后不用再自己管可见性（原生关窗后整条不再绘制）。
func _transition_finished(opened: bool) -> void:
	if not opened:
		hide()
