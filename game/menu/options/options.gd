extends Control
## 选项页：四张卡与返回主菜单确认。

## 返回主菜单的确认框（宿主页用它开合，不按字符串 `get_node` 翻子节点）。
@onready var return_window: Control = $ReturnWindow

var host: Control

func _ready() -> void:
	host = get_parent()
	hide()
	for index in range(host.OPTION_MESSAGE_IDS.size()):
		var button: Button = get_node("Card%d" % index)
		button.pressed.connect(_select_option.bind(index))
	$ReturnWindow.chosen.connect(_on_return_choice)
	$ReturnWindow.transition_finished.connect(_return_finished)


func open_return() -> void:
	$ReturnWindow.present_select(host._menu_text(36), host.selected_option_return)
	$ReturnWindow.open_window()


func handle_key(key: String) -> bool:
	if host.settings_open or host.help_open:
		return true
	if host.option_return_open:
		if $ReturnWindow.is_transitioning():
			return true
		if key in ["Escape", "Backspace"]:
			$ReturnWindow.close_window()
		elif key in ["ArrowLeft", "ArrowRight"]:
			$ReturnWindow.move_selection(-1)
			host.selected_option_return = $ReturnWindow.selection()
			host._render_content()
		elif key in ["Enter", "Space"]:
			$ReturnWindow.accept()
		return true
	if not host.option_navigation_open:
		if key in ["ArrowUp", "ArrowDown", "Enter", "Space"]:
			host.option_navigation_open = true
			if key == "ArrowUp":
				host.selected_option_index = host.OPTION_MESSAGE_IDS.size() - 1
			else:
				host.selected_option_index = 0
			host._render_content()
			return true
		return false
	if key in ["Escape", "Backspace"]:
		host.option_navigation_open = false
		host.notice = ""
		host._render_content()
		return true
	if key in ["Enter", "Space"]:
		host._activate_option(host.selected_option_index)
		return true
	if key in ["ArrowUp", "ArrowDown"]:
		var direction := 1
		if key == "ArrowUp":
			direction = -1
		host.selected_option_index = posmod(host.selected_option_index + direction, host.OPTION_MESSAGE_IDS.size())
		host._render_content()
		return true
	return false


func _render_options() -> void:
	for index in range(host.OPTION_MESSAGE_IDS.size()):
		var card: Button = get_node("Card%d" % index)
		# 列表行统一走通用 `list_row`：文字 + 选中态，边框/字色由它一处决定。
		card.call("present", host._menu_text(host.OPTION_MESSAGE_IDS[index]),
			host.option_navigation_open and index == host.selected_option_index)
		card.disabled = host.option_return_open
	$ReturnWindow.visible = host.option_return_open
	if host.option_return_open:
		$ReturnWindow.set_selection(host.selected_option_return)


func _select_option(index: int) -> void:
	if host.option_return_open:
		return
	var selected: bool = host.option_navigation_open and index == host.selected_option_index
	host.option_navigation_open = true
	host.selected_option_index = index
	host.notice = ""
	if selected:
		host._activate_option(index)
	else:
		host._render_content()


## 触控/鼠标：控件内部已做「先移光标，光标在那颗才算确认」，这里只收结果。
func _on_return_choice(accepted: bool) -> void:
	if $ReturnWindow.is_transitioning():
		return
	if accepted:
		host.selected_option_return = 0
	else:
		host.selected_option_return = 1
	_confirm_return()


func _confirm_return() -> void:
	host.option_return_accepted = host.selected_option_return == 0
	$ReturnWindow.close_window()


func _return_finished(opened: bool) -> void:
	if opened:
		return
	var accepted: bool = host.option_return_accepted
	host.option_return_open = false
	host.option_return_accepted = false
	host._render_content()
	if accepted:
		host.closed = true
		host.title_requested.emit()
