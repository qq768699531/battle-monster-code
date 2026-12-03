extends Control

@onready var window: Control = $Window
@onready var _rows: Array[Control] = _initial_rows()

## 原生初始精灵选择的第一级：`Game_Character_Select`（`GAME_STATE_CHARACTER_SELECT_15`，六个流派
## 候选的立绘）。第二级 `GAME_STATE_BOOK_MONSTER_16` 与图鉴是同一张页，落点是
## `scripts\menu\book_monster.gd` 的 `Mode.STARTER`（`field_runtime` 直接显示那份 Scene）。
##
## 依据：
## * `Game_Character_Select_init`：六个候选物种 `21／43／65／87／109／131`
##   （每 22 个一组的最后一只），立绘走 `Object_resLOAD(12, 物种 + 1000)`；
## * `Game_Character_Select_mPaint` → `Menu_CharacterSelect_Draw`：228×214 的 Box4 窗、
##   33×93 的格子、步距 35、立绘站位表 `v43`、选中格的渐变与白框；
## * `Game_Character_Select_mKeyPressed:23-31`：OK 打开 Box2「决定吗?」（fxt 164），
##   `:58-61` 选「是」才 `GameCanvas_SetNext(GAME_STATE_BOOK_MONSTER_16, 流派)`。
##
## 确认框是嵌套在同一个 Box4 窗里的 `components/window_transition`（Box2 相位），
## 取值、几何与差异见 wiki\growth\starter-select.md。
## `field_runtime` 只调用 `present`／`move`／`row_at`／`press_row`／`selected`／`clear`。

const Book = preload("res://game/collection/book_records/book_records.gd")
const MasterySlot = preload("res://game/field/monsters/mastery_view/mastery_slot/mastery_slot.gd")
const MonsterAnimation = preload("res://engine/anim/monster_animation/monster_animation.gd")
const TextLayout = preload("res://engine/ui/native_text_layout/native_text_layout.gd")

## Box2 确认框的页面状态：原生 `current_state_index_bits+1`（`Game_Character_Select_mKeyPressed`），
## 0 浏览候选、1 确认框打开；框收拢到相位 −4 时 `Game_Character_Select_mRun` 把它清零。
## 这是**页面**状态，不是窗相位——框的开合相位用父脚本的 `BoxPhase`。
enum ConfirmState { BROWSE, OPEN }

## `Menu_win_Box2_DrawSelect` 的 cursor（原生 `transition_parameter_bits+6`）：
## 0 = 左「是」、1 = 右「否」。一级确认框打开时置 1（`Game_Character_Select_mKeyPressed:28`）。
enum Answer { YES = 0, NO = 1 }

## `Menu_CharacterSelect_Draw:74`：`Menu_win_Box4_DrawWindow(…, 228, 214, …, 1, 16)`。
const MASTERY_WINDOW := Vector2i(228, 214)
## 确认框宽：`Menu_win_Box2_DrawSelect` 的 `width` 参数（`Game_Character_Select_mKeyPressed:27`
## 传 160）。窗高不写死，按正文折行数走 `ConfirmLayout.select_size`。
## 正文折行宽度 `width − 16`（`Menu_win_Box2_DrawSelect:41` 的 `JC_fntGetPage(…, width_1 - 16, …)`）。
## 候选数：`Game_Character_Select_init` 写 `transition+1 = 6`。
const MASTERY_ROWS := 6
## 六个物种号＝每组（`Book.MONSTER_SLOTS` 个）的最后一只（`22 * m + 21`）。
const MASTERY_REPRESENTATIVE_SLOT := 21
## 候选格与属性图标框在 `mastery_slot` 里：格 33×93、图标 33×30（`Menu_battleDrawIcon14`）。
## 六个流派名（`Menu_CharacterSelect_Draw:56-61` 的 `v44`；正文是 `[水` 这种带方括号的前缀，
## 页脚 fxt 162 `%s属性]精灵` 把它拼成 `[水属性]精灵`）。
const MASTERY_NAME_IDS := [
	Msg.Id.MASTERY_NAME_WATER, Msg.Id.MASTERY_NAME_FIRE, Msg.Id.MASTERY_NAME_WOOD,
	Msg.Id.MASTERY_NAME_WIND, Msg.Id.MASTERY_NAME_LIGHT, Msg.Id.MASTERY_NAME_DARK,
]
## `v43`（`:43-54`）每个候选的立绘参数：x 偏移／y 偏移／朝向码（`2 - t`，1 在
## `MonsterAnimation.present` 里镜像，见 `Object_drawBASIC` 的第 3 个参数）。
## 现已随属性槽收进 `mastery_slot.PORTRAIT_LAYOUT`，按物种的属性组选取。
## 二级列表里立绘的朝向、格框切片与格子数都是 `book_monster.gd`（状态 16／19 同一张页）的事。

var last_error := ""

## —— 被其它宿主复用时的参数 ——
## 原生这条绘制（`Menu_CharacterSelect_Draw`）有两家：初始精灵选择（96／160+161／162+163、
## OK 弹「决定吗?」）与精灵市场属性页（287／只 161／只 162、`n5 = -1` 不弹窗）。
## 差异全部走参数，不另建一份列表。
@export var title_message_id := Msg.Id.MASTERY_TITLE
@export var headline_prefix := true
@export var footer_suffix := true
@export var confirm_on_ok := true

## `confirm_on_ok = false` 时 OK 的出口（市场属性页的宿主用它接着查挂单价）。
signal chosen(index: int)

var _mastery_names: Array[String] = []
## 当前选中的流派（`Game_Book_Monster_init:12` 的 `transition_parameters % 6` 就是它；
## 从二级页 CLR 回来时也停在它上面）。
var _selected := 0
var _catalog: GameplayData
var _confirm := ConfirmState.BROWSE
var _answer := Answer.NO
## 确认框在收拢中（原生相位 −1..−4、子相位仍是 1）：收拢播完才回列表，期间不再开框或提交。
var _closing_confirm := false


func _ready() -> void:
	window.set_content($Body)
	set_process_input(true)
	_catalog = AssetCatalog.load_gameplay_catalog()
	$Confirm.transition_finished.connect(_confirm_finished)
	$Confirm.chosen.connect(_on_confirm_choice)
	# 候选格是真实 Control：格自己的 `gui_input` 报点击，不再靠父层坐标表。
	for index in range(MASTERY_ROWS):
		var row: Control = _mastery_row(index)
		row.mouse_filter = Control.MOUSE_FILTER_STOP
		row.gui_input.connect(_on_row_input.bind(index))


## `choice` 是二级页 CLR 回来时要停在的流派（`GameCanvas_SetNext(CHARACTER_SELECT_15,
## preferred_mastery_index)`）；新开局传 0。
func present(names: Array[String], choice: int = 0) -> bool:
	if not _present_content(names, choice):
		return false
	if not visible:
		visible = true
		window.open_window()
	return true


## 被动呈现：只铺内容与选中，不播开窗动画——Prime 页按自己的 `window_state` 写相位。
func present_passive(names: Array[String], choice: int = 0) -> bool:
	if not _present_content(names, choice):
		return false
	visible = true
	return true


func _present_content(names: Array[String], choice: int) -> bool:
	last_error = ""
	_reset_confirm()
	if names.size() != MASTERY_ROWS:
		last_error = "流派候选数量不是 %d" % MASTERY_ROWS
		return false
	_mastery_names = names.duplicate()
	_enter_mastery(choice)
	return true


## 复用方（市场属性页）的模式参数：标题号、是否拼 160、是否接 163、OK 是否弹窗。
func apply_mode(title_id: int, with_headline_prefix: bool, with_footer_suffix: bool,
		with_confirm: bool) -> void:
	title_message_id = title_id
	headline_prefix = with_headline_prefix
	footer_suffix = with_footer_suffix
	confirm_on_ok = with_confirm


## 外部宿主直接指定光标（不动开合、不重播确认框）。
func select(index: int) -> void:
	if _mastery_names.size() != MASTERY_ROWS:
		return
	_selected = clampi(index, 0, MASTERY_ROWS - 1)
	_render_mastery()


## 窗相位：复用方按自己的 `window_state` 逐帧写开合，不调 open_window。
## 开合动画负责的 `Content`／正文／页脚显隐要自己落回去（否则窗框出来了、正文整块不显示）。
func set_phase(value: int) -> void:
	window.phase = value
	window.call("sync_phase_visibility")


## 只画不接输入：Prime 页的命中区统一由 `RegionButtons` 给，组件整棵子树必须 IGNORE，
## 否则全屏的 Control 会把页脚/格子的点击全吃掉（表现就是页面出来了但点不动）。
## 键盘也要交出去：`_input` 里 ENTER 会被这里 `set_input_as_handled()` 掉，
## 宿主就收不到 Enter→OK（市场属性页的 OK 是宿主的 dispatch）。
func ignore_input() -> void:
	_ignore_input_recursive(self)
	set_process_input(false)


static func _ignore_input_recursive(node: Node) -> void:
	if node is Control:
		(node as Control).mouse_filter = Control.MOUSE_FILTER_IGNORE
	for child: Node in node.get_children():
		_ignore_input_recursive(child)


## OK 的唯一接口：开了确认就有框，关了就直接把选中项交给宿主。
func submit() -> void:
	if confirm_on_ok:
		_open_confirm()
		return
	chosen.emit(_selected)


## `Body` 在 `_ready` 中重挂，先保留格子引用，让重挂前后的调用都读同一份布局。
func _initial_rows() -> Array[Control]:
	return [$Body/MasteryPage/Row0, $Body/MasteryPage/Row1, $Body/MasteryPage/Row2,
		$Body/MasteryPage/Row3, $Body/MasteryPage/Row4, $Body/MasteryPage/Row5]


## 六个属性格的屏幕矩形（复用方拿去做命中区，不靠猜坐标）。
func slot_rects() -> Array[Rect2i]:
	var result: Array[Rect2i] = []
	var rows: Array[Control] = _rows if is_node_ready() else _initial_rows()
	for slot: Control in rows:
		result.append(Rect2i(Vector2i(slot.position), Vector2i(slot.size)))
	return result


func move(step: int) -> void:
	if step == 0:
		return
	if _confirm == ConfirmState.OPEN:
		# 原生子相位 1 的 −4／−3 只翻单选的「是／否」（`Game_Character_Select_mKeyPressed:40-48`）。
		$Confirm.move_selection(-1 if step < 0 else 1)
		_answer = $Confirm.selection()
		return
	var count := _mastery_names.size()
	if count == 0:
		return
	_selected = posmod(_selected + step, count)
	_render_mastery()


func selected() -> int:
	return _selected


## 触控点中某一格（`row_at` 的返回值）。原生每个候选格都登记一个触控键
## （`Menu_CharacterSelect_Draw`）：光标左侧的格是 −3、右侧是 −4（带「按几次」的计数，
## `:156`／`:168`），**光标格是 −5**（`:203`）——所以点光标格等于按 OK，打开 Box2 确认框，
## 不会直接提交。
func press_row(index: int) -> void:
	if _confirm == ConfirmState.OPEN:
		return
	if index < 0 or index >= _mastery_names.size():
		return
	if index == _selected:
		submit()
		return
	move(index - _selected)


## 点到的行号（-1 表示没点在任何一行上），用于触屏选择。
## 确认框打开时列表不再接受触点（原生 `Menu_win_Box2_DrawSelect:36` 先 `EFC_mainTouchINIT`
## 只登记框内两块）。
func _on_row_input(event: InputEvent, index: int) -> void:
	if _confirm == ConfirmState.OPEN:
		return
	if (event is InputEventMouseButton or event is InputEventScreenTouch) and event.pressed:
		press_row(index)


func clear() -> void:
	_reset_confirm()
	visible = false
	_selected = 0


## 确认框打开时这里拦框内的键：−4／−3 翻选项、−5／−16 关框回列表，只有右「否」这一侧
## 关框（原生 `Game_Character_Select_mKeyPressed:54-61` 的 `transition+6 != 0` 分支）。
func _input(event: InputEvent) -> void:
	if not visible:
		return
	if not event is InputEventKey:
		return
	var key := event as InputEventKey
	if not key.pressed or key.echo:
		return
	if _confirm == ConfirmState.OPEN:
		if _confirm_key(key.keycode):
			get_viewport().set_input_as_handled()
		return
	if key.keycode in [KEY_ENTER, KEY_KP_ENTER, KEY_SPACE]:
		# 开合动画里也要拦：宿主的 OK 分支会直接提交，跳过确认框。
		submit()
		get_viewport().set_input_as_handled()


## 确认框内的按键。返回 true 表示事件已处理（拦住不外传）。
func _confirm_key(keycode: int) -> bool:
	match keycode:
		KEY_LEFT, KEY_RIGHT:
			move(1)
			return true
		KEY_ESCAPE, KEY_BACKSPACE:
			_close_confirm()
			return true
		KEY_ENTER, KEY_KP_ENTER, KEY_SPACE:
			# 收拢中不提交：原生这一帧框已在退场，宿主的 OK 分支会直接读 `selected()`。
			if _answer == Answer.NO or _closing_confirm:
				_close_confirm()
				return true
			# 「是」不拦事件：宿主的 OK 分支读 `selected()` 后提交，`clear()` 顺手收起确认框。
			return false
	return false


func _enter_mastery(choice: int) -> void:
	window.window_size = MASTERY_WINDOW
	window.set_title(AssetCatalog.text_message(Msg.SOURCE, title_message_id))
	($Window/Content/Body/MasteryPage/Headline as Control).text = _mastery_headline()
	_selected = clampi(choice, 0, MASTERY_ROWS - 1)
	_render_mastery()


func _render_mastery() -> void:
	($Window/Content/Body/MasteryPage/Notice as Control).text = _mastery_notice()
	for index in MASTERY_ROWS:
		var slot: Control = _mastery_row(index)
		var focused := index == _selected
		var species := Book.monster_id(index, MASTERY_REPRESENTATIVE_SLOT)
		if not slot.present(species, focused):
			last_error = slot.last_error
			return


## 头部一行：fxt 160「主角的 」+ fxt 161「请确认属性」（`Menu_CharacterSelect_Draw:93-98`）。
func _mastery_headline() -> String:
	return (AssetCatalog.text_message(Msg.SOURCE, Msg.Id.MASTERY_HEADLINE)
		if headline_prefix else "") + \
		AssetCatalog.text_message(Msg.SOURCE, Msg.Id.MASTERY_HEADLINE_SUFFIX)


## 页脚一行：fxt 162「%s属性]精灵」套 fxt 154–159 的流派名，再接 fxt 163「正确使用」
## （`Menu_CharacterSelect_Draw:105-119`：先 `EX_knlSprintk` 拼成一行，再 `JC_fntDrawChars` 整行画）。
## fxt 162 的正文整体落在自己的白色段里，而流派名带的是另一段颜色；
## `NativeTextLayout` 不允许嵌套段（`_strip_color_markup` 直接报错、整行不画），
## 所以把模板的开／闭标记挪到名字两侧，按原生的换色顺序并列成两段。
func _mastery_notice() -> String:
	var species := Book.monster_id(_selected, MASTERY_REPRESENTATIVE_SLOT)
	var attribute := MasterySlot.attribute_index(_catalog, species)
	var label := MasterySlot.attribute_label(
		AssetCatalog.text_message(Msg.SOURCE, MASTERY_NAME_IDS[attribute]))
	var template := AssetCatalog.text_message(Msg.SOURCE, Msg.Id.MASTERY_FOOTER)
	var suffix := AssetCatalog.text_message(Msg.SOURCE, Msg.Id.MASTERY_FOOTER_SUFFIX) \
		if footer_suffix else ""
	# 原生模板 fxt 162 是 `[color=#FFFFFF]%s属性]精灵[/color]`，名字自带 `[水` 的换色。
	# 这里按需求把整个 `[水属性]` 都换成属性色，只留「精灵」和 fxt 163 的白色。
	var inner := template.substr(template.find("]") + 1)
	inner = inner.substr(0, inner.length() - TextLayout.COLOR_SPAN_CLOSE.length())
	var parts := inner.split("%s")
	var color := MasterySlot.attribute_color(attribute).to_html(false)
	return "[color=#%s]%s%s[/color]" % [color, label, parts[1].left(parts[1].length() - 2)] + \
		parts[1].right(2) + suffix


## 原生 OK 打开 Box2 确认框：子相位置 1、选项置 1（「否」）、框的窗口相位置 1
## （`Game_Character_Select_mKeyPressed:27-30`／`Game_Book_Monster_mKeyPressed:155-157`）。
func _open_confirm() -> void:
	if _confirm == ConfirmState.OPEN:
		return
	_confirm = ConfirmState.OPEN
	_closing_confirm = false
	_answer = Answer.NO
	_render_confirm()
	var confirm := $Confirm as Control
	confirm.show()
	confirm.open_window()


## 关框回列表：原生把框相位写 −1 起收拢（`Menu_win_Box2_DrawWindow` 每帧 ±1），
## `Game_Character_Select_mRun`／`Game_Book_Monster_mRun` 收到 `MainData + 7 == −4` 才把子相位清零
## ⇒ 这里只起收拢，`_confirm` 落回 `BROWSE` 在 `_confirm_finished(false)` 里做。
func _close_confirm() -> void:
	if _confirm != ConfirmState.OPEN or _closing_confirm:
		return
	_closing_confirm = true
	($Confirm as Control).close_window()


## 确认框正在收拢：宿主（`field_runtime.submit_mastery`）这段时间不得提交。
func confirm_closing() -> bool:
	return _closing_confirm


## 宿主强制复位（`present`／`clear`）：原生接受或换页时把相位直接写 0／−1，框同帧不再画，
## 所以这条路径不播收拢动画。
func _reset_confirm() -> void:
	_confirm = ConfirmState.BROWSE
	_answer = Answer.NO
	_closing_confirm = false
	var confirm := $Confirm as Control
	confirm.stop_transition()
	confirm.hide()


func _render_confirm() -> void:
	($Confirm as Control).present_select(_confirm_prompt(), _answer)


## 正文 fxt 164「决定吗?」（`Menu_CharacterSelect_Draw:177-178`）。
func _confirm_prompt() -> String:
	return AssetCatalog.text_message(Msg.SOURCE, Msg.Id.MASTERY_CONFIRM)


## 原生触控：选中那一块注册 −5（确认），另一块 −3／−4（切光标）。键盘的「是」靠宿主读光标后提交，
## 触控没有按键事件，只好请宿主的公开入口 `submit_mastery()`——与键盘确定走的是同一个入口。
## 触控：光标先移过去，光标已在的那颗才算确认（`chosen` 只在确认时发）。
func _on_confirm_choice(accepted: bool) -> void:
	if _confirm != ConfirmState.OPEN or _closing_confirm:
		return
	_answer = Answer.YES if accepted else Answer.NO
	if not accepted:
		_close_confirm()
		return
	var field: Object = get_parent()
	if field != null and field.has_method("submit_mastery"):
		field.submit_mastery()


## 确认框的收拢播完（相位 −4，`transition_finished(false)`）才回列表。
func _confirm_finished(opened: bool) -> void:
	if opened:
		return
	_reset_confirm()


func _mastery_row(index: int) -> Control:
	return $Window/Content/Body/MasteryPage.get_node("Row%d" % index) as Control


