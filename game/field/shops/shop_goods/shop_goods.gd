extends "res://game/field/runtime/item_grid_window/item_grid_window.gd"

## 原生 `Field_Item_Buy_*`（`FieldCanvas` 状态 13）／`Field_Item_Sell_*`（状态 14）共用同一套绘制：
## `Field_Item_Buy_mPaint`／`Field_Item_Sell_mPaint` → `Field_Item_DrawList`。
## 窗口 `Menu_win_Box4_DrawWindow(228, 240, …, side 1, header 16)`，即 (86, 0)：
## - 标题 `msg 71/72`（购买，按 `shop_mode_code` 分道具／装备）、`msg 73/74`（出售）。
## - 列表框 `Menu_Item_DrawList` 左上 `(窗x + 9, 窗y + 52)`、大小 `32 × 6 + 20 = 212` 宽、
##   `32 × 行数 + 15` 高（`#196485` 1 px 圆角框 + 底部 11 px `#0E1B2F` 条）；6 列 × 32 步距，
##   格子左上 `(框x + 4 + 32c, 框y + 3 + 32r)`，格子 30×30。
## - 详情面板 `(窗x + 9, 窗y + 144, 212, 59)`（原生 `Menu_Item_DrawInfoEtc`）。
## - 价格牌 `Field_Item_Buy_DrawPrice` 60×9 在 `(窗x + 158, 210)`、
##   `Field_Item_Sell_DrawPrice` 48×9 在 `(窗x + 170, 210)`，`#024562` 圆角底 + 金币图标。
## - 数量／确认框走 `Field_Item_DrawSelect`（`shop_select.tscn`）。
##
## 货架来源：买页的商品 id 全部来自 `Field_Item_Buy_SetList`（`assets/shops.tres`，
## 由 `script\export_shops.py` 从反编译立即数导出），不在运行时按目录自造；
## 查不到该组／该地图的条目就直接报错而不是回退。原生那时由事件参数填的组（97 号地图）与
## 空货架（`Item_stdSet` 循环 0 次）都照实显示成空列表，原因写在详情行。
##
## 拒绝分支照 `Field_Item_Buy_mKeyPressed` 的消息记录号：单价 ≤ 0 → `msg 80`、
## 钱不够 → `msg 79`、入包失败 → `msg 81`；出售单价 ≤ 0 → `msg 87`。

signal completed   ## 一次成交结束（宿主可刷新 HUD 金钱）

const SlotGrade = preload("res://game/menu/party/slot_grade/slot_grade.gd")

const BUY := 0
const SELL := 1
## `Field_Item_Buy_Get`：道具店（`shop_mode_code` 0）只有 0 号组、装备店（1）1 号组；
## 97 号地图的装备店再追加 3 号组（书）。下标就是 `Field_Item_Buy_SetList` 的实参。
## 其余 `shop_mode_code` 在原生返回 0 组（`v1 = 0`），这里同样返回空表。
static func buy_groups(shop_mode: int, map_id: int) -> Array[int]:
	var groups: Array[int] = []
	if shop_mode == 0:
		groups.append(0)
	elif shop_mode == 1:
		groups.append(1)
		if map_id == 97:
			groups.append(3)
	return groups


## `Field_Item_Sell_Get`：卖页列的是「袋」，道具店 0／2／4、装备店 1／3（与地图无关）。
static func sell_bags(shop_mode: int) -> Array[int]:
	var bags: Array[int] = []
	if shop_mode == 0:
		bags.assign([0, 2, 4])
	elif shop_mode == 1:
		bags.assign([1, 3])
	return bags


## `Field_Item_Buy_SetList` 的货架表（`script\export_shops.py` 从反编译立即数导出）。
const Shops = preload("res://game/field/shops/shop_goods/shops.tres")
const TypedItemGrid = preload("res://engine/ui/typed_item_grid/typed_item_grid.gd")
const ConfirmLayout = preload("res://engine/ui/confirm_layout/confirm_layout.gd")
## 原版页签图标：`Menu_winDrawIcon14` 从 `MenuRes.window_ui_resource` 第 14 帧裁 33×30，
## `(33 * 页签号, 30 * (选中 0 / 未选 1))`。页签号就是组号（道具 0、装备 1、书 3）。
const TAB_SHEET := "common/ui_window/frame-014"
## 原版详情面板（`Menu_Item_DrawInfoEtc`／`Equip`）：`item_description.tscn` 就是这份实现
## （标题 `[ 名 X 数量 ]`／品级色、说明箭头、4 行属性、换行说明），菜单道具页与商店共用。
const MenuModel = preload("res://game/menu/screen/menu_model/menu_model.gd")
const SaveData = preload("res://game/save/save_data/save_data.gd")
const ItemInventoryRules = preload("res://game/inventory/item_inventory_rules/item_inventory_rules.gd")
const ItemText = preload("res://game/inventory/item_text/item_text.gd")

var mode := BUY
var shop_mode_code := 0
## 档位游标（原生 `FieldData+0x20` 的组游标），与 `Field_Item_Buy_Get`／`Field_Item_Sell_Get`
## 的组表下标一一对应；左右键按 `(游标 + 1) % 组数` 循环。
## 页签与格子的键路由（页签号、方向键、焦点/激活转发）统一交给通用组件，
## 本页只管「换档后重取哪一组货架」与页签的贴图。
var _typed_grid: Control
## 货架取不到时的原因（`shops.tres` 缺条目／事件参数／目录缺记录）；空串表示正常。
var stock_error := ""
var quantity := 1
## 当前页的「物品栏上限」：卖页取角色 `progress.itemCapacity[袋号]`（原生 `Item_bagList` 的
## `slot_capacity`），买页仍是列表格数。计数与滚动条都按这个上限画，不再写死 18。
var capacity := 0

var _records: Array[ItemDefinition] = []
var _groups: Array[int] = []
var _first := 0
var _click_armed := false
@onready var _detail: Control = $Body/Detail
@onready var _tabs: Array[Button] = [$Body/Tab0, $Body/Tab1, $Body/Tab2]


func _ready() -> void:
	# `Body` 的挂载由 `field_window._ready` 统一做；子页别再提前 `set_content($Body)`，
	# 否则 `$Body` 已被搬进窗口内容区，`super()` 里取到 null 会在 `get_parent()` 上崩。
	# 原版买／卖页的装备／道具页签是 3 行 18 格（`Field_Item_DrawList:274-289` 的页签行数表）；
	# 技能书页签 3 才是 2 行。先把可见行数改掉，再连格子信号。
	visible_rows = 3
	cells = COLUMNS * visible_rows
	super()
	# 信号在构造时接一次：`present()` 每次打开都会调用，把 connect 放那里就会重复连接。
	_typed_grid = $Window/Content/Body/Grid
	_typed_grid.focused.connect(_on_grid_focused)
	_typed_grid.activated.connect(_on_grid_activated)
	_typed_grid.changed.connect(_on_grid_changed)
	_typed_grid.category_changed.connect(_on_category_changed)
	_typed_grid.submitted.connect(_open_select)
	_typed_grid.exit_requested.connect(close)
	_typed_grid.fallback = _on_grid_fallback
	# 页面只摆页签控件：选中/呼吸/点击换档都由组件按同一套焦点状态驱动。
	_typed_grid.bind_tabs(_tabs)
	for index in range(_tabs.size()):
		_tabs[index].pressed.connect(_select_tab.bind(index))
	$Select.decided.connect(_decided)
	$Select.cancelled.connect(_cancelled)


func present(story: Object, assets: Node, next_mode: int = BUY, next_shop_mode: int = 0) -> void:
	_story = story
	_assets = assets
	mode = BUY if next_mode == BUY else SELL
	shop_mode_code = 0 if next_shop_mode == 0 else 1
	cursor = 0
	_first = 0
	quantity = 1
	notice_id = -1
	stock_error = ""
	_closing = false
	_catalog = assets.load_gameplay_catalog()
	_groups = buy_groups(shop_mode_code, _map_id()) if mode == BUY else sell_bags(shop_mode_code)
	# 档位定了再挂组件：它要按档数初始化页签。
	_prepare_typed_grid()
	_names.clear()
	for source: String in ["common/item_basic.dat", "common/item_skill.dat"]:
		_names.merge(assets.text_messages(source))
	window.set_title(_text(_title_id()))
	# 买／卖价格牌的两套原生几何都写在场景：买 60×9 @ (158,210)、卖 48×9 @ (170,210)，
	# 只切可见性，不在代码里改 position／size。
	$Window/Content/Body/BuyPrice.visible = mode == BUY
	$Window/Content/Body/SellPrice.visible = mode != BUY
	_rebuild()
	_refresh_tabs()
	show()
	window.open_window()


## 分级按键：数量选择（最上层）→ 通用栏位组件（页签/格子/焦点）→ 页面兜底。
## 页面不重复写方向键/Enter/Esc 分支，只把「组件不吃的键」交给 `_on_grid_fallback`。
func handle_key(key: String) -> bool:
	if $Select.visible:
		return $Select.handle_key(key)
	if window.is_transitioning() or _closing:
		return true
	return _typed_grid.handle_key(key)


## 页面层：页签行上再退一次就关窗（与原生 CLR 同义）。
func _on_grid_fallback(key: String) -> bool:
	if key in ["Escape", "Backspace"]:
		close()
		return true
	return false


## 组件改变了光标/焦点：重画（`SlotGrid` 自己不发移动信号）。
func _on_grid_changed() -> void:
	cursor = _typed_grid.cursor()
	notice_id = -1
	_refresh()


func selected_id() -> int:
	return _record().id if _record() != null else -1


## 当前页的档位表（`Field_Item_Buy_Get` 的组号／`Field_Item_Sell_Get` 的袋号）。
func groups() -> Array[int]:
	return _groups.duplicate()


## 当前档位的组号（买页）或袋号（卖页）；没有档位时 −1。
func group_code() -> int:
	if _typed_grid == null or _groups.is_empty():
		return -1
	return _groups[_typed_grid.category]


## 单笔上限：买受钱限制，卖受持有数限制。**不再用单格堆叠上限**——精灵球这类
## `Item_stdMax == 1` 的道具也要能一次买/卖多个，堆叠只决定入包时占几格。
func max_quantity() -> int:
	var record := _record()
	if record == null:
		return 0
	if mode == SELL:
		return _owned_count(record.id)
	var unit := StoryRuntime.shop_buy_price(record, 1)
	if unit <= 0:
		return 0
	return money() / unit


## 原生 `Field_Item_Buy_mKeyPressed`／`Field_Item_Sell_mKeyPressed` 的成交与拒绝分支。
## 返回写进 `notice_id` 的记录号（−1 表示成功）。
func trade(count: int) -> int:
	notice_id = -1
	var record := _record()
	if record == null:
		return -1
	var reason := ""
	if mode == BUY:
		var unit := StoryRuntime.shop_buy_price(record, 1)
		if unit <= 0:
			return _note(Msg.Id.SHOP_CANNOT_BUY)
		if StoryRuntime.shop_buy_price(record, count) > money():
			return _note(Msg.Id.SHOP_NOT_ENOUGH_MONEY)
		reason = _story.buy_item(record.id, count)
		if not reason.is_empty():
			return _note(Msg.Id.SHOP_BAG_FULL)
	else:
		if StoryRuntime.shop_sell_price(record, 1) <= 0:
			return _note(Msg.Id.SHOP_CANNOT_SELL)
		reason = _story.sell_item(record.id, count)
		if not reason.is_empty():
			return _note(Msg.Id.SHOP_CANNOT_SELL)
	var bought_name := _item_name(record) if mode == BUY else ""
	var bought_icon := record.icon
	var bought_grade := record.grade_index
	_rebuild()
	completed.emit()
	# 原生 `Item_stdAddEx` 成功后走 `Game_infoInit` 的「获得道具」栈消息（与捡道具同一套），
	# 不是商店自己的静态提示行。
	if mode == BUY:
		MessageStack.push_item(bought_name, count, bought_icon, bought_grade)
	return -1


func _title_id() -> int:
	if mode == BUY:
		return Msg.Id.SHOP_ITEM_BUY_PAGE if shop_mode_code == 0 else Msg.Id.SHOP_EQUIPMENT_BUY_PAGE
	return Msg.Id.SHOP_ITEM_SELL_PAGE if shop_mode_code == 0 else Msg.Id.SHOP_EQUIPMENT_SELL_PAGE


## 成交后的「获得道具」栈消息要道具名：取名走 `ItemText.display_name`，
## 不在这里另抄一份文本源判断。
func _item_name(record: ItemDefinition) -> String:
	return ItemText.display_name(_assets, record)

func _record() -> ItemDefinition:
	return _records[cursor] if cursor >= 0 and cursor < _records.size() else null


## 买页按 `Field_Item_Buy_SetList` 的货架取商品；卖页按 `Field_Item_Sell_Get` 的袋列背包。
func _rebuild() -> void:
	_owned = _inventory_counts()
	quantity = 1
	_records.clear()
	stock_error = ""
	var map_id := _map_id()
	if mode == BUY:
		_load_shelf(map_id)
		capacity = cells
	else:
		_load_bag()
		capacity = _bag_capacity(group_code())
		# 买页保持原生 `Item_stdSet` 的货架顺序；卖页按 id 排（同一袋里 `Item_bagList` 就是这个序）。
		_records.sort_custom(func(a: ItemDefinition, b: ItemDefinition) -> bool: return a.id < b.id)
	cursor = clampi(cursor, 0, maxi(0, _records.size() - 1))
	_refresh()


## 原生 `Field_Item_Buy_init` 一开始就 `SetList(0)`，即第一个档位；左右切档同
## `Field_Item_Buy_mKeyPressed` 的列表子状态 0；卖页同 `Field_Item_Sell_mKeyPressed`。
func _load_shelf(map_id: int) -> void:
	var group := group_code()
	if not Shops.has(group, map_id):
		_fail_stock("shops.tres 缺少 %d 号组（地图 %d）的货架" % [group, map_id])
		return
	var dynamic := Shops.dynamic_source(group, map_id)
	if not dynamic.is_empty():
		# 原生这块货架不是常量表：97 号地图上货架组 1（装备）与组 3（技能书）由
		# `ParamData.event_map_npc_count +1..+5`／`+11..+15` 逐条 `Item_stdSet` 填，
		# 而那 10 字节就是未知岛当天的两组货架（`Story.refresh_island` 每日重掷）。
		_load_island_shelf(group)
		return
	_append_shelf(Shops.stock(group, map_id))


## 未知岛货架：装备 5 件、技能书 5 件，取存档里的当日库存（跨天由 `refresh_island` 重掷）。
func _load_island_shelf(group: int) -> void:
	var stock: Variant = _story.progress.get("islandStock", {})
	if not stock is Dictionary:
		_fail_stock("未知岛的货架缺少当日库存")
		return
	var shelf: Array = StoryRuntime.island_shelf(stock, group)
	if shelf.is_empty():
		_fail_stock("未知岛的 %d 号组今天没有商品" % group)
		return
	_append_shelf(shelf)


## 货架 → 记录：普通货架与未知岛货架共用这一段（记录缺失即响亮失败，不猜替代品）。
func _append_shelf(item_ids: Array) -> void:
	for item_id: Variant in item_ids:
		var record: ItemDefinition = _catalog.item(int(item_id))
		if record == null:
			_fail_stock("原道具目录缺少货架上的 %d" % int(item_id))
			return
		_records.append(record)


## 卖页按当前袋号（`Field_Item_Sell_Get` 的袋表）列这一袋里能卖的东西。
func _load_bag() -> void:
	var bag := group_code()
	for item_id: int in _owned.keys():
		var record: ItemDefinition = _catalog.item(int(item_id))
		if record == null or ItemInventoryRules.bag_of(record.type, record.index) != bag:
			continue
		if StoryRuntime.shop_sell_price(record, 1) > 0:
			_records.append(record)


## 每次打开只做这两件事：按本页档数初始化页签、把焦点放回类型选择（与菜单物品栏一致）。
## 信号连接在 `_ready()` 里做一次，不随打开次数重复。
func _prepare_typed_grid() -> void:
	_typed_grid.set_categories(_groups.size())
	_typed_grid.category = 0
	_typed_grid.navigation = true
	_typed_grid.zone = 0


func _on_category_changed(_index: int) -> void:
	_switch_group()

## 货架缺失（组表没登记该组／原道具目录缺记录）时响亮失败：控制台报错 + 详情行显示原因，
## 不回退到任何自造货架。
func _fail_stock(message: String) -> void:
	_records.clear()
	stock_error = message
	push_error("野外商店：" + message)
	# 数据缺失对玩家也是一条要看见的反馈（原生此时会弹信息行），所以同时进提示栈。
	MessageStack.say(message)


func _map_id() -> int:
	return int(_story.progress.get("mapId", -1))


func _bag_capacity(bag: int) -> int:
	return SaveData.item_capacity(_story.progress, bag)


func _refresh() -> void:
	var per_page := COLUMNS * visible_rows
	_first = int(cursor / per_page) * per_page
	var grid := $Window/Content/Body/Grid
	grid.set_rows(visible_rows)
	# 与菜单物品栏一致：焦点在类型选择上时格子不画选中框、也不呼吸。
	grid.focus_enabled = _typed_grid != null and _typed_grid.navigation and _typed_grid.zone == 1
	grid.bind(_records, capacity, _describe_record)
	grid.set_cursor(cursor)
	$Window/Content/Body/Money.present(money())
	$Window/Content/Body/Count.present("%d/%d" % [mini(_records.size(), capacity), capacity])
	var record := _record()
	if record == null:
		_detail.present_id(-1)
	else:
		var quantity := maxi(1, _owned_count(record.id)) if mode == SELL else 1
		_detail.present_id(record.id, quantity,
			1 if record.type == ItemKind.Kind.EQUIPMENT else 0)
	var price := ($Window/Content/Body/BuyPrice if mode == BUY else $Window/Content/Body/SellPrice) as CurrencyAmount
	price.present(_unit_price(record) * maxi(1, quantity))


## 栏位属性只给数据：稀有度，卖页数量；白框由 `slot_grid` 兜底。
func _describe_record(entry: Variant, _index: int) -> Dictionary:
	var record: ItemDefinition = entry
	var grade: Variant = SlotGrade.of(int(record.grade_index), false)
	return {
		"icon": _assets.item_icon(record.icon) if record.icon >= 0 else null,
		"grade": grade,
		"quantity": _owned_count(record.id) if mode == SELL else 0,
	}


func _detail_text(record: ItemDefinition) -> String:
	if record == null:
		return ""
	var unit := _unit_price(record)
	return ("单价 %d" % unit) if mode == BUY else ("出售价 %d" % unit)


func _unit_price(record: ItemDefinition) -> int:
	if record == null:
		return 0
	return StoryRuntime.shop_buy_price(record, 1) if mode == BUY else \
		StoryRuntime.shop_sell_price(record, 1)


func _on_grid_focused(index: int) -> void:
	if _closing or window.is_transitioning() or $Select.visible:
		return
	_click_armed = index == cursor
	cursor = index
	notice_id = -1
	_refresh()


func _on_grid_activated(_index: int) -> void:
	if _closing or window.is_transitioning() or $Select.visible:
		return
	if _click_armed:
		_open_select()



## 换档（组件发 `category_changed`）：`Field_Item_Buy_SetList(游标)` 重取货架，
## 并把格子光标与滚动清零（卖页换的是袋表）。
func _switch_group() -> void:
	cursor = 0
	_first = 0
	quantity = 1
	notice_id = -1
	_rebuild()
	_refresh_tabs()


## 点页签：与菜单物品栏一致——换到该档并把焦点放回页签行（组件 `press_tab`）。
func _select_tab(index: int) -> void:
	if _closing or window.is_transitioning() or _typed_grid == null:
		return
	_typed_grid.press_tab(index)


## 页签行与菜单物品栏同一套：图集列 = 组号、行 = 选中态；贴图交给组件，
## 选中且焦点在页签行时由组件打开呼吸（`Field_Item_DrawList` 自己只换行不提亮，
## 这里按菜单道具页类别行的规则统一）。
func _refresh_tabs() -> void:
	var sheet: Variant = _assets.load_sprite(TAB_SHEET) if _assets != null else null
	var frames: Array = []
	for index in range(_tabs.size()):
		if index < _groups.size() and sheet is AtlasTexture:
			frames.append([_tab_frame(sheet, _groups[index], 0), _tab_frame(sheet, _groups[index], 1)])
		else:
			frames.append([])
	if _typed_grid != null:
		_typed_grid.present_tabs(frames)


## 图集 `common/ui_window/frame-014` 的 `(33 × 组号, 30 × 行)` 切 33×30。
func _tab_frame(sheet: AtlasTexture, code: int, row: int) -> AtlasTexture:
	var frame := AtlasTexture.new()
	frame.atlas = sheet.atlas
	frame.region = Rect2(33 * code, 30 * row, 33, 30)
	return frame


func _move(step: int) -> void:
	if _records.is_empty():
		return
	notice_id = -1
	$Window/Content/Body/Grid.move_step(step)


func _open_select() -> void:
	if _closing or window.is_transitioning() or $Select.visible:
		return
	var limit := max_quantity()
	var record := _record()
	if record == null:
		return
	if limit <= 0:
		# 原生在校验单价与余额时就拦下，直接把 `msg 79／80` 显示在详情行。
		trade(1)
		return
	quantity = 1
	var frame: Texture2D = SlotFrame.frame_of(cell_frames, true, false) if not cell_frames.is_empty() else null
	var grade: Variant = SlotGrade.of(int(record.grade_index), false)
	$Select.present(_text(Msg.Id.SHOP_BUY_PROMPT if mode == BUY else Msg.Id.SHOP_SELL_PROMPT),
		_text(Msg.Id.ANSWER_YES), _text(Msg.Id.ANSWER_NO),
		_assets.item_icon(record.icon) if record.icon >= 0 else null, limit,
		ConfirmLayout.ItemSelect.BUY if mode == BUY else ConfirmLayout.ItemSelect.SELL,
		_unit_price(record), frame, grade)


func _decided(count: int) -> void:
	quantity = count
	trade(count)


## 页脚滚动条：`Menu_Item_DrawScroll(x=291, y=56, a3=32*行数-4, 首行, 页数)`。
## 拇指高度 `3*(1-页数) + 轨道`（最小 3），位置按首行在轨道内分页；引用即显示。
## 滚动条上/下箭头：原生 `Menu_Item_DrawScroll` 登记 -1／-2；页内就是游标上下移一行。
func _scroll_row(step: int) -> void:
	if _closing or window.is_transitioning() or $Select.visible:
		return
	_move(step * COLUMNS)


func _cancelled() -> void:
	quantity = 1
	_refresh()
