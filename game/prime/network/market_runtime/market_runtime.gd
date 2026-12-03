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
## 存档：Prime 层没有常驻 Story 实例，买卖改的金币与球袋都在存档槽里，所以经宿主的两个
## Callable（`market_read_progress`／`market_write_progress`，`entry` 绑到 `_save_store` 与
## `_slot_progress`）读写。原生改的是同一份 `ParamData`：买精灵 `Param_moneySET(-价)` 与
## `Ball_stdAddEx`、取消出售 `Ball_stdAddEx`、收取货款 `Item_stdAddEx(组26)`。
##
## 与原生对齐：BACK 链（出售→列表、购买列表→种类→属性→列表、出售列表→列表）、属性 6 格
## （水/火/木/风/光/暗，代表怪 21+22×属性）、种类页每属性前 17 格、购买 5 条/页、出售列表 6 条/页、
## `*`(42) 切价格序、`#`(35) 切等级顺序、上架前拒传说品级（4/5，555）、购买前查金币（79）与
## 球袋空位（295）、取消出售把精灵放回球袋、收取货款把售价加进金币。确认框走 Prime 统一模态
## （296／299／300），结果提示走 Prime 警告框（286／289／295／79／555）。
##
## 本地替身口径（唯一与原生不同处）：原生由服务端按属性／种类／页／排序分页回包；本地服务
## 一次按参数算好再回，所以请求就是原生那组参数（`attr`／`species`／`page`／`limit`／`sort`），
## 客户端不做二次筛选。列表页的「0 键详情」（原生 `Menu_Monster_DrawDetail`）没有移植：
## 那份只读详情窗与队伍页的 `party_detail` 是同一个原生组件，市场这里不需要它也能完成交易。

const SaveData = preload("res://game/save/save_data/save_data.gd")
const Story = preload("res://game/field/runtime/story_runtime/story.gd")
const MenuModel = preload("res://game/menu/screen/menu_model/menu_model.gd")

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
## 售价上限（原生 `Online_Auction_Sell_Item_mKeyPressed` 的 20000）与排序初值（`Buy_List_init` 的 2）。
const PRICE_MAX := 20000
const SORT_DEFAULT := 2
## 品级 4／5 是「传说级以上」，原生提示 555 并拒绝上架（`Ball_datBasic[132]`）。
const NOT_SELLABLE_GRADE := 4
## 数字键码：原生是 ASCII 48…57，本工程的 `normalize_key` 已把 50／52／53／54／56 映射成面板键，
## 所以数字键改到 100…109（与未知岛编号键盘同一套）。
const KEY_DIGIT_0 := 100
## 面板 42（`*`）切价格序、35（`#`）切等级顺序（原生 `Buy_List_mKeyPressed:143-151`）。
const KEY_SORT_PRICE := 42
const KEY_SORT_LEVEL := 35
const SORT_PRICE_VALUES := [0, 1]
const SORT_LEVEL_VALUES := [3, 4]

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
var sell_cursor := 0
var sell_price := 0
## 价格确认框的光标：0 是、1 否。
var sell_confirm := 0
## 已从球袋取出、等着回包的记录（成功就清掉，失败原样放回）。
var sell_pending_record: Dictionary = {}
## 市场里显示的金币：进市场与每次改存档后刷新，paint 同样不读存档。
var money := 0

# 购买（页 15/16/17）。
var attr := 0
var kind_cursor := 0
var kind_scroll := 0
## species → 该种类最低挂单价（0 表示没有挂单）。
var kind_prices: Dictionary = {}
var listing_species := -1
var listing_rows: Array = []
var listing_cursor := 0
var listing_page := 1
var listing_total := 0
var sort_value := SORT_DEFAULT

# 出售列表（页 18）。
var my_rows: Array = []
var my_cursor := 0
var my_page := 1
var my_total := 0

## 确认框正文的消息 id（0 = 没有确认框）、接受后的动作与被操作的那条记录 id。
var modal_id := 0
var modal_action := Confirm.NONE
var modal_subject := ""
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
	sell_cursor = 0
	sell_price = 0
	sell_confirm = 0
	sell_pending_record = {}
	money = 0
	attr = 0
	kind_cursor = 0
	kind_scroll = 0
	kind_prices = {}
	listing_species = -1
	listing_rows = []
	listing_cursor = 0
	listing_page = 1
	listing_total = 0
	sort_value = SORT_DEFAULT
	my_rows = []
	my_cursor = 0
	my_page = 1
	my_total = 0
	modal_id = 0
	modal_action = Confirm.NONE
	modal_subject = ""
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


## 每帧收尾：确认框收完（相位 −4）才清本模块的框状态；相位本身由 `runtime_state` 归零。
func run(context: RefCounted) -> void:
	if context.modal_state == -4:
		modal_id = 0
		modal_action = Confirm.NONE
		modal_subject = ""


func take_notices() -> Array[int]:
	var result := notices.duplicate()
	notices.clear()
	return result


func dispatch(context: RefCounted, key: int) -> void:
	# 确认框开着时键全归 `dispatch_modal`（宿主已先分流），等回包时整页吞键。
	if modal_id != 0 or waiting:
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
	if context.modal_state not in [2, 3, 4]:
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
		open = false
		selected = 1
		context.network_selected = 1
		context.window_state = 1
		context._clear_input()
		return
	if key in [TouchCode.Pad.UP, TouchCode.Pad.DOWN]:
		selected = posmod(selected + (-1 if key == TouchCode.Pad.UP else 1), 3)
		return
	if key != TouchCode.Key.OK:
		return
	match selected:
		0:
			_open_sell_item(context)
		1:
			# 原生进属性页不发请求：6 格是静态的代表怪，点 OK 才查该属性的挂单价。
			attr = 0
			page = Page.BUY_ATTR
		2:
			_send(context, "market-mine", {"page": 1, "limit": SELL_PAGE_SIZE, "sort": SORT_DEFAULT})


## 出售选择页（原生 `Online_Auction_Sell_Item_mKeyPressed`）。
func _dispatch_sell_item(context: RefCounted, key: int) -> void:
	match sell_substate:
		SellSubstate.BROWSE:
			_sell_browse(context, key)
		SellSubstate.PRICE:
			_sell_price(context, key)
		SellSubstate.CONFIRM:
			_sell_confirm(context, key)


func _sell_browse(context: RefCounted, key: int) -> void:
	if key == TouchCode.Key.BACK:
		page = Page.LIST
		selected = 0
		context.window_state = 1
		context._clear_input()
		return
	var count := sell_slots.size()
	if count == 0:
		return
	if key in [TouchCode.Pad.LEFT, TouchCode.Pad.RIGHT]:
		sell_cursor = posmod(sell_cursor + (-1 if key == TouchCode.Pad.LEFT else 1), count)
		context._clear_input()
	elif key in [TouchCode.Pad.UP, TouchCode.Pad.DOWN]:
		sell_cursor = posmod(sell_cursor + (-SELL_VISIBLE if key == TouchCode.Pad.UP else SELL_VISIBLE),
			count)

	elif key == TouchCode.Key.OK:
		if _grade_of_species(int(sell_slots[sell_cursor].get("species", -1))) >= \
				NOT_SELLABLE_GRADE:
			notices.append(Msg.Id.MARKET_NOT_SELLABLE)
			return
		sell_price = 0
		sell_confirm = 0
		sell_substate = SellSubstate.PRICE
		context._clear_input()


## 输价子状态：数字逐位追加（上限 20000），BACK 退一位／清空，OK 进是/否确认。
func _sell_price(context: RefCounted, key: int) -> void:
	if key >= KEY_DIGIT_0 and key <= KEY_DIGIT_0 + 9:
		sell_price = mini(sell_price * 10 + (key - KEY_DIGIT_0), PRICE_MAX)
		context._clear_input()
		return
	if key == TouchCode.Key.BACK:
		if sell_price > 0:
			sell_price = int(sell_price / 10)
		else:
			sell_substate = SellSubstate.BROWSE
		context._clear_input()
		return
	if key == TouchCode.Key.OK:
		sell_confirm = 0
		sell_substate = SellSubstate.CONFIRM
		context._clear_input()


## 价格确认子状态：左右切是/否，OK 提交（否回输价，价 0 提示 283）。
func _sell_confirm(context: RefCounted, key: int) -> void:
	if key in [TouchCode.Pad.LEFT, TouchCode.Pad.RIGHT, TouchCode.Pad.UP, TouchCode.Pad.DOWN]:
		sell_confirm = 1 - sell_confirm
		context._clear_input()
		return
	if key == TouchCode.Key.BACK:
		sell_substate = SellSubstate.PRICE
		context._clear_input()
		return
	if key != TouchCode.Key.OK:
		return
	if sell_confirm != 0:
		sell_substate = SellSubstate.PRICE
		context._clear_input()
		return
	if sell_price <= 0:
		notices.append(Msg.Id.MARKET_PRICE_PROMPT)
		context._clear_input()
		return
	_submit_listing(context)


## 上架：先从球袋取出这只（原生在选中时 `Ball_stdDel`，这里挪到提交这一下，失败原样放回），
## 再发 `Net_auction_1REQUEST(怪, 价)` 的替身请求。
func _submit_listing(context: RefCounted) -> void:
	var progress := _progress(context)
	var index := int(sell_slots[sell_cursor].get("index", -1)) \
		if sell_cursor < sell_slots.size() else -1
	var record := Story.remove_monster_at(progress, index)
	if record.is_empty():
		notices.append(Msg.Id.MARKET_PRICE_PROMPT)
		return
	_store(context, progress)
	sell_pending_record = record
	_rebuild_sell_slots(progress)
	_send(context, "market-create", {"monster": record, "price": sell_price})


## 属性页（原生 `Online_Auction_Buy_Attr_mKeyPressed`）：左右选 6 格，OK 查该属性的挂单价。
func _dispatch_buy_attr(context: RefCounted, key: int) -> void:
	if key == TouchCode.Key.BACK:
		page = Page.LIST
		selected = 1
		context.window_state = 1
		context._clear_input()
		return
	if key in [TouchCode.Pad.LEFT, TouchCode.Pad.RIGHT]:
		attr = posmod(attr + (-1 if key == TouchCode.Pad.LEFT else 1), ATTR_COUNT)
	elif key == TouchCode.Key.OK:
		kind_prices = {}
		kind_cursor = 0
		kind_scroll = 0
		_send(context, "market-prices", {"attr": attr + 1})


## 种类页（原生 `Online_Auction_Buy_Kind_mKeyPressed`）：上下选 17 格，OK 进列表（无挂单提示 289）。
func _dispatch_buy_kind(context: RefCounted, key: int) -> void:
	if key == TouchCode.Key.BACK:
		page = Page.BUY_ATTR
		context.window_state = 1
		context._clear_input()
		return
	if key in [TouchCode.Pad.UP, TouchCode.Pad.DOWN]:
		kind_cursor = posmod(kind_cursor + (-1 if key == TouchCode.Pad.UP else 1), KIND_COUNT)
		_sync_kind_scroll()
	elif key == TouchCode.Key.OK:
		var species := attr * GROUP_SIZE + kind_cursor
		if int(kind_prices.get(species, 0)) <= 0:
			notices.append(Msg.Id.MARKET_EMPTY)
			return
		listing_species = species
		listing_cursor = 0
		sort_value = SORT_DEFAULT
		_send_list(context, 1)


## 购买列表页（原生 `Online_Auction_Buy_List_mKeyPressed`）：上下选、左右翻页、
## `*`/`#` 切排序、OK 开购买确认（先查金币 79）、BACK 回种类页。
func _dispatch_buy_list(context: RefCounted, key: int) -> void:
	if key == TouchCode.Key.BACK:
		page = Page.BUY_KIND
		kind_cursor = clampi(listing_species % GROUP_SIZE, 0, KIND_COUNT - 1)
		_sync_kind_scroll()
		context.window_state = 1
		context._clear_input()
		return
	if key in [TouchCode.Pad.LEFT, TouchCode.Pad.RIGHT]:
		var target := listing_page + (-1 if key == TouchCode.Pad.LEFT else 1)
		if target != listing_page:
			_send_list(context, target)
		return
	if key in [TouchCode.Pad.UP, TouchCode.Pad.DOWN]:
		if listing_rows.is_empty():
			return
		listing_cursor = posmod(listing_cursor +
			(-1 if key == TouchCode.Pad.UP else 1), listing_rows.size())
		return
	if key == KEY_SORT_PRICE:
		sort_value = SORT_PRICE_VALUES[1] if sort_value in SORT_PRICE_VALUES and \
			sort_value == SORT_PRICE_VALUES[0] else SORT_PRICE_VALUES[0]
		_send_list(context, 1)
		return
	if key == KEY_SORT_LEVEL:
		sort_value = SORT_LEVEL_VALUES[1] if sort_value in SORT_LEVEL_VALUES and \
			sort_value == SORT_LEVEL_VALUES[0] else SORT_LEVEL_VALUES[0]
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
	if key == TouchCode.Key.BACK:
		page = Page.LIST
		selected = 2
		context.window_state = 1
		context._clear_input()
		return
	if key in [TouchCode.Pad.LEFT, TouchCode.Pad.RIGHT]:
		var target := my_page + (-1 if key == TouchCode.Pad.LEFT else 1)
		if target != my_page:
			_send_mine(context, target)
		return
	if key in [TouchCode.Pad.UP, TouchCode.Pad.DOWN]:
		if my_rows.is_empty():
			return
		my_cursor = posmod(my_cursor + (-1 if key == TouchCode.Pad.UP else 1), my_rows.size())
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


## 回包落位。服务端错误只在其业务分支里能对上原生消息，其余交宿主开通用详情窗。
func complete(context: RefCounted, operation: String, status: int, payload: Dictionary) -> void:
	var ok := status >= 200 and status < 300
	waiting = false
	if not ok and operation in ["market-prices", "market-list", "market-mine"]:
		pending_error = _error_payload(payload)
		context.window_state = 1
		return
	match operation:
		"market-prices":
			_apply_prices(payload)
			page = Page.BUY_KIND
			kind_cursor = 0
			kind_scroll = 0
		"market-list":
			_apply_list(payload)
			listing_cursor = 0
			page = Page.BUY_LIST
		"market-mine":
			_apply_mine(payload)
			my_cursor = 0
			page = Page.SELL_LIST
		"market-create":
			_finish_listing(context, ok, payload)
		"market-cancel":
			_finish_cancel(context, ok, payload)
		"market-collect":
			_finish_collect(context, ok, payload)
		"market-buy":
			_finish_buy(context, ok, payload)
	context.window_state = 1


func _apply_prices(payload: Dictionary) -> void:
	kind_prices = {}
	var prices: Variant = payload.get("prices", [])
	if not prices is Array:
		return
	for entry: Variant in prices:
		if not entry is Dictionary:
			continue
		var species := _integer(entry.get("species"), -1)
		var price := _integer(entry.get("price"), 0)
		if species < 0 or price <= 0:
			continue
		kind_prices[species] = mini(price, int(kind_prices.get(species, price)))


func _apply_list(payload: Dictionary) -> void:
	listing_rows = _rows(payload, true)
	listing_total = maxi(_integer(payload.get("total"), listing_rows.size()), listing_rows.size())
	listing_page = clampi(_integer(payload.get("page"), listing_page), 1,
		_page_count(listing_total, BUY_PAGE_SIZE))
	listing_cursor = clampi(listing_cursor, 0, maxi(listing_rows.size() - 1, 0))


func _apply_mine(payload: Dictionary) -> void:
	my_rows = _rows(payload, false)
	my_total = maxi(_integer(payload.get("total"), my_rows.size()), my_rows.size())
	my_page = clampi(_integer(payload.get("page"), my_page), 1, _page_count(my_total, SELL_PAGE_SIZE))
	my_cursor = clampi(my_cursor, 0, maxi(my_rows.size() - 1, 0))


## 上架回包：成功提示 286 并重建候选；失败把取出的那只原样放回球袋。
func _finish_listing(context: RefCounted, ok: bool, payload: Dictionary) -> void:
	var record := sell_pending_record
	sell_pending_record = {}
	if ok:
		notices.append(Msg.Id.MARKET_LISTED)
	else:
		var progress := _progress(context)
		if not record.is_empty():
			progress["monsters"].append(record)
			_store(context, progress)
		pending_error = _error_payload(payload)
	var progress_after := _progress(context)
	_rebuild_sell_slots(progress_after)
	sell_substate = SellSubstate.BROWSE
	sell_price = 0
	sell_confirm = 0


## 取消出售回包：成功把精灵放回球袋并重取自己的列表（原生 `Sell_List_mRun` case 2）。
func _finish_cancel(context: RefCounted, ok: bool, payload: Dictionary) -> void:
	if not ok:
		pending_error = _error_payload(payload)
		return
	var progress := _progress(context)
	var listing: Variant = payload.get("listing", {})
	var monster: Variant = (listing as Dictionary).get("monster", {}) if listing is Dictionary else {}
	if monster is Dictionary and not (monster as Dictionary).is_empty():
		progress["monsters"].append(Story.normalize_integer_types(monster))
		_store(context, progress)
	_send_mine(context, my_page)


## 收取货款回包：成功把钱加进存档并重取自己的列表（原生 `Sell_List_mRun` case 4）。
func _finish_collect(context: RefCounted, ok: bool, payload: Dictionary) -> void:
	if not ok:
		pending_error = _error_payload(payload)
		return
	var listing: Variant = payload.get("listing", {})
	var price := _integer((listing as Dictionary).get("price", 0), 0) \
		if listing is Dictionary else 0
	var progress := _progress(context)
	Story.add_money_to(progress, price)
	_store(context, progress)
	_refresh_money(context)
	_send_mine(context, my_page)


## 购买回包：成功扣钱、把精灵入袋、重取当前页（原生 `Buy_List_mRun` case 2 同一顺序）。
func _finish_buy(context: RefCounted, ok: bool, payload: Dictionary) -> void:
	if not ok:
		pending_error = _error_payload(payload)
		return
	var listing: Variant = payload.get("listing", {})
	if not listing is Dictionary:
		pending_error = _error_payload({})
		return
	var monster: Variant = (listing as Dictionary).get("monster", {})
	var price := _integer((listing as Dictionary).get("price", 0), 0)
	var progress := _progress(context)
	if not monster is Dictionary or (monster as Dictionary).is_empty() or \
			SaveData.monsters(progress).size() >= SaveData.monster_capacity(progress):
		notices.append(Msg.Id.MARKET_BALL_FULL)
		return
	Story.add_money_to(progress, -price)
	# 原生 `Ball_stdInit(…,100,100,100,100)` ＋ `Ball_stdAddEx`：入包并登记图鉴。
	progress["monsters"].append(Story.normalize_integer_types(monster))
	_store(context, progress)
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
	context.modal_selection = default_selection
	context.modal_state = 1
	context._clear_input()


func _accept_modal(context: RefCounted) -> void:
	var action := modal_action
	var subject := modal_subject
	_close_modal(context)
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
	_send(context, "market-buy", {"id": identifier})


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
	sell_cursor = 0
	_rebuild_sell_slots(progress)
	sell_price = 0
	sell_confirm = 0
	sell_substate = SellSubstate.BROWSE
	page = Page.SELL_ITEM
	context._clear_input()


## 球袋 → 只读取景：`index` 是 `progress.monsters` 的下标，上架按它取出这只。
## 球图标／品级／装备标记就是原生 `Menu_Party_DrawBall` 的三个输入，由状态机算好交给
## `SlotGrid` 的绘制回调，页面不解物种、不查品级。
func _rebuild_sell_slots(progress: Dictionary) -> void:
	var result: Array = []
	var monsters: Array = SaveData.monsters(progress)
	var party := SaveData.party_order(progress)
	for index in range(monsters.size()):
		if party.has(index) or not monsters[index] is Dictionary:
			continue
		var record: Dictionary = monsters[index]
		var species := _species(record)
		var definition := _definition(species)
		var icon: Variant = MenuModel.menu_ball_icon(int(definition.attribute_group),
			AssetCatalog.ball_icon_frames()) \
			if definition != null else null
		var arguments: Variant = record.get("nativeArguments")
		result.append({
			"index": index,
			"species": species,
			"level": _level(record),
			"icon_id": int(icon) if icon != null else -1,
			"grade": int(definition.attribute_entry) if definition != null else -1,
			"marked": false,
			"equipped": arguments is Array and arguments.size() > 3 and int(arguments[3]) >= 0,
		})
	sell_slots = result
	sell_cursor = clampi(sell_cursor, 0, maxi(sell_slots.size() - 1, 0))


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


## 种类页 17 行：物种＝`22×属性+行号`，价格取自 `market-prices`（0 表示没有挂单）。
func _kind_rows() -> Array:
	var result: Array = []
	for index in range(KIND_COUNT):
		var species := attr * GROUP_SIZE + index
		result.append({"species": species, "price": int(kind_prices.get(species, 0)),
			"has_listing": int(kind_prices.get(species, 0)) > 0})
	return result


## 物种在原物种表里的定义（立绘、品级、球图标都从它取）。
static func _definition(species: int) -> MonsterDefinition:
	var catalog: GameplayData = AssetCatalog.load_gameplay_catalog()
	return catalog.monster(species) if catalog != null else null


## 服务端回包的一页记录 → 页面用的行数据（只留绘制与购买需要的字段）。
static func _rows(payload: Dictionary, buying: bool) -> Array:
	var result: Array = []
	var listings: Variant = payload.get("listings", [])
	if not listings is Array:
		return result
	for entry: Variant in listings:
		if not entry is Dictionary:
			continue
		var monster: Variant = entry.get("monster", {})
		if not monster is Dictionary:
			continue
		var row := {
			"id": str(entry.get("id", "")),
			"price": _integer(entry.get("price"), 0),
			"seller": str(entry.get("seller", "")),
			"status": str(entry.get("status", "")),
			"on_sale": str(entry.get("status", "")) != "sold",
			"buyer": str(entry.get("buyer", "")),
			"species": _species(monster),
			"level": _level(monster),
			"brain_current": _integer(monster.get("brainCurrent"), -1),
			"brain_limit": _integer(monster.get("brainLimit"), -1),
		}
		if buying and int(row.price) <= 0:
			continue
		result.append(row)
	return result


static func _species(record: Dictionary) -> int:
	var value: Variant = record.get("species")
	if value is int:
		return value
	var args: Variant = record.get("nativeArguments")
	if args is Array and not args.is_empty() and args[0] is int:
		return int(args[0])
	return -1


static func _level(record: Dictionary) -> int:
	var value: Variant = record.get("level")
	if value is int:
		return value
	var args: Variant = record.get("nativeArguments")
	if args is Array and args.size() > 1 and args[1] is int:
		return int(args[1])
	return 0


## 品级（原生 `Ball_datBasic[132]`）：原物种表的 `attribute_entry`，4/5 是传说级以上。
static func _grade_of_species(species: int) -> int:
	var catalog: GameplayData = AssetCatalog.load_gameplay_catalog()
	if catalog == null:
		return -1
	var definition: MonsterDefinition = catalog.monster(species)
	return int(definition.attribute_entry) if definition != null else -1


static func _error_payload(payload: Dictionary) -> Dictionary:
	var message := str(payload.get("message", ""))
	return {"message": message if not message.is_empty() else "本地服务没有返回结果。"}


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


static func _store(context: RefCounted, progress: Dictionary) -> void:
	if progress.is_empty():
		return
	var writer: Variant = context.get("market_write_progress")
	if writer is Callable and (writer as Callable).is_valid():
		(writer as Callable).call(progress)


## 金币缓存的唯一刷新点：进市场、买精灵、收取货款（都是本模块改存档的那一刻）。
func _refresh_money(context: RefCounted) -> void:
	money = Story.money_of(_progress(context))


## 把本帧的市场状态并进 paint；六个页面脚本只读这些键。
## 这里不碰存档：`network_runtime.paint_page` 每帧都会调进来（市场关着时也一样）。
func paint_page(paint: Dictionary) -> void:
	paint.merge({
		"network_market_open": open,
		"network_market_page": page,
		"network_market_selected": selected,
		"network_market_waiting": waiting,
		"network_market_money": money,
		"network_market_modal": modal_id,
		"network_market_sell_substate": sell_substate,
		"network_market_sell_price_open": sell_substate != SellSubstate.BROWSE,
		"network_market_sell_confirming": sell_substate == SellSubstate.CONFIRM,
		"network_market_sell_slots": sell_slots.duplicate(true) \
			if open and page == Page.SELL_ITEM else [],
		"network_market_sell_count": sell_slots.size(),
		"network_market_sell_selected": sell_cursor,
		"network_market_sell_price": sell_price,
		"network_market_sell_confirm": sell_confirm,
		"network_market_attr": attr,
		"network_market_kind_selected": kind_cursor - kind_scroll,
		"network_market_kind_cursor": kind_cursor,
		"network_market_kind_scroll": kind_scroll,
		"network_market_kind_rows": _kind_rows(),
		"network_market_rows": listing_rows.duplicate(true),
		"network_market_row_selected": listing_cursor,
		"network_market_row_cursor": (listing_page - 1) * BUY_PAGE_SIZE + listing_cursor,
		"network_market_page_index": listing_page,
		"network_market_page_count": _page_count(listing_total, BUY_PAGE_SIZE),
		"network_market_total": listing_total,
		"network_market_sort": sort_value,
		"network_market_sort_price_active": sort_value in SORT_PRICE_VALUES,
		"network_market_sort_level_active": sort_value in SORT_LEVEL_VALUES,
		"network_market_mine_rows": my_rows.duplicate(true),
		"network_market_mine_selected": my_cursor,
		"network_market_mine_cursor": (my_page - 1) * SELL_PAGE_SIZE + my_cursor,
		"network_market_mine_page_index": my_page,
		"network_market_mine_page_count": _page_count(my_total, SELL_PAGE_SIZE),
		"network_market_mine_total": my_total,
	})
