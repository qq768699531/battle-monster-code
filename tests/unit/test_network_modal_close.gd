extends "res://tests/unit/gut_case.gd"
## 用实际组合确认框及其 AnimationPlayer 验证网络确认的关闭、输入隔离与后续动作时序。

const Context = preload("res://tests/unit/prime_presented_context.gd")


func _open_modal(context: RefCounted, family: String) -> void:
	context.scene = Context.NETWORK
	context._notices[Context.NETWORK] = context.view.notice_resource(Context.NETWORK)
	context.network_menu_open = true
	context.window_state = 4
	match family:
		"market":
			context.market_read_progress = func() -> Dictionary:
				return {"monsters": [], "monsterCapacity": 100}
			var market: RefCounted = context.market_runtime
			market._ask(context, Msg.Id.MARKET_CANCEL_CONFIRM, market.Confirm.CANCEL,
				"aaaaaaaaaaaaaaaa", 0)
		"island":
			var island: RefCounted = context.island_runtime
			island._ask(context, Msg.Id.ISLAND_FAVORITE_CONFIRM, island.Action.FAVORITE_ADD,
				"01123456789")
		"friend":
			context.battle_zone_runtime._ask_friend(context, "battle-friend-add", "other")
		"mail":
			var mail: RefCounted = context.network_runtime.mail_runtime
			mail.entries = [{"id": "aaaaaaaaaaaaaaaa", "gift": {"kind": "money", "amount": 1}}]
			mail._open_modal(context, mail.ModalAction.CLAIM)
	context.advance_phases(0.2)
	context._pending_effects.clear()


func test_network_confirmations_keep_the_close_animation_and_defer_requests() -> void:
	for family in ["market", "island", "friend", "mail"]:
		var context: RefCounted = Context.new()
		_open_modal(context, family)
		context.network_runtime._dispatch_network_key(context, TouchCode.Key.OK)
		assert_true(context._pending_effects.is_empty(), family + ": 收完前不能发请求")
		context.advance_phases(0.02)
		var phase := int(context.modal_state)
		for key in [TouchCode.Key.OK, TouchCode.Key.BACK, TouchCode.Pad.DOWN]:
			context.network_runtime._dispatch_network_key(context, key)
		context.network_runtime.run(context)
		assert_eq(int(context.modal_state), phase, family + ": 关闭中按键不能清零相位")
		assert_true(context.view._dialogs.modal.visible, family + ": 仍显示组合确认框")
		assert_true(context._pending_effects.is_empty(), family + ": 动画中不能发请求")
		context.advance_phases(0.2)
		assert_eq(int(context.modal_state), -4, family + ": 通用播放器完成关闭")
		context.network_runtime.run(context)
		context.network_runtime.run(context)
		assert_eq(context._pending_effects.size(), 1, family + ": 关闭后只发一次请求")
		context.close_modal_phase()
		context.present_view()
		assert_false(context.view._dialogs.modal.visible)


func test_rejection_and_back_close_without_request_or_underlying_input() -> void:
	for family in ["market", "island", "friend", "mail"]:
		for key in [TouchCode.Key.OK, TouchCode.Key.BACK]:
			var context: RefCounted = Context.new()
			_open_modal(context, family)
			context.modal_selection = 1
			context.network_runtime._dispatch_network_key(context, key)
			context.advance_phases(0.02)
			context.network_runtime._dispatch_network_key(context, TouchCode.Pad.DOWN)
			assert_true(context.modal_state < 0, family + ": 否/BACK 也播关闭")
			assert_eq(context.network_selected, 0, family + ": 底层菜单不能移动")
			context.advance_phases(0.2)
			context.network_runtime.run(context)
			context.close_modal_phase()
			assert_eq(int(context.modal_state), 0)
			assert_true(context._pending_effects.is_empty(), family + ": 拒绝不请求")


func test_full_market_bag_notice_waits_until_confirmation_closes() -> void:
	var context: RefCounted = Context.new()
	_open_modal(context, "market")
	context.market_read_progress = func() -> Dictionary:
		return {"monsters": [{}], "monsterCapacity": 1}
	context.network_runtime._dispatch_network_key(context, TouchCode.Key.OK)
	context.advance_phases(0.02)
	context.network_runtime.run(context)
	assert_true(context.market_runtime.notices.is_empty(), "关闭前不能覆盖成容量提示")
	context.advance_phases(0.2)
	context.network_runtime.run(context)
	assert_eq(context.market_runtime.notices, [Msg.Id.MARKET_BALL_FULL])
	assert_true(context._pending_effects.is_empty())


func _detail_context() -> RefCounted:
	var context: RefCounted = Context.new()
	context.scene = Context.NETWORK
	context._notices[Context.NETWORK] = context.view.notice_resource(Context.NETWORK)
	context.network_runtime.show_result(context, {"operation": "market", "status": 200,
		"payload": {"listings": [{"id": "aaaaaaaaaaaaaaaa", "status": "active", "price": 25}]}})
	context.advance_phases(0.2)
	return context


func test_detail_final_purchase_waits_for_the_shared_window_close() -> void:
	var context := _detail_context()
	var network: RefCounted = context.network_runtime
	network._dispatch_network_key(context, TouchCode.Key.OK)
	assert_true(network.network_action_confirming, "第一次 OK 只进入最终确认")
	assert_true(context._pending_effects.is_empty())
	network._dispatch_network_key(context, TouchCode.Key.OK)
	assert_eq(int(context.window_state), -1)
	assert_false(context.network_request_pending, "旧详情收完前不请求")
	context.advance_phases(0.02)
	network._dispatch_network_key(context, TouchCode.Key.OK)
	network.run(context)
	assert_true(context._pending_effects.is_empty(), "关闭期间不能重复或提前提交")
	context.advance_phases(0.2)
	network.run(context)
	network.run(context)
	assert_eq(context._pending_effects.size(), 1)
	assert_eq(context._pending_effects[0].action, {"kind": "market-buy",
		"id": "aaaaaaaaaaaaaaaa", "seller": "", "price": 25})
	network.complete_network_request(context, "market-buy", 200, {"message": "已购买"})
	assert_eq(int(context.window_state), 1, "快回包也只在旧窗收完后打开结果")
	assert_true(network.network_detail)


func test_detail_back_closes_without_submitting_purchase() -> void:
	var context := _detail_context()
	var network: RefCounted = context.network_runtime
	network._dispatch_network_key(context, TouchCode.Key.OK)
	network._dispatch_network_key(context, TouchCode.Key.BACK)
	context.advance_phases(0.02)
	network._dispatch_network_key(context, TouchCode.Key.OK)
	assert_true(network.network_detail, "关闭期间仍保留详情正文")
	context.advance_phases(0.2)
	network.run(context)
	assert_false(network.network_detail)
	assert_true(context._pending_effects.is_empty(), "放弃最终确认不请求购买")
