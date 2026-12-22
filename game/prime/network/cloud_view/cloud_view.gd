extends Node2D
## 在线存档独立窗口。菜单和编号行随窗裁切，触摸数字键盘留在窗口外。
## 槽位和确认框复用 Prime 的现有实例，只向组件提供标题、正文和按钮形式。

const Runtime = preload("res://game/prime/network/cloud_runtime/cloud_runtime.gd")
const C = preload("res://game/prime/data/runtime_constants/runtime_constants.gd")
const UI = preload("res://game/prime/ui/layout/layout.gd")
const WindowTransition = preload("res://engine/ui/window_transition/window_transition.gd")
const Footer = preload("res://engine/ui/window_footer/window_footer.gd")
const IdInput = preload("res://game/prime/pages/id_input/id_input.gd")
const NumberPad = preload("res://engine/input/virtual_number_pad.gd")

@onready var _frame: WindowTransition = $Frame
@onready var _body: Control = $Body
@onready var _buttons: Array[Control] = [$Body/Upload, $Body/Download]
@onready var _input: IdInput = $IdInput

var _catalog: Object
var _host: WeakRef
var _state: Runtime
var _slots: Node
var _dialogs: Node
var pressed_digit := -1


func _ready() -> void:
	_input.mount_row($Body/InputRow)
	_frame.set_content(_body)


func bind(context: RefCounted, slots: Node, dialogs: Node) -> void:
	_host = weakref(context)
	_slots = slots
	_dialogs = dialogs
	if _state != null and _state != context.cloud_runtime:
		_state.prompt_changed.disconnect(_on_prompt_changed)
		_state = null
	if _state == null:
		_state = context.cloud_runtime
		_state.prompt_changed.connect(_on_prompt_changed)


func _on_prompt_changed(text: String, single: bool) -> void:
	_dialogs.set_message_override(text, single)


func configure(catalog: Object) -> bool:
	_catalog = catalog
	return _frame.configure_footer(catalog, WindowTransition.FooterSlot.LEFT, Footer.Glyph.OK) and \
		_frame.configure_footer(catalog, WindowTransition.FooterSlot.RIGHT, Footer.Glyph.BACK)


func presentation_window() -> Control:
	return _frame


func present(_paint: Dictionary) -> void:
	if _host == null:
		return
	var host: RefCounted = _host.get_ref()
	var active: bool = host != null and host.scene == C.CLOUD_SAVE
	var selecting: bool = active and _state.page == Runtime.Page.SLOTS
	_slots.selection_title = _catalog.text_message(Msg.SOURCE, _state.title_id) if selecting else ""
	visible = active and not selecting and host.window_state not in [WindowTransition.BoxPhase.HIDDEN, WindowTransition.BoxPhase.CLOSED]
	if not visible:
		return
	modulate.a = _frame.present_player_phase(host.window_state, false, self)
	_frame.set_title(_catalog.text_message(Msg.SOURCE, _state.title_id))
	_frame.set_footer_visible(WindowTransition.FooterSlot.LEFT, true)
	_frame.set_footer_visible(WindowTransition.FooterSlot.RIGHT, true)
	_input.visible = _state.page == Runtime.Page.INPUT
	_input.set_caption(_catalog.text_message(Msg.SOURCE, Msg.Id.CLOUD_ID))
	_input.present(_input.visible, true, _input.visible and host.number_pad_active(),
		_state.identifier, _state.editor.cursor, pressed_digit, host._held_key == NumberPad.Key.DIGIT)
	for index in _buttons.size():
		var button := _buttons[index]
		button.visible = not _input.visible
		button.caption = _catalog.text_message(Msg.SOURCE, [Msg.Id.CLOUD_UPLOAD, Msg.Id.CLOUD_DOWNLOAD][index])
		button.selected = index == _state.selected


func regions(_paint: Dictionary) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if not visible or _state.pending or _frame.phase != WindowTransition.BoxPhase.STABLE:
		return result
	if _input.visible and _state.editing:
		return IdInput.regions(_input.key_rects())
	for index in _buttons.size():
		if _buttons[index].visible:
			result.append(UI._region(UI.selection_key(index, _state.selected), Rect2i(_buttons[index].get_global_rect())))
	result.append(UI._region(TouchCode.Key.OK, _frame.footer_rect(WindowTransition.FooterSlot.LEFT)))
	result.append(UI._region(TouchCode.Key.BACK, _frame.footer_rect(WindowTransition.FooterSlot.RIGHT)))
	return result
