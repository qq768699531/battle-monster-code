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
	"game_cancel": KEY_BACKSPACE,
	"game_menu": KEY_ESCAPE,
	"game_book": KEY_B,
	"game_map": KEY_M,
	"game_save": KEY_S,
	"game_warp": KEY_W,
	"game_auto": KEY_A,
	"game_info": KEY_I,
	"game_capture": KEY_C,
	"game_sort_price": KEY_P,
	"game_sort_level": KEY_L,
}

## 左摇杆保留连续方向与径向幅度；幅度超过径向死区才移动。
## 数字方向键仍走原有按键翻译，幅度不重映射，以保持走跑阈值。
class Stick:
	extends RefCounted

	const DEADZONE := 0.4
	var device := -1
	var axes := Vector2.ZERO
	var direction := Vector2.ZERO
	var strength := 0.0

	func update(event: InputEventJoypadMotion) -> bool:
		if event.axis != JOY_AXIS_LEFT_X and event.axis != JOY_AXIS_LEFT_Y:
			return false
		if device != event.device:
			if direction != Vector2.ZERO:
				return false
			device = event.device
			axes = Vector2.ZERO
		if event.axis == JOY_AXIS_LEFT_X:
			axes.x = event.axis_value
		else:
			axes.y = event.axis_value
		strength = minf(axes.length(), 1.0)
		direction = axes.normalized() if strength > DEADZONE and \
				not is_equal_approx(strength, DEADZONE) else Vector2.ZERO
		return true

	func clear() -> void:
		device = -1
		axes = Vector2.ZERO
		direction = Vector2.ZERO
		strength = 0.0


## 摇杆模拟方向键：回中后重新触发，换轴时留出余量以避免对角线抖动。
class StickPad:
	extends RefCounted

	const PRESS_THRESHOLD := 0.5
	const RELEASE_THRESHOLD := 0.3
	const AXIS_MARGIN := 0.15
	var stick := Stick.new()
	var key := 0

	func update(event: InputEventJoypadMotion) -> int:
		if not stick.update(event):
			return 0
		if stick.strength < RELEASE_THRESHOLD:
			key = 0
			return 0
		if stick.strength < PRESS_THRESHOLD:
			return 0
		var axes := stick.axes
		if ((key == KEY_LEFT and axes.x < 0.0) or (key == KEY_RIGHT and axes.x > 0.0)) and \
				absf(axes.x) + AXIS_MARGIN >= absf(axes.y):
			return 0
		if ((key == KEY_UP and axes.y < 0.0) or (key == KEY_DOWN and axes.y > 0.0)) and \
				absf(axes.y) + AXIS_MARGIN >= absf(axes.x):
			return 0
		var next := KEY_LEFT if axes.x < 0.0 else KEY_RIGHT
		if absf(axes.y) > absf(axes.x):
			next = KEY_UP if axes.y < 0.0 else KEY_DOWN
		if next == key:
			return 0
		key = next
		return key

	func clear() -> void:
		stick.clear()
		key = 0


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
