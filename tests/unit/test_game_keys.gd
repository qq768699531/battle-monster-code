extends "res://tests/unit/gut_case.gd"

const GameKeys = preload("res://engine/input/game_keys.gd")
const GamepadHints = preload("res://engine/ui/gamepad_hints/gamepad_hints.tscn")
const NumberPad = preload("res://engine/input/virtual_number_pad.gd")

## 键盘/手柄经 InputMap 动作折成游戏键码；鼠标与触控不走这里（它们是 Control）。

func _key(keycode: int) -> InputEventKey:
	var event := InputEventKey.new()
	event.physical_keycode = keycode
	return event


func test_actions_map_to_game_keycodes() -> void:
	assert_eq([GameKeys.keycode_of(_key(KEY_UP)), GameKeys.keycode_of(_key(KEY_DOWN)),
		GameKeys.keycode_of(_key(KEY_LEFT)), GameKeys.keycode_of(_key(KEY_RIGHT)),
		GameKeys.keycode_of(_key(KEY_ENTER)), GameKeys.keycode_of(_key(KEY_SPACE)),
		GameKeys.keycode_of(_key(KEY_ESCAPE)), GameKeys.keycode_of(_key(KEY_B))],
		[KEY_UP, KEY_DOWN, KEY_LEFT, KEY_RIGHT, KEY_ENTER, KEY_SPACE, KEY_ESCAPE, KEY_B],
		"方向、确认、取消与图鉴键各自命中 InputMap 动作")
	assert_eq(GameKeys.keycode_of(_key(KEY_Z)), 0, "没绑定的键不映射")


func test_gamepad_buttons_use_the_same_actions() -> void:
	var accept := InputEventJoypadButton.new()
	accept.button_index = JOY_BUTTON_A
	var cancel := InputEventJoypadButton.new()
	cancel.button_index = JOY_BUTTON_B
	assert_eq([GameKeys.keycode_of(accept), GameKeys.keycode_of(cancel)],
		[KEY_ENTER, KEY_ESCAPE], "手柄键与键盘走同一张动作表")
	var shoulder := InputEventJoypadButton.new()
	shoulder.button_index = JOY_BUTTON_LEFT_SHOULDER
	assert_eq(GameKeys.keycode_of(shoulder), KEY_M, "左肩键进入地图或战斗信息")
	assert_eq([GameKeys.keycode_of(_key(KEY_A)), GameKeys.keycode_of(_key(KEY_I)),
		GameKeys.keycode_of(_key(KEY_C)), GameKeys.keycode_of(_key(KEY_S)),
		GameKeys.keycode_of(_key(KEY_N))], [KEY_A, KEY_I, KEY_C, KEY_S, KEY_N],
		"附加快捷键使用对应功能的首字母")


func test_press_and_release_detection() -> void:
	var down := _key(KEY_ENTER)
	down.pressed = true
	var echo := _key(KEY_ENTER)
	echo.pressed = true
	echo.echo = true
	var up := _key(KEY_ENTER)
	assert_eq([GameKeys.is_pressed(down), GameKeys.is_pressed(echo), GameKeys.is_released(up)],
		[true, false, true], "自动重复不算新按下，松开能识别")


func test_gamepad_hints_follow_the_last_input_device() -> void:
	var hints: CanvasLayer = GamepadHints.instantiate()
	add_child_autofree(hints)
	var button := InputEventJoypadButton.new()
	button.pressed = true
	hints.observe(button)
	hints.present("A:确认 B:返回")
	assert_true(hints.get_node("Bar").visible)
	assert_eq(hints.get_node("Bar/Label").text, "A:确认 B:返回")
	var label: Label = hints.get_node("Bar/Label")
	var hint := "方向:移动  A:交互  B:菜单  Y:图鉴  LB:地图  RB:存档  START:网络"
	var width := label.get_theme_font("font").get_string_size(hint,
		HORIZONTAL_ALIGNMENT_LEFT, -1, label.get_theme_font_size("font_size")).x
	assert_lte(width, label.size.x, "野外手柄提示不能溢出屏幕")
	var key := _key(KEY_ENTER)
	key.pressed = true
	hints.observe(key)
	assert_false(hints.get_node("Bar").visible)


func test_number_pad_reads_physical_and_keypad_digits() -> void:
	assert_eq(NumberPad.digit_of(_key(KEY_2)), 2)
	assert_eq(NumberPad.digit_of(_key(KEY_KP_9)), 9)
	assert_eq(NumberPad.digit_of(_key(KEY_A)), -1)
