extends Control
## 队伍、战斗与只读精灵检查器共用的详细情报窗口；资料、技能与装备使用同一份布局和渲染。

@onready var window: Control = $Window
@onready var monster: Control = %Monster
@onready var _portrait: Control = $Body/Portrait
@onready var _caption: Control = %Caption
@onready var _attribute: TextureRect = %Attribute
@onready var _error: Control = %Error

var body: Control
signal closed
signal phase_changed(phase: int)

const TextLayout = preload("res://engine/ui/native_text_layout/native_text_layout.gd")
const StatusPortrait = preload("res://game/menu/status/status_portrait/status_portrait.gd")

var host: Control


func _ready() -> void:
	var content: Control = $Body
	window.set_content(content)
	window.set_body_content(content)
	monster.mount_toggle(window)
	host = get_parent()
	_on_phase_changed(window.phase)


func _on_transition_finished(opened: bool) -> void:
	if not opened:
		host.party_details_open = false
		host._render_content()
		closed.emit()


func _on_phase_changed(phase: int) -> void:
	if not is_node_ready():
		return
	monster.set_toggle_visible(phase == 4)
	phase_changed.emit(phase)


func handle_key(key: String) -> bool:
	if window.is_transitioning():
		return true
	if key in ["Escape", "Backspace"]:
		window.close_window()
	elif key in ["0", "Digit0"]:
		toggle_equipment()
	elif key in ["ArrowLeft", "ArrowRight"] and not host.party_equipment_display_open:
		var step := 1
		if key == "ArrowLeft":
			step = -1
		select_skill(posmod(host.selected_party_detail_skill + step, 6))
	return true


func select_skill(index: int) -> void:
	if window.is_transitioning() or host.party_equipment_display_open:
		return
	host.selected_party_detail_skill = index
	host._render_content()


func toggle_equipment() -> void:
	if window.is_transitioning():
		return
	host.party_equipment_display_open = not host.party_equipment_display_open
	host._render_content()


func _render_party_detail() -> void:
	var member: Dictionary = host._presentation_progress().monsters[host.selected_party_member_index]
	var details: Dictionary = host.Menu.native_member_details(host._presentation_progress(),
		host.gameplay_catalog, host.selected_party_member_index)
	present(member, details)


func present(member: Dictionary, details: Dictionary) -> void:
	window.set_title(host._menu_text(153))
	_portrait.present_request(host,
		StatusPortrait.member_request(host, host.selected_party_member_index))
	_error.visible = not details.get("ok", false)
	monster.visible = not _error.visible
	if _error.visible:
		_error.text = "详情不可用：%s" % details.get("error", "原始成员记录缺失")
		return
	monster.present(member, details)
	var nickname: String = monster.nickname_label.text
	var caption := ""
	if not nickname.is_empty():
		caption = nickname + " "
	_caption.text = caption + monster.name_label.text
	_caption.color = monster.name_label.color
	var layout: Dictionary = TextLayout.layout(_caption.text, _caption.theme.default_font,
		_caption.theme.default_font_size)
	if not layout.error.is_empty():
		push_error(layout.error)
		return
	_caption.custom_minimum_size.x = layout.lines[0].width
	_attribute.texture = monster.attribute_icon.texture
	_attribute.visible = monster.attribute_icon.visible
