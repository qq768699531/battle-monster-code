extends "res://tests/unit/gut_case.gd"

const Entry = preload("res://game/prime/entry/entry.gd")
const Prime = preload("res://game/prime/title/prime_title_runtime/prime_title_runtime.gd")
const NetworkMessage = preload("res://game/prime/network/network_message/network_message.tscn")
const Client = preload("res://game/field/network/service_client/service_client.gd")
const Notice = preload("res://game/prime/network/notice_view/notice_view.tscn")
const BusyScene = preload("res://engine/ui/busy_overlay/busy_overlay.tscn")
const BusyView = preload("res://engine/ui/busy_overlay/busy_overlay.gd")
const MainScene = preload("res://main.tscn")
const TouchScene = preload("res://game/field/runtime/touch_controls/touch_controls.tscn")
const BattleView = preload("res://game/battle/presentation/battle_view/battle_view.gd")

var BusyOverlay: BusyView


class TimeoutEntry extends Entry:
	func _present_state(_paint: Dictionary) -> void:
		pass


class VisualEntry extends Entry:
	func _ready() -> void:
		set_process(false)
		set_process_input(false)


class ChainedRequestEntry extends TimeoutEntry:
	var next_request: HTTPRequest

	func _apply_effects(effects: Array) -> void:
		for effect: Dictionary in effects:
			if effect.get("kind") == "service-request":
				_pending_service_action = effect
				next_request = HTTPRequest.new()
				_service_client.add_child(next_request)
				_service_client._requests[next_request.get_instance_id()] = effect.action
				_service_client._sync_busy()


func before_each() -> void:
	super()
	BusyOverlay = BusyScene.instantiate()
	add_child_autofree(BusyOverlay)


func _settle_busy() -> void:
	for index in range(5):
		BusyOverlay._box.window.advance_transition(1.0)
		await get_tree().process_frame


func _click_gui(point: Vector2) -> void:
	for down: bool in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = down
		event.position = point
		event.global_position = point
		get_tree().root.push_input(event, true)
		await get_tree().process_frame


func test_quick_battle_keeps_one_prompt_across_both_requests() -> void:
	var entry := ChainedRequestEntry.new()
	entry._busy_overlay = BusyOverlay
	entry._runtime = Prime.new()
	entry._runtime.scene = Prime.NETWORK
	var notice := Notice.instantiate()
	add_child_autofree(notice)
	assert_true(notice.configure(AssetCatalog))
	entry._runtime.set_notice(Prime.NETWORK, notice.notice_resource(Prime.NETWORK))
	entry._runtime.battle_zone_runtime.open(entry._runtime, {})
	entry._runtime.window_state = 4
	entry._runtime.battle_zone_runtime.dispatch(entry._runtime, TouchCode.Key.OK)
	assert_false(entry._runtime.network_request_pending, "战斗区域收窗完成前不发请求")
	entry._runtime.window_state = -4
	entry._runtime.network_runtime.run(entry._runtime)
	assert_true(entry._runtime.network_request_pending)
	var client := Client.new()
	add_child_autofree(client)
	entry._service_client = client
	client.busy_changed.connect(entry._on_network_busy_changed)
	client.response_received.connect(entry._on_service_response)
	var busy_changes: Array[bool] = []
	client.busy_changed.connect(func(active: bool) -> void: busy_changes.append(active))
	entry._apply_effects(entry._runtime.take_pending_effects())
	var initial_request := entry.next_request
	client._on_request_completed(HTTPRequest.RESULT_SUCCESS, 200, PackedStringArray(),
		JSON.stringify({"entries": [{"username": "rival"}]}).to_utf8_buffer(), initial_request)
	assert_eq(busy_changes, [true], "对手请求接续时等待窗不能收起重开")
	assert_true(BusyOverlay.is_busy())
	assert_eq(entry._pending_service_action.action, "battle-target")
	assert_true(entry._runtime._pending_effects.is_empty(), "后续请求不能在下一帧重复发送")
	var own := {"username": "self", "display_name": "Self", "rank": 1,
		"wins": 0, "losses": 0, "team": []}
	var rival := {"username": "rival", "display_name": "Rival", "rank": 2,
		"wins": 0, "losses": 0, "team": []}
	client._on_request_completed(HTTPRequest.RESULT_SUCCESS, 200, PackedStringArray(),
		JSON.stringify({"username": "rival", "team": [], "own": own, "opponent": rival}).to_utf8_buffer(),
		entry.next_request)
	assert_eq(busy_changes, [true, false])
	assert_eq(entry._runtime.battle_zone_runtime.page, entry._runtime.battle_zone_runtime.Page.TARGET)
	assert_eq(entry._runtime.window_state, 1, "回包直接打开目标页面")
	assert_false(BusyOverlay.is_busy())
	await _settle_busy()
	entry.free()


func test_market_and_island_transitions_keep_the_network_prompt() -> void:
	var notice := Notice.instantiate()
	add_child_autofree(notice)
	assert_true(notice.configure(AssetCatalog))
	for operation in ["market-mine", "island-logs"]:
		var entry := TimeoutEntry.new()
		entry._busy_overlay = BusyOverlay
		entry._runtime = Prime.new()
		entry._runtime.scene = Prime.NETWORK
		entry._runtime.set_notice(Prime.NETWORK, notice.notice_resource(Prime.NETWORK))
		entry._runtime.window_state = 4
		entry._runtime.network_request_pending = true
		entry._runtime.market_runtime.open = operation == "market-mine"
		entry._runtime.island_runtime.open = operation == "island-logs"
		entry._pending_service_action = {"action": operation, "slot": 0}
		entry._on_network_busy_changed(true)
		var payload := {"logs": []}
		if operation == "market-mine":
			payload = {"total": 0, "page": 1, "limit": 6, "listings": []}
		entry._on_service_response(operation, 200, payload)
		entry._on_network_busy_changed(false)
		assert_true(BusyOverlay.is_busy(), "%s 收窗期间提示仍显示" % operation)
		entry._on_network_busy_changed(true)
		entry._runtime.window_state = -4
		entry._runtime.network_runtime.run(entry._runtime)
		entry._finish_network_transition()
		assert_true(BusyOverlay.is_busy(), "新请求仍在途时不能结束提示")
		entry._on_network_busy_changed(false)
		assert_false(BusyOverlay.is_busy())
		await _settle_busy()
		entry.free()


func test_overlapping_tasks_keep_overlay_until_last_completion() -> void:
	var first := BusyOverlay.begin_task("连接中...")
	await get_tree().process_frame
	await get_tree().process_frame
	assert_true(UiWindows.any_open(), "等待窗复用引擎窗口栈与背景")
	var second := BusyOverlay.begin_task("保存中...")
	assert_eq(BusyOverlay.message_text(), "保存中...")
	BusyOverlay.end_task(second)
	assert_true(BusyOverlay.is_busy())
	assert_eq(BusyOverlay.message_text(), "连接中...")
	BusyOverlay.end_task(first)
	assert_false(BusyOverlay.is_busy())
	await _settle_busy()
	assert_false(UiWindows.any_open(), "全部任务结束后不遗留阻塞窗口")


func test_busy_blocks_prime_keys_and_restores_focus() -> void:
	var button := Button.new()
	add_child_autofree(button)
	button.grab_focus()
	var entry := Entry.new()
	entry._busy_overlay = BusyOverlay
	entry._runtime = Prime.new()
	var task := BusyOverlay.begin_task("连接中...")
	var event := InputEventKey.new()
	event.physical_keycode = KEY_ENTER
	event.pressed = true
	assert_null(get_viewport().gui_get_focus_owner())
	assert_true(entry._handle_prime_key_event(event))
	assert_eq(entry._runtime._held_key, 0)
	BusyOverlay.end_task(task)
	await _settle_busy()
	assert_eq(get_viewport().gui_get_focus_owner(), button)
	entry.free()


func test_busy_modal_keeps_touch_visible_and_blocks_underlying_gui() -> void:
	var entry: Node2D = MainScene.instantiate()
	entry.set_script(VisualEntry)
	add_child_autofree(entry)
	entry._title.hide()
	entry._background.hide()
	BusyOverlay = entry._busy_overlay
	var backdrop := ColorRect.new()
	backdrop.size = Vector2(400, 240)
	backdrop.color = Color(0.3, 0.6, 0.7)
	entry._dynamic_content.add_child(backdrop)
	var underneath := Button.new()
	underneath.size = Vector2(400, 240)
	var underlying_clicks: Array[bool] = []
	underneath.pressed.connect(func() -> void: underlying_clicks.append(true))
	entry._dynamic_content.add_child(underneath)
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var base := get_viewport().get_texture().get_image()
	var touch: Node2D = TouchScene.instantiate()
	entry._dynamic_content.add_child(touch)
	touch.present(BattleView.TouchStyle.SELECT, 0)
	var touch_keys: Array[int] = []
	touch.key_pressed.connect(func(key: int) -> void: touch_keys.append(key))
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var controls := get_viewport().get_texture().get_image()
	var task := BusyOverlay.begin_task("连接中")
	await _settle_busy()
	await RenderingServer.frame_post_draw
	var busy := get_viewport().get_texture().get_image()
	assert_gt(_image_difference(base, controls, Rect2i(340, 170, 40, 40)), 20,
		"验证前操作按钮必须绘制")
	var untouched := 0
	for y in range(170, 210):
		for x in range(340, 380):
			var source := base.get_pixel(x, y)
			var control := controls.get_pixel(x, y)
			var over := busy.get_pixel(x, y)
			if control.r > source.r + 0.1 and over.r > control.r * 0.5 + 0.05:
				untouched += 1
	assert_gt(untouched, 20, "等待遮罩不能压暗操作按钮")
	await _click_gui(Vector2(360, 190))
	assert_true(touch_keys.is_empty(), "等待期间操作按钮不能触发底层动作")
	BusyOverlay.end_task(task, "连接失败")
	await _settle_busy()
	await _click_gui(Vector2(360, 190))
	assert_true(touch_keys.is_empty(), "确认期间操作按钮不能触发底层动作")
	var confirm: Button = BusyOverlay._box._confirm
	var point := confirm.get_global_rect().get_center()
	await _click_gui(point)
	await _settle_busy()
	assert_false(BusyOverlay.is_active(), "真实点击必须关闭确认框")
	assert_true(underlying_clicks.is_empty(), "确认点击不能穿透到下层")


func test_network_activity_uses_one_global_prompt_and_keeps_errors_on_page() -> void:
	var entry := Entry.new()
	entry._busy_overlay = BusyOverlay
	entry._runtime = Prime.new()
	entry._on_network_busy_changed(true)
	assert_true(BusyOverlay.is_busy())
	assert_eq(BusyOverlay.message_text(),
		AssetCatalog.text_message(Msg.SOURCE, Msg.Id.NETWORK_CONNECTING))
	var message := NetworkMessage.instantiate()
	add_child_autofree(message)
	assert_false(message._box.window.window_open(), "未显示时不占用窗口名额")
	var paint := {"scene": Prime.NETWORK, "window_state": 4,
		"network_entry_request": true, "network_request_pending": true}
	message.present(paint)
	assert_false(message.visible, "页面不重复绘制等待框")
	entry._on_network_busy_changed(false)
	assert_false(BusyOverlay.is_busy())
	await _settle_busy()
	paint.network_request_pending = false
	paint.network_result = {"entry_error": true, "payload": {"message": "连接失败"}}
	message.present(paint)
	assert_true(message.visible, "等待结束后的错误仍可确认")
	entry.free()


func test_timeout_requires_confirmation_and_dismisses_the_underlying_error() -> void:
	var entry := TimeoutEntry.new()
	entry._busy_overlay = BusyOverlay
	entry._runtime = Prime.new()
	var notice := Notice.instantiate()
	add_child_autofree(notice)
	assert_true(notice.configure(AssetCatalog))
	entry._runtime.set_notice(Prime.NETWORK, notice.notice_resource(Prime.NETWORK))
	entry._runtime.scene = Prime.NETWORK
	entry._runtime.network_request_pending = true
	entry._runtime.network_entry_request = true
	var client := Client.new()
	add_child_autofree(client)
	client.busy_changed.connect(entry._on_network_busy_changed)
	client.response_received.connect(entry._on_service_response)
	BusyOverlay.confirmation_closed.connect(entry._on_network_timeout_confirmed)
	client._requests[4242] = "network-time"
	client._sync_busy()
	client._watch_timeout(4242, null, 0.01)
	await get_tree().create_timer(0.1, true, false, true).timeout
	assert_push_error("网络入口请求失败：network-time HTTP 0")
	assert_true(entry._runtime.network_request_pending, "技术错误保留未完成的请求状态")
	assert_false(BusyOverlay.is_busy())
	assert_true(BusyOverlay.is_active(), "超时后等待结束，但确认前仍阻止底层操作")
	assert_true(BusyOverlay.message_text().contains("超时"))
	await _settle_busy()
	var event := InputEventKey.new()
	event.physical_keycode = KEY_ENTER
	event.pressed = true
	entry._handle_prime_key_event(event)
	await _settle_busy()
	assert_false(BusyOverlay.is_active())
	entry._runtime.window_state = -4
	entry._runtime.network_runtime.run(entry._runtime)
	assert_false(entry._runtime.network_detail, "确认后不再露出第二个入口错误框")
	entry.free()


func test_pending_confirmation_survives_other_tasks_and_accepts_gamepad_back() -> void:
	var first := BusyOverlay.begin_task("连接中...")
	var second := BusyOverlay.begin_task("保存中...")
	BusyOverlay.end_task(first, "网络请求超时。")
	assert_eq(BusyOverlay.message_text(), "保存中...")
	BusyOverlay.end_task(second)
	assert_eq(BusyOverlay.message_text(), "网络请求超时。")
	await _settle_busy()
	var event := InputEventJoypadButton.new()
	event.button_index = JOY_BUTTON_B
	event.pressed = true
	BusyOverlay.handle_key_event(event)
	await _settle_busy()
	assert_false(BusyOverlay.is_active())
	var third := BusyOverlay.begin_task("连接中...")
	BusyOverlay.end_task(third, "网络请求超时。")
	await _settle_busy()
	event.button_index = JOY_BUTTON_START
	BusyOverlay.handle_key_event(event)
	await _settle_busy()
	assert_false(BusyOverlay.is_active(), "拆分菜单动作后 START 仍能关闭提示")


func test_busy_result_closes_status_before_opening_confirmation() -> void:
	var task := BusyOverlay.begin_task("连接中")
	var box: Control = BusyOverlay._box
	box.window.advance_transition(1.0)
	BusyOverlay.indicator = "__-"
	assert_true(box.body_text().ends_with("__-"), "等待动画只更新当前框")
	BusyOverlay.end_task(task, "连接失败")
	assert_true(box.is_transitioning())
	assert_true(box.body_text().begins_with("连接中"))
	assert_true(BusyOverlay.is_active(), "切换期间持续拦截底层输入")
	box.window.advance_transition(1.0)
	await get_tree().process_frame
	assert_eq(box.body_text(), "连接失败")
	assert_true(box.is_transitioning())
	box.window.advance_transition(1.0)
	box.accept()
	assert_true(BusyOverlay.is_active(), "确认后仍须完整收窗")
	box.window.advance_transition(1.0)
	await get_tree().process_frame
	assert_false(BusyOverlay.is_active())
