extends "res://tests/unit/gut_case.gd"

const GameKeys = preload("res://engine/input/game_keys.gd")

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


func test_press_and_release_detection() -> void:
	var down := _key(KEY_ENTER)
	down.pressed = true
	var echo := _key(KEY_ENTER)
	echo.pressed = true
	echo.echo = true
	var up := _key(KEY_ENTER)
	assert_eq([GameKeys.is_pressed(down), GameKeys.is_pressed(echo), GameKeys.is_released(up)],
		[true, false, true], "自动重复不算新按下，松开能识别")
