extends "res://tests/unit/gut_case.gd"

const Entry = preload("res://game/prime/entry/entry.gd")
const Prime = preload("res://game/prime/title/prime_title_runtime/prime_title_runtime.gd")
const NetworkMessage = preload("res://game/prime/network/network_message/network_message.tscn")
const Client = preload("res://game/field/network/local_service_client/local_service_client.gd")
const Notice = preload("res://game/prime/network/notice_view/notice_view.tscn")


class TimeoutEntry extends Entry:
	func _render(_paint: Dictionary) -> void:
		pass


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
	assert_false(UiWindows.any_open(), "全部任务结束后不遗留阻塞窗口")


func test_busy_blocks_prime_keys_and_restores_focus() -> void:
	var button := Button.new()
	add_child_autofree(button)
	button.grab_focus()
	var entry := Entry.new()
	entry._runtime = Prime.new()
	var task := BusyOverlay.begin_task("连接中...")
	var event := InputEventKey.new()
	event.physical_keycode = KEY_ENTER
	event.pressed = true
	assert_null(get_viewport().gui_get_focus_owner())
	assert_true(entry._handle_prime_key_event(event))
	assert_eq(entry._runtime._held_key, 0)
	BusyOverlay.end_task(task)
	assert_eq(get_viewport().gui_get_focus_owner(), button)
	entry.free()


func test_network_activity_uses_one_global_prompt_and_keeps_errors_on_page() -> void:
	var entry := Entry.new()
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
	paint.network_request_pending = false
	paint.network_result = {"entry_error": true, "payload": {"message": "连接失败"}}
	message.present(paint)
	assert_true(message.visible, "等待结束后的错误仍可确认")
	entry.free()


func test_timeout_requires_confirmation_and_dismisses_the_underlying_error() -> void:
	var entry := TimeoutEntry.new()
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
	client.response_received.connect(entry._on_local_service_response)
	BusyOverlay.confirmation_closed.connect(entry._on_network_timeout_confirmed)
	client._requests[4242] = "network-time"
	client._sync_busy()
	client._watch_timeout(4242, null, 0.01)
	await get_tree().create_timer(0.1, true, false, true).timeout
	assert_false(entry._runtime.network_request_pending)
	assert_false(BusyOverlay.is_busy())
	assert_true(BusyOverlay.is_active(), "超时后等待结束，但确认前仍阻止底层操作")
	assert_true(BusyOverlay.message_text().contains("超时"))
	var event := InputEventKey.new()
	event.physical_keycode = KEY_ENTER
	event.pressed = true
	entry._handle_prime_key_event(event)
	assert_false(BusyOverlay.is_active())
	assert_false(entry._runtime.network_detail, "确认后不再露出第二个入口错误框")
	entry.free()


func test_pending_confirmation_survives_other_tasks_and_accepts_gamepad_back() -> void:
	var first := BusyOverlay.begin_task("连接中...")
	var second := BusyOverlay.begin_task("保存中...")
	BusyOverlay.end_task(first, "网络请求超时。")
	assert_eq(BusyOverlay.message_text(), "保存中...")
	BusyOverlay.end_task(second)
	assert_eq(BusyOverlay.message_text(), "网络请求超时。")
	var event := InputEventJoypadButton.new()
	event.button_index = JOY_BUTTON_B
	event.pressed = true
	BusyOverlay.handle_key_event(event)
	assert_false(BusyOverlay.is_active())
