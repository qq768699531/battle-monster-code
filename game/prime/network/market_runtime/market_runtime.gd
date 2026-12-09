extends RefCounted
## 精灵市场（原生 `Online_Auction_List`／`Sell_Item`／`Buy_Attr`／`Buy_Kind`／`Buy_List`／
## `Sell_List` 六页）的状态机。
##
## 链路：`network_runtime._dispatch_network_key` → 本模块 `dispatch()`；请求追加进宿主的
## `_pending_effects`（`local-service-request`），回包经 `network_runtime.complete_network_request`
## → 本模块 `complete()` 落位。每帧 `paint_page()` 把页面状态并进 paint，五个页面只读 paint。
##
## **paint 不读存档**：`network_runtime.paint_page` 每帧都会调到这里（市场关着时也调），
## 所以金币与球袋候选都是本模块的缓存——金币在进市场与买/收款后刷新，球袋投影在进
## 出售页与每次改存档（上架取出/失败放回）后重建，paint 只切缓存。存档只在
## `open_market()` 与买卖那几个落点读一次。
##
## 存档：宿主负责持久化事务与结算，本页面通过 `market_read_progress` 读取已提交的槽位。
##
## 与原生对齐：BACK 链（出售→列表、购买列表→种类→属性→列表、出售列表→列表）、属性 6 格
## （水/火/木/风/光/暗，代表怪 21+22×属性）、种类页每属性前 17 格、购买 5 条/页、出售列表 6 条/页、
## `*`(42) 切价格序、`#`(35) 切等级顺序、上架前拒传说品级（4/5，555）、购买前查金币（79）与
## 球袋空位（295）、取消出售把精灵放回球袋、收取货款把售价加进金币。确认框走 Prime 统一模态
## （296／299／300），结果提示走 Prime 警告框（286／289／295／79／555）。
## 取消成功提示等确认框收完后再打开，列表刷新不关闭它，必须由用户明确确认结束。
##
## 本地替身分页口径：原生由服务端按属性／种类／页／排序分页回包；本地服务
## 一次按参数算好再回，所以请求就是原生那组参数（`attr`／`species`／`page`／`limit`／`sort`），
## 客户端不做二次筛选。购买及出售列表的「0 键详情」直接复用队伍的 party_detail：
## 保留挂单记录快照，详情输入交给视图，收窗完成前不允许操作下方列表。

signal detail_key_pressed(key: int)

const SaveData = preload("res://game/save/save_data/save_data.gd")
const Story = preload("res://game/field/runtime/story_runtime/story.gd")
const MenuModel = preload("res://game/menu/screen/menu_model/menu_model.gd")
const MarketTransaction = preload("res://game/save/market_transaction/market_transaction.gd")
const IslandId = preload("res://game/prime/network/island_id/island_id.gd")
const NumberPad = preload("res://engine/input/virtual_number_pad.gd")
const NumericInput = preload("res://engine/input/numeric_input.gd")
const Layout = preload("res://game/prime/ui/layout/layout.gd")

## 原生 `ONLINE_STATE_AUCTION_*`（13–18）六页。
enum Page {
	LIST,
	SELL_ITEM,
	BUY_ATTR,
	BUY_KIND,
	BUY_LIST,
	SELL_LIST,
}
## 出售页子状态（原生 `OnlineData.current_state_index_bits+1`）：浏览／输价／确认。
enum SellSubstate {
	BROWSE,
	PRICE,
	CONFIRM,
}
## 收窗信号只标记待提交；上架请求由 run() 生成，保持窗口状态与提交时序一致。
enum PriceTransition { NONE, OPENING, CLOSING, SUBMITTING, READY_TO_SUBMIT }
## 确认框接受后执行的动作。
enum Confirm {
	NONE,
	BUY,
	CANCEL,
	COLLECT,
}

## 属性页 6 格（原生 `Online_Auction_Buy_Attr` 的循环上限）。
const ATTR_COUNT := 6
## 每属性的物种格数（原生 `Book.MONSTER_SLOTS`；代表怪取 `22×属性+21`）。
const GROUP_SIZE := 22
## 种类页只列每属性前 17 格（原生 `Buy_Kind_init` 的循环上限，快照未说明为何是 17）。
const KIND_COUNT := 17
## 购买列表每页 5 条、出售列表每页 6 条（原生 `Net_auction_3REQUEST` 的第 6 实参）。
const BUY_PAGE_SIZE := 5
const SELL_PAGE_SIZE := 6
## 每屏可见行数：种类页 5、购买列表 5、出售选择 6、出售列表 6。
const KIND_VISIBLE := 5
const SELL_VISIBLE := 6
## 售价上限（原生 `Online_Auction_Sell_Item_mKeyPressed` 的 20000）与出售列表的默认排序。
const PRICE_MAX := 20000
const SORT_DEFAULT := 2
## 品级 4／5 是「传说级以上」，原生提示 555 并拒绝上架（`Ball_datBasic[132]`）。
const NOT_SELLABLE_GRADE := 4
## 数字键码：原生是 ASCII 48…57，本工程的 `normalize_key` 已把 50／52／53／54／56 映射成面板键，
## 所以数字键改到 100…109（与未知岛编号键盘同一套）。
const KEY_DIGIT_0 := Layout.NUMBER_PAD_DIGIT_0
## 面板 42（`*`）切价格序、35（`#`）切等级顺序（原生 `Buy_List_mKeyPressed:143-151`）。
const KEY_SORT_PRICE := 42
const KEY_SORT_LEVEL := 35
const SORT_PRICE_VALUES := [0, 1]
const SORT_LEVEL_VALUES := [3, 4]
## 购买列表默认按价格升序，确保高亮与实际请求的排序一致。
const SORT_BUY_DEFAULT := SORT_PRICE_VALUES[0]

var open := false
var page := Page.LIST
## 主菜单光标（0 出售／1 购买／2 出售精灵）。
var selected := 0
## 有请求在路上：整页吞键，等待框显示 249。
var waiting := false

# 出售（页 14）：候选是球袋里非出战精灵的只读投影（index／species／level）。
# 进页与每次改存档后重建一次，paint 只切这一段——网络页每帧都会走 paint_page，
# 那里不能读存档。
var sell_substate := SellSubstate.BROWSE
var sell_slots: Array = []
## 完整选择窗所需的只读存档快照，与候选列表一起重建，不在 paint 时读取存档。
var sell_progress: Dictionary = {}
var sell_cursor := 0
var sell_equipment := false
var sell_price := 0
var sell_price_cursor := 0
var sell_price_state := NumericInput.State.INACTIVE
var _sell_price_edit_base := 0
var sell_price_transition := PriceTransition.NONE
## 价格确认框的光标：0 是、1 否。
var sell_confirm := 0
## 已从球袋取出、等着回包的记录（成功就清掉，失败原样放回）。
## 市场里显示的金币：进市场与每次改存档后刷新，paint 同样不读存档。
var money := 0

# 购买（页 15/16/17）。
var attr := 0
var kind_cursor := 0
var kind_scroll := 0
## species → 该种类当前可购买的挂单数量。
var kind_counts: Dictionary = {}
var listing_species := -1
var listing_rows: Array = []
var listing_cursor := 0
var listing_page := 1
var listing_total := 0
var buy_detail_open := false
var sort_value := SORT_BUY_DEFAULT

# 出售列表（页 18）。
var my_rows: Array = []
var my_cursor := 0
var my_page := 1
var my_total := 0
var mine_detail_open := false
var _cancel_notice_pending := false

## 确认框正文的消息 id（0 = 没有确认框）、接受后的动作与被操作的那条记录 id。
var modal_id := 0
var modal_action := Confirm.NONE
var modal_subject := ""
var _modal_confirmed := false
## 待宿主处理的结果提示（消息 id 队列）与服务端错误的正文。
var notices: Array[int] = []
var pending_error: Dictionary = {}


func reset() -> void:
	open = false
	page = Page.LIST
	selected = 0
	waiting = false
	sell_substate = SellSubstate.BROWSE
	sell_slots = []
	sell_progress = {}
	sell_cursor = 0
	sell_equipment = false
	sell_price = 0
	sell_price_cursor = 0
	sell_price_state = NumericInput.State.INACTIVE
	sell_price_transition = PriceTransition.NONE
	sell_confirm = 0
	money = 0
	attr = 0
	kind_cursor = 0
	kind_scroll = 0
	kind_counts = {}
	listing_species = -1
	listing_rows = []
	listing_cursor = 0
	listing_page = 1
	listing_total = 0
	buy_detail_open = false
	sort_value = SORT_BUY_DEFAULT
	my_rows = []
	my_cursor = 0
	my_page = 1
	my_total = 0
	mine_detail_open = false
	_cancel_notice_pending = false
	modal_id = 0
	modal_action = Confirm.NONE
	modal_subject = ""
	_modal_confirmed = false
	notices.clear()
	pending_error = {}


## 本模块接不接这条回包：只认自己发出去的那些 operation。
static func handles(operation: String) -> bool:
	return operation in ["market-prices", "market-list", "market-mine", "market-create",
		"market-cancel", "market-collect", "market-buy"]


func is_open() -> bool:
	return open


## 进市场：清状态并取一次要显示的金币。之后金币只在本模块改存档时刷新；
## `paint_page` 每帧被调用，那里不读存档（存档里可能还没有 `monsters` 等字段）。
func open_market(context: RefCounted) -> void:
	reset()
	open = true
	_refresh_money(context)


## 保持旧页及其输入数据直到通用窗口收起，再切换并展开新页。
func _change_page(context: RefCounted, next: Page) -> void:
	if page != next:
		context.network_runtime.switch_after_close(context, _commit_page.bind(context, next))


func _commit_page(context: RefCounted, next: Page) -> void:
	page = next
	context.window_state = Layout.WINDOW_PHASE.BAR_FADED
	context._clear_input()


func _leave_market(context: RefCounted) -> void:
	open = false
	context.network_selected = 1
	context.window_state = Layout.WINDOW_PHASE.BAR_FADED
	context._clear_input()


## 详情由独立的情报窗播放开合；旧列表收完后保持输入路由，直到详情自己关闭。
func _open_detail(context: RefCounted, buy: bool) -> void:
	buy_detail_open = buy
	mine_detail_open = not buy
	context.window_state = Layout.WINDOW_PHASE.STABLE
	context._clear_input()


## 动画回调排队的上架请求在逻辑帧内生成；确认框相位仍由 `runtime_state` 归零。
func run(context: RefCounted) -> void:
	if sell_price_transition == PriceTransition.READY_TO_SUBMIT:
		sell_price_transition = PriceTransition.NONE
		_submit_listing(context)
	if context.modal_state == -4:
		if _modal_confirmed:
			_modal_confirmed = false
			_execute_modal(context)
		modal_id = 0
		modal_action = Confirm.NONE
		modal_subject = ""
	if _cancel_notice_pending and context.modal_state in [0, -4] and context.warning_kind == 0:
		_cancel_notice_pending = false
		context.set_warning(1, "取消出售成功。")


func take_notices() -> Array[int]:
	var result := notices.duplicate()
	notices.clear()
	return result


func dispatch(context: RefCounted, key: int) -> void:
	# 确认框开着时键全归 `dispatch_modal`（宿主已先分流），等回包时整页吞键。
	if modal_id != 0 or waiting or _cancel_notice_pending:
		return
	if mine_detail_open or buy_detail_open:
		detail_key_pressed.emit(key)
		return
	match page:
		Page.LIST:
			_dispatch_list(context, key)
		Page.SELL_ITEM:
			_dispatch_sell_item(context, key)
		Page.BUY_ATTR:
			_dispatch_buy_attr(context, key)
		Page.BUY_KIND:
			_dispatch_buy_kind(context, key)
		Page.BUY_LIST:
			_dispatch_buy_list(context, key)
		Page.SELL_LIST:
			_dispatch_sell_list(context, key)


## 确认框收键（`dialog_view` 的 `$Modal` 已把 是／否 摆好）。
func dispatch_modal(context: RefCounted, key: int) -> void:
	if context.modal_state != 4:
		return
	if key in [TouchCode.Pad.LEFT, TouchCode.Pad.RIGHT, TouchCode.Pad.UP, TouchCode.Pad.DOWN]:
		context.modal_selection = 1 - int(context.modal_selection)
		context._clear_input()
	elif key == TouchCode.Key.OK:
		if int(context.modal_selection) == 0:
			_accept_modal(context)
		else:
			_close_modal(context)
		context._clear_input()
	elif key == TouchCode.Key.BACK:
		_close_modal(context)
		context._clear_input()


## 主菜单（原生 `Online_Auction_List_mKeyPressed`）：三入口，BACK 回网络菜单。
func _dispatch_list(context: RefCounted, key: int) -> void:
	if key == TouchCode.Key.BACK:
		selected = 1
		context.network_runtime.switch_after_close(context, _leave_market.bind(context))
		return
	if key in [TouchCode.Pad.UP, TouchCode.Pad.DOWN]:
		var step := 1
		if key == TouchCode.Pad.UP:
			step = -1
		selected = posmod(selected + step, 3)
		return
	if key != TouchCode.Key.OK:
		return
	match selected:
		0:
			_open_sell_item(context)
		1:
			# 原生进属性页不发请求：6 格是静态的代表怪，点 OK 才查该属性的挂单价。
			attr = 0
			_change_page(context, Page.BUY_ATTR)
		2:
			context.network_runtime.switch_after_close(context,
				_send.bind(context, "market-mine", {"page": 1, "limit": SELL_PAGE_SIZE, "sort": SORT_DEFAULT}))


## 出售选择页（原生 `Online_Auction_Sell_Item_mKeyPressed`）。
func _dispatch_sell_item(context: RefCounted, key: int) -> void:
	if sell_price_transition != PriceTransition.NONE:
		return
	match sell_substate:
		SellSubstate.BROWSE:
			_sell_browse(context, key)
		SellSubstate.PRICE:
			_sell_price(context, key)
		SellSubstate.CONFIRM:
			_sell_confirm(context, key)


func _sell_browse(context: RefCounted, key: int) -> void:
	if key == TouchCode.Key.BACK:
		selected = 0
		_change_page(context, Page.LIST)
		return
	if key == Layout.PanelKey.MIDDLE:
		sell_equipment = not sell_equipment
		context._clear_input()
		return
	var count := sell_slots.size()
	if count == 0:
		return
	if key in [TouchCode.Pad.LEFT, TouchCode.Pad.RIGHT]:
		var step := 1
		if key == TouchCode.Pad.LEFT:
			step = -1
		sell_cursor = posmod(sell_cursor + step, count)
		context._clear_input()
	elif key in [TouchCode.Pad.UP, TouchCode.Pad.DOWN]:
		var step := SELL_VISIBLE
		if key == TouchCode.Pad.UP:
			step = -SELL_VISIBLE
		sell_cursor = posmod(sell_cursor + step, count)

	elif key == TouchCode.Key.OK:
		if int(sell_slots[sell_cursor]["grade"]) >= NOT_SELLABLE_GRADE:
			notices.append(Msg.Id.MARKET_NOT_SELLABLE)
			return
		sell_price = 0
		sell_price_cursor = 0
		sell_price_state = NumericInput.State.SELECTED
		sell_confirm = 0
		sell_substate = SellSubstate.PRICE
		sell_price_transition = PriceTransition.OPENING
		context._clear_input()


func _close_sell_price(context: RefCounted, submit := false) -> void:
	if submit:
		sell_price_transition = PriceTransition.SUBMITTING
	else:
		sell_price_transition = PriceTransition.CLOSING
	context._clear_input()


## 由视图转发通用窗口的 animation_finished；本模块不另设动画计时器。
func finish_price_transition(context: RefCounted, opened: bool) -> void:
	if not open or page != Page.SELL_ITEM:
		return
	if opened:
		if sell_price_transition == PriceTransition.OPENING:
			sell_price_transition = PriceTransition.NONE
			context._clear_input()
		return
	if sell_price_transition not in [PriceTransition.CLOSING, PriceTransition.SUBMITTING]:
		return
	var submit := sell_price_transition == PriceTransition.SUBMITTING
	if submit:
		sell_price_transition = PriceTransition.READY_TO_SUBMIT
	else:
		sell_price_transition = PriceTransition.NONE
	sell_substate = SellSubstate.BROWSE
	context._clear_input()


## 价格行先选中再编辑；确认编辑后焦点进入是／否，返回则撤销本次编辑。
func _sell_price(context: RefCounted, key: int) -> void:
	var transition := NumericInput.transition(sell_price_state, key)
	match transition.action:
		NumericInput.Action.BEGIN:
			_sell_price_edit_base = sell_price
		NumericInput.Action.EXIT:
			_close_sell_price(context)
		NumericInput.Action.CANCEL:
			sell_price = _sell_price_edit_base
		NumericInput.Action.COMMIT:
			sell_substate = SellSubstate.CONFIRM
	if transition.action != NumericInput.Action.NONE:
		sell_price_state = transition.state
		context._clear_input()
		return
	if sell_price_state == NumericInput.State.SELECTED:
		if key in [TouchCode.Pad.UP, TouchCode.Pad.DOWN]:
			sell_substate = SellSubstate.CONFIRM
		context._clear_input()
		return
	if sell_price_state != NumericInput.State.EDITING:
		return
	if key in [NumberPad.Key.UP, NumberPad.Key.DOWN, NumberPad.Key.LEFT, NumberPad.Key.RIGHT]:
		sell_price_cursor = NumberPad.move_digit(sell_price_cursor, key)
		context._clear_input()
		return
	if key == NumberPad.Key.DIGIT:
		_sell_price(context, KEY_DIGIT_0 + NumberPad.DIGITS[sell_price_cursor])
		return
	if key == NumberPad.Key.DELETE:
		sell_price = int(sell_price / 10)
		context._clear_input()
		return
	if key >= KEY_DIGIT_0 and key <= KEY_DIGIT_0 + 9:
		sell_price_cursor = NumberPad.DIGITS.find(key - KEY_DIGIT_0)
		sell_price = mini(sell_price * 10 + (key - KEY_DIGIT_0), PRICE_MAX)
		context._clear_input()
		return
## 价格确认子状态：左右切是/否，上下回数值行；否／CLR 关框，价 0 提示 283。
func _sell_confirm(context: RefCounted, key: int) -> void:
	if key in [TouchCode.Pad.UP, TouchCode.Pad.DOWN]:
		sell_substate = SellSubstate.PRICE
		sell_price_state = NumericInput.State.SELECTED
		context._clear_input()
		return
	if key in [TouchCode.Pad.LEFT, TouchCode.Pad.RIGHT]:
		sell_confirm = 1 - sell_confirm
		context._clear_input()
		return
	if key == TouchCode.Key.BACK:
		_close_sell_price(context)
		return
	if key != TouchCode.Key.OK:
		return
	if sell_confirm != 0:
		_close_sell_price(context)
		return
	if sell_price <= 0:
		notices.append(Msg.Id.MARKET_PRICE_PROMPT)
		context._clear_input()
		return
	_close_sell_price(context, true)


## 上架请求只携带槽位下标；宿主在发送前持久化取出精灵和事务记录。
func _submit_listing(context: RefCounted) -> void:
	var index := -1
	if sell_cursor < sell_slots.size():
		index = int(sell_slots[sell_cursor].get("index", -1))
	if index < 0:
		notices.append(Msg.Id.MARKET_PRICE_PROMPT)
		return
	_send(context, "market-create", {"index": index, "price": sell_price})


## 属性页（原生 `Online_Auction_Buy_Attr_mKeyPressed`）：左右选 6 格，OK 查询该属性的挂单数量。
func _dispatch_buy_attr(context: RefCounted, key: int) -> void:
	if key == TouchCode.Key.BACK:
		selected = 1
		_change_page(context, Page.LIST)
		return
	if key in [TouchCode.Pad.LEFT, TouchCode.Pad.RIGHT]:
		var step := 1
		if key == TouchCode.Pad.LEFT:
			step = -1
		attr = posmod(attr + step, ATTR_COUNT)
	elif key == TouchCode.Key.OK:
		kind_counts = {}
		kind_cursor = 0
		kind_scroll = 0
		context.network_runtime.switch_after_close(context, _request_buy_counts.bind(context, attr + 1))


## 等属性窗收完才显示联网提示；回包到达前保持隐藏，避免提示结束后旧窗再次闪现。
func _request_buy_counts(context: RefCounted, attribute: int) -> void:
	context.window_state = Layout.WINDOW_PHASE.HIDDEN
	_send(context, "market-prices", {"attr": attribute})


## 种类页：数量只是查询时的快照，OK 必须重查挂单；只有服务端确认列表为空才提示 289，
## 避免属性页返回重进或新增挂单时，用缓存的零数量误判库存。
func _dispatch_buy_kind(context: RefCounted, key: int) -> void:
	if key == TouchCode.Key.BACK:
		_change_page(context, Page.BUY_ATTR)
		return
	if key in [TouchCode.Pad.UP, TouchCode.Pad.DOWN]:
		var step := 1
		if key == TouchCode.Pad.UP:
			step = -1
		kind_cursor = posmod(kind_cursor + step, KIND_COUNT)
		_sync_kind_scroll()
	elif key == TouchCode.Key.OK:
		var species := attr * GROUP_SIZE + kind_cursor
		listing_species = species
		listing_cursor = 0
		sort_value = SORT_BUY_DEFAULT
		context.network_runtime.switch_after_close(context, _send_list.bind(context, 1))


## 购买列表页（原生 `Online_Auction_Buy_List_mKeyPressed`）：上下选、左右翻页、
## `*`/`#` 切排序、0 查看详情、OK 开购买确认（先查金币 79）、BACK 回种类页。
func _dispatch_buy_list(context: RefCounted, key: int) -> void:
	if key == Layout.PanelKey.MIDDLE and not listing_rows.is_empty():
		context.network_runtime.switch_after_close(context, _open_detail.bind(context, true))
		return
	if key == TouchCode.Key.BACK:
		kind_cursor = clampi(listing_species % GROUP_SIZE, 0, KIND_COUNT - 1)
		_sync_kind_scroll()
		_change_page(context, Page.BUY_KIND)
		return
	if key in [TouchCode.Pad.LEFT, TouchCode.Pad.RIGHT]:
		var step := 1
		if key == TouchCode.Pad.LEFT:
			step = -1
		var target := listing_page + step
		if target != listing_page:
			_send_list(context, target)
		return
	if key in [TouchCode.Pad.UP, TouchCode.Pad.DOWN]:
		if listing_rows.is_empty():
			return
		var step := 1
		if key == TouchCode.Pad.UP:
			step = -1
		listing_cursor = posmod(listing_cursor + step, listing_rows.size())
		return
	if key == KEY_SORT_PRICE:
		if sort_value in SORT_PRICE_VALUES and sort_value == SORT_PRICE_VALUES[0]:
			sort_value = SORT_PRICE_VALUES[1]
		else:
			sort_value = SORT_PRICE_VALUES[0]
		_send_list(context, 1)
		return
	if key == KEY_SORT_LEVEL:
		if sort_value in SORT_LEVEL_VALUES and sort_value == SORT_LEVEL_VALUES[0]:
			sort_value = SORT_LEVEL_VALUES[1]
		else:
			sort_value = SORT_LEVEL_VALUES[0]
		_send_list(context, 1)
		return
	if key != TouchCode.Key.OK or listing_rows.is_empty():
		return
	var row: Dictionary = listing_rows[clampi(listing_cursor, 0, listing_rows.size() - 1)]
	if Story.money_of(_progress(context)) < int(row.get("price", 0)):
		notices.append(Msg.Id.SHOP_NOT_ENOUGH_MONEY)
		return
	_ask(context, Msg.Id.MARKET_BUY_CONFIRM, Confirm.BUY, str(row.get("id", "")), 0)


## 出售列表（原生 `Online_Auction_Sell_List_mKeyPressed`）：上下选、左右翻页、
## OK 开确认（未售 299 / 已售 300）、BACK 回主菜单。
func _dispatch_sell_list(context: RefCounted, key: int) -> void:
	if key == Layout.PanelKey.MIDDLE and not my_rows.is_empty():
		var member: Variant = my_rows[my_cursor].get("monster")
		if not member is Dictionary or member.is_empty():
			pending_error = {"message": "挂单未提供完整精灵记录，无法查看详细情报。"}
			return
		context.network_runtime.switch_after_close(context, _open_detail.bind(context, false))
		return
	if key == TouchCode.Key.BACK:
		selected = 2
		_change_page(context, Page.LIST)
		return
	if key in [TouchCode.Pad.LEFT, TouchCode.Pad.RIGHT]:
		var step := 1
		if key == TouchCode.Pad.LEFT:
			step = -1
		var target := my_page + step
		if target != my_page:
			_send_mine(context, target)
		return
	if key in [TouchCode.Pad.UP, TouchCode.Pad.DOWN]:
		if my_rows.is_empty():
			return
		var step := 1
		if key == TouchCode.Pad.UP:
			step = -1
		my_cursor = posmod(my_cursor + step, my_rows.size())
		return
	if key != TouchCode.Key.OK or my_rows.is_empty():
		return
	var row: Dictionary = my_rows[clampi(my_cursor, 0, my_rows.size() - 1)]
	var identifier := str(row.get("id", ""))
	if str(row.get("status", "")) == "sold":
		_ask(context, Msg.Id.MARKET_COLLECT_CONFIRM, Confirm.COLLECT, identifier, 0)
	else:
		# 原生取消出售默认停在「否」（`run_counter=1`），避免误触把精灵放回球袋。
		_ask(context, Msg.Id.MARKET_CANCEL_CONFIRM, Confirm.CANCEL, identifier, 1)


func finish_detail(context: RefCounted) -> void:
	if not mine_detail_open and not buy_detail_open:
		return
	mine_detail_open = false
	buy_detail_open = false
	context.window_state = 1
	context._clear_input()


## 回包落位。服务端错误只在其业务分支里能对上原生消息，其余交宿主开通用详情窗。
func complete(context: RefCounted, operation: String, status: int, payload: Dictionary) -> void:
	var ok := status >= 200 and status < 300
	waiting = false
	if not ok and operation in ["market-prices", "market-list", "market-mine"]:
		pending_error = _error_payload(payload)
		if context.window_state not in [Layout.WINDOW_PHASE.HIDDEN, Layout.WINDOW_PHASE.CLOSED]:
			context.window_state = 1
		return
	match operation:
		"market-prices":
			if not _apply_counts(payload):
				pending_error = {"message": "市场数量响应格式无效。"}
				if context.window_state not in [Layout.WINDOW_PHASE.HIDDEN, Layout.WINDOW_PHASE.CLOSED]:
					context.window_state = 1
				return
			kind_cursor = 0
			kind_scroll = 0
			_change_page(context, Page.BUY_KIND)
		"market-list":
			if not _apply_list(payload):
				pending_error = {"message": "市场列表响应格式无效。"}
				if context.window_state != Layout.WINDOW_PHASE.CLOSED:
					context.window_state = 1
				return
			kind_counts[listing_species] = listing_total
			if page == Page.BUY_KIND and listing_total == 0:
				notices.append(Msg.Id.MARKET_EMPTY)
				return
			listing_cursor = 0
			_change_page(context, Page.BUY_LIST)
		"market-mine":
			if not _apply_mine(payload):
				pending_error = {"message": "市场列表响应格式无效。"}
				if context.window_state != Layout.WINDOW_PHASE.CLOSED:
					context.window_state = 1
				return
			my_cursor = 0
			_change_page(context, Page.SELL_LIST)
		"market-create":
			_finish_listing(context, ok, payload)
		"market-cancel":
			_finish_cancel(context, ok, payload)
		"market-collect":
			_finish_collect(context, ok, payload)
		"market-buy":
			_finish_buy(context, ok, payload)
	if context.window_state != Layout.WINDOW_PHASE.CLOSING_BODY:
		context.window_state = 1


func _apply_counts(payload: Dictionary) -> bool:
	var prices: Variant = payload.get("prices")
	if not prices is Array:
		return false
	var next_counts := {}
	for entry: Variant in prices:
		if not entry is Dictionary:
			return false
		var species := _integer(entry.get("species"), -1)
		var count := _integer(entry.get("count"), -1)
		if species < 0 or count <= 0 or next_counts.has(species):
			return false
		next_counts[species] = count
	kind_counts = next_counts
	return true


func _apply_list(payload: Dictionary) -> bool:
	var parsed: Variant = _rows(payload, true)
	if parsed == null:
		return false
	listing_rows = parsed.rows
	listing_total = parsed.total
	listing_page = clampi(parsed.page, 1,
		_page_count(listing_total, BUY_PAGE_SIZE))
	listing_cursor = clampi(listing_cursor, 0, maxi(listing_rows.size() - 1, 0))
	return true


func _apply_mine(payload: Dictionary) -> bool:
	var parsed: Variant = _rows(payload, false)
	if parsed == null:
		return false
	my_rows = parsed.rows
	my_total = parsed.total
	my_page = clampi(parsed.page, 1, _page_count(my_total, SELL_PAGE_SIZE))
	my_cursor = clampi(my_cursor, 0, maxi(my_rows.size() - 1, 0))
	return true


## 宿主已完成存档结算或保留待确认事务；这里只更新页面状态。
func _finish_listing(context: RefCounted, ok: bool, payload: Dictionary) -> void:
	if ok:
		notices.append(Msg.Id.MARKET_LISTED)
	else:
		pending_error = _error_payload(payload)
	var progress_after := _progress(context)
	var error := _rebuild_sell_slots(progress_after)
	if not error.is_empty() and pending_error.is_empty():
		pending_error = {"message": error}
	sell_substate = SellSubstate.BROWSE
	sell_price_transition = PriceTransition.NONE
	sell_price = 0
	sell_confirm = 0


## 取消出售回包：成功把精灵放回球袋并重取自己的列表（原生 `Sell_List_mRun` case 2）。
func _finish_cancel(context: RefCounted, ok: bool, payload: Dictionary) -> void:
	if not ok:
		pending_error = _error_payload(payload)
		return
	_cancel_notice_pending = true
	_send_mine(context, my_page)


## 收取货款回包：成功把钱加进存档并重取自己的列表（原生 `Sell_List_mRun` case 4）。
func _finish_collect(context: RefCounted, ok: bool, payload: Dictionary) -> void:
	if not ok:
		pending_error = _error_payload(payload)
		return
	_refresh_money(context)
	_send_mine(context, my_page)


## 购买回包：成功扣钱、把精灵入袋、重取当前页（原生 `Buy_List_mRun` case 2 同一顺序）。
func _finish_buy(context: RefCounted, ok: bool, payload: Dictionary) -> void:
	if not ok:
		pending_error = _error_payload(payload)
		return
	_refresh_money(context)
	_send_list(context, listing_page)


func _send_list(context: RefCounted, target_page: int) -> void:
	var pages := _page_count(listing_total, BUY_PAGE_SIZE)
	listing_page = clampi(target_page, 1, pages)
	_send(context, "market-list", {"species": listing_species, "attr": attr + 1,
		"page": listing_page, "limit": BUY_PAGE_SIZE, "sort": sort_value})


func _send_mine(context: RefCounted, target_page: int) -> void:
	var pages := _page_count(my_total, SELL_PAGE_SIZE)
	my_page = clampi(target_page, 1, pages)
	_send(context, "market-mine", {"page": my_page, "limit": SELL_PAGE_SIZE, "sort": SORT_DEFAULT})


func _send(context: RefCounted, action: String, extra: Dictionary = {}) -> void:
	waiting = true
	context.network_request_pending = true
	var effect := {"kind": "local-service-request", "action": action,
		"slot": context.save_slot_selected}
	effect.merge(extra)
	context._pending_effects.append(effect)
	context._clear_input()


func _ask(context: RefCounted, message_id: int, action: Confirm, subject: String,
		default_selection: int) -> void:
	if subject.is_empty():
		return
	modal_id = message_id
	modal_action = action
	modal_subject = subject
	_modal_confirmed = false
	context.modal_selection = default_selection
	context.modal_state = 1
	context._clear_input()


func _accept_modal(context: RefCounted) -> void:
	_modal_confirmed = true
	_close_modal(context)


## 与邮箱相同：只消费通用 Box2 播放器的 CLOSED，收完才发请求或显示容量提示。
func _execute_modal(context: RefCounted) -> void:
	var action := modal_action
	var subject := modal_subject
	match action:
		Confirm.BUY:
			_begin_buy(context, subject)
		Confirm.CANCEL:
			if _ball_full(context):
				notices.append(Msg.Id.MARKET_BALL_FULL)
				return
			_send(context, "market-cancel", {"id": subject})
		Confirm.COLLECT:
			_send(context, "market-collect", {"id": subject})


func _begin_buy(context: RefCounted, identifier: String) -> void:
	if _ball_full(context):
		notices.append(Msg.Id.MARKET_BALL_FULL)
		return
	for row: Dictionary in listing_rows:
		if row.get("id") == identifier:
			_send(context, "market-buy", {"id": identifier, "price": int(row.price)})
			return
	pending_error = _error_payload({"message": "购买的挂单已不在列表中。"})


func _close_modal(context: RefCounted) -> void:
	context.modal_state = -1


func _ball_full(context: RefCounted) -> bool:
	var progress := _progress(context)
	return SaveData.monsters(progress).size() >= SaveData.monster_capacity(progress)


## 出售选择页：从球袋重建只读投影（出战的三只不上架，原生 `Game_Monster_SetList(0)`）。
func _open_sell_item(context: RefCounted) -> void:
	var progress := _progress(context)
	if progress.is_empty():
		context.set_warning(1, "没有可用的存档，精灵市场读不到球袋。")
		return
	var error := _rebuild_sell_slots(progress)
	if not error.is_empty():
		context.set_warning(1, error)
		return
	sell_cursor = 0
	sell_equipment = false
	sell_price = 0
	sell_confirm = 0
	sell_substate = SellSubstate.BROWSE
	_change_page(context, Page.SELL_ITEM)


## 球袋 → 只读取景：`index` 是 `progress.monsters` 的下标，上架按它取出这只。
## 候选列表与完整资料快照保持同一版本，显示由共用精灵选择窗负责。
func _rebuild_sell_slots(progress: Dictionary) -> String:
	var result := build_ball_slots(progress)
	if not result.ok:
		return result.error
	sell_slots = result.slots
	sell_progress = progress.duplicate(true)
	sell_cursor = clampi(sell_cursor, 0, maxi(sell_slots.size() - 1, 0))
	return ""


static func build_ball_slots(progress: Dictionary) -> Dictionary:
	if progress.is_empty():
		return {"ok": false, "error": "没有可用的存档，精灵市场读不到球袋。"}
	var result: Array = []
	var monsters: Array = progress["monsters"]
	var party := SaveData.party_order(progress)
	var catalog: GameplayData = AssetCatalog.load_gameplay_catalog()
	if catalog == null:
		return {"ok": false, "error": "精灵市场缺少玩法数据。"}
	var ball_icons: Array[int] = AssetCatalog.ball_icon_frames()
	for index in range(monsters.size()):
		if party.has(index):
			continue
		var record: Dictionary = monsters[index]
		var species: int = record["species"]
		var definition: MonsterDefinition = catalog.monster(species)
		if definition == null:
			return {"ok": false, "error": "精灵市场缺少物种 %d 的定义。" % species}
		var icon: Variant = MenuModel.menu_ball_icon(definition.attribute_group, ball_icons)
		if icon == null:
			return {"ok": false, "error": "精灵市场缺少物种 %d 的球图标配置。" % species}
		var arguments: Array = record["nativeArguments"]
		result.append({
			"index": index,
			"species": species,
			"level": record["level"],
			"icon_id": int(icon),
			"grade": definition.attribute_entry,
			"marked": false,
			"equipped": arguments[3] >= 0,
		})
	return {"ok": true, "slots": result}


func _sync_kind_scroll() -> void:
	kind_scroll = _scroll_for(kind_cursor, kind_scroll, KIND_COUNT, KIND_VISIBLE)


## 原生 `JC_knlSTART(当前偏移, 目标项, 1, 可见行)`：只把窗口挪到能看见目标项的位置。
static func _scroll_for(cursor: int, scroll: int, count: int, visible: int) -> int:
	var maximum := maxi(count - visible, 0)
	var value := clampi(scroll, 0, maximum)
	if cursor < value:
		value = cursor
	elif cursor >= value + visible:
		value = cursor - visible + 1
	return clampi(value, 0, maximum)


static func _page_count(total: int, size: int) -> int:
	return maxi(1, int((total + size - 1) / size))


## 种类页 17 行：物种＝`22×属性+行号`，数量取自 `market-prices`（0 表示没有挂单）。
func _kind_rows() -> Array:
	var result: Array = []
	for index in range(KIND_COUNT):
		var species := attr * GROUP_SIZE + index
		result.append({"species": species, "count": int(kind_counts.get(species, 0)),
			"has_listing": int(kind_counts.get(species, 0)) > 0})
	return result


## 服务端回包的一页记录 → 页面用的行数据；挂单保留独立精灵快照供通用详情窗展示。
static func _rows(payload: Dictionary, buying: bool) -> Variant:
	var normalized: Dictionary = Story.normalize_integer_types(payload)
	var listings: Variant = normalized.get("listings")
	var total: Variant = normalized.get("total")
	var page_number: Variant = normalized.get("page")
	var limit: Variant = normalized.get("limit")
	var page_size: int = SELL_PAGE_SIZE
	var allowed_status := ["active", "sold"]
	if buying:
		page_size = BUY_PAGE_SIZE
		allowed_status = ["active"]
	if not listings is Array or not total is int or total < 0 or \
			not page_number is int or page_number < 1 or limit != page_size or \
			listings.size() > page_size or listings.size() > total:
		return null
	var result: Array = []
	var seen := {}
	for entry: Variant in listings:
		if not entry is Dictionary or not MarketTransaction._hex(entry.get("id"), 16) or \
				seen.has(entry.id) or not entry.get("seller") is String or entry.seller.is_empty() or \
				not entry.get("price") is int or entry.price <= 0 or entry.price > 1000000 or \
				entry.get("status") not in allowed_status or \
				(entry.status == "sold" and \
				(not entry.get("buyer") is String or entry.buyer.is_empty())) or \
				not Story.valid_monster(entry.get("monster")):
			return null
		# 旧版服务没有 seller_id，但存档 ID 账户的 seller 本身就是公开 ID。
		var seller_id: Variant = entry.get("seller_id", entry.seller)
		if (buying or entry.status == "sold") and \
				(not seller_id is String or not IslandId.is_valid(seller_id)):
			return null
		seen[entry.id] = true
		var monster: Dictionary = entry.monster
		Story.migrate_legacy_monster(monster)
		var row := {
			"id": entry.id,
			"price": entry.price,
			"seller": entry.seller,
			"seller_id": seller_id,
			"status": entry.status,
			"on_sale": entry.status != "sold",
			"buyer": str(entry.get("buyer", "")),
			"species": monster.species,
			"level": monster.level,
			"brain_current": monster.brainCurrent,
			"brain_limit": monster.brainLimit,
			"monster": monster.duplicate(true),
		}
		result.append(row)
	return {"rows": result, "total": total, "page": page_number}


static func _error_payload(payload: Dictionary) -> Dictionary:
	var message := str(payload.get("message", ""))
	if message.is_empty():
		message = "本地服务没有返回结果。"
	return {"message": message}


static func _integer(value: Variant, fallback: int) -> int:
	if value is int:
		return value
	if value is float and is_finite(value) and floor(value) == value and \
			value >= -2147483647 and value <= 2147483647:
		return int(value)
	return fallback


## 当前存档槽的 progress（宿主绑定；没有存档时是空字典）。
static func _progress(context: RefCounted) -> Dictionary:
	var reader: Variant = context.get("market_read_progress")
	if reader is Callable and (reader as Callable).is_valid():
		var value: Variant = (reader as Callable).call()
		if value is Dictionary:
			return value
	return {}


## 金币缓存的唯一刷新点：进市场、买精灵、收取货款（都是本模块改存档的那一刻）。
func _refresh_money(context: RefCounted) -> void:
	money = Story.money_of(_progress(context))


## 把本帧的市场状态并进 paint；六个页面脚本只读这些键。
## 这里不碰存档：`network_runtime.paint_page` 每帧都会调进来（市场关着时也一样）。
func paint_page(paint: Dictionary) -> void:
	var visible_sell_slots: Array = []
	var visible_sell_progress := {}
	if open and page == Page.SELL_ITEM:
		visible_sell_slots = sell_slots.duplicate(true)
		visible_sell_progress = sell_progress
	var kind_rows := _kind_rows()
	var visible_listing_rows := listing_rows.duplicate(true)
	var buy_detail: Variant = {}
	if buy_detail_open and listing_cursor in range(listing_rows.size()):
		buy_detail = listing_rows[listing_cursor].get("monster", {}).duplicate(true)
	var listing_page_count := _page_count(listing_total, BUY_PAGE_SIZE)
	var visible_my_rows := my_rows.duplicate(true)
	var my_page_count := _page_count(my_total, SELL_PAGE_SIZE)
	var mine_detail: Variant = {}
	if mine_detail_open and my_cursor in range(my_rows.size()):
		mine_detail = my_rows[my_cursor].get("monster", {}).duplicate(true)
	paint.merge({
		"network_market_open": open,
		"network_market_page": page,
		"network_market_selected": selected,
		"network_market_waiting": waiting,
		"network_market_money": money,
		"network_market_modal": modal_id,
		"network_market_sell_substate": sell_substate,
		"network_market_sell_price_open": sell_substate != SellSubstate.BROWSE,
		"network_market_sell_price_transitioning": sell_price_transition != PriceTransition.NONE,
		"network_market_sell_price_closing": sell_price_transition in \
			[PriceTransition.CLOSING, PriceTransition.SUBMITTING],
		"network_market_sell_confirming": sell_substate == SellSubstate.CONFIRM,
		"network_market_sell_slots": visible_sell_slots,
		"network_market_sell_count": sell_slots.size(),
		"network_market_progress": visible_sell_progress,
		"network_market_sell_equipment": sell_equipment,
		"network_market_sell_selected": sell_cursor,
		"network_market_sell_price": sell_price,
		"network_market_sell_price_editing": sell_price_state == NumericInput.State.EDITING,
		"network_market_sell_price_cursor": sell_price_cursor,
		"network_market_sell_confirm": sell_confirm,
		"network_market_attr": attr,
		"network_market_kind_selected": kind_cursor - kind_scroll,
		"network_market_kind_cursor": kind_cursor,
		"network_market_kind_scroll": kind_scroll,
		"network_market_kind_rows": kind_rows,
		"network_market_rows": visible_listing_rows,
		"network_market_buy_detail_open": buy_detail_open,
		"network_market_buy_detail_monster": buy_detail,
		"network_market_row_selected": listing_cursor,
		"network_market_row_cursor": (listing_page - 1) * BUY_PAGE_SIZE + listing_cursor,
		"network_market_page_index": listing_page,
		"network_market_page_count": listing_page_count,
		"network_market_total": listing_total,
		"network_market_sort": sort_value,
		"network_market_sort_price_active": sort_value in SORT_PRICE_VALUES,
		"network_market_sort_level_active": sort_value in SORT_LEVEL_VALUES,
		"network_market_mine_rows": visible_my_rows,
		"network_market_mine_selected": my_cursor,
		"network_market_mine_cursor": (my_page - 1) * SELL_PAGE_SIZE + my_cursor,
		"network_market_mine_page_index": my_page,
		"network_market_mine_page_count": my_page_count,
		"network_market_mine_total": my_total,
		"network_market_mine_detail_open": mine_detail_open,
		"network_market_mine_detail_monster": mine_detail,
	})
