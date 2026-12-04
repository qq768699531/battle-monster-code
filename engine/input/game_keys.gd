class_name GameKeys
## 键盘／手柄 → 游戏键码的唯一翻译表。
##
## 绑定本身在 `project.godot` 的 InputMap 里：
## 加手柄键、改键位、做重绑定界面都只动工程设置，不用改脚本。这里只做「动作 → 页面认的键码」，
## 后面的页面逻辑仍然按原生键码走（-1…-4 方向、-5 确认、-16 返回、48 触控 OK、42 图鉴）。
##
## 鼠标与触控**不经过这里**：它们是 Control 的 `gui_input`，由按钮自己报键码。

const ACTION_KEYCODE := {
	"game_up": KEY_UP,
	"game_down": KEY_DOWN,
	"game_left": KEY_LEFT,
	"game_right": KEY_RIGHT,
	"game_accept": KEY_ENTER,
	"game_space": KEY_SPACE,
	"game_cancel": KEY_ESCAPE,
	"game_book": KEY_B,
	"game_map": KEY_M,
	"game_save": KEY_S,
	"game_network": KEY_N,
	"game_auto": KEY_A,
	"game_info": KEY_I,
	"game_capture": KEY_C,
	"game_sort_price": KEY_P,
	"game_sort_level": KEY_L,
}


## 事件命中的动作折成键码；没有命中返回 0。
static func keycode_of(event: InputEvent) -> int:
	for action: String in ACTION_KEYCODE:
		if InputMap.event_is_action(event, action):
			return int(ACTION_KEYCODE[action])
	return 0


## 按下（键盘不取自动重复，重复由各页的按住语义自己处理）。
static func is_pressed(event: InputEvent) -> bool:
	if event is InputEventKey:
		return event.pressed and not event.echo
	if event is InputEventJoypadButton:
		return event.pressed
	return false


static func is_released(event: InputEvent) -> bool:
	if event is InputEventKey:
		return not event.pressed
	if event is InputEventJoypadButton:
		return not event.pressed
	return false
