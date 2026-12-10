extends Control
## 原生 `Field_Item_DrawSelect` 的通用数量／确认框：道具买卖、丢弃共用同一套交互。
##
## 窗口 `Menu_win_Box2_DrawWindow(160, …)`，正文取 `fxt 82/83/84`（要扔掉吗?／要购买吗?／要出售吗?），
## 提示行居中；底部两个 44×16 的确认键固定是 `fxt 85/86`（是／否），选中的那只用 `#FF9200` 底 + 黑字。
## 先选数量（数字嵌在橙色底上），再切是／否（数字改黑底白字）；是／否与一般确认框一致：
## 光标不在按钮上时第一次点只移光标（数量阶段从“无光标”切进框里），光标已在按钮上再点才确认。
##
## 宿主提供名称、图标、格底、品级色并订阅下方信号处理业务；数量步进、是／否、开合、
## 小号数字和居中提示都在这里，避免各宿主维护不同的交互实现。

const ConfirmLayout = preload("res://engine/ui/confirm_layout/confirm_layout.gd")

const BOX_WIDTH := 160

signal decided(count: int)
signal cancelled
signal quantity_changed(quantity: int)
signal selection_changed(step: int, selected: int)
signal transition_finished(opened: bool)

## 宿主页要开合这个框时，走这个成员（页面根不代为转发窗口信号）。
@onready var window: Control = $Window
## 宿主内容区：`$Window.set_content($Body)` 挂进来的节点。确认框是组合结构，正文区在窗口子实例
## 下面，写 `Window/Content/Body/...` 路径会多穿一层；现取而不是 `@onready`（基类的 onready 变量
## 在整棵树 ready 之前就初始化，那时宿主还没调 `set_content()`）。
var body: Control:
	get:
		return $Window.body

## 原生 `n4`：0 = 数量步进，1 = 是／否。
var step := 0
var quantity := 1
var maximum := 1
var selected := 0

var _yes := ""
var _no := ""
var _decided := false
## 原生 `n2`（`ConfirmLayout.ItemSelect`）与单价；买／卖才画价格行。
var _kind := ConfirmLayout.ItemSelect.DISCARD
var _unit_price := 0
var _frame_texture: Texture2D = null
var _grade_color: Variant = null


func _ready() -> void:
	visible = false
	$Window.transition_finished.connect(_transition_finished)
	$Window.chosen.connect(_on_confirm_choice)
	$Window.choice_focused.connect(_on_choice_focused)
	for hit: String in ["MinusHit", "PlusHit"]:
		var button: Button = body.get_node_or_null("%s" % hit) as Button
		if button != null:
			var step_size := 1
			if hit == "MinusHit":
				step_size = -1
			button.pressed.connect(_step_quantity.bind(step_size))


## `prompt`／`yes`／`no` 是宿主取好的 `msg.fxt` 正文；`limit` 是可选数量上限（至少 1）。
## `frame_texture`／`grade_color` 是 32×32 道具格的实时边框与品级色。
func present(prompt: String, yes: String, no: String, icon: Texture2D, limit: int,
		kind: int = ConfirmLayout.ItemSelect.DISCARD, unit_price := 0,
		frame_texture: Texture2D = null, grade_color: Variant = null) -> void:
	present_item(prompt, yes, no, icon, limit, 1, 0, kind, unit_price, frame_texture, grade_color)


## 丢弃时从宿主已有的数量／相位进入；买／卖走 `present()` 的 1／数量步进。
func present_item(prompt: String, yes: String, no: String, icon: Texture2D, limit: int,
		start_quantity: int, start_step: int, kind: int, unit_price: int,
		frame_texture: Texture2D = null, grade_color: Variant = null) -> void:
	step = clampi(start_step, 0, 1)
	maximum = maxi(1, limit)
	quantity = clampi(start_quantity, 1, maximum)
	selected = 0
	_decided = false
	_kind = kind
	_unit_price = unit_price
	_yes = yes
	_no = no
	_frame_texture = frame_texture
	_grade_color = grade_color
	_render_item(icon)
	_apply_window_size(kind)
	$Window.present_neutral(prompt)
	$Window.set_body_alignment(1)
	_render()
	show()
	# `Window` 在场景里是 `visible = false`（`confirm_box` 自己不会在 `open_window` 里 show），
	# 不显式打开的话根节点可见、窗口本身仍然隐藏。
	$Window.show()
	$Window.open_window()


func handle_key(key: String) -> bool:
	if $Window.is_transitioning():
		return true
	# 三个可选中项：数量、是、否。上下在「数量」与「是/否」之间换焦点，
	# 左右在数量上改数值、在是/否上切换；−/＋ 不参与焦点，只接鼠标点击。
	if key in ["ArrowUp", "ArrowDown"]:
		step = 1 - step
		_emit_selection_changed()
		_render()
		return true
	if step == 0:
		match key:
			"ArrowLeft":
				_step_quantity(-1)
			"ArrowRight":
				_step_quantity(1)
			"Enter", "Space":
				step = 1
				_emit_selection_changed()
				_render()
			"Escape", "Backspace":
				_close()
			_:
				return false
		return true
	match key:
		"ArrowLeft", "ArrowRight":
			selected = 1 - selected
			_emit_selection_changed()
			_render()
		"Enter", "Space":
			_confirm()
		"Escape", "Backspace":
			step = 0
			_emit_selection_changed()
			_render()
		_:
			return false
	return true


## 正文是 fxt 82／83／84 的中心对齐单行（`:135-138`），不参与定高；买／卖多 12 px 价格行。
## 所以正文、点线、确认键整体下移 `ITEM_SELECT_PRICE_ROW`。
## 价格牌几何交给通用控件自己算：只改 `length`／`height`，不去动它内部的图标／数字 offset。
func _apply_window_size(kind: int) -> void:
	$Window.window_size = ConfirmLayout.item_select_size(BOX_WIDTH, kind)
	var header_offset := 0
	if kind != ConfirmLayout.ItemSelect.DISCARD:
		header_offset = ConfirmLayout.ITEM_SELECT_PRICE_ROW
	$Window.header_offset = header_offset
	var plate := body.get_node_or_null("Price") as CurrencyAmount
	if plate != null:
		plate.position = Vector2(ConfirmLayout.ITEM_SELECT_PRICE_PLATE.position)
		plate.length = float(ConfirmLayout.ITEM_SELECT_PRICE_PLATE.size.x)
		plate.height = float(ConfirmLayout.ITEM_SELECT_PRICE_PLATE.size.y)
		plate.visible = kind != ConfirmLayout.ItemSelect.DISCARD


func _step_quantity(direction: int) -> void:
	# 鼠标点 −/＋ 时把焦点移回数量；键盘左右在数量焦点上走同一条路径。
	step = 0
	_emit_selection_changed()
	quantity = quantity + direction
	if quantity > maximum:
		quantity = 1
	elif quantity < 1:
		quantity = maximum
	_emit_quantity_changed()
	_render()


func _emit_selection_changed() -> void:
	selection_changed.emit(step, selected)


func _emit_quantity_changed() -> void:
	quantity_changed.emit(quantity)


func _confirm() -> void:
	if step != 1 or $Window.is_transitioning():
		return
	if selected != 0:
		_close()
		return
	var count := quantity
	_decided = true
	_close()
	decided.emit(count)


## 触控：第一次点不在光标上的是／否只切光标（`choice_focused`），光标已在该键再点才到这里。
## 键盘 OK 仍走数量阶段 → 是/否阶段的两次确认。
func _on_confirm_choice(accepted: bool) -> void:
	if $Window.is_transitioning():
		return
	if step == 0:
		step = 1
		_emit_selection_changed()
	selected = 1
	if accepted:
		selected = 0
	_emit_selection_changed()
	_confirm()


## 数量阶段（确认框的中性态）第一次点是／否：把光标移进框里、切到是/否阶段；
## 再点一次（光标已在该键）才由 `_on_confirm_choice` 确认。
func _on_choice_focused(index: int) -> void:
	if $Window.is_transitioning():
		return
	step = 1
	selected = index
	_emit_selection_changed()
	_render()


func _close() -> void:
	$Window.close_window()


func _transition_finished(opened: bool) -> void:
	if opened:
		transition_finished.emit(opened)
		return
	hide()
	if _decided:
		_decided = false
	else:
		cancelled.emit()
	transition_finished.emit(opened)


## 未选中那只确认键是灰字、没有底色（`Menu_win_Box2_DrawSelect` 的 0x808080 分支）。
func _render() -> void:
	var choosing := step == 0
	var quantity_plate: Panel = body.get_node("QuantityBackground")
	var plate_style: StyleBoxFlat = quantity_plate.get_theme_stylebox("panel") as StyleBoxFlat
	if plate_style != null:
		var background := Color.BLACK
		if choosing:
			background = Color("#ff9600")
		plate_style.bg_color = background
	var quantity_color := Color.WHITE
	if choosing:
		quantity_color = Color.BLACK
	body.get_node("Quantity").modulate = quantity_color
	# 数量本身用字体（仅这一处；价格、计数仍走原生数字图集）。
	body.get_node("Quantity").text = str(quantity)
	if choosing:
		$Window.set_neutral_selection(true)
	else:
		$Window.set_neutral_selection(false, selected)
	# 是/否可随时鼠标直选；键盘 OK 的两次确认由 `handle_key` 保证。
	$Window.set_choices_enabled(true)
	# 原生数量框的提示行是居中；`present_*` 会重造行，所以每次重画后都要再设。
	$Window.set_body_alignment(1)
	var plate := body.get_node_or_null("Price") as CurrencyAmount
	if plate != null and _kind != ConfirmLayout.ItemSelect.DISCARD:
		plate.present(_unit_price * quantity)


## 道具格：格底、图标、品级都走通用 `ItemCell.present_cell`。
func _render_item(icon: Texture2D) -> void:
	var cell: Control = body.get_node("Item")
	cell.present_cell(icon, _frame_texture, false, _grade_color, 0)
