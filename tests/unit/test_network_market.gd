extends "res://tests/unit/gut_case.gd"

## 精灵市场模块（原生 `Online_Auction_List`／`Sell_Item`／`Buy_Attr`／`Buy_Kind`／`Buy_List`／
## `Sell_List` 六页）：状态机、买卖对存档的改动与页面几何。

const Context = preload("res://tests/unit/prime_presented_context.gd")
const MarketRuntime = preload("res://game/prime/network/market_runtime/market_runtime.gd")
const Story = preload("res://game/field/runtime/story_runtime/story.gd")
const MenuView = preload("res://game/prime/pages/market_view/market_view.gd")
const SellItemView = preload("res://game/prime/pages/market_sell_item/market_sell_item.gd")
const BuyAttrView = preload("res://game/prime/pages/market_buy_attr/market_buy_attr_regions.gd")
const BuyKindView = preload("res://game/prime/pages/market_buy_kind/market_buy_kind.gd")
const BuyListView = preload("res://game/prime/pages/market_buy_list/market_buy_list.gd")
const SellListView = preload("res://game/prime/pages/market_sell_list/market_sell_list.gd")
const NumberPad = preload("res://engine/input/virtual_number_pad.gd")
const Picker = preload("res://game/menu/party/party_picker/party_picker.gd")
const Party = preload("res://game/menu/party/party.gd")
const TouchNumberPad = preload("res://engine/ui/touch_number_pad/touch_number_pad.gd")
const PageArrow = preload("res://engine/ui/page_arrow/page_arrow.gd")


## 宿主绑定的两个钩子：读槽内 progress、写盘（测试里写盘只记下最后一份）。
func _context(progress: Dictionary) -> RefCounted:
	var context: RefCounted = Context.new()
	context.market_read_progress = func() -> Dictionary: return progress
	context.market_runtime.open_market(context)
	return context


func _monster(species: int, level := 5) -> Dictionary:
	return {"species": species, "level": level, "nativeArguments": [species, level, 0, 0, 0],
		"nickname": 0, "experience": 0, "feel": 0, "food": 100,
		"brainCurrent": 10, "brainLimit": 99, "hp": 20, "sp": 10}


func _progress(monsters: Array, party: Array = [], money := 100) -> Dictionary:
	return {"monsters": monsters, "partyOrder": party, "monsterCapacity": 100,
		"itemCapacity": [72, 72, 72, 72, 72, 72], "inventory": {},
		"parameter": {"moneyBalance": money}, "quests": {"slots": []}}


func _finish_market_page_change(context: RefCounted) -> void:
	context.advance_phases(0.25)
	context.tick(0.0)
	context.advance_phases(0.25)


func test_list_regions_disappear_when_window_starts_closing() -> void:
	var paint := {"window_state": 4, "network_market_kind_rows": [{}],
		"network_market_rows": [{}], "network_market_mine_rows": [{}]}
	for page in [BuyKindView, BuyListView, SellListView]:
		assert_false(page.regions(paint).is_empty(), "打开时列表可交互")
		paint.window_state = 3
		assert_true(page.regions(paint).is_empty(), "开窗完成前不可交互")
		paint.window_state = -1
		assert_true(page.regions(paint).is_empty(), "关闭时隐藏内容不可交互")
		paint.window_state = 4


## 原物种表里挑一只指定品级的物种（-1 = 没有）。`max_slot` 限定它在种类页前 17 格内——
## 每属性的 17…21 格是稀有格，只能作为出售候选，不在购买种类页里。
func _species(minimum_grade: int, maximum_grade: int, max_slot := 21) -> int:
	var catalog: GameplayData = AssetCatalog.load_gameplay_catalog()
	for monster: MonsterDefinition in catalog.monsters:
		var grade := int(monster.attribute_entry)
		if grade >= minimum_grade and grade <= maximum_grade and int(monster.id) % 22 <= max_slot:
			return int(monster.id)
	return -1


## 主菜单三个入口与 BACK：出售 → 列表、购买 → 属性页、出售精灵先取自己的挂单。
func test_menu_moves_between_the_three_entries() -> void:
	var context := _context(_progress([]))
	var market: Object = context.market_runtime
	market.dispatch(context, TouchCode.Key.OK)
	assert_eq(int(market.page), market.Page.SELL_ITEM, "0 号入口开出售选择页")
	market.dispatch(context, TouchCode.Key.BACK)
	assert_eq(int(market.page), market.Page.LIST, "出售页 BACK 回主菜单")
	market.dispatch(context, TouchCode.Pad.DOWN)
	assert_eq(int(market.selected), 1, "下键移到购买")
	context._pending_effects.clear()
	market.dispatch(context, TouchCode.Key.OK)
	assert_eq(int(market.page), market.Page.BUY_ATTR, "1 号入口开属性页")
	assert_eq(int(context._pending_effects.size()), 0, "属性页不发请求")
	market.dispatch(context, TouchCode.Key.BACK)
	market.dispatch(context, TouchCode.Pad.DOWN)
	market.dispatch(context, TouchCode.Key.OK)
	assert_true(market.waiting, "出售精灵先取自己的列表")
	assert_eq(str(context._pending_effects.back().action), "market-mine", "对应自己的挂单列表")


func test_detail_purchase_uses_market_buy_and_keeps_detail_response_route() -> void:
	for status: int in [200, 409]:
		var context: RefCounted = Context.new()
		context.scene = Context.NETWORK
		context.window_state = 0
		var network: Object = context.network_runtime
		var action: Dictionary = network._network_action_for_result("market", {"listings": [
			{"id": "aaaaaaaaaaaaaaaa", "status": "active", "price": 25}]})
		assert_eq(action.kind, "market-buy")
		network.network_detail = true
		network.network_request_pending = true
		network.complete_network_request(context, "market-buy", status,
			{"error": "listing_closed", "message": "result"})
		assert_true(network.network_detail, "详情购买回包仍由详情处理")
		assert_eq(network.network_result.operation, "market-buy")
		assert_eq(network.network_result.status, status)


func test_detail_purchase_service_failure_preserves_pending_request() -> void:
	var context: RefCounted = Context.new()
	context.scene = Context.NETWORK
	var network: Object = context.network_runtime
	network.network_detail = true
	network.network_request_pending = true
	assert_eq(network.complete_network_request(context, "market-buy", 503, {}), ERR_CANT_CONNECT)
	assert_push_error("市场请求失败")
	assert_true(network.network_request_pending)
	assert_true(network.network_result.is_empty())


func test_network_entry_errors_preserve_pending_request() -> void:
	var context: RefCounted = Context.new()
	context.scene = Context.NETWORK
	var network: Object = context.network_runtime
	network.network_entry_request = true
	network.network_request_pending = true
	assert_eq(network.complete_network_request(context, "server-time", 503, {}), ERR_CANT_CONNECT)
	assert_push_error("网络入口请求失败")
	assert_eq(network.complete_network_request(context, "server-time", 200,
		{"server_time": "invalid"}), ERR_INVALID_DATA)
	assert_push_error("服务器时间响应无效")
	assert_true(network.network_entry_request)
	assert_true(network.network_request_pending)
	assert_true(network.network_result.is_empty())
	assert_false(network.network_menu_open)


func test_native_clock_correction_and_noon_boundary() -> void:
	for delta in [-30, 1, 30]:
		var context: RefCounted = Context.new()
		context.scene = Context.NETWORK
		var network: Object = context.network_runtime
		network.network_entry_request = true
		network.network_request_pending = true
		var before := int(Time.get_unix_time_from_system())
		var server: int = before + delta
		assert_eq(network.complete_network_request(context, "server-time", 200,
			{"server_time": server}), OK)
		var after := int(Time.get_unix_time_from_system())
		var offset: int = context.network_server_time_delta_seconds
		assert_between(offset, server - after, server - before)
		if before == after:
			assert_eq(offset, delta)
			assert_eq(Story.island_day(43170 + offset), 1 if delta == 30 else 0)
			if delta == 1:
				assert_eq(Story.island_day(43199 + offset), Story.island_day(42900) + 1)


func test_native_market_price_cap() -> void:
	var species := _species(0, 3, 16)
	for sample in [[19999, 19999], [20000, 20000], [20001, 20000]]:
		var context := _context(_progress([_monster(species), _monster(species), _monster(species)], [0]))
		context.scene = Context.NETWORK
		context._notices[Context.NETWORK] = []
		var market: Object = context.market_runtime
		market.dispatch(context, TouchCode.Key.OK)
		market.dispatch(context, TouchCode.Key.OK)
		market.finish_price_transition(context, true)
		market.dispatch(context, TouchCode.Key.OK)
		for digit in str(sample[0]):
			market.dispatch(context, 100 + int(digit))
		assert_eq(int(market.sell_price), sample[1])


func test_network_entry_accepts_valid_server_time() -> void:
	var context: RefCounted = Context.new()
	context.scene = Context.NETWORK
	var network: Object = context.network_runtime
	network.network_entry_request = true
	network.network_request_pending = true
	assert_eq(network.complete_network_request(context, "server-time", 200,
		{"server_time": 2000000000}), OK)
	assert_false(network.network_entry_request)
	assert_false(network.network_request_pending)
	assert_true(network.network_menu_open)


func test_failed_queries_preserve_page_and_report_error() -> void:
	var context: RefCounted = _context(_progress([]))
	var market: Object = context.market_runtime
	market.page = market.Page.BUY_ATTR
	for operation: String in ["market-prices", "market-list", "market-mine"]:
		market.waiting = true
		assert_eq(market.complete(context, operation, 0, {"message": "连接失败"}), ERR_CANT_CONNECT)
		assert_push_error("市场请求失败")
		assert_eq(int(market.page), market.Page.BUY_ATTR)
		assert_true(market.waiting)
		assert_true(market.pending_error.is_empty())


func test_failed_mutations_preserve_request_without_scene_error() -> void:
	var context: RefCounted = _context(_progress([]))
	var market: Object = context.market_runtime
	context.network_request_pending = true
	market.waiting = true
	for operation: String in ["market-create", "market-cancel", "market-collect", "market-buy"]:
		assert_eq(market.complete(context, operation, 503, {"message": "unavailable"}), ERR_CANT_CONNECT)
		assert_push_error("市场请求失败")
		assert_true(context.network_request_pending)
		assert_true(market.waiting)
		assert_true(market.pending_error.is_empty())


func test_invalid_listing_error_is_not_a_business_rejection() -> void:
	var context: RefCounted = _context(_progress([]))
	var market: Object = context.market_runtime
	context.network_request_pending = true
	market.waiting = true
	assert_eq(market.complete(context, "market-create", 400,
		{"error": "invalid_listing", "message": "invalid monster"}), ERR_INVALID_DATA)
	assert_push_error("市场响应无效")
	assert_true(context.network_request_pending)
	assert_true(market.waiting)
	assert_true(market.pending_error.is_empty())


func test_invalid_count_response_does_not_replace_market_state() -> void:
	var context := _context(_progress([]))
	var market: Object = context.market_runtime
	market.page = market.Page.BUY_ATTR
	market.kind_counts = {3: 2}
	market.waiting = true
	assert_eq(market.complete(context, "market-prices", 200,
		{"prices": [{"species": 4, "price": 80, "count": 3}, {"species": 5}]}), ERR_INVALID_DATA)
	assert_push_error("市场数量响应格式无效")
	assert_eq(int(market.page), market.Page.BUY_ATTR)
	assert_eq(market.kind_counts, {3: 2}, "错误回包不能提交部分结果")
	assert_true(market.waiting)
	assert_true(market.pending_error.is_empty())


func test_invalid_listing_response_preserves_the_whole_page() -> void:
	var context := _context(_progress([]))
	var market: Object = context.market_runtime
	market.page = market.Page.BUY_ATTR
	market.listing_rows = [{"id": "previous"}]
	market.my_rows = [{"id": "previous"}]
	var good := {"id": "aaaaaaaaaaaaaaaa", "seller": "other", "seller_id": "01123456789", "price": 25,
		"status": "active", "monster": _monster(4)}
	var bad := {"id": "bbbbbbbbbbbbbbbb", "seller": "other", "price": 25,
		"status": "active", "monster": {"species": 4}}
	for operation in ["market-list", "market-mine"]:
		market.waiting = true
		var limit := 6
		if operation == "market-list":
			limit = 5
		assert_eq(market.complete(context, operation, 200, {"total": 2, "page": 1,
			"limit": limit, "listings": [good, bad]}), ERR_INVALID_DATA)
		assert_push_error("市场列表响应格式无效")
		assert_eq(int(market.page), market.Page.BUY_ATTR)
		assert_true(market.waiting)
		assert_true(market.pending_error.is_empty())
		assert_eq(market.listing_rows, [{"id": "previous"}])
		assert_eq(market.my_rows, [{"id": "previous"}])


func test_purchase_listing_uses_public_seller_id_and_rejects_missing_legacy_id() -> void:
	var listing := {"id": "aaaaaaaaaaaaaaaa", "seller": "legacy_seller",
		"seller_id": "01123456789", "price": 25, "status": "active", "monster": _monster(4)}
	var payload := {"total": 1, "page": 1, "limit": 5, "listings": [listing]}
	var result: Variant = MarketRuntime._rows(payload, true)
	assert_eq(result.rows[0].seller, "legacy_seller")
	assert_eq(result.rows[0].seller_id, "01123456789")
	listing.erase("seller_id")
	assert_null(MarketRuntime._rows(payload, true), "旧用户名不能作为公开数字 ID 显示")
	listing.seller = "01123456789"
	assert_eq(MarketRuntime._rows(payload, true).rows[0].seller_id, "01123456789",
		"旧服务的存档 ID 本身就是公开 ID")
	listing.seller_id = "invalid"
	assert_null(MarketRuntime._rows(payload, true), "无效的显式 ID 不能被掩盖")


func test_sold_listing_requires_public_seller_id() -> void:
	var listing := {"id": "aaaaaaaaaaaaaaaa", "seller": "legacy_seller",
		"seller_id": "01123456789", "buyer": "other", "price": 25,
		"status": "sold", "monster": _monster(4)}
	var payload := {"total": 1, "page": 1, "limit": 6, "listings": [listing]}
	assert_eq(MarketRuntime._rows(payload, false).rows[0].seller_id, "01123456789")
	listing.erase("seller_id")
	assert_null(MarketRuntime._rows(payload, false), "旧用户名不能作为数字 ID")
	listing.seller = "01987654321"
	assert_eq(MarketRuntime._rows(payload, false).rows[0].seller_id, "01987654321")


func test_legacy_listing_migrates_brain_on_a_copy_for_display() -> void:
	var context := _context(_progress([]))
	var market: Object = context.market_runtime
	var legacy := _monster(4)
	legacy.erase("brainCurrent")
	legacy.erase("brainLimit")
	var payload := {"total": 1.0, "page": 1.0, "limit": 5.0, "listings": [
		{"id": "aaaaaaaaaaaaaaaa", "seller": "other", "seller_id": "01123456789", "price": 25.0,
			"status": "active", "monster": legacy}]}
	market.complete(context, "market-list", 200, payload)
	assert_eq([market.listing_rows[0].brain_current, market.listing_rows[0].brain_limit], [0, 99])
	assert_false(legacy.has("brainCurrent"), "显示迁移不能修改收到的旧记录")
	assert_false(legacy.has("brainLimit"))


## 出售候选：出战的三只不上架；传说品级按 555 拒绝。
func test_sell_skips_party_members_and_rejects_legendary() -> void:
	var normal := _species(0, 3, 16)
	var legendary := _species(4, 5)
	assert_true(normal >= 0 and legendary >= 0, "原物种表里有普通与传说品级")
	var context := _context(_progress([_monster(normal), _monster(legendary), _monster(normal)], [0]))
	var market: Object = context.market_runtime
	market.dispatch(context, TouchCode.Key.OK)
	assert_eq(Array(market.sell_slots).map(func(slot: Dictionary) -> int: return int(slot.index)),
		[1, 2], "出战的那只不上架")
	market.dispatch(context, TouchCode.Key.OK)
	assert_eq(int(market.notices.back()), Msg.Id.MARKET_NOT_SELLABLE, "传说品级提示 555")
	assert_eq(int(market.sell_substate), market.SellSubstate.BROWSE, "被拒绝时停在浏览态")


func test_sell_rejects_missing_species_definition_without_partial_slots() -> void:
	var species := _species(0, 3, 16)
	var context := _context(_progress([_monster(species), _monster(65535)]))
	var market: Object = context.market_runtime
	market.sell_slots = [{"index": 99}]
	market.dispatch(context, TouchCode.Key.OK)
	assert_eq(int(market.page), market.Page.LIST)
	assert_eq(market.sell_slots, [{"index": 99}], "物种缺失时不能显示部分出售列表")
	assert_eq(context.warning_text, "", "资源缺失原生报错，不写画面提示")
	assert_push_error("精灵市场缺少物种 65535 的定义。")


## 输价子状态：数字逐位追加、上限 20000、BACK 退一位；确认后先取出精灵再发上架请求。
func test_price_entry_and_listing_moves_the_monster() -> void:
	var species: int = _species(0, 3, 16)
	var progress: Dictionary = _progress([_monster(species), _monster(species), _monster(species)], [0])
	var context: RefCounted = _context(progress)
	context.scene = Context.NETWORK
	context._notices[Context.NETWORK] = []
	var market: Object = context.market_runtime
	market.dispatch(context, TouchCode.Key.OK)
	market.dispatch(context, TouchCode.Key.OK)
	assert_eq(int(market.sell_substate), market.SellSubstate.PRICE, "选中后进输价")
	market.finish_price_transition(context, true)
	market.dispatch(context, 101)
	assert_eq(market.sell_price, 0, "选中但未编辑时不能输入")
	market.dispatch(context, TouchCode.Key.OK)
	for digit: int in [1, 2, 3, 4, 5]:
		market.dispatch(context, 100 + digit)
	assert_eq(int(market.sell_price), 12345, "数字键逐位追加")
	for _index: int in range(10):
		market.dispatch(context, 100 + 9)
	assert_eq(int(market.sell_price), 20000, "价格上限 20000")
	market.dispatch(context, NumberPad.Key.DELETE)
	assert_eq(int(market.sell_price), 2000, "退格删除一位")
	market.dispatch(context, TouchCode.Key.OK)
	assert_eq(int(market.sell_substate), market.SellSubstate.CONFIRM, "OK 进是/否确认")
	market.dispatch(context, TouchCode.Key.OK)
	assert_eq(int(progress.monsters.size()), 3, "页面不在写盘前修改球袋")
	assert_true(context._pending_effects.is_empty(), "收窗动画结束前不上架")
	market.finish_price_transition(context, false)
	var effect: Dictionary = context.tick(0.0).effects.back()
	assert_eq(str(effect.action), "market-create", "发上架请求")
	assert_eq(int(effect.price), 2000, "请求带售价")
	assert_eq(int(effect.index), 1, "请求带球袋下标供宿主持久化")
	Story.remove_monster_at(progress, effect.index)
	market.complete(context, "market-create", 201, {"listing": {"id": "x", "price": 2000}})
	assert_eq(int(market.notices.back()), Msg.Id.MARKET_LISTED, "成功提示 286")
	assert_eq(int(market.sell_substate), market.SellSubstate.BROWSE, "成功后回浏览态")
	# 再来一次，服务端报告无效上架资料时保留请求现场。
	market.dispatch(context, TouchCode.Key.OK)
	market.finish_price_transition(context, true)
	market.dispatch(context, TouchCode.Key.OK)
	market.dispatch(context, 100 + 5)
	market.dispatch(context, TouchCode.Key.OK)
	market.dispatch(context, TouchCode.Key.OK)
	market.finish_price_transition(context, false)
	context.tick(0.0)
	assert_eq(int(progress.monsters.size()), 2, "未结算前页面不修改球袋")
	assert_eq(market.complete(context, "market-create", 400,
		{"error": "invalid_listing", "message": "无效上架资料。"}), ERR_INVALID_DATA)
	assert_push_error("市场响应无效")
	assert_eq(int(progress.monsters.size()), 2)
	assert_true(market.waiting)


func test_gamepad_price_keypad_enters_and_confirms_price() -> void:
	var species := _species(0, 3, 16)
	var context := _context(_progress([_monster(species)]))
	var market: Object = context.market_runtime
	market.dispatch(context, TouchCode.Key.OK)
	market.dispatch(context, TouchCode.Key.OK)
	context.scene = context.NETWORK
	context.window_state = 4
	market.finish_price_transition(context, true)
	market.dispatch(context, TouchCode.Key.OK)
	var regions := SellItemView.regions({"window_state": 4,
		"network_market_sell_price_open": true, "network_market_sell_confirming": false,
		"network_market_sell_price_editing": true})
	var digits: Array = regions.filter(func(region: Dictionary) -> bool:
		return region.key >= 100 and region.key <= 109)
	assert_eq(digits.size(), 10, "左侧数字圆键均有触控区域")
	assert_eq([digits[0].x, digits[0].y, digits[0].key], [2, 62, 101])
	var viewport := Rect2i(0, 0, 400, 240)
	assert_true(digits.all(func(region: Dictionary) -> bool:
		return viewport.encloses(Rect2i(region.x, region.y, region.width, region.height))),
		"数字键命中区位于逻辑画布内")
	var controls: Array = regions.filter(func(region: Dictionary) -> bool:
		return region.key == TouchCode.Key.OK or region.key == TouchCode.Key.BACK)
	assert_true(controls.any(func(region: Dictionary) -> bool:
		return region.key == TouchCode.Key.OK and region.x > 300), "右侧 OK 可确认输入")
	assert_true(controls.any(func(region: Dictionary) -> bool:
		return region.key == TouchCode.Key.BACK and region.x > 300), "右侧 CLR 可退格")
	market.dispatch(context, context.device_keycode_to_native(KEY_RIGHT))
	market.dispatch(context, context.device_keycode_to_native(KEY_SPACE))
	assert_eq(market.sell_price, 2)
	market.dispatch(context, NumberPad.Key.ACCEPT)
	assert_eq(int(market.sell_substate), market.SellSubstate.CONFIRM, "完成输入后进入确认")


## 购买链路：属性页查数量 → 种类页 → 列表页；金币不足提示 79，够钱走 296 确认后扣款入袋。
func test_buy_flow_counts_kind_and_purchase() -> void:
	var species := _species(0, 3, 16)
	var attribute := int(species / 22) + 1
	var progress := _progress([_monster(species)], [], 500)
	var context := _context(progress)
	var market: Object = context.market_runtime
	market.selected = 1
	market.dispatch(context, TouchCode.Key.OK)
	market.dispatch(context, TouchCode.Key.OK)
	var prices_effect: Dictionary = context._pending_effects.back()
	assert_eq(str(prices_effect.action), "market-prices", "属性页 OK 查该属性挂单数量")
	assert_eq(int(prices_effect.attr), attribute, "请求带属性序号（1 基）")
	market.complete(context, "market-prices", 200,
		{"prices": [{"species": species, "price": 300, "count": 7}]})
	assert_eq(int(market.page), market.Page.BUY_KIND, "回包后进种类页")
	assert_eq(market._kind_rows()[species % 22].count, 7, "种类页显示数量而不是最低价")
	# 零数量也查询实时挂单；只有服务端确认无货，才在种类页提示 289。
	market.kind_cursor = (int(species) % 22 + 1) % 17
	context._pending_effects.clear()
	market.dispatch(context, TouchCode.Key.OK)
	assert_eq(str(context._pending_effects.back().action), "market-list")
	assert_true(market.notices.is_empty(), "数量为零不能直接判定无货")
	market.complete(context, "market-list", 200,
		{"total": 0, "page": 1, "limit": 5, "listings": []})
	assert_eq(int(market.notices.back()), Msg.Id.MARKET_EMPTY, "没有出售中的精灵球.")
	assert_eq(int(market.page), market.Page.BUY_KIND, "确认无货时保留种类选择页")
	market.kind_cursor = int(species) % 22
	market.dispatch(context, TouchCode.Key.OK)
	var list_effect: Dictionary = context._pending_effects.back()
	assert_eq(str(list_effect.action), "market-list", "种类页 OK 取列表")
	assert_eq(int(list_effect.species), species, "请求带种族")
	assert_eq(int(list_effect.sort), 0, "购买列表首次请求按价格升序")
	market.complete(context, "market-list", 200, {"total": 1, "page": 1, "limit": 5, "listings": [
		{"id": "aaaaaaaaaaaaaaaa", "seller": "other", "seller_id": "01123456789", "price": 300, "status": "active",
			"monster": _monster(species)}]})
	assert_eq(int(market.page), market.Page.BUY_LIST, "回包后进购买列表")
	assert_eq(int(market.listing_rows.size()), 1, "一行在售记录")
	assert_eq(market._kind_rows()[species % 22].count, 1, "列表回包更新该种类的数量")
	assert_eq(int(market.listing_rows[0].level), 5, "行内等级来自挂单记录")
	progress["parameter"]["moneyBalance"] = 100
	market.dispatch(context, TouchCode.Key.OK)
	assert_eq(int(market.notices.back()), Msg.Id.SHOP_NOT_ENOUGH_MONEY, "金币不足提示 79")
	assert_eq(int(context.modal_state), 0, "金币不足不开确认框")
	progress["parameter"]["moneyBalance"] = 500
	market.dispatch(context, TouchCode.Key.OK)
	assert_eq(int(context.modal_state), 1, "够钱开 Prime 模态")
	assert_eq(int(market.modal_id), Msg.Id.MARKET_BUY_CONFIRM, "正文 296 要购买吗?")
	assert_eq(int(context.modal_selection), 0, "购买确认默认选是")
	context.advance_phases(0.2)
	market.dispatch_modal(context, TouchCode.Key.OK)
	context.advance_phases(0.2)
	market.run(context)
	assert_eq(str(context._pending_effects.back().action), "market-buy", "选「是」发购买请求")
	assert_eq(int(context._pending_effects.back().price), 300, "购买请求绑定确认过的价格")
	progress.parameter.moneyBalance = 200
	progress.monsters.append(_monster(species))
	market.complete(context, "market-buy", 200, {"listing": {"id": "aaaaaaaaaaaaaaaa", "price": 300,
		"monster": _monster(species)}})
	assert_eq(int(progress["parameter"]["moneyBalance"]), 200, "买精灵扣款")
	assert_eq(int(progress.monsters.size()), 2, "精灵入袋")
	assert_eq(str(context._pending_effects.back().action), "market-list", "买完重取当前页")


func test_buy_list_reentry_checks_live_listings_instead_of_cached_counts() -> void:
	var species := _species(0, 3, 16)
	var context := _context(_progress([]))
	var market: Object = context.market_runtime
	market.selected = 1
	market.dispatch(context, TouchCode.Key.OK)
	market.attr = int(species / 22)
	market.dispatch(context, TouchCode.Key.OK)
	market.complete(context, "market-prices", 200,
		{"prices": [{"species": species, "price": 25, "count": 1}]})
	market.kind_cursor = species % 22
	market.dispatch(context, TouchCode.Key.OK)
	var listing := {"id": "aaaaaaaaaaaaaaaa", "seller": "other", "seller_id": "01123456789", "price": 25,
		"status": "active", "monster": _monster(species)}
	market.complete(context, "market-list", 200,
		{"total": 1, "page": 1, "limit": 5, "listings": [listing]})
	market.dispatch(context, TouchCode.Key.BACK)
	market.dispatch(context, TouchCode.Key.BACK)
	assert_eq(market.page, market.Page.BUY_ATTR)
	market.dispatch(context, TouchCode.Key.OK)
	# 属性数量只是快照；返回重进时，挂单可以在查询后新增。
	market.complete(context, "market-prices", 200, {"prices": []})
	market.kind_cursor = species % 22
	context._pending_effects.clear()
	market.dispatch(context, TouchCode.Key.OK)
	assert_true(market.notices.is_empty(), "不能把过期的零数量当成无挂单")
	assert_eq(context._pending_effects.size(), 1, "返回重进后仍查询所选精灵的实时挂单")
	if context._pending_effects.is_empty():
		return
	assert_eq(context._pending_effects[0].species, species)
	market.complete(context, "market-list", 200,
		{"total": 1, "page": 1, "limit": 5, "listings": [listing]})
	assert_eq(market.page, market.Page.BUY_LIST)
	assert_eq(market.listing_rows.size(), 1)


## 我的出售列表：取消出售把精灵放回球袋、收取货款把钱加进存档金币。
func test_expired_listing_can_only_be_reclaimed() -> void:
	var context := _context(_progress([], [], 0))
	var market: Object = context.market_runtime
	market.selected = 2
	market.dispatch(context, TouchCode.Key.OK)
	var listing := {"id": "aaaaaaaaaaaaaaaa", "seller": "01123456789", "price": 120,
		"status": "active", "expired": true, "monster": _monster(_species(0, 3, 16))}
	var payload := {"total": 1, "page": 1, "limit": 6, "listings": [listing]}
	market.complete(context, "market-mine", 200, payload)
	var row: Dictionary = market.my_rows[0]
	assert_true(row.get("expired", false))
	assert_false(row.on_sale)
	market.dispatch(context, TouchCode.Key.OK)
	assert_eq(int(market.modal_id), Msg.Id.MARKET_CANCEL_CONFIRM)
	context.advance_phases(0.2)
	context.modal_selection = 0
	market.dispatch_modal(context, TouchCode.Key.OK)
	context.advance_phases(0.2)
	market.run(context)
	assert_eq(context._pending_effects.back().action, "market-cancel")
	payload.limit = MarketRuntime.BUY_PAGE_SIZE
	assert_null(MarketRuntime._rows(payload, true))


func test_sell_list_cancel_and_collect() -> void:
	var species := _species(0, 3, 16)
	var progress := _progress([], [], 0)
	var context := _context(progress)
	var market: Object = context.market_runtime
	market.selected = 2
	market.dispatch(context, TouchCode.Key.OK)
	market.complete(context, "market-mine", 200, {"total": 2, "page": 1, "limit": 6, "listings": [
		{"id": "aaaaaaaaaaaaaaaa", "seller": "player", "price": 120, "status": "active", "monster": _monster(species)},
		{"id": "bbbbbbbbbbbbbbbb", "seller": "player", "seller_id": "01123456789", "price": 80, "status": "sold", "buyer": "other",
			"monster": _monster(species)}]})
	assert_eq(int(market.page), market.Page.SELL_LIST, "回包后进出售列表")
	market.dispatch(context, TouchCode.Key.OK)
	assert_eq(int(market.modal_id), Msg.Id.MARKET_CANCEL_CONFIRM, "未售出问 299 要取消出售吗?")
	assert_eq(int(context.modal_selection), 1, "取消出售默认停在「否」")
	context.advance_phases(0.2)
	context.modal_selection = 0
	market.dispatch_modal(context, TouchCode.Key.OK)
	context.advance_phases(0.2)
	market.run(context)
	assert_eq(str(context._pending_effects.back().action), "market-cancel", "选「是」发取消请求")
	progress.monsters.append(_monster(species))
	market.complete(context, "market-cancel", 200, {"listing": {"id": "aaaaaaaaaaaaaaaa",
		"monster": _monster(species)}})
	assert_eq(int(progress.monsters.size()), 1, "取消后精灵回球袋")
	assert_eq(str(context._pending_effects.back().action), "market-mine", "取消后重取列表")
	# 确认框收完（相位 −4）才清 `modal_id`，与 Prime 每帧 `run()` 的口径一致。
	market.run(context)
	context.close_modal_phase()
	assert_eq(int(market.modal_id), 0, "收框后不再吞键")
	context.advance_phases(0.2)
	assert_eq(int(context.warning_state), 4, "取消成功提示先展开")
	context.key_down(TouchCode.Key.OK)
	context.tick(0.0)
	context.key_up()
	context.advance_phases(0.2)
	context.tick(0.0)
	assert_eq(int(context.warning_kind), 0, "关闭成功提示后才能进入下一次确认")
	market.complete(context, "market-mine", 200, {"total": 1, "page": 1, "limit": 6, "listings": [
		{"id": "bbbbbbbbbbbbbbbb", "seller": "player", "seller_id": "01123456789", "price": 80, "status": "sold", "buyer": "other",
			"monster": _monster(species)}]})
	market.my_cursor = 0
	market.dispatch(context, TouchCode.Key.OK)
	assert_eq(int(market.modal_id), Msg.Id.MARKET_COLLECT_CONFIRM, "已售出问 300 收取货款")
	context.advance_phases(0.2)
	context.modal_selection = 0
	market.dispatch_modal(context, TouchCode.Key.OK)
	context.advance_phases(0.2)
	market.run(context)
	assert_eq(str(context._pending_effects.back().action), "market-collect", "发收款请求")
	progress.parameter.moneyBalance = 80
	market.complete(context, "market-collect", 200, {"listing": {"id": "bbbbbbbbbbbbbbbb", "price": 80}})
	assert_eq(Story.money_of(progress), 80, "货款进存档金币")
	var paint := {}
	market.paint_page(paint)
	assert_eq(int(paint.network_market_money), 80, "paint 用的是缓存金币")


func test_failed_cancel_keeps_the_error_without_a_success_notice() -> void:
	var context: RefCounted = _context(_progress([]))
	context.scene = Context.NETWORK
	context._notices[Context.NETWORK] = []
	var market: Object = context.market_runtime
	market.page = market.Page.SELL_LIST
	market.complete(context, "market-cancel", 409, {"error": "listing_closed", "message": "挂单已售出。"})
	context.tick(0.2)
	context.tick(0.2)
	assert_eq(market.pending_error.get("message"), "挂单已售出。")
	assert_eq(context.warning_kind, 0, "取消失败不能弹出成功提示")


## paint 不读存档：进市场读一次取金币，之后每帧只读缓存。
func test_paint_never_reads_the_save() -> void:
	var context: RefCounted = Context.new()
	var reads := [0]
	context.market_read_progress = func() -> Dictionary:
		reads[0] += 1
		return {}
	context.market_runtime.open_market(context)
	var opened: int = reads[0]
	assert_eq(opened, 1, "进市场读一次取金币")
	var paint := {}
	context.market_runtime.paint_page(paint)
	context.market_runtime.paint_page(paint)
	assert_eq(reads[0], opened, "paint 不读存档")


## paint 每帧被调用，不能碰存档：`market_read_progress` 未绑定时（网络页刚打开、没选存档槽）
## 也要给出空槽与 0 金币，而不是去读 `progress["monsters"]`。
func test_paint_without_a_save_slot_keeps_the_market_idle() -> void:
	var context: RefCounted = Context.new()
	context.market_runtime.open = true
	context.market_runtime.page = context.market_runtime.Page.SELL_ITEM
	var paint := {}
	context.market_runtime.paint_page(paint)
	assert_eq(Array(paint.network_market_sell_slots), [], "没有存档槽时出售槽为空")
	assert_eq(int(paint.network_market_money), 0, "没有存档槽时金币按 0 显示")
	# 市场整个关着时（网络页刚打开的那几帧）更是每帧都会走到这里。
	context.market_runtime.open = false
	context.market_runtime.page = context.market_runtime.Page.LIST
	var closed := {}
	context.market_runtime.paint_page(closed)
	assert_eq(Array(closed.network_market_sell_slots), [], "市场关着时不读存档")


## 状态机把排序高亮放进 paint：页面不解释 0／1／3／4 这几个排序值。
func test_paint_exposes_sort_flags() -> void:
	var context := _context(_progress([]))
	var market: Object = context.market_runtime
	var paint := {}
	market.paint_page(paint)
	assert_true(bool(paint.network_market_sort_price_active), "默认选中价格序")
	assert_false(bool(paint.network_market_sort_level_active), "默认不选等级序")
	market.sort_value = 4
	var level_paint := {}
	market.paint_page(level_paint)
	assert_true(bool(level_paint.network_market_sort_level_active), "等级序亮")
	assert_false(bool(level_paint.network_market_sort_price_active), "切到等级序后价格序不亮")


func test_buy_sort_toggles_from_default_price_order() -> void:
	var context := _context(_progress([]))
	var market: Object = context.market_runtime
	market.page = market.Page.BUY_LIST
	market.listing_species = _species(0, 3, 16)
	market.dispatch(context, 42)
	assert_eq(context._pending_effects.back().sort, 1, "再次选择价格序切为降序")
	market.waiting = false
	market.dispatch(context, 35)
	assert_eq(context._pending_effects.back().sort, 3, "等级序使用对应排序")
	market.waiting = false
	market.dispatch(context, 42)
	assert_eq(context._pending_effects.back().sort, 0, "切回价格序从升序开始")


## 测试里把相位置回 0、「隐藏并等两帧宽限期：窗口栈是全局的，泄漏一扇窗会
## 让后面的 `test_window_manager` 拿不到定格帧。
func _close_page(page: Node) -> void:
	for node: Node in page.find_children("*", "Control", true, false):
		if node.has_method("window_open"):
			node.set("phase", 0)
			(node as CanvasItem).visible = false
	page.visible = false
	for _frame in range(4):
		await get_tree().process_frame


## 出售与邮箱共用完整选择窗；候选下标仍指向原存档，不把筛选后的位置当球袋下标。
func test_sell_page_reuses_the_complete_monster_picker() -> void:
	var page: Node = load("res://game/prime/pages/market_sell_item/market_sell_item.tscn").instantiate()
	add_child_autofree(page)
	assert_true(bool(page.configure(AssetCatalog)), "出售页装资源")
	var species := _species(0, 3, 16)
	var context := _context(_progress([_monster(species), _monster(species, 6),
		_monster(species, 7)], [0]))
	context.scene = Context.NETWORK
	context._notices[Context.NETWORK] = []
	context.window_state = 4
	var market: Object = context.market_runtime
	market.dispatch(context, TouchCode.Key.OK)
	_finish_market_page_change(context)
	market.dispatch(context, TouchCode.Pad.RIGHT)
	var paint: Dictionary = context._paint(0.0)
	page.present(paint)
	assert_eq(page.picker.get_script(), Picker)
	assert_eq(page.picker.party_page.get_script(), Party, "完整资料与技能由队伍页渲染")
	assert_eq(page.picker._party_display_members(), [1, 2])
	assert_eq(page.picker.selected_party_member_index, 1)
	assert_eq(page.picker.story_progress.monsters[2].level, 7)
	market.dispatch(context, context.device_keycode_to_native(KEY_0))
	page.present(context._paint(0.0))
	assert_true(page.picker.party_equipment_display_open, "键盘 0 切换共用装备显示")
	var equip_regions: Array = page.regions(paint).filter(func(region: Dictionary) -> bool:
		return region.key == SellItemView.EQUIPMENT_KEY)
	assert_eq(equip_regions.size(), 1, "EQUIP 按钮由页面提供单一命中区")
	paint.window_state = 1
	page.present(paint)
	var frame: Control = page.presentation_window()
	frame.advance_transition(0.0625)
	paint.window_state = 2
	page.present(paint)
	var opening: float = frame.window_rect().size.y
	assert_true(page.picker.party_page.visible, "选择窗打开期间正文随窗裁切")
	frame.advance_transition(0.025)
	page.present(paint)
	assert_gt(frame.window_rect().size.y, opening,
		"选择窗跟随公共动画连续展开")
	await _close_page(page)


## 有界等待真实 AnimationPlayer 完成；每帧重画也不能重播开合。
func _settle_price_window(page: Node, context: RefCounted) -> void:
	for _frame in range(60):
		page.present(context._paint(0.0))
		await get_tree().process_frame
		if context.market_runtime.sell_price_transition == context.market_runtime.PriceTransition.NONE:
			page.present(context._paint(0.0))
			return
	fail_test("通用售价窗口的开合动画未在限定帧数内结束")


func test_price_dialog_keeps_picker_visible_and_uses_external_numeric_controls() -> void:
	var page: Node = load("res://game/prime/pages/market_sell_item/market_sell_item.tscn").instantiate()
	add_child_autofree(page)
	assert_true(bool(page.configure(AssetCatalog)))
	var context := _context(_progress([_monster(_species(0, 3, 16))]))
	context.scene = Context.NETWORK
	context._notices[Context.NETWORK] = []
	context.window_state = 4
	var market: Object = context.market_runtime
	page.price_transition_finished.connect(func(opened: bool) -> void:
		market.finish_price_transition(context, opened))
	market.dispatch(context, TouchCode.Key.OK)
	_finish_market_page_change(context)
	market.dispatch(context, TouchCode.Key.OK)
	market.dispatch(context, 101)
	var paint: Dictionary = context._paint(0.0)
	page.present(paint)
	assert_true(page.price_dialog.window.is_transitioning(), "售价框复用通用开窗动画")
	assert_true(page.price_dialog.amount.is_visible_in_tree(), "正文在开窗期间随窗裁切")
	assert_eq(int(market.sell_price), 0, "开窗期间不接数字输入")
	assert_true(SellItemView.regions(paint).is_empty(), "开合期间不注册命中区")
	await _settle_price_window(page, context)
	market.dispatch(context, TouchCode.Key.OK)
	market.dispatch(context, 101)
	page.present(context._paint(0.0))
	assert_true(page.picker.party_page.is_visible_in_tree(), "输入时保留后方精灵资料")
	assert_eq(page.price_dialog.window.window_size, Vector2i(160, 80))
	assert_eq(page.price_dialog.layout_geometry().panel, Rect2i(120, 80, 160, 80))
	assert_eq(page.price_dialog.amount.text, "1")
	assert_eq(page.price_dialog.unit_label.text, "G", "数字单位为金币而不是物品数量")
	assert_eq(page.number_pad.get_script(), TouchNumberPad, "复用左侧数字圆键组件")
	assert_true(page.number_pad.is_visible_in_tree())
	market.dispatch(context, TouchCode.Key.OK)
	market.dispatch(context, TouchCode.Pad.RIGHT)
	page.present(context._paint(0.0))
	assert_eq(int(market.sell_confirm), 1, "首次点否只将焦点移入确认框")
	assert_false(page.price_dialog.window.is_transitioning(), "同一窗口切换输入焦点不重播动画")
	assert_false(page.number_pad.visible, "确认阶段收起数字键盘")
	assert_true(page.picker.party_page.is_visible_in_tree())
	market.dispatch(context, TouchCode.Pad.UP)
	page.present(context._paint(0.0))
	assert_false(page.number_pad.visible, "返回数值行先选中，不自动编辑")
	market.dispatch(context, TouchCode.Key.OK)
	page.present(context._paint(0.0))
	assert_true(page.number_pad.visible, "确认选中行后进入编辑")
	assert_eq(page.price_dialog.amount.text, "1")
	market.dispatch(context, TouchCode.Key.BACK)
	assert_eq(int(market.sell_price), 1)
	market.dispatch(context, TouchCode.Key.BACK)
	page.present(context._paint(0.0))
	assert_true(page.price_dialog.window.is_transitioning(), "取消先播放通用收窗动画")
	assert_true(page.price_dialog.visible, "收窗结束前保留窗口")
	await _settle_price_window(page, context)
	assert_false(page.price_dialog.visible, "空值 CLR 取消输入，回到选择窗")
	market.dispatch(context, TouchCode.Key.OK)
	await _settle_price_window(page, context)
	assert_eq(int(market.sell_substate), market.SellSubstate.PRICE, "重新打开售价行")
	market.dispatch(context, TouchCode.Key.OK)
	assert_eq(int(market.sell_price_input.state), market.NumericInput.State.EDITING, "重新进入编辑")
	market.dispatch(context, 101)
	market.dispatch(context, TouchCode.Key.OK)
	assert_eq(int(market.sell_substate), market.SellSubstate.CONFIRM, "完成输入")
	assert_eq(market.sell_price_input.state, market.NumericInput.State.INACTIVE, "焦点前进时输入行不再选中")
	market.dispatch(context, TouchCode.Pad.RIGHT)
	market.dispatch(context, TouchCode.Key.OK)
	await _settle_price_window(page, context)
	assert_eq(int(market.sell_substate), market.SellSubstate.BROWSE, "否关闭售价输入框")
	market.dispatch(context, TouchCode.Key.OK)
	await _settle_price_window(page, context)
	market.dispatch(context, TouchCode.Key.OK)
	market.dispatch(context, TouchCode.Key.OK)
	market.dispatch(context, TouchCode.Key.BACK)
	await _settle_price_window(page, context)
	assert_eq(int(market.sell_substate), market.SellSubstate.BROWSE, "确认阶段 CLR 取消整个框")
	await _close_page(page)


func test_market_entry_pages_restart_the_shared_window_transition() -> void:
	for selection in [0, 1]:
		var context := _context(_progress([_monster(_species(0, 3, 16))]))
		context.scene = Context.NETWORK
		context.window_state = 4
		context.market_runtime.selected = selection
		context._dispatch_key(TouchCode.Key.OK)
		assert_eq(context.window_state, -1, "切页先关闭旧窗口")
		assert_eq(context.market_runtime.page, context.market_runtime.Page.LIST)
		context._dispatch_key(TouchCode.Key.OK)
		assert_eq(int(context.market_runtime.sell_substate),
			context.market_runtime.SellSubstate.BROWSE, "窗口收起期间不穿透确定键")
		context.advance_phases(0.2)
		context.tick(0.0)
		assert_eq(context.window_state, 1, "旧窗口收完后展开新窗口")
		context.advance_phases(0.2)
		assert_eq(context.window_state, 4)


## 属性选择页整页复用 `mastery_view`：市场模式只改参数（标题号/是否拼 160/是否接 163/是否弹窗），
## 选中与��相位由 Prime 转发。
func test_attribute_page_drives_the_shared_mastery_view() -> void:
	var page: Node = load("res://game/prime/pages/market_buy_attr/market_buy_attr.tscn").instantiate()
	add_child_autofree(page)
	assert_true(bool(page.configure(AssetCatalog)), "属性页装资源")
	var paint := {"scene": 15, "network_market_open": true, "network_market_page": 2,
		"window_state": 4, "window_geometry_phase": 4.0, "window_transition_alpha": 1.0,
		"network_market_attr": 3, "network_market_waiting": false}
	page.present(paint)
	var mastery: Control = page.get_node("Mastery")
	assert_true(mastery.visible, "复用组件在页面上显示")
	assert_eq(int(mastery.call("selected")), 3, "选中属性转发给组件")
	assert_eq(str(mastery.get("last_error")), "", "组件铺内容没有错误")
	assert_eq(int(mastery.get("title_message_id")), Msg.Id.MARKET_ATTR_TITLE, "标题参数是 287")
	assert_false(bool(mastery.get("confirm_on_ok")), "市场模式不弹「决定吗?」")
	# Enter→OK 必须留在宿主（entry → prime runtime）那一层，组件不能再吃键盘。
	assert_false(mastery.is_processing_input(), "组件不抢键盘输入，Enter 交给宿主当 OK")
	# 只写相位不跑开合动画时，窗框里的正文必须自己显出来（`Content` 在场景里默认隐藏）。
	assert_true(mastery.get_node("Window/Bounds/Content").visible, "正文层已显示")
	assert_true(mastery.get_node("Window/Bounds/Content/Layout/Body/MasteryPage/Row0").visible, "属性格可见")
	assert_eq(page.layout_geometry().cells, BuyAttrView.geometry().cells,
		"正文重挂前后的命中区一致")
	for state in [2, -2]:
		paint.window_state = state
		paint.window_geometry_phase = 2.5
		page.present(paint)
		var frame: Control = mastery.get_node("Window")
		var clip: Control = frame.get_node("Bounds/Content")
		assert_true(clip.clip_contents)
		assert_almost_eq(clip.get_global_rect().end.y,
			frame.window_rect().end.y + frame.get_node("Bounds/Body").offset_bottom, 0.01)
	# 选中别的属性后，上一格必须重新置灰：`set_running(..., reset_pose)` 的 seek 会把 ANI 轨里
	# 的材质写回来，盖掉刚设的灰度（会看到旧选中格仍是彩色）。
	page.present({"scene": 15, "network_market_open": true, "network_market_page": 2,
		"window_state": 4, "window_geometry_phase": 4.0, "window_transition_alpha": 1.0,
		"network_market_attr": 4, "network_market_waiting": false})
	await get_tree().process_frame
	var old_slot: Control = mastery.get_node("Window/Bounds/Content/Layout/Body/MasteryPage/Row3")
	var portrait: Node2D = old_slot.get_node("Clip/Portrait")
	assert_true(bool(portrait.get("_grayscale")), "取消选中后组件标了灰度")
	var sprites: Dictionary = portrait.get("_source_materials")
	var grays: Dictionary = portrait.get("_gray_materials")
	var all_gray := not sprites.is_empty()
	for sprite: Sprite2D in sprites:
		if sprite.material != grays.get(sprite):
			all_gray = false
	assert_true(all_gray, "取消选中后每一层都换回灰度材质")
	await _close_page(page)


## 种类页：外框半透明、行区裁切、滚动条复用 `engine/ui/scrollbar`、没有挂单也画 0。
func test_kind_page_draws_frame_mask_scrollbar_and_counts() -> void:
	var page: Node = load("res://game/prime/pages/market_buy_kind/market_buy_kind.tscn").instantiate()
	add_child_autofree(page)
	assert_true(bool(page.configure(AssetCatalog)), "种类页装资源")
	var species := _species(0, 3, 16)
	var rows: Array = []
	for index in range(17):
		rows.append({"species": species, "count": 0, "has_listing": false})
	rows[2].count = 7
	var paint := {"scene": 15, "network_market_open": true, "network_market_page": 3,
		"window_state": 4, "window_geometry_phase": 4.0, "window_transition_alpha": 1.0,
		"network_market_attr": 1, "network_market_kind_scroll": 1,
		"network_market_kind_selected": 2, "network_market_kind_cursor": 3,
		"network_market_kind_rows": rows, "network_market_waiting": false}
	page.present(paint)
	assert_eq(page._inner.bg_color.a, 0.0, "外框只画描边，内部不填色")
	assert_true(page.get_node("Frame/Bounds/Body/Background").color.a < 1.0, "内部透出窗体的半透明底")
	assert_true(page._ranking.texture != null, "RANKING 是图标（原生 ui_window/frame-009）")
	assert_eq(page._ranking.texture.get_size(), Vector2(48, 5), "RANKING 图标 48×5")
	assert_true(bool(page._rows_clip.clip_contents), "行区有裁切遮罩")
	assert_true(bool(page._scrollbar.visible), "滚动条显示")
	var arrows: Array[Rect2i] = []
	for region: Dictionary in BuyKindView.regions(paint):
		if Vector2i(int(region.width), int(region.height)) == Vector2i(13, 8):
			arrows.append(Rect2i(int(region.x), int(region.y), 13, 8))
	assert_true(arrows.has(Rect2i(290, 49, 13, 8)), "滚动条上箭头可点（等同按上键）")
	assert_true(arrows.has(Rect2i(290, 195, 13, 8)), "滚动条下箭头可点（等同按下键）")
	var row: Control = page._rows_container.get_child(0)
	assert_true(bool(row.visible), "首行可见")
	assert_eq(str(row.get_node("Count").text), "0", "没有挂单也画 0")
	assert_eq(str(page._rows_container.get_child(1).get_node("Count").text), "7", "显示实际数量")
	assert_eq(row.get_node("Count").color, Color.WHITE, "数量数字是白字")
	assert_eq(row.get_node("CountBox").border_color, Color.WHITE, "数量框是白框")
	assert_true(bool(row.get_node("CountBox").bg_color.v < 0.3), "数量框底板是深色")
	assert_true(bool(row.get_node("Clip").clip_contents), "单行立绘也被裁切")
	assert_eq(row.get_node("Name").outline, Color.BLACK, "精灵名称有黑色描边")
	assert_false(bool(row.get_node("Frame").selected), "未选中行没有外侧描边")
	var picked: Control = page._rows_container.get_child(2)
	assert_true(bool(picked.get_node("Frame").selected), "选中行多一圈朝外的描边")
	await _close_page(page)


## 购买列表 / 我的出售列表与种类页同一套列表外观：半透明底板 + 行区裁切 + 复用滚动条。
func test_auction_lists_share_frame_mask_and_scrollbar() -> void:
	var species := _species(0, 3, 16)
	var listing := {"id": "a", "seller": "other", "seller_id": "01123456789", "price": 120, "status": "active",
		"level": 5, "brain_current": 10, "brain_limit": 99, "monster": _monster(species)}
	var buy: Node = load("res://game/prime/pages/market_buy_list/market_buy_list.tscn").instantiate()
	add_child_autofree(buy)
	assert_true(bool(buy.configure(AssetCatalog)), "购买列表装资源")
	buy.present({"scene": 15, "network_market_open": true, "network_market_page": 4,
		"window_state": 4, "window_geometry_phase": 4.0, "window_transition_alpha": 1.0,
		"network_market_rows": [listing, listing],
		"network_market_row_selected": 1, "network_market_row_cursor": 6,
		"network_market_total": 12, "network_market_page_index": 2,
		"network_market_page_count": 3, "network_market_sort": 0,
		"network_market_sort_price_active": true, "network_market_sort_level_active": false,
		"network_market_money": 1275, "network_market_waiting": false})
	assert_eq(buy._inner.bg_color.a, 0.0, "购买列表外框只画描边")
	assert_true(buy.get_node("Frame/Bounds/Body/Background").color.a < 1.0, "内部透出窗体的半透明底")
	assert_true(bool(buy._rows_clip.clip_contents), "购买列表行区有遮罩")
	assert_true(bool(buy._scrollbar.visible), "购买列表有滚动条")
	assert_eq(buy._sort_price.bg_color, Color("#024F85"), "价格序高亮")
	assert_eq(buy._sort_level.bg_color, Color("#0E1B2F"), "等级序未选中")
	assert_eq(buy.list_footer.amount.text, "1,275", "金币按千位分组")
	assert_eq(buy.list_footer.amount.get_global_rect().end, Vector2(291, 204), "金币数字右对齐原版坐标")
	assert_eq(buy.list_footer.unit.get_global_rect().end, Vector2(301, 204), "金币单位独立右对齐")
	assert_true(buy.list_footer.unit.color.is_equal_approx(Color("#FF9200")), "金币单位为橙色")
	assert_eq(buy.list_footer.page_text.text, "2/3")
	assert_eq(buy.list_footer.page_box.get_global_rect(), Rect2(120, 190, 50, 18))
	assert_eq(buy.list_footer.money_box.get_global_rect(), Rect2(210, 190, 96, 18))
	assert_eq(buy._rows_container.get_child_count(), 5, "行在裁切层里")
	var buy_row: Control = buy._rows_container.get_child(0).row
	assert_true(buy_row.seller_heading.visible, "购买行显示原版卖家图标")
	assert_true(buy_row.seller_number.visible, "卖家编号复用数字图集")
	var glyphs: Node = buy_row.seller_number.get_child(0)
	assert_eq(glyphs.get_child_count(), 13, "编号按 011-XXXX-6789 绘制")
	assert_eq(glyphs.get_child(0).get_child(0).texture.region, Rect2(0, 0, 6, 7), "首位 0")
	assert_eq(glyphs.get_child(1).get_child(0).texture.region, Rect2(6, 0, 3, 7), "首段 1")
	assert_eq(glyphs.get_child(9).get_child(0).texture.region, Rect2(33, 0, 6, 7), "尾段 6")
	assert_eq(glyphs.get_child(3).get_child(0).texture.region, Rect2(74, 0, 5, 7), "连字符来自数字图集")
	assert_eq(glyphs.get_child(4).get_child(0).texture.region, Rect2(82, 0, 5, 7), "掩码 X 来自数字图集")
	assert_eq(buy_row.price_label.text, "120", "购买行复用价格与金币单位")
	assert_eq(buy.list_footer.previous_arrow.get_script(), PageArrow, "购买列表复用翻页图标")
	assert_eq(buy.list_footer.previous_arrow.get_global_rect(), Rect2(90, 185, 40, 25))
	assert_eq(buy.list_footer.next_arrow.get_global_rect(), Rect2(160, 185, 40, 25))
	await _close_page(buy)
	var sell: Node = load("res://game/prime/pages/market_sell_list/market_sell_list.tscn").instantiate()
	add_child_autofree(sell)
	assert_eq(sell.list_footer.get_script(), buy.list_footer.get_script(), "买卖列表复用同一底部组件")
	assert_true(bool(sell.configure(AssetCatalog)), "出售列表装资源")
	sell.present({"scene": 15, "network_market_open": true, "network_market_page": 5,
		"window_state": 4, "window_geometry_phase": 4.0, "window_transition_alpha": 1.0,
		"network_market_mine_rows": [listing, listing],
		"network_market_mine_selected": 0, "network_market_mine_cursor": 1,
		"network_market_mine_total": 7, "network_market_mine_page_index": 1,
		"network_market_mine_page_count": 2, "network_market_money": 100,
		"network_market_waiting": false})
	assert_eq(sell._list_frame.bg_color.a, 0.0, "出售列表外框只画描边")
	assert_true(bool(sell._rows_clip.clip_contents), "出售列表行区有遮罩")
	assert_true(bool(sell._scrollbar.visible), "出售列表有滚动条")
	assert_eq(sell._row_container.get_child_count(), 6, "六行在裁切层里")
	await _close_page(sell)


func test_sell_list_batches_shared_rows_and_formats_the_footer() -> void:
	var sell: Node = load("res://game/prime/pages/market_sell_list/market_sell_list.tscn").instantiate()
	add_child_autofree(sell)
	assert_true(bool(sell.configure(AssetCatalog)))
	var listings: Array[Dictionary] = []
	for index in range(6):
		listings.append({"level": index + 2, "brain_current": 0, "brain_limit": 99,
			"status": "active", "price": 8888 + index})
	listings[1].status = "sold"
	listings[1].seller_id = "01123456789"
	listings[1].buyer = "01987654321"
	listings[2].expired = true
	listings[2].on_sale = false
	var paint := {"scene": 15, "network_market_open": true, "network_market_page": 5,
		"window_state": 4, "window_geometry_phase": 4.0, "window_transition_alpha": 1.0,
		"network_market_mine_rows": listings,
		"network_market_mine_selected": 0, "network_market_money": 1275}
	sell.present(paint)
	await get_tree().process_frame
	await get_tree().process_frame
	assert_eq(sell.list_footer.previous_arrow.get_script(), PageArrow, "左角标复用通用组件")
	assert_eq(sell.list_footer.next_arrow.get_script(), PageArrow, "右角标复用通用组件")
	assert_eq(sell.list_footer.previous_arrow.arrow_image.get_global_rect(), Rect2(106, 194, 8, 13),
		"左角标绘制位置与原生居中锚点一致")
	assert_eq(sell.list_footer.next_arrow.arrow_image.get_global_rect(), Rect2(176, 194, 8, 13))
	assert_eq(sell.list_footer.previous_arrow.get_global_rect(), Rect2(90, 187, 40, 25),
		"角标点击区随图标一起对齐")
	assert_eq(sell.list_footer.page_box.bg_color.a, 1.0, "页码框不透出背景")
	assert_eq(sell.list_footer.page_box.get_global_rect(), Rect2(120, 192, 50, 16))
	assert_eq(sell.list_footer.money_box.get_global_rect(), Rect2(210, 192, 96, 16))
	assert_eq(sell.list_footer.page_text.get_global_rect().position.y, 195.0)
	assert_eq(sell.list_footer.amount.text, "1,275", "余额按千位分组")
	assert_eq(sell.list_footer.amount.get_global_rect().end, Vector2(291, 206))
	assert_eq(sell.list_footer.unit.get_global_rect().end, Vector2(301, 206))
	assert_true(sell.list_footer.unit.color.is_equal_approx(Color("#FF9200")))
	assert_true(sell.list_footer.money_box.get_global_rect().encloses(sell.list_footer.amount.get_global_rect()))
	var layout: Dictionary = sell.layout_geometry()
	for index in range(6):
		assert_eq(Rect2i(sell.rows[index].get_global_rect()), layout.rows[index],
			"批量条目布局与命中区一致")
	assert_eq(sell.rows[0].price_label.text, "8888")
	assert_eq(sell.rows[2].status_label.text, "已过期")
	assert_true(sell.rows[0].status_label.visible, "在售条目保持出售中文字")
	assert_false(sell.rows[1].status_label.visible, "已售出条目隐藏状态文字")
	assert_true(sell.rows[1].buyer_heading.visible, "已售出条目显示 BUYER 图标")
	assert_false(sell.rows[1].seller_heading.visible, "已售出条目不显示 SELLER 图标")
	assert_eq(sell.rows[1].buyer_heading.texture.region, Rect2(951, 0, 26, 7))
	assert_true(sell.rows[1].seller_number.visible, "卖家编号复用数字图集")
	var glyphs: Node = sell.rows[1].seller_number.get_child(0)
	assert_eq(glyphs.get_child_count(), 13)
	assert_eq(glyphs.get_child(4).get_child(0).texture.region, Rect2(82, 0, 5, 7))
	assert_eq(glyphs.get_child(9).get_child(0).texture.region, Rect2(33, 0, 6, 7))
	listings[1].status = "active"
	sell.present(paint)
	assert_true(sell.rows[1].status_label.visible, "复用行切回在售时恢复状态文字")
	assert_false(sell.rows[1].buyer_heading.visible)
	assert_false(sell.rows[1].seller_number.visible)
	assert_true(sell.rows[0].gold_label.color.is_equal_approx(Color("#FF9200")))
	for label: Control in [sell.rows[0].status_label, sell.rows[0].price_label,
			sell.rows[0].gold_label]:
		assert_eq(label.vertical_alignment, 1, "文字与售价数字按整行垂直居中")
		assert_eq(label.get_global_rect().get_center().y,
			sell.rows[0].get_global_rect().get_center().y)
	paint.network_market_mine_rows = listings.slice(0, 1)
	sell.present(paint)
	assert_false(sell.rows[1].visible, "翻到不足一屏的列表时隐藏剩余复用行")
	await _close_page(sell)


func _visible_normal_windows() -> int:
	return UiWindows.entries().filter(func(entry: Dictionary) -> bool:
		return entry.kind == UiWindows.Kind.WINDOW and entry.layer.window_open()).size()


func _finish_list_close_for_detail(context: RefCounted, page: Node) -> void:
	page.present(context._paint(0.0))
	var frame: Control = page.presentation_window()
	assert_true(frame.is_transitioning(), "旧列表先播放收窗动画")
	frame.advance_transition(0.25)
	context.apply_presentation({"window": frame.presentation_phase()})
	context.network_runtime.run(context)
	page.present(context._paint(0.0))


func _check_market_detail_keys(inspector: Control, buy: bool) -> void:
	var window: Control = inspector.detail.window
	assert_false(window.footer_available(window.FooterSlot.LEFT))
	assert_eq(window.footer_available(window.FooterSlot.RIGHT), not buy)
	assert_eq(window.get_node("Bounds/FooterRight").is_visible_in_tree(), not buy)
	var controls := inspector.get_node("TouchKeys/InteractionLayer")
	assert_eq(controls.get_node("Pad").is_visible_in_tree(), buy)
	assert_eq(controls.get_node("Clear").is_visible_in_tree(), buy)
	assert_false(controls.get_node("Confirm").is_visible_in_tree())


func test_buy_detail_uses_selected_listing_and_returns_to_list() -> void:
	var progress := _progress([_monster(3)], [], 500)
	var original := progress.duplicate(true)
	var context := _context(progress)
	context.scene = Context.NETWORK
	context._notices[Context.NETWORK] = []
	var market: Object = context.market_runtime
	market.page = market.Page.BUY_LIST
	market.dispatch(context, context.device_keycode_to_native(KEY_0))
	assert_false(market.buy_detail_open, "空列表不能打开详情")
	market.complete(context, "market-list", 200, {"total": 7, "page": 2, "limit": 5,
		"listings": [
			{"id": "aaaaaaaaaaaaaaaa", "seller": "seller", "seller_id": "01123456789", "price": 25,
				"status": "active", "monster": _monster(5)},
			{"id": "bbbbbbbbbbbbbbbb", "seller": "seller", "seller_id": "01987654321", "price": 50,
				"status": "active", "monster": _monster(4, 9)},
		]})
	market.listing_cursor = 1
	context.window_state = 4
	context._pending_effects.clear()
	var page: Node = load("res://game/prime/pages/market_buy_list/market_buy_list.tscn").instantiate()
	add_child_autofree(page)
	assert_true(bool(page.configure(AssetCatalog)))
	market.detail_key_pressed.connect(page.handle_detail_key)
	page.detail_closed.connect(func() -> void: market.finish_detail(context))
	page.present(context._paint(0.0))
	assert_true(page.regions(context._paint(0.0)).any(func(region: Dictionary) -> bool:
		return region.key == 48), "有商品时提供 DETAIL 命中区")
	market.dispatch(context, context.device_keycode_to_native(KEY_0))
	assert_false(market.buy_detail_open, "旧窗关闭前不能显示详情")
	_finish_list_close_for_detail(context, page)
	page.present(context._paint(0.0))
	assert_false(page.presentation_window().is_visible_in_tree())
	assert_lt(page.presentation_window().content_alpha(), 1.0, "列表收窗透明度由窗口组件负责")
	assert_eq(page.modulate.a, 1.0, "列表的收窗透明度不能影响详情")
	assert_eq(page.inspector.story_progress.monsters[0].species, 4)
	assert_eq(page.inspector.story_progress.monsters[0].level, 9)
	assert_true(page.regions(context._paint(0.0)).is_empty())
	for _frame in range(90):
		page.present(context._paint(0.0))
		assert_lte(_visible_normal_windows(), 1)
		await get_tree().process_frame
		if not page.inspector.detail.window.is_transitioning():
			break
	assert_eq(page.inspector.detail.window.phase, 4)
	assert_eq(page.modulate.a, 1.0, "详情完全打开后保持不透明")
	_check_market_detail_keys(page.inspector, true)
	market.dispatch(context, TouchCode.Pad.RIGHT)
	assert_eq(page.inspector.selected_party_detail_skill, 1)
	page.inspector.get_node("TouchKeys").key_pressed.emit(TouchCode.Pad.LEFT)
	assert_eq(page.inspector.selected_party_detail_skill, 0, "窗外方向键操作同一技能栏")
	market.dispatch(context, context.device_keycode_to_native(KEY_0))
	assert_true(page.inspector.party_equipment_display_open)
	_check_market_detail_keys(page.inspector, true)
	market.dispatch(context, TouchCode.Key.OK)
	assert_eq(market.modal_id, 0, "浏览详情不能发起购买")
	market.dispatch(context, TouchCode.Key.BACK)
	for _frame in range(90):
		page.present(context._paint(0.0))
		assert_lte(_visible_normal_windows(), 1)
		await get_tree().process_frame
		if not market.buy_detail_open:
			break
	page.present(context._paint(0.0))
	assert_false(market.buy_detail_open)
	assert_eq([market.listing_page, market.listing_cursor], [2, 1])
	assert_eq(context.window_state, 1)
	assert_eq(progress, original)
	assert_true(context._pending_effects.is_empty())
	await _close_page(page)


func test_sell_detail_uses_the_shared_window_and_detached_listing_record() -> void:
	var progress := _progress([_monster(3)])
	var original := progress.duplicate(true)
	var context := _context(progress)
	context.scene = Context.NETWORK
	context._notices[Context.NETWORK] = []
	var market: Object = context.market_runtime
	market.complete(context, "market-mine", 200, {"total": 8, "page": 2, "limit": 6,
		"listings": [
			{"id": "aaaaaaaaaaaaaaaa", "seller": "seller", "price": 25,
				"status": "active", "monster": _monster(5)},
			{"id": "bbbbbbbbbbbbbbbb", "seller": "seller", "seller_id": "01123456789", "price": 50,
				"status": "sold", "buyer": "buyer", "monster": _monster(4, 9)},
		]})
	market.page = market.Page.SELL_LIST
	market.my_cursor = 1
	context.window_state = 4
	context._pending_effects.clear()
	var page: Node = load("res://game/prime/pages/market_sell_list/market_sell_list.tscn").instantiate()
	add_child_autofree(page)
	assert_true(bool(page.configure(AssetCatalog)))
	market.detail_key_pressed.connect(page.handle_detail_key)
	page.detail_closed.connect(func() -> void: market.finish_detail(context))
	page.present(context._paint(0.0))
	var detail_footer: Control = page.window.get_node("Bounds/FooterMiddle")
	assert_true(detail_footer.visible)
	market.dispatch(context, context.device_keycode_to_native(KEY_0))
	assert_false(market.mine_detail_open, "旧窗关闭前不能显示详情")
	_finish_list_close_for_detail(context, page)
	page.present(context._paint(0.0))
	assert_false(page.window.is_visible_in_tree(), "开详情前必须隐藏整个列表窗，不只隐藏内容")
	assert_lt(page.window.content_alpha(), 1.0, "列表收窗透明度由窗口组件负责")
	assert_eq(page.modulate.a, 1.0, "列表的收窗透明度不能影响详情")
	assert_eq(page.inspector.detail.scene_file_path,
		"res://game/menu/party/party_detail/party_detail.tscn", "直接复用精灵详细情报")
	assert_eq(page.inspector.story_progress.monsters[0].species, 4,
		"已售出的精灵也从挂单快照读取，不读取球袋索引")
	assert_true(page.inspector.detail.window.is_transitioning(), "详情使用通用开窗动画")
	assert_true(page.regions(context._paint(0.0)).is_empty(), "详情期间列表不留点击区")
	for _frame in range(90):
		page.present(context._paint(0.0))
		assert_lte(_visible_normal_windows(), 1, "开详情期间全局最多显示一个普通窗口")
		await get_tree().process_frame
		if not page.inspector.detail.window.is_transitioning():
			break
	assert_eq(page.inspector.detail.window.phase, 4)
	assert_eq(page.modulate.a, 1.0, "详情完全打开后保持不透明")
	_check_market_detail_keys(page.inspector, false)
	market.dispatch(context, TouchCode.Pad.RIGHT)
	assert_eq(page.inspector.selected_party_detail_skill, 1, "左右键交给共用技能栏")
	market.dispatch(context, context.device_keycode_to_native(KEY_0))
	assert_true(page.inspector.party_equipment_display_open, "0 键切换共用装备资料")
	_check_market_detail_keys(page.inspector, false)
	market.dispatch(context, TouchCode.Key.OK)
	assert_eq(market.modal_id, 0, "详情里的 OK 不能收款或取消挂单")
	market.dispatch(context, TouchCode.Key.BACK)
	assert_true(market.mine_detail_open, "收窗动画结束前不能操作列表")
	for _frame in range(90):
		page.present(context._paint(0.0))
		assert_lte(_visible_normal_windows(), 1, "收详情期间列表窗不能提前出现")
		await get_tree().process_frame
		if not market.mine_detail_open:
			break
	page.present(context._paint(0.0))
	assert_false(market.mine_detail_open)
	assert_true(page.window.is_visible_in_tree(), "详情收完后恢复列表窗口")
	assert_eq(context.window_state, 1, "返回列表重新播放开窗相位")
	assert_eq(_visible_normal_windows(), 1)
	assert_eq([market.my_page, market.my_cursor], [2, 1], "返回后保留页码和选中行")
	assert_eq(progress, original, "详情浏览不修改存档")
	assert_eq(context._pending_effects.size(), 0, "详情浏览不发送交易请求")
	await _close_page(page)


func test_empty_sell_list_does_not_open_detail() -> void:
	var context := _context(_progress([]))
	var market: Object = context.market_runtime
	market.page = market.Page.SELL_LIST
	market.dispatch(context, context.device_keycode_to_native(KEY_0))
	assert_false(market.mine_detail_open)


## 属性页点远处格子：命中区把「从第 1 格点到第 5 格」编码成 RIGHT×4（原生触点也是按次数），
## entry 走 `key_repeat` 一次排进队列；运行时不能在中途 `_clear_input()` 把后面的按键冲掉，
## 否则一次点击只挪一格。这里走真实的队列（`key_repeat` → `tick`），而不是直接 dispatch。
func test_clicking_a_distant_attribute_jumps_directly() -> void:
	var context := _context(_progress([]))
	var market: Object = context.market_runtime
	context.scene = Context.NETWORK
	context._notices[Context.NETWORK] = []
	market.selected = 1
	market.dispatch(context, TouchCode.Key.OK)
	assert_eq(int(market.page), market.Page.BUY_ATTR, "在属性页")
	assert_eq(int(market.attr), 0, "从第 1 格出发")
	context.advance_phases(0.2)
	context.key_repeat(TouchCode.Pad.RIGHT, 4)
	context.tick(0.016)
	assert_eq(int(market.attr), 4, "一次点击直接落到第 5 格")


## 种类页的远距离点击同理：17 格跨屏也不能只挪一格（队列上限 20 条要够）。
func test_clicking_a_far_kind_row_jumps_directly() -> void:
	var context := _context(_progress([]))
	var market: Object = context.market_runtime
	context.scene = Context.NETWORK
	context._notices[Context.NETWORK] = []
	market.page = market.Page.BUY_KIND
	market.attr = 0
	market.kind_cursor = 0
	context.window_state = 4
	context.key_repeat(TouchCode.Pad.DOWN, 16)
	context.tick(0.016)
	assert_eq(int(market.kind_cursor), 16, "一次点击直接落到第 17 格")


## 每个页面都能装资源并画一帧：节点路径、文案与开合相位的下限。
func test_pages_present_a_frame_without_missing_nodes() -> void:
	var paint := {"scene": 15, "network_market_open": true, "network_market_page": 0,
		"network_detail": false, "window_state": 4, "window_geometry_phase": 4.0,
		"window_transition_alpha": 1.0, "network_market_selected": 0,
		"network_market_money": 120, "network_market_waiting": false,
		"network_market_sell_substate": 2, "network_market_sell_price_open": true,
		"network_market_sell_confirming": true, "network_market_sell_price": 150,
		"network_market_sell_confirm": 1, "network_market_sell_slots": [],
		"network_market_progress": _progress([]),
		"network_market_attr": 2, "network_market_kind_rows": [],		"network_market_kind_selected": 0, "network_market_kind_scroll": 0,
		"network_market_rows": [], "network_market_row_selected": 0,
		"network_market_page_index": 1, "network_market_page_count": 1,
		"network_market_sort": 2, "network_market_mine_rows": [],
		"network_market_mine_selected": 0, "network_market_mine_page_index": 1,
		"network_market_mine_page_count": 1}
	var scenes := [
		"res://game/prime/pages/market_view/market_view.tscn",
		"res://game/prime/pages/market_sell_list/market_sell_list.tscn",
		"res://game/prime/pages/market_buy_list/market_buy_list.tscn",
		"res://game/prime/pages/market_buy_kind/market_buy_kind.tscn",
		"res://game/prime/pages/market_sell_item/market_sell_item.tscn",
		"res://game/prime/pages/market_buy_attr/market_buy_attr.tscn",
	]
	var scene_pages := [0, 5, 4, 3, 1, 2]
	for index in range(scenes.size()):
		var page: Node = load(scenes[index]).instantiate()
		add_child_autofree(page)
		assert_true(bool(page.configure(AssetCatalog)), "页面装资源：%s" % scenes[index])
		paint["network_market_page"] = scene_pages[index]
		page.present(paint)
		assert_true(bool(page.visible), "页面在 state 4 呈现：%s" % scenes[index])
		if index < 4:
			var body_clip: Control = page._body_clip
			var clip: Control = body_clip.get_parent().get_parent()
			var body: Control = body_clip.get_node("Body")
			var original_size := body.size
			for state in [2, -2]:
				paint.window_state = state
				paint.window_geometry_phase = 2.5
				page.present(paint)
				var frame: Control = page.get_node("Frame")
				assert_true(clip.clip_contents)
				assert_almost_eq(clip.get_global_rect().end.y,
					frame.window_rect().end.y + frame.get_node("Bounds/Body").offset_bottom, 0.01)
				assert_eq(body.size, original_size, "正文尺寸在开合时不应改变")
				assert_true(frame.is_ancestor_of(body_clip), "正文属于通用窗口")
			paint.window_state = 4
			paint.window_geometry_phase = 4.0
		await _close_page(page)


## 六个窗口与槽位按原生的尺寸／居中位置摆放（属性页与出售页高 214，其余 212）。
func test_pages_use_the_native_window_rects() -> void:
	assert_eq(MenuView.geometry().panel, Rect2i(86, 16, 228, 208), "菜单 228×208")
	assert_eq(SellItemView.geometry().panel, Rect2i(86, 13, 228, 214), "出售页 228×214")
	assert_eq(BuyAttrView.geometry().panel, Rect2i(86, 13, 228, 214), "属性页 228×214")
	assert_eq(BuyKindView.geometry().panel, Rect2i(86, 14, 228, 212), "种类页 228×212")
	assert_eq(BuyListView.geometry().panel, Rect2i(86, 14, 228, 212), "购买列表 228×212")
	assert_eq(SellListView.geometry().panel, Rect2i(86, 14, 228, 212), "出售列表 228×212")
	assert_eq(SellItemView.geometry().slots.size(), 6, "出售选择每屏 6 格")
	assert_eq(BuyAttrView.geometry().cells.size(), 6, "属性 6 格")
	assert_eq(BuyKindView.geometry().rows.size(), 5, "种类每屏 5 行")
	assert_eq(BuyListView.geometry().rows.size(), 5, "购买列表每屏 5 行")
	assert_eq(SellListView.geometry().rows.size(), 6, "出售列表每屏 6 行")
	assert_eq(BuyKindView.geometry().rows[0], Rect2i(99, 49, 189, 29), "种类行 189×29 @ (99,49)")
	assert_eq(BuyListView.geometry().rows[0], Rect2i(99, 62, 189, 23), "购买行 189×23 @ (99,62)")
	assert_eq(SellListView.geometry().rows[0], Rect2i(99, 39, 189, 23), "出售行 189×23 @ (99,39)")
	assert_eq(SellItemView.geometry().slots[0], Rect2i(98, 40, 30, 30), "首格 30×30 @ (98,40)")
	assert_eq(BuyAttrView.geometry().cells[0], Rect2i(96, 61, 33, 125), "属性格 33×125 @ (96,61)")
