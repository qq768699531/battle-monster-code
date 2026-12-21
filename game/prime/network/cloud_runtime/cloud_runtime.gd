extends RefCounted
## 在线存档沿用网络窗口与槽位。只有确认框收完后才发出转移请求。

const C = preload("res://game/prime/data/runtime_constants/runtime_constants.gd")
const UI = preload("res://game/prime/ui/layout/layout.gd")
const IdInput = preload("res://game/prime/pages/id_input/id_input.gd")
const IslandId = preload("res://game/prime/network/island_id/island_id.gd")
const Outcome = preload("res://game/prime/network/cloud_runtime/cloud_transfer.gd").Outcome
const RESULT_TEXT := {
	Outcome.READ_FAILED: Msg.Id.CLOUD_READ_FAILED,
	Outcome.KEY_WRITE_FAILED: Msg.Id.CLOUD_KEY_WRITE_FAILED,
	Outcome.KEY_INVALID: Msg.Id.CLOUD_KEY_INVALID,
	Outcome.FORMAT_ERROR: Msg.Id.CLOUD_FORMAT_ERROR,
	Outcome.FINISH_FAILED: Msg.Id.CLOUD_FINISH_FAILED,
	Outcome.NOT_FOUND: Msg.Id.CLOUD_NOT_FOUND,
	Outcome.CONFLICT: Msg.Id.CLOUD_CONFLICT,
	Outcome.TRANSFER_FAILED: Msg.Id.CLOUD_TRANSFER_FAILED,
	Outcome.FINISH_RETRIED: Msg.Id.CLOUD_FINISH_RETRIED,
	Outcome.DOWNLOAD_DONE: Msg.Id.CLOUD_DOWNLOAD_DONE,
	Outcome.SLOT_CHANGED: Msg.Id.CLOUD_SLOT_CHANGED,
	Outcome.RECEIPT_FAILED: Msg.Id.CLOUD_RECEIPT_FAILED,
	Outcome.DELETE_FAILED: Msg.Id.CLOUD_DELETE_FAILED,
	Outcome.UPLOAD_DONE: Msg.Id.CLOUD_UPLOAD_DONE,
	Outcome.INVALID_SAVE: Msg.Id.CLOUD_INVALID_SAVE,
	Outcome.VALIDATION_FAILED: Msg.Id.CLOUD_VALIDATION_FAILED,
	Outcome.WRITE_FAILED: Msg.Id.CLOUD_WRITE_FAILED,
	Outcome.BLOCKED: Msg.Id.CLOUD_BLOCKED,
}
signal prompt_changed(text: String, single: bool)

enum Page { MENU, SLOTS, INPUT }
enum Prompt { NONE, UPLOAD, OVERWRITE, DOWNLOAD, RESULT }

var receipt_id := ""
var pending := false
var _next_page := -1
var selected := 0
var editing: bool:
	get: return editor.state == IdInput.State.EDITING
var title_id: int:
	get:
		if page == Page.MENU:
			return Msg.Id.TITLE_MENU_CLOUD_SAVE
		return Msg.Id.CLOUD_UPLOAD if selected == 0 else Msg.Id.CLOUD_DOWNLOAD
var page := Page.MENU
var prompt := Prompt.NONE
var message := ""
var accepted := false
var editor := IdInput.NumericInput.new()
var identifier := ""


static func _text(id: int) -> String:
	return AssetCatalog.text_message(Msg.SOURCE, id)


func bind_service(service: RefCounted, context: RefCounted) -> void:
	service.receipt_loaded.connect(_set_receipt)
	service.completed.connect(_on_completed.bind(context))
	service.failed.connect(_on_failure.bind(context))


func _set_receipt(id: String) -> void:
	receipt_id = id


func _on_completed(outcome: int, id: String, context: RefCounted) -> void:
	var text := _text(RESULT_TEXT[outcome])
	complete(context, text if id.is_empty() else text % IslandId.grouped_text(id))


func _on_failure(reason: String, context: RefCounted) -> void:
	complete(context, reason)


func open(context: RefCounted, slot: int) -> void:
	context._reset_page_state()
	context.scene = C.CLOUD_SAVE
	context.save_slot_selected = slot
	context.window_state = UI.WINDOW_PHASE.BAR_FADED
	context._pending_effects.append({"kind": "audio-stop-all", "release": true})
	context._pending_effects.append({"kind": "scene-change", "from": C.TITLE, "to": C.CLOUD_SAVE})
	context._pending_effects.append({"kind": "cloud-open"})
	_next_page = -1
	pending = false
	selected = 0
	page = Page.MENU
	prompt = Prompt.NONE
	accepted = false
	identifier = ""
	editor.focus(false)


func _switch(context: RefCounted, target: Page) -> void:
	_next_page = target
	context.window_state = UI.WINDOW_PHASE.CLOSING_BODY
	context._clear_input()


func _enter(context: RefCounted, target: Page) -> void:
	page = target
	_next_page = -1
	context.window_state = UI.WINDOW_PHASE.BAR_FADED
	context._clear_input()
	if page == Page.INPUT:
		identifier = ""
		editor.focus(true)
		IdInput.edit(editor, identifier, TouchCode.Key.OK)
	else:
		editor.focus(false)


func _ask(context: RefCounted, kind: Prompt, text: String) -> void:
	prompt = kind
	message = text
	prompt_changed.emit(text, kind == Prompt.RESULT)
	context.modal_selection = 0 if kind == Prompt.RESULT else 1
	context.modal_state = 1
	context._clear_input()


func complete(context: RefCounted, text: String) -> void:
	pending = false
	_ask(context, Prompt.RESULT, text)


func dispatch(context: RefCounted, key: int) -> void:
	if pending or context.window_state != UI.WINDOW_PHASE.STABLE:
		return
	if context.modal_state != 0:
		if context.modal_state == 4:
			if key in [TouchCode.Key.OK, TouchCode.Key.BACK]:
				accepted = key == TouchCode.Key.OK and context.modal_selection == 0
				context.modal_state = -1
				context._clear_input()
			elif prompt != Prompt.RESULT and key in [TouchCode.Pad.LEFT, TouchCode.Pad.RIGHT]:
				context.modal_selection = 1 - context.modal_selection
		return
	if page == Page.MENU:
		if key == TouchCode.Key.BACK:
			context.window_state = UI.WINDOW_PHASE.CLOSING_BODY
		elif key in [TouchCode.Pad.UP, TouchCode.Pad.DOWN]:
			selected = 1 - selected
		elif key == TouchCode.Key.OK:
			_switch(context, Page.SLOTS)
	elif page == Page.SLOTS:
		if key == TouchCode.Key.BACK:
			_switch(context, Page.MENU)
		elif key in [TouchCode.Pad.UP, TouchCode.Pad.DOWN]:
			context.save_slot_selected = 1 - context.save_slot_selected
		elif key == TouchCode.Key.OK:
			var occupied: bool = context.save_slots[context.save_slot_selected]
			if selected == 0:
				if occupied:
					_ask(context, Prompt.UPLOAD, _text(Msg.Id.CLOUD_CONFIRM_UPLOAD))
			elif occupied:
				_ask(context, Prompt.OVERWRITE, _text(Msg.Id.CLOUD_CONFIRM_OVERWRITE))
			else:
				_switch(context, Page.INPUT)
	else:
		var action := IdInput.edit(editor, identifier, key)
		identifier = editor.value
		if action == IdInput.Action.SUBMIT:
			if IslandId.is_valid(identifier):
				_ask(context, Prompt.DOWNLOAD, _text(Msg.Id.CLOUD_CONFIRM_DOWNLOAD) % IslandId.grouped_text(identifier))
			else:
				context.set_warning(1, _text(Msg.Id.CLOUD_INVALID_ID))
		elif action in [IdInput.Action.EXIT, IdInput.Action.EXIT_UP, IdInput.Action.EXIT_DOWN]:
			_switch(context, Page.SLOTS)
		context._clear_input()


func run(context: RefCounted) -> void:
	if context.window_state == UI.WINDOW_PHASE.CLOSED:
		if _next_page == -1:
			context._return_to_title(C.TITLE_TARGETS.find(C.CLOUD_SAVE))
		else:
			_enter(context, _next_page)
		return
	if page == Page.MENU and context.window_state == UI.WINDOW_PHASE.STABLE and \
			context.modal_state == 0 and not receipt_id.is_empty():
		complete(context, _text(Msg.Id.CLOUD_LAST_UPLOAD) % IslandId.grouped_text(receipt_id))
		return
	if context.modal_state != -4:
		return
	var closing := prompt
	prompt_changed.emit("", false)
	prompt = Prompt.NONE
	if closing == Prompt.RESULT:
		if not receipt_id.is_empty():
			context._pending_effects.append({"kind": "cloud-receipt-read"})
			receipt_id = ""
		if page == Page.INPUT:
			_switch(context, Page.SLOTS)
	elif accepted:
		if closing == Prompt.OVERWRITE:
			_switch(context, Page.INPUT)
		elif closing in [Prompt.UPLOAD, Prompt.DOWNLOAD]:
			pending = true
			context._pending_effects.append({"kind": "cloud-transfer", "slot": context.save_slot_selected,
				"id": identifier if closing == Prompt.DOWNLOAD else ""})
	accepted = false
