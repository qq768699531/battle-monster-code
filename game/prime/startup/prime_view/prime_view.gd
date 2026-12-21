extends Node2D
## Prime（标题）页面宿主：只做配置、分发、汇总命中区与整层可见性，再把这一层登记成窗口。
##
## 每个子页的窗口／绘制／命中区都在自己的目录里，宿主不写任何一页的实现：
## - 标题 `title_view`、启动欢迎页与空间不足页 `startup_view`、环境设定 `settings_view`；
## - 对话框与警告 `dialog_view`；帮助 `text_page_view`、支持 `info_view`；
## - 网络连接与提示页 `notice_view`（网络页的按钮／子页矩形与页脚命中区都在 `notice_view.regions()` 里汇总）；
## - 存档槽 `slot_view`、战场区域 `battle_zone_scene`、市场六页（菜单／出售／属性／种类／购买列表／
##   我的出售列表）、未知岛（菜单／目标资料／喜欢／访问记录）、邮箱各自 `*_view`。
##
## 对话框只在收到业务请求时切换相位，普通刷新只显示选择。
## 命中区优先级＝`_region_pages` 的顺序，对话框／警告浮层最后覆盖整页。

## 子页里的窗框（`settings_view` 本身、各页的 `Frame`）是 `WindowTransition`，它们自己管入栈；
## 宿主不再按场景号替它们登记。

const UI = preload("res://game/prime/ui/layout/layout.gd")

## 分发顺序：每个子页自己决定 `visible`。
@onready var _pages: Array[Node] = [
	$Title, $Startup, $Settings, $Dialogs, $TextPage, $Info, $Notice, $CloudSave, $Request,
	$Slots, $BattleZone, $BattlePages, $Market, $MarketSellItem, $MarketBuyAttr, $MarketBuyKind,
	$MarketBuyList, $MarketSellList, $Island, $IslandTarget, $IslandFavorite, $IslandLog, $Mail,
]
## 只有这些页自己产出命中区；对话框／警告由 `_dialogs` 单独覆盖，其余页的命中区由网络页汇总。
@onready var _region_pages: Array[Node] = [
	$Startup, $Settings, $TextPage, $Info, $Notice, $CloudSave, $Slots,
]
## 需要装资源／文案的子页（标题页只有展示，没有可装的东西）。
@onready var _configure_pages: Array[Node] = [
	$Startup, $Settings, $Dialogs, $TextPage, $Info, $Notice, $CloudSave,
	$Slots, $BattleZone, $BattlePages, $Market, $MarketSellItem, $MarketBuyAttr, $MarketBuyKind,
	$MarketBuyList, $MarketSellList, $Island, $IslandTarget, $IslandFavorite, $IslandLog, $Mail,
]
@onready var cloud_view: Node2D = $CloudSave
@onready var _dialogs: Node = $Dialogs
@onready var _notice: Node = $Notice
@onready var _request: Node = $Request
@onready var _slots: Node = $Slots
@onready var _region_buttons: Control = $RegionButtons
@onready var market_sell_item: Node2D = $MarketSellItem

## 命中区按钮被点到：转给 `entry` 按原生键码派发（`repeats` 是同一区域连按次数）。
signal region_pressed(key: int, repeats: int)
signal region_hovered(key: int)
## 命中区按钮松开：清掉运行时按住的键。
signal region_released
signal market_price_transition_finished(opened: bool)
signal market_detail_closed

var regions: Array[Dictionary] = []
var last_error := ""

func _presented_window() -> Control:
	var closed_window: Control
	for page: Node in _pages:
		if page.is_visible_in_tree() and page.has_method("presentation_window"):
			var window: Control = page.presentation_window()
			if window.is_visible_in_tree():
				return window
			if window.phase == window.BoxPhase.CLOSED:
				closed_window = window
	return closed_window


func presentation_state() -> Dictionary:
	var state: Dictionary = $Dialogs.presentation_state()
	var window := _presented_window()
	if window != null:
		state["window"] = window.presentation_phase()
	if $Startup.visible:
		state.merge($Startup.presentation_state())
	return state


## 快进仍推进实际页面的同一播放器，不创建替代时钟。
func advance_presentations(delta: float) -> void:
	var window := _presented_window()
	if window != null:
		window.advance_transition(delta)
	$Dialogs.advance_presentations(delta)
	advance_welcome(delta)


func finish_launch() -> void:
	$Startup.visible = true
	$Startup.startup_ready = true
	$Startup.startup_progress = 1.0


func advance_welcome(delta: float) -> void:
	$Startup.advance_welcome(delta)


func _ready() -> void:
	_region_buttons.activated.connect(_on_region_activated)
	_region_buttons.hovered.connect(func(key: int) -> void: region_hovered.emit(key))
	_region_buttons.released.connect(func() -> void: region_released.emit())


func _on_market_price_transition_finished(opened: bool) -> void:
	market_price_transition_finished.emit(opened)


func handle_market_detail_key(key: int) -> void:
	$MarketBuyList.handle_detail_key(key)
	$MarketSellList.handle_detail_key(key)


func _on_market_detail_closed() -> void:
	market_detail_closed.emit()


## 把当前帧的命中区交给按钮池；坐标是本层坐标（Prime 层在原点）。
func bind_regions(regions_to_bind: Array[Dictionary]) -> void:
	_region_buttons.bind(regions_to_bind)


func _on_region_activated(key: int, repeats: int) -> void:
	region_pressed.emit(key, repeats)


func _on_slot_released() -> void:
	region_released.emit()


func _on_help_navigation(key: String) -> void:
	var touch_key: int
	match key:
		"ArrowLeft": touch_key = TouchCode.Pad.LEFT
		"ArrowRight": touch_key = TouchCode.Pad.RIGHT
		"ArrowUp": touch_key = TouchCode.Pad.UP
		"ArrowDown": touch_key = TouchCode.Pad.DOWN
		"Escape": touch_key = TouchCode.Key.BACK
		_: return
	region_pressed.emit(touch_key, 1)
	region_released.emit()


func bind_runtime(context: RefCounted) -> void:
	cloud_view.bind(context, _slots, _dialogs)


## 各页自己装自己的贴图／文案；任何一页失败就把它自己的 `last_error` 交出去。
func configure(catalog: Object) -> bool:
	_notice.bind_network_pages(_slots, $BattleZone, $Market, $Island, $Mail, _request)
	for page: Node in _configure_pages:
		if not page.configure(catalog):
			last_error = str(page.get("last_error"))
			if last_error.is_empty():
				last_error = "Prime page failed: %s" % page.name
			return false
	return true


func apply_dialog_requests(requests: Dictionary, paint: Dictionary) -> void:
	_dialogs.apply_requests(requests, paint)


## 分发一帧 paint：先各页自绘，再取当前页的命中区，最后决定整层可见性与窗口登记。
func present(paint: Dictionary) -> void:
	var pressed_key: int = _region_buttons.pressed_key()
	var digit := pressed_key - UI.NUMBER_PAD_DIGIT_0
	if digit < 0 or digit > 9:
		digit = -1
	paint["number_pad_pressed_digit"] = digit
	cloud_view.pressed_digit = digit
	for page: Node in _pages:
		page.present(paint)
	if _dialogs.overlay_active(paint):
		regions.assign(_dialogs.regions(paint))
	else:
		regions.clear()
		for page: Node in _region_pages:
			var page_regions: Array[Dictionary] = page.regions(paint)
			if not page_regions.is_empty():
				regions.assign(page_regions)
				break
	visible = _any_page_visible() or _dialogs.overlay_active(paint)
	# 命中区变成真实控件：本帧汇总出来的矩形摆到按钮池上，点击走 GUI。
	_region_buttons.bind(regions)


## 每个子页自己决定 `visible`；整层只在有页时渲染，比维护一张场景号清单更不容易漏。
func _any_page_visible() -> bool:
	for page: Node in _pages:
		if (page as CanvasItem).visible:
			return true
	return false


## 网络提示页的文案由 `notice_view` 自己生成（原生 `Prime_Notice_*` 的标题与正文）。
func notice_resource(target: int) -> Dictionary:
	return _notice.notice_resource(target)


## entry 推进的存档槽进度；字段本身留在 `slot_view`。
var slot_progress: Array[Dictionary]:
	get: return _slots.slot_progress
	set(value): _slots.slot_progress = value
