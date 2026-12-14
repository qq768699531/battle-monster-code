extends VBoxContainer
## 队伍页的动作菜单。

const GradientButton = preload("res://engine/ui/gradient_button/gradient_button.gd")

@onready var host: Control = get_parent().get_parent().get_parent()

var _messages: Array[int] = []


func _ready() -> void:
	hide()
	for index in range(get_child_count()):
		get_child(index).pressed.connect(func(): _select(index))


func present() -> void:
	visible = host.party_actions_open
	if not visible:
		return
	var index: int = host.selected_party_member_index
	var member: Dictionary = host._presentation_progress().monsters[index]
	var in_party: bool = host.Menu.native_party_order(host._presentation_progress()).has(index)
	var party_action := 171
	if in_party:
		party_action = 172
	var equipment_action := 173
	if member.nativeArguments[3] >= 0:
		equipment_action = 174
	_messages.assign([party_action, 175, equipment_action])
	if not in_party:
		_messages.append(178)
	host.selected_party_action = clampi(host.selected_party_action, 0, _messages.size() - 1)
	for row in range(get_child_count()):
		var button: GradientButton = get_child(row)
		button.visible = row < _messages.size()
		if button.visible:
			button.caption = host._menu_text(_messages[row])
			button.button_pressed = row == host.selected_party_action


func handle_key(key: String) -> bool:
	if key in ["Escape", "Backspace"]:
		host.party_actions_open = false
		host.notice = ""
		host._render_content()
	elif key in ["ArrowUp", "ArrowDown"]:
		var step := 1
		if key == "ArrowUp":
			step = -1
		host.selected_party_action = posmod(host.selected_party_action + step, _messages.size())
		host.notice = ""
		host._render_content()
	elif key in ["Enter", "Space"]:
		_confirm()
	return true


func _select(index: int) -> void:
	if host.selected_party_action == index:
		_confirm()
	else:
		host.selected_party_action = index
		host.notice = ""
		host._render_content()


func _confirm() -> void:
	if _messages[host.selected_party_action] == 175:
		host.open_party_detail()
		return
	if _messages[host.selected_party_action] == 173:
		host.open_party_equipment()
		return
	if _messages[host.selected_party_action] == 171:
		host.join_selected_party_member()
		return
	if _messages[host.selected_party_action] == 172:
		host.leave_selected_party_member()
		return
	if _messages[host.selected_party_action] == 174:
		host.unequip_selected_party_member()
		return
	if _messages[host.selected_party_action] == 178:
		host.open_party_discard()
