extends RefCounted
## 网络各页的请求与状态机。

const C = preload("res://game/prime/data/runtime_constants/runtime_constants.gd")
const UI = preload("res://game/prime/ui/layout/layout.gd")
const View = preload("res://game/prime/network/network_view/network_view.gd")
const IslandRuntime = preload("res://game/prime/network/island_runtime/island_runtime.gd")
const MarketRuntime = preload("res://game/prime/network/market_runtime/market_runtime.gd")
const MarketTransactionRuntime = preload("res://game/prime/network/market_transaction_runtime/market_transaction_runtime.gd")
const MailRuntime = preload("res://game/prime/network/mail_runtime/mail_runtime.gd")

var network_selected := 0
var network_slot_page := false
var network_menu_open := false
var network_detail := false
var network_request_pending := false
var network_entry_request := false
var network_server_time_delta_seconds := 0
var network_result := {}
var network_detail_action := {}
var network_action_confirming := false
var network_mail_open := false
var network_mail_selected := 0
var mail_runtime := MailRuntime.new()

## 战斗区经通用结果路径回包的操作；成功码见 `tools/service/service_battle.py`
## （加好友 201，其余 200）。
const BATTLE_OPERATIONS: Array[String] = ["battle-records", "battle-quick", "battle-ranked",
	"battle-friendly", "battle-challenge", "battle-ranking", "battle-log", "battle-target",
	"battle-friend-add", "battle-friend-delete"]
var _after_window_close := Callable()


## 保留旧页面直到其通用窗口播放器完成收框，再提交切页或请求。
func _switch_after_close(context: RefCounted, action: Callable) -> void:
	_after_window_close = action
	context.window_state = UI.WINDOW_PHASE.CLOSING_BODY
	context._clear_input()


## 子页只提交一次待切换操作；旧窗口的 AnimationPlayer 是唯一的收窗时钟。
func switch_after_close(context: RefCounted, action: Callable) -> void:
	if _after_window_close.is_valid():
		push_error("A network window transition is already pending.")
		return
	if context.scene != C.NETWORK or context.window_state in \
			[UI.WINDOW_PHASE.HIDDEN, UI.WINDOW_PHASE.CLOSED]:
		action.call()
		return
	_switch_after_close(context, action)


func transition_pending() -> bool:
	return _after_window_close.is_valid()


func _leave_mail(context: RefCounted) -> void:
	network_mail_open = false
	network_selected = 3
	context.window_state = UI.WINDOW_PHASE.BAR_FADED
	context._clear_input()


func complete_network_request(context: RefCounted, operation: String, status: int, payload: Dictionary) -> Error:
	if context.scene != C.NETWORK or not network_request_pending:
		push_error("Service response arrived outside a pending network action.")
		return ERR_INVALID_DATA
	if operation == "market-buy" and network_detail and status >= 400 and status < 500 and status != 401 and \
			not MarketTransactionRuntime.is_business_rejection(operation, status, payload):
		push_error("市场响应无效：%s HTTP %d %s" % [operation, status, payload])
		return ERR_INVALID_DATA
	if operation == "market-buy" and network_detail and \
			(status < 200 or (status >= 300 and status < 400) or status == 401 or status >= 500):
		push_error("市场请求失败：%s HTTP %d %s" % [operation, status, payload])
		return ERR_CANT_CONNECT
	if MarketRuntime.handles(operation) and not (network_detail and operation == "market-buy"):
		var error: Error = context.market_runtime.complete(context, operation, status, payload)
		if error != OK:
			return error
		network_detail = false
		network_result = {}
		context._clear_input()
		return OK
	if IslandRuntime.handles(operation):
		var error: Error = context.island_runtime.complete(context, operation, status, payload)
		if error != OK:
			return error
		network_detail = false
		network_result = {}
		context._clear_input()
		return OK
	if operation in ["mail-list", "mail-present", "mail-send", "mail-claim", "mail-delete"]:
		var error: Error = mail_runtime.complete(context, operation, status, payload)
		if error != OK:
			return error
		context._clear_input()
		return OK
	if network_entry_request:
		if status != 200:
			push_error("网络入口请求失败：%s HTTP %d %s" % [operation, status, payload])
			return ERR_CANT_CONNECT
		if not payload.get("server_time") is int and not payload.get("server_time") is float:
			push_error("服务器时间响应无效。")
			return ERR_INVALID_DATA
		var timestamp: float = float(payload.server_time)
		if not is_finite(timestamp) or timestamp <= 0 or timestamp > 2147483647 or timestamp != floor(timestamp):
			push_error("服务器时间响应无效。")
			return ERR_INVALID_DATA
		network_request_pending = false
		network_entry_request = false
		network_server_time_delta_seconds = int(timestamp) - int(Time.get_unix_time_from_system())
		network_menu_open = true
		network_slot_page = false
		network_detail = false
		network_selected = 0
		network_result.clear()
		context.window_state = 1
		context._clear_input()
		return OK
	if operation in BATTLE_OPERATIONS:
		return _complete_battle(context, operation, status, payload)
	if not _is_result_response(operation, status, payload):
		push_error("网络请求失败：%s HTTP %d %s" % [operation, status, payload])
		return ERR_CANT_CONNECT
	network_request_pending = false
	show_result(context, {"operation": operation, "status": status, "payload": payload})
	return OK


## 通用结果窗只收 2xx 结果与服务端定义的业务拒绝：领取不存在的邮件（`service_mail.py`
## 404 mail_missing）、详情购买的市场拒绝（与交易页共用 MarketTransactionRuntime 的逐操作白名单）；
## 未接入操作（状态 0）与其余错误码都是技术错误，由调用方原生报错。
static func _is_result_response(operation: String, status: int, payload: Dictionary) -> bool:
	if status >= 200 and status < 300:
		return true
	if operation == "market-buy":
		return MarketTransactionRuntime.is_business_rejection(operation, status, payload)
	return operation == "claim-mail" and status == 404 and \
		str(payload.get("error", "")) == "mail_missing"


## 战斗区回包：服务端定义的业务拒绝照常进结果窗；其余非成功码与形状无效的成功回包都是
## 技术错误——原生报错并停在原状态，不开结果窗、不结束待发请求。
func _complete_battle(context: RefCounted, operation: String, status: int,
		payload: Dictionary) -> Error:
	if _is_battle_rejection(operation, status, payload):
		network_request_pending = false
		show_result(context, {"operation": operation, "status": status, "payload": payload})
		return OK
	if not _is_battle_success(operation, status):
		push_error("对战请求失败：%s HTTP %d %s" % [operation, status, payload])
		return ERR_CANT_CONNECT
	if operation == "battle-records":
		network_request_pending = false
		if context.network_battle_zone:
			context.battle_zone_runtime.refresh_records(context, payload)
		else:
			context.battle_zone_runtime.open(context, payload)
	elif not context.battle_zone_runtime.complete(context, operation, payload):
		push_error("对战响应无效：%s HTTP %d %s" % [operation, status, payload])
		return ERR_INVALID_DATA
	network_detail = false
	network_result.clear()
	context._clear_input()
	return OK


## 业务拒绝只认 `service_battle.py` 抛出的错误码：好友不存在／已在列表／满 10 人，
## 以及对手未登记队伍；其余 4xx 都是请求或协议错误。
static func _is_battle_rejection(operation: String, status: int, payload: Dictionary) -> bool:
	var error: String = str(payload.get("error", ""))
	if operation == "battle-friend-add":
		return (status == 404 and error == "friend_missing") or \
			(status == 409 and error in ["friend_exists", "friend_limit"])
	if operation == "battle-friend-delete":
		return status == 404 and error == "friend_missing"
	if operation == "battle-target":
		return status == 404 and error == "battle_team_missing"
	return false


static func _is_battle_success(operation: String, status: int) -> bool:
	if operation in ["battle-friend-add", "battle-friend-delete"]:
		return status in [200, 201]
	return status == 200


func show_result(context: RefCounted, result: Dictionary, before_show := Callable()) -> void:
	switch_after_close(context, _show_result.bind(context, result, before_show))


func _show_result(context: RefCounted, result: Dictionary, before_show: Callable) -> void:
	if before_show.is_valid():
		before_show.call()
	network_detail = true
	network_result = result
	network_detail_action = _network_action_for_result(str(result.get("operation", "")),
		result.get("payload", {}))
	network_action_confirming = false
	context.window_state = UI.WINDOW_PHASE.BAR_FADED
	context._clear_input()


func _network_action_for_result(operation: String, payload: Dictionary) -> Dictionary:
	if operation == "mail":
		var messages: Variant = payload.get("messages", [])
		if not messages is Array:
			return {}
		for message in messages:
			if message is Dictionary and not message.get("claimed", false) and \
					message.get("id") is String:
				return {"kind": "claim-mail", "id": message.id}
	elif operation == "market":
		var listings: Variant = payload.get("listings", [])
		if not listings is Array:
			return {}
		for listing in listings:
			if not listing is Dictionary or listing.get("status") != "active" or \
					not listing.get("id") is String:
				continue
			var raw_price: Variant = listing.get("price")
			var price := -1
			if raw_price is int:
				price = raw_price
			elif raw_price is float and is_finite(raw_price) and floor(raw_price) == raw_price \
					and raw_price <= 1_000_000:
				price = int(raw_price)
			if price > 0:
				return {"kind": "market-buy", "id": listing.id,
					"seller": str(listing.get("seller", "")), "price": price}
	return {}


## 页面结果与全局超时确认共用同一收尾，确认后不再露出第二个入口错误框。
func dismiss_result(context: RefCounted) -> void:
	switch_after_close(context, _dismiss_result.bind(context))


func _dismiss_result(context: RefCounted) -> void:
	if network_result.get("entry_error", false):
		network_slot_page = false
	network_detail = false
	network_result.clear()
	network_detail_action.clear()
	network_action_confirming = false
	context.window_state = UI.WINDOW_PHASE.BAR_FADED
	context._clear_input()


func _dispatch_network_key(context: RefCounted, key: int, after_close := false) -> void:
	if _after_window_close.is_valid():
		return
	if context.battle_zone_runtime.modal_id != 0:
		if context.modal_state != 0:
			context.battle_zone_runtime.dispatch_modal(context, key)
			return
		context.battle_zone_runtime.modal_id = 0
		context.modal_selection = 0
	# 未知岛的进岛／加喜欢／删喜欢确认框走 Prime 统一模态：开着时整页只认它。
	# 负相位仍是通用 Box2 的关闭动画；保留正文与输入归属直到播放器到 −4、run 收尾。
	# 只有相位已归零的残留标识可以清理，不能让按键中止播放器或提前操作底层页面。
	if context.island_runtime.modal_id != 0:
		if context.modal_state != 0:
			context.island_runtime.dispatch_modal(context, key)
			return
		context.island_runtime.modal_id = 0
		context.modal_selection = 0
	# 精灵市场的确认框（296／299／300）走同一扇模态，开着时整页只认它。
	if context.market_runtime.modal_id != 0:
		if context.modal_state != 0:
			context.market_runtime.dispatch_modal(context, key)
			return
		context.market_runtime.modal_id = 0
		context.modal_selection = 0
	if mail_runtime.modal_action != mail_runtime.ModalAction.NONE:
		mail_runtime.dispatch_modal(context, key)
		return
	if network_request_pending:
		return
	if not after_close and context.window_state > 0 and not network_detail \
			and not context.network_battle_zone and not context.island_runtime.is_open() \
			and not context.market_runtime.is_open() and not network_mail_open:
		var switching := false
		if not network_menu_open:
			switching = (not network_slot_page and key == TouchCode.Key.OK) or \
				(network_slot_page and (key == TouchCode.Key.BACK or \
				(key == TouchCode.Key.OK and context.save_slots[context.save_slot_selected])))
		else:
			switching = key in [TouchCode.Key.BACK, TouchCode.Key.OK]
		if switching:
			_switch_after_close(context, _dispatch_network_key.bind(context, key, true))
			return
	if network_detail:
		if context.window_state != UI.WINDOW_PHASE.STABLE:
			return
		if network_result.get("entry_error", false):
			if key in [TouchCode.Key.OK, TouchCode.Key.BACK]:
				dismiss_result(context)
			return
		if key == TouchCode.Key.BACK:
			dismiss_result(context)
		elif key == TouchCode.Key.OK:
			if network_detail_action.is_empty():
				dismiss_result(context)
			elif network_detail_action.kind == "market-buy" and not network_action_confirming:
				network_action_confirming = true
			else:
				switch_after_close(context, _submit_detail_action.bind(context,
					network_detail_action.duplicate(true)))
			context._clear_input()
		return
	if context.network_battle_zone:
		if context.window_state == UI.WINDOW_PHASE.STABLE:
			context.battle_zone_runtime.dispatch(context, key)
		return
	if context.island_runtime.is_open():
		if context.window_state == UI.WINDOW_PHASE.STABLE:
			context.island_runtime.dispatch(context, key)
		return
	if context.market_runtime.is_open():
		if context.window_state == 4:
			context.market_runtime.dispatch(context, key)
		return
	if network_mail_open:
		if context.window_state != 4:
			return
		if not mail_runtime.dispatch(context, key):
			switch_after_close(context, _leave_mail.bind(context))
		network_mail_selected = mail_runtime.selected
		return
	if not network_menu_open:
		if network_slot_page:
			if key == TouchCode.Key.BACK:
				network_slot_page = false
				context.window_state = 1
				network_selected = 0
				context._clear_input()
			elif key in [TouchCode.Pad.UP, TouchCode.Pad.DOWN]:
				context.save_slot_selected = 1 - context.save_slot_selected
			elif key == TouchCode.Key.OK and context.save_slots[context.save_slot_selected]:
				network_request_pending = true
				network_entry_request = true
				network_slot_page = false
				context.window_state = 1
				context._pending_effects.append({"kind": "service-request",
					"action": "network-time", "slot": context.save_slot_selected})
				context._clear_input()
			return
		if key == TouchCode.Key.BACK:
			if context.window_state > 0:
				context.window_state = -1
		elif key == TouchCode.Key.OK:
			network_slot_page = true
			context.window_state = 1
			network_selected = 0
			context._clear_input()
		return
	if key == TouchCode.Key.BACK:
		if context.window_state > 0:
			network_menu_open = false
			network_slot_page = false
			network_selected = 0
			context.window_state = 1
			context._clear_input()
	elif key in [TouchCode.Pad.UP, TouchCode.Pad.DOWN]:
		var step := 1
		if key == TouchCode.Pad.UP:
			step = 3
		network_selected = posmod(network_selected + step, 4)
	elif key == TouchCode.Key.OK:
		if network_selected == 1:
			context.market_runtime.open_market(context)
			context.window_state = 1
			context._clear_input()
			return
		if network_selected == 3:
			network_mail_open = true
			network_mail_selected = 0
			mail_runtime.open()
			context.window_state = 1
			context._clear_input()
			return
		context.window_state = UI.WINDOW_PHASE.HIDDEN
		network_request_pending = true
		context._pending_effects.append({"kind": "service-request",
			"action": ["battle-records", "market", "island-entry", "mail"][network_selected],
			"slot": context.save_slot_selected})
		context._clear_input()


## 详情的最终确认也走旧窗口收完后的提交；快回包不能在关闭途中切换正文或打开警告。
func _submit_detail_action(context: RefCounted, action: Dictionary) -> void:
	network_request_pending = true
	context._pending_effects.append({"kind": "service-detail-action", "action": action})
	context._clear_input()


func paint_page(context: RefCounted, paint: Dictionary) -> void:
	paint.merge({"notice": context._notices[context.scene], "window_state": context.window_state,
		"modal_state": context.modal_state, "modal_selection": context.modal_selection,
		"network_selected": network_selected, "save_slot_selected": context.save_slot_selected,
		"network_detail": network_detail,
		"network_slot_page": network_slot_page,
		"network_menu_open": network_menu_open,
		"network_request_pending": network_request_pending,
		"network_entry_request": network_entry_request,
		"network_mail_open": network_mail_open,
		"network_mail_selected": network_mail_selected,
		"network_result": network_result.duplicate(true),
		"network_detail_action": network_detail_action.duplicate(true),
		"network_action_confirming": network_action_confirming})
	context.battle_zone_runtime.paint_page(paint)
	context.island_runtime.paint_page(paint)
	context.market_runtime.paint_page(paint)
	mail_runtime.paint(context, paint)
	paint.regions = View.network_regions(paint)


func run(context: RefCounted) -> void:
	if _after_window_close.is_valid():
		if context.scene != C.NETWORK:
			_after_window_close = Callable()
		elif context.window_state == UI.WINDOW_PHASE.CLOSED:
			var action := _after_window_close
			_after_window_close = Callable()
			action.call()
		return
	context.battle_zone_runtime.run(context)
	context.island_runtime.run(context)
	context.market_runtime.run(context)
	mail_runtime.run(context)
	# 请求在旧窗收完后开始；等待回包时 CLOSED 不代表离开网络页。
	if context.scene == C.NETWORK and context.window_state == -4 and not network_request_pending:
		context._return_to_title(4)
