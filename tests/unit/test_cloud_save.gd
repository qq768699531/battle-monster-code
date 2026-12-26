extends "res://tests/unit/gut_case.gd"

const Context = preload("res://tests/unit/prime_presented_context.gd")
const Transfer = preload("res://game/prime/network/cloud_runtime/cloud_transfer.gd")
const Store = preload("res://engine/data/save_store/save_store.gd")
const Story = preload("res://game/field/runtime/story_runtime/story.gd")
const ID := "01012345678"


func test_transfer_roundtrip_and_lost_ack() -> void:
	var directory := "user://cloud-test-%d" % Time.get_ticks_usec()
	var store := Store.new(directory, Callable(Story, "initial_progress"),
		Callable(Story, "validate_progress"), Callable(Story, "save_summary"))
	assert_eq(store.check_storage(), OK)
	var progress := Story.initial_progress(0)
	progress.networkId = ID
	assert_eq(store.save(0, progress), OK)
	var transfer := Transfer.new()
	var upload := transfer.begin(store, "test", 0, ID, true)
	assert_true(upload.has("body"), str(upload.get("outcome")))
	if not upload.has("body"):
		_cleanup(directory)
		return
	transfer.receive(0, {})
	assert_eq(store.load_slot(0).status, "ready")
	assert_eq(transfer.begin(store, "test", 0, ID, true).body.key, upload.body.key)
	var result := transfer.receive(200, {"key": upload.body.key, "id": ID, "action": "upload"})
	assert_eq(Transfer.pending_id(directory, "test"), ID)
	assert_eq(result.outcome, Transfer.Outcome.UPLOAD_DONE)
	assert_eq(result.id, ID)
	assert_eq(store.load_slot(0).status, "empty")
	var previous := Story.initial_progress(1)
	assert_eq(store.save(1, previous), OK)
	var rejected := transfer.begin(store, "test", 1, ID, false)
	transfer.receive(200, {"key": rejected.body.key, "id": ID, "data": {"slot": 0, "networkId": ID}})
	assert_eq(store.load_slot(1).progress, previous)
	var claim := transfer.begin(store, "test", 1, ID, false)
	assert_eq(transfer.begin(store, "test", 1, ID, false).body.key, claim.body.key)
	var response: Dictionary = claim.body.duplicate()
	response.data = JSON.parse_string(JSON.stringify(upload.body.data))
	var finish := transfer.receive(200, response)
	assert_eq(finish.get("operation"), "finish", str(finish.get("outcome")))
	progress.slot = 1
	assert_eq(store.load_slot(1).progress, progress)
	transfer.receive(0, {})
	var retry := Transfer.new()
	assert_eq(retry.begin(store, "test", 1, ID, false), finish)
	retry.receive(200, {"key": claim.body.key, "id": ID, "action": "finish"})
	assert_eq(retry.begin(store, "test", 1, ID, false).operation, "claim")
	_cleanup(directory)


func test_download_interrupted_before_and_after_slot_write() -> void:
	var directory := "user://cloud-interrupt-%d" % Time.get_ticks_usec()
	var store := Store.new(directory, Callable(Story, "initial_progress"),
		Callable(Story, "validate_progress"), Callable(Story, "save_summary"))
	assert_eq(store.check_storage(), OK)
	var incoming := Story.initial_progress(1)
	incoming.networkId = ID
	var transfer := Transfer.new()
	var claim := transfer.begin(store, "test", 1, ID, false)
	assert_true(transfer._record_write(incoming))
	transfer = Transfer.new()
	assert_eq(transfer.begin(store, "test", 1, ID, false), claim)
	var response: Dictionary = claim.body.duplicate()
	response.data = incoming
	# 用同名目录制造凭据改名失败，存档此时已经落盘。
	var blocked := ProjectSettings.globalize_path(transfer._finish_path)
	assert_eq(DirAccess.make_dir_absolute(blocked), OK)
	assert_eq(transfer.receive(200, response).outcome, Transfer.Outcome.FINISH_FAILED)
	assert_eq(DirAccess.remove_absolute(blocked), OK)
	assert_eq(Transfer.new().begin(store, "test", 0, ID, false).outcome, Transfer.Outcome.SLOT_CHANGED)
	var changed := incoming.duplicate(true)
	changed.parameter.moneyBalance = 735
	assert_eq(store.save(1, changed), OK)
	assert_eq(Transfer.new().begin(store, "test", 1, ID, false).outcome, Transfer.Outcome.SLOT_CHANGED)
	assert_eq(store.load_slot(1).progress, changed)
	assert_eq(store.save(1, incoming), OK)
	assert_eq(Transfer.new().begin(store, "test", 1, ID, false), {"operation": "finish", "body": claim.body})
	_cleanup(directory)


func _advance(context: RefCounted) -> void:
	context.advance_phases(0.5)
	context.cloud_runtime.run(context)
	context.close_modal_phase()


func test_title_to_download_and_confirmation() -> void:
	var context := Context.new()
	context.scene = Context.TITLE
	context.menu_open = true
	context.title_runtime.skip_menu_entrance()
	context._dispatch_key(TouchCode.Pad.UP)
	assert_eq(context.selected, 5)
	context._dispatch_key(TouchCode.Key.OK)
	_advance(context)
	assert_eq(context.scene, Context.CLOUD_SAVE)
	context._dispatch_key(TouchCode.Key.OK)
	_advance(context)
	_advance(context)
	assert_eq(context.cloud_runtime.page, context.cloud_runtime.Page.SLOTS)
	context._dispatch_key(TouchCode.Key.OK)
	assert_eq(context.modal_state, 0)
	context._dispatch_key(TouchCode.Key.BACK)
	_advance(context)
	_advance(context)
	context._dispatch_key(TouchCode.Pad.DOWN)
	context._dispatch_key(TouchCode.Key.OK)
	_advance(context)
	_advance(context)
	context._dispatch_key(TouchCode.Key.OK)
	_advance(context)
	_advance(context)
	assert_true(context.id_input_active())
	for digit in ID:
		context.select_number_pad_digit(int(digit))
		context._dispatch_key(context.NumberPad.Key.DIGIT)
	context._dispatch_key(context.NumberPad.Key.ACCEPT)
	_advance(context)
	assert_eq(context.modal_state, 4)
	context._pending_effects.clear()
	context._dispatch_key(TouchCode.Pad.LEFT)
	context._dispatch_key(TouchCode.Key.OK)
	assert_true(context._pending_effects.is_empty())
	_advance(context)
	assert_eq(context._pending_effects, [{"kind": "cloud-transfer", "slot": 0, "id": ID}])


func test_occupied_slot_prompts_and_cancel() -> void:
	var context := Context.new()
	context.scene = Context.CLOUD_SAVE
	context.cloud_runtime.page = context.cloud_runtime.Page.SLOTS
	context.save_slots[0] = true
	var slots: Array[Dictionary] = [Story.initial_progress(0), {}]
	context.view.slot_progress = slots
	context.window_state = 4
	for index in 2:
		context.cloud_runtime.selected = index
		context._dispatch_key(TouchCode.Key.OK)
		_advance(context)
		assert_eq(context.cloud_runtime.message, ["确认上传此存档吗？", "确定要覆盖吗？"][index])
		assert_eq(context.modal_selection, 1)
		context._dispatch_key(TouchCode.Key.OK)
		_advance(context)
		assert_true(context._pending_effects.is_empty())
		assert_eq(context.cloud_runtime.page, context.cloud_runtime.Page.SLOTS)
	context._dispatch_key(TouchCode.Key.OK)
	_advance(context)
	context._dispatch_key(TouchCode.Pad.LEFT)
	context._dispatch_key(TouchCode.Key.OK)
	_advance(context)
	_advance(context)
	_advance(context)
	assert_true(context.id_input_active())


func test_real_cloud_transfer() -> void:
	if not OS.has_environment("BM_TEST_SERVICE_URL"):
		pending("需要独立的临时服务")
		return
	var directory := "user://cloud-http-%d" % Time.get_ticks_usec()
	var store := Store.new(directory, Callable(Story, "initial_progress"),
		Callable(Story, "validate_progress"), Callable(Story, "save_summary"))
	assert_eq(store.check_storage(), OK)
	var progress := Story.initial_progress(0)
	progress.parameter.moneyBalance = 1234
	assert_eq(store.save(0, progress), OK)
	var entry := preload("res://game/prime/entry/entry.gd").new()
	autofree(entry)
	entry._save_store = store
	entry._runtime = Context.new()
	entry._runtime.scene = Context.CLOUD_SAVE
	var client := ServiceClient.new()
	add_child_autofree(client)
	client.base_url = OS.get_environment("BM_TEST_SERVICE_URL")
	client.response_received.connect(entry.services.receive)
	entry.services.client = client
	entry._runtime.cloud_runtime.bind_service(entry.services.cloud, entry._runtime)
	entry.services.cloud.bind(store, client, "", entry.services.ensure_save_network_id, entry._refresh_slots)
	var id := ""
	for step in 3:
		entry._runtime.cloud_runtime.pending = true
		entry.services.cloud.begin(1 if step == 1 else 0, id)
		for frame in 600:
			if not entry._runtime.cloud_runtime.pending:
				break
			await get_tree().process_frame
		assert_false(entry._runtime.cloud_runtime.pending)
		var message: String = entry._runtime.cloud_runtime.message
		if step == 0:
			id = entry._runtime.cloud_runtime.receipt_id
			assert_true(message.contains("上传成功"), message)
			assert_true(message.contains(Transfer.IslandId.grouped_text(id)))
			assert_eq(store.load_slot(0).status, "empty")
		elif step == 1:
			assert_eq(message, "下载完成。")
			progress.slot = 1
			progress.networkId = id
			assert_eq(store.load_slot(1).progress, progress)
		else:
			assert_eq(message, "未找到存档或已被下载。")
			assert_eq(store.load_slot(0).status, "empty")
	_cleanup(directory)


func test_cloud_has_distinct_target_and_localized_message_ids() -> void:
	const C = preload("res://game/prime/data/runtime_constants/runtime_constants.gd")
	assert_eq(C.TITLE_TARGETS[4], C.NETWORK)
	assert_eq(C.TITLE_TARGETS[5], C.CLOUD_SAVE)
	assert_ne(C.CLOUD_SAVE, C.NETWORK)
	assert_eq(C.TITLE_TEXT_IDS[5], Msg.Id.TITLE_MENU_CLOUD_SAVE)
	var previous := TranslationServer.get_locale()
	var translation := Translation.new()
	translation.locale = "en"
	translation.add_message("%s:%d" % [Msg.SOURCE, Msg.Id.TITLE_MENU_CLOUD_SAVE], "Cloud Save")
	translation.add_message("%s:%d" % [Msg.SOURCE, Msg.Id.CLOUD_LAST_UPLOAD], "%s was uploaded")
	TranslationServer.add_translation(translation)
	TranslationServer.set_locale("en")
	assert_eq(AssetCatalog.text_message(Msg.SOURCE, C.TITLE_TEXT_IDS[5]), "Cloud Save")
	var context := Context.new()
	context.window_state = 4
	var cloud := context.cloud_runtime

	cloud.receipt_id = ID
	cloud.run(context)
	assert_eq(cloud.message, "010-1234-5678 was uploaded")
	TranslationServer.set_locale(previous)
	TranslationServer.remove_translation(translation)


func test_rebinding_cloud_view_releases_previous_prompt_connection() -> void:
	var previous := Context.new()
	var current := Context.new()
	var view := previous.view
	current.use_view(view)
	view.bind_runtime(current)
	current.cloud_runtime.prompt_changed.emit("current", true)
	previous.cloud_runtime.prompt_changed.emit("stale", false)
	assert_eq(view._dialogs.message_override, "current")
	assert_true(previous.cloud_runtime.prompt_changed.get_connections().is_empty())
	assert_eq(current.cloud_runtime.prompt_changed.get_connections().size(), 1)


func test_bound_cloud_selection_updates_hits_without_a_new_paint() -> void:
	var context := Context.new()
	context.scene = Context.CLOUD_SAVE
	context.window_state = 4

	var frame := context._paint(0.0)
	for field: String in frame:
		assert_false(field.begins_with("cloud"), field)
	context.view.present(frame)
	assert_eq(context.view.regions.size(), 4)
	var upload: Dictionary = context.view.regions[0]
	assert_eq(Vector2i(upload.x, upload.y), Vector2i(141, 95))
	assert_eq(context.view.regions[0].key, TouchCode.Key.OK)
	context._dispatch_key(TouchCode.Pad.DOWN)
	context.view.present(frame)
	assert_eq(context.view.regions[0].key, TouchCode.Pad.UP)
	assert_eq(context.view.regions[1].key, TouchCode.Key.OK)
	context.scene = Context.NETWORK
	context._notices[Context.NETWORK] = context.view.notice_resource(Context.NETWORK)
	context.network_menu_open = true
	context.present_view()
	assert_eq(context.view.regions.size(), 6)
	assert_eq(context.view.regions[0].key, TouchCode.Key.OK)


func test_close_cloud_slots_and_return_to_normal_slots() -> void:
	var context := Context.new()
	context.cloud_runtime.open(context, 0)
	_advance(context)
	context._dispatch_key(TouchCode.Key.OK)
	_advance(context)
	_advance(context)
	assert_eq(context.cloud_runtime.page, context.cloud_runtime.Page.SLOTS)
	context._dispatch_key(TouchCode.Key.BACK)
	_advance(context)
	_advance(context)
	context._dispatch_key(TouchCode.Key.BACK)
	_advance(context)
	assert_eq(context.scene, Context.TITLE)
	assert_eq(context.selected, Context.TITLE_TARGETS.find(Context.CLOUD_SAVE))
	context._dispatch_key(TouchCode.Pad.DOWN)
	context._dispatch_key(TouchCode.Key.OK)
	_advance(context)
	assert_eq(context.scene, Context.SAVE_SELECT)
	assert_eq(context.window_state, 4)
