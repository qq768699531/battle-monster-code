extends "res://tests/unit/gut_case.gd"

const GameKeys = preload("res://engine/input/game_keys.gd")
const GamepadHintsScene = preload("res://engine/ui/gamepad_hints/gamepad_hints.tscn")
const NumberPad = preload("res://engine/input/virtual_number_pad.gd")
const IdInput = preload("res://game/prime/pages/id_input/id_input.gd")
const Prime = preload("res://game/prime/title/prime_title_runtime/prime_title_runtime.gd")
const WindowScene = preload("res://engine/ui/window_transition/window_transition.tscn")
const WindowTransition = preload("res://engine/ui/window_transition/window_transition.gd")
const Entry = preload("res://game/prime/entry/entry.gd")
const BattleSession = preload("res://game/prime/network/battle_session/battle_session.gd")
const FieldRuntime = preload("res://game/field/runtime/field_runtime/field_runtime.gd")
const FieldActors = preload("res://game/field/runtime/field_actors/field_actors.gd")

class AirshipField:
	extends "res://game/field/runtime/field_runtime/field_runtime.gd"

	var received_keys: Array[int] = []

	func _press_field_key(key: int) -> void:
		received_keys.append(key)


class DialogueField:
	extends "res://game/field/runtime/field_runtime/field_runtime.gd"

	var actions: Array[String] = []

	func can_control_map() -> bool:
		return focused and dialogue.is_empty() and not menu_open and battle_view == null

	func confirm_dialogue() -> bool:
		actions.append("confirm")
		return true

	func cancel_dialogue() -> bool:
		actions.append("cancel")
		return true

	func _open_menu() -> void:
		actions.append("menu")

	func _refresh() -> void:
		pass


class MenuReceiver extends Control:
	var keys: Array[String] = []

	func press(key: String) -> void:
		keys.append(key)


class FooterField extends FieldRuntime:
	var keys: Array[int] = []

	func press(key: int) -> void:
		keys.append(key)


class StickField:
	extends "res://game/field/runtime/field_runtime/field_runtime.gd"

	var hero := {"id": 0, "x": 1.0, "y": 1.0, "direction": 32, "lastDirection": 32, "action": 0}

	func can_control_map() -> bool:
		return focused and battle_view == null

	func _actor(_id: int) -> Dictionary:
		return hero

	func _sync_actors() -> void:
		pass

	func _motions_paused() -> bool:
		return false


class StickEntry extends Entry:
	func _ready() -> void:
		set_process_input(false)


class StickBattleView extends "res://game/battle/presentation/battle_view/battle_view.gd":
	var commands: Array[String] = []
	var target_changes: Array[int] = []

	func _request_command(action: String) -> void:
		commands.append(action)

	func _change_target(change: int) -> void:
		target_changes.append(change)

## 键盘/手柄经 InputMap 动作折成游戏键码；鼠标与触控不走这里（它们是 Control）。

func _key(keycode: int) -> InputEventKey:
	var event := InputEventKey.new()
	event.physical_keycode = keycode
	return event


func _stick_field() -> StickField:
	var field := StickField.new()
	var map := BattleMap.new()
	var rows: Array = []
	for y: int in range(8):
		var row: Array = []
		row.resize(8)
		row.fill(0)
		rows.append(row)
	assert_true(map.setup_terrain({"width_tiles": 8, "height_tiles": 8, "cell_flags": rows}))
	add_child_autofree(map)
	var actors := FieldActors.new()
	add_child_autofree(actors)
	actors.configure(AssetCatalog)
	actors.set_collision_map(map)
	actors.sync([field.hero], [])
	field._actors = actors
	actors.motion_cancelled.connect(field._on_actor_motion_cancelled)
	return field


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
		[KEY_ENTER, KEY_BACKSPACE], "手柄确认与取消映射到独立动作")
	var menu := InputEventJoypadButton.new()
	menu.button_index = JOY_BUTTON_START
	assert_eq([GameKeys.keycode_of(menu), GameKeys.keycode_of(_key(KEY_BACKSPACE))],
		[KEY_ESCAPE, KEY_ESCAPE], "START 与键盘菜单快捷键保持原有行为")
	var shoulder := InputEventJoypadButton.new()
	shoulder.button_index = JOY_BUTTON_LEFT_SHOULDER
	assert_eq(GameKeys.keycode_of(shoulder), KEY_M, "通用左肩键进入战斗信息")
	assert_eq([GameKeys.keycode_of(_key(KEY_A)), GameKeys.keycode_of(_key(KEY_I)),
		GameKeys.keycode_of(_key(KEY_C)), GameKeys.keycode_of(_key(KEY_S)),
		GameKeys.keycode_of(_key(KEY_W))], [KEY_A, KEY_I, KEY_C, KEY_S, KEY_W],
		"附加快捷键使用对应功能的首字母")


func test_field_shoulders_follow_layout_without_changing_other_contexts() -> void:
	var field := AirshipField.new()
	var button := InputEventJoypadButton.new()
	button.pressed = true
	button.button_index = JOY_BUTTON_LEFT_SHOULDER
	field.handle_key(button)
	button.button_index = JOY_BUTTON_RIGHT_SHOULDER
	field.handle_key(button)
	assert_eq(field.received_keys, [TouchCode.Key.HELP, field.FieldKey.MAP],
		"野外左肩存档、右肩地图")
	assert_eq(GameKeys.keycode_of(button), KEY_S, "通用右肩键仍用于战斗捕获和市场等级排序")
	var save := _key(KEY_S)
	var map := _key(KEY_M)
	save.pressed = true
	map.pressed = true
	field.handle_key(save)
	field.handle_key(map)
	assert_eq(field.received_keys, [TouchCode.Key.HELP, field.FieldKey.MAP,
		TouchCode.Key.HELP, field.FieldKey.MAP], "键盘存档和地图快捷键不变")
	field.free()


func test_dialogue_gamepad_confirm_and_cancel_do_not_open_menu() -> void:
	var field := DialogueField.new()
	field.dialogue = {"ordinary": true}
	var button := InputEventJoypadButton.new()
	button.button_index = JOY_BUTTON_A
	button.pressed = true
	field.handle_key(button)
	button.button_index = JOY_BUTTON_B
	field.handle_key(button)
	button.pressed = false
	field.handle_key(button)
	assert_eq(field.actions, ["confirm", "cancel"], "手柄 A 继续、B 退出，松开不重复触发")
	field.dialogue = {}
	button.pressed = true
	field.handle_key(button)
	assert_eq(field.actions, ["confirm", "cancel"], "野外 B 不打开菜单")
	button.button_index = JOY_BUTTON_START
	field.handle_key(button)
	var escape := _key(KEY_ESCAPE)
	escape.pressed = true
	field.handle_key(escape)
	var backspace := _key(KEY_BACKSPACE)
	backspace.pressed = true
	field.handle_key(backspace)
	assert_eq(field.actions, ["confirm", "cancel", "menu", "menu", "menu"],
		"START、键盘 ESC 和退格保持原有菜单行为")
	var menu := MenuReceiver.new()
	field.menu_view = menu
	button.button_index = JOY_BUTTON_B
	field.handle_key(button)
	assert_eq(menu.keys, ["Escape"], "菜单打开时 B 仍然返回")
	field.menu_view = null
	field.battle_view = menu
	field.handle_key(button)
	assert_eq(menu.keys, ["Escape", "Escape"], "战斗中 B 仍然取消")
	field.battle_view = null
	menu.free()
	field.free()


func test_press_and_release_detection() -> void:
	var down := _key(KEY_ENTER)
	down.pressed = true
	var echo := _key(KEY_ENTER)
	echo.pressed = true
	echo.echo = true
	var up := _key(KEY_ENTER)
	assert_eq([GameKeys.is_pressed(down), GameKeys.is_pressed(echo), GameKeys.is_released(up)],
		[true, false, true], "自动重复不算新按下，松开能识别")


func test_left_stick_deadzone_direction_release_and_disconnect() -> void:
	var field := _stick_field()
	var event := InputEventJoypadMotion.new()
	event.device = 0
	event.axis = JOY_AXIS_LEFT_X
	event.axis_value = 0.1
	field.handle_stick(event)
	assert_eq(field._walk_direction, Vector2i.ZERO, "死区内不移动")
	event.axis_value = 0.8
	field.handle_stick(event)
	event.axis = JOY_AXIS_LEFT_Y
	event.axis_value = -0.4
	field.handle_stick(event)
	assert_true(field._walk_stick.direction.is_equal_approx(Vector2(0.8, -0.4).normalized()) and \
		field.hero.lastDirection == FieldAction.Facing.RIGHT and \
		field.hero.direction == (FieldAction.Facing.RIGHT | FieldAction.Facing.UP),
		"斜向保留连续角度并以主轴选择动画，记录另一轴朝向")
	field._push_walk_direction(Vector2i.DOWN)
	event.axis = JOY_AXIS_LEFT_X
	event.axis_value = 0.0
	field.handle_stick(event)
	event.axis = JOY_AXIS_LEFT_Y
	field.handle_stick(event)
	assert_eq(field._walk_direction, Vector2i.DOWN, "摇杆回中后恢复仍按住的方向键")
	event.axis_value = -0.8
	field.handle_stick(event)
	field._on_joy_connection_changed(0, false)
	assert_eq([field._walk_direction, field._walk_stick.direction], [Vector2i.DOWN, Vector2.ZERO],
		"断开手柄后停止摇杆并恢复仍按住的方向键")
	field._release_walk_direction(Vector2i.DOWN)
	assert_eq(field.hero.action, FieldAction.Hero.IDLE, "松开所有输入后回待机")
	field.free()


func test_left_stick_preserves_continuous_motion_direction() -> void:
	var field: StickField = _stick_field()
	var actor: FieldActor = field._actors._actors[0]["group"]
	var event: InputEventJoypadMotion = InputEventJoypadMotion.new()
	event.axis = JOY_AXIS_LEFT_X
	event.axis_value = 0.8
	field.handle_stick(event)
	var motion_id: int = field._manual_motion_id
	event.axis = JOY_AXIS_LEFT_Y
	event.axis_value = -0.4
	field.handle_stick(event)
	assert_true(actor._manual_velocity.is_equal_approx(Vector2(0.8, -0.4).normalized() * 120.0),
		"非轴对齐摇杆应保持角度和走路速度")
	event.axis_value = -0.8
	field.handle_stick(event)
	assert_true(actor._manual_velocity.is_equal_approx(Vector2(1.0, -1.0).normalized() * 160.0),
		"斜向推满应保持角度并按径向幅度跑步")
	assert_eq(field._manual_motion_id, motion_id, "持续换向不应重启公共移动")
	event.axis = JOY_AXIS_LEFT_X
	event.axis_value = 0.0
	field.handle_stick(event)
	assert_true(actor._manual_velocity.is_equal_approx(Vector2.UP * 120.0),
		"释放横轴后应保留纵轴方向和对应速度")
	event.axis = JOY_AXIS_LEFT_Y
	field.handle_stick(event)
	assert_false(actor.has_active_motion(), "释放两个轴后应停止移动")
	field.free()


func test_left_stick_strength_changes_walk_and_run_without_repressing() -> void:
	var field := _stick_field()
	var event := InputEventJoypadMotion.new()
	event.axis = JOY_AXIS_LEFT_X
	event.axis_value = 0.45
	field.handle_stick(event)
	assert_eq(field.hero.action, FieldAction.Hero.WALK, "轻推摇杆走路")
	event.axis_value = 0.949
	field.handle_stick(event)
	assert_eq(field.hero.action, FieldAction.Hero.WALK, "跑步阈值以下仍走路")
	event.axis_value = 0.95
	field.handle_stick(event)
	assert_eq(field.hero.action, FieldAction.Hero.RUN, "同方向达到跑步阈值立即跑步")
	event.axis_value = 0.5
	field.handle_stick(event)
	assert_eq(field.hero.action, FieldAction.Hero.WALK, "幅度减小时恢复走路")
	event.axis_value = 0.7
	field.handle_stick(event)
	event.axis = JOY_AXIS_LEFT_Y
	event.axis_value = 0.7
	field.handle_stick(event)
	assert_eq(field.hero.action, FieldAction.Hero.RUN, "斜向按径向幅度判断跑步")
	field._start_manual_walk(Vector2i.DOWN)
	field._release_walk_direction(Vector2i.DOWN)
	field._start_manual_walk(Vector2i.DOWN)
	event.axis = JOY_AXIS_LEFT_X
	event.axis_value = 0.0
	field.handle_stick(event)
	event.axis = JOY_AXIS_LEFT_Y
	field.handle_stick(event)
	assert_eq(field.hero.action, FieldAction.Hero.RUN, "摇杆回中后恢复按键跑步状态")
	field._release_walk_direction(Vector2i.DOWN)
	field.free()


func test_left_stick_deadzone_threshold() -> void:
	var field := _stick_field()
	var event := InputEventJoypadMotion.new()
	event.axis = JOY_AXIS_LEFT_X
	event.axis_value = 0.4
	field.handle_stick(event)
	assert_eq(field._walk_direction, Vector2i.ZERO, "达到死区边界仍不移动")
	event.axis_value = 0.41
	field.handle_stick(event)
	assert_eq(field._walk_direction, Vector2i.RIGHT, "超过死区后立即移动")
	event.axis_value = 0.39
	field.handle_stick(event)
	assert_eq(field._walk_direction, Vector2i.ZERO, "回到死区立即停止")
	event.axis_value = -0.39
	field.handle_stick(event)
	assert_eq([field._walk_direction, field.hero.action], [Vector2i.ZERO, FieldAction.Hero.IDLE],
		"死区内的反向输入不重新启动")
	event.axis_value = -0.41
	field.handle_stick(event)
	assert_eq(field._walk_direction, Vector2i.LEFT, "超过死区后立即反向移动")
	field.free()


func test_entry_stick_only_moves_in_field_and_never_controls_battle() -> void:
	var entry := StickEntry.new()
	for node_name: String in ["Title", "Background", "PrimeView"]:
		var node := Node2D.new()
		node.name = node_name
		entry.add_child(node)
	add_entry_overlay_fixture(entry)
	add_child_autofree(entry)
	var walking := _stick_field()
	entry._field = walking
	var event := InputEventJoypadMotion.new()
	event.axis = JOY_AXIS_LEFT_X
	event.axis_value = 0.8
	entry._input(event)
	assert_eq(walking._walk_direction, Vector2i.RIGHT, "野外仍可用摇杆行走")
	entry._field = null
	walking.free()
	var field := FieldRuntime.new()
	var battle := StickBattleView.new()
	battle.phase = "command"
	field.battle_view = battle
	entry._field = field
	event.axis_value = -0.8
	entry._input(event)
	event.axis = JOY_AXIS_LEFT_Y
	event.axis_value = -0.8
	entry._input(event)
	assert_true(battle.commands.is_empty(), "野外战斗摇杆不触发轮盘指令")
	battle.phase = "target"
	event.axis_value = 1.0
	entry._input(event)
	assert_true(battle.target_changes.is_empty(), "野外战斗摇杆不切换目标")
	var session := BattleSession.new()
	session.battle_view = battle
	entry._battle_session = session
	event.axis = JOY_AXIS_LEFT_X
	event.axis_value = 0.8
	entry._input(event)
	assert_true(battle.target_changes.is_empty(), "联网战斗摇杆不切换目标")
	var button := InputEventJoypadButton.new()
	button.button_index = JOY_BUTTON_DPAD_RIGHT
	button.pressed = true
	entry._input(button)
	assert_eq(battle.target_changes, [1], "联网战斗仍可用十字键选择目标")
	entry._battle_session = null
	battle.phase = "command"
	button.button_index = JOY_BUTTON_DPAD_LEFT
	entry._input(button)
	assert_eq(battle.commands, ["skill"], "野外战斗仍可用十字键选择指令")
	entry._field = null
	session.free()
	field.battle_view = null
	field.free()
	battle.free()


func test_gamepad_hints_toggle_and_slide_only_for_gamepad() -> void:
	var hints: CanvasLayer = GamepadHintsScene.instantiate()
	add_child_autofree(hints)
	var button := InputEventJoypadButton.new()
	button.button_index = JOY_BUTTON_BACK
	button.pressed = true
	assert_true(hints.observe(button))
	hints.present("A:确认 B:返回")
	var bar: Control = hints.get_node("Bar")
	var animation: AnimationPlayer = hints.get_node("AnimationPlayer")
	animation.advance(0.1)
	assert_true(bar.position.y > -15.0 and bar.position.y < 0.0, "手柄按键让提示滑入")
	button.pressed = false
	assert_true(hints.observe(button), "松开切换键也不会传给游戏")
	button.pressed = true
	hints.observe(button)
	animation.advance(0.2)
	assert_eq(bar.position.y, -15.0, "滑入途中再次按键能反向滑出")
	hints.observe(button)
	animation.advance(0.2)
	assert_eq(bar.position.y, 0.0)
	assert_eq(hints.get_node("Bar/Label").text, "A:确认 B:返回  VIEW:提示")
	var label: Label = hints.get_node("Bar/Label")
	assert_eq(label.texture_filter, CanvasItem.TEXTURE_FILTER_PARENT_NODE,
		"手柄提示文字应跟随画面设置切换鲜明和柔和")
	var hint := "方向:移动 START:菜单 A:交互 X:飞艇 Y:图鉴 LB:存档 RB:地图  VIEW:提示"
	var width := label.get_theme_font("font").get_string_size(hint,
		HORIZONTAL_ALIGNMENT_LEFT, -1, label.get_theme_font_size("font_size")).x
	assert_lte(width, label.size.x, "野外手柄提示不能溢出屏幕")
	var key := _key(KEY_ENTER)
	key.pressed = true
	assert_false(hints.observe(key))
	animation.advance(0.2)
	assert_eq(bar.position.y, -15.0, "键盘输入收起提示")
	button.button_index = JOY_BUTTON_A
	assert_false(hints.observe(button))
	assert_eq(bar.position.y, -15.0, "其他手柄按键不会重新展开")


func test_number_pad_reads_physical_and_keypad_digits() -> void:
	assert_eq(NumberPad.digit_of(_key(KEY_2)), 2)
	assert_eq(NumberPad.digit_of(_key(KEY_KP_9)), 9)
	assert_eq(NumberPad.digit_of(_key(KEY_A)), -1)


func test_id_pad_navigation_only_selects_digits() -> void:
	var positions: Array[int] = []
	for cursor in NumberPad.DIGITS.size():
		for key in [NumberPad.Key.UP, NumberPad.Key.DOWN, NumberPad.Key.LEFT, NumberPad.Key.RIGHT]:
			positions.append(NumberPad.move_digit(cursor, key))
	assert_true(positions.all(func(value: int) -> bool: return value in range(NumberPad.DIGITS.size())),
		"方向键只在十个数字间移动，不选中 OK、CLR 或空位")
	var editor := IdInput.NumericInput.new()
	editor.focus(true)
	editor.handle(TouchCode.Key.OK, "12", 11)
	editor.cursor = NumberPad.move_digit(7, NumberPad.Key.DOWN)
	var action := IdInput.edit(editor, "12", NumberPad.Key.DIGIT)
	assert_eq([editor.value, editor.cursor, action], ["120", 9, IdInput.Action.NONE],
		"最后一行的 0 可以输入，不会退格或提交")
	assert_eq([NumberPad.move_digit(9, NumberPad.Key.LEFT), NumberPad.move_digit(9, NumberPad.Key.RIGHT),
		NumberPad.move_digit(9, NumberPad.Key.UP)], [9, 9, 7], "0 的左右空位不获得焦点")


func test_id_input_selection_editing_and_full_confirmation() -> void:
	var editor := IdInput.NumericInput.new()
	IdInput.edit(editor, "", 101)
	var inactive: String = editor.value
	editor.focus(true)
	IdInput.edit(editor, "", 101)
	assert_eq([inactive, editor.value], ["", ""], "未选中或未编辑时不能输入")
	var entered := IdInput.edit(editor, "", TouchCode.Key.OK)
	assert_eq([editor.state, editor.value, entered],
		[IdInput.State.EDITING, "", IdInput.Action.NONE], "选中行的 OK 只进入编辑")
	IdInput.edit(editor, "", 101)
	var exited := IdInput.edit(editor, editor.value, TouchCode.Key.BACK)
	assert_eq([editor.state, editor.value, exited],
		[IdInput.State.SELECTED, "", IdInput.Action.NONE], "空行 CLR 回选中，不离开编号行")
	IdInput.edit(editor, "01987654321", TouchCode.Key.OK)
	var confirmed := IdInput.edit(editor, "01987654321", TouchCode.Key.OK)
	assert_eq([editor.value, confirmed, editor.state],
		["01987654321", IdInput.Action.SUBMIT, IdInput.State.SELECTED],
		"编辑中的确认结束输入并推进焦点")


func test_numeric_inputs_keep_independent_cancel_snapshots() -> void:
	var first := IdInput.NumericInput.new()
	var second := IdInput.NumericInput.new()
	first.focus(true)
	second.focus(true)
	first.handle(TouchCode.Key.OK, "12", 11)
	second.handle(TouchCode.Key.OK, 2, 25)
	first.handle(103, "12", 11)
	second.handle(109, 2, 25)
	assert_eq([first.value, second.value], ["123", 25], "编号和金币按各自的限制输入")
	first.handle(TouchCode.Key.BACK, first.value, 11)
	assert_eq([first.value, first.state, second.state], ["12", first.State.SELECTED, second.State.EDITING],
		"取消只恢复当前字段，另一字段继续编辑")


func test_window_middle_shortcut_matches_visible_footer_and_blocks_dialog() -> void:
	UiWindows.set_background(Image.create(400, 240, false, Image.FORMAT_RGBA8))
	var window: Control = WindowScene.instantiate()
	add_child_autofree(window)
	window.phase = WindowTransition.BoxPhase.STABLE
	assert_true(window.configure_footer_options(AssetCatalog, [WindowTransition.WindowFooter.Glyph.DETAIL]))
	var entry := Entry.new()
	add_entry_overlay_fixture(entry)
	entry._runtime = Prime.new()
	entry._runtime.scene = entry._runtime.NETWORK
	entry._runtime.window_state = 4
	entry._runtime.network_battle_zone = true
	var zone := entry._runtime.battle_zone_runtime
	zone.page = zone.Page.FRIENDLY
	zone.entries = [{"username": "bob"}]
	var triggered: Array[int] = []
	for gamepad in [false, true]:
		var event: InputEvent
		if gamepad:
			var button := InputEventJoypadButton.new()
			button.button_index = JOY_BUTTON_X
			button.pressed = true
			event = button
		else:
			var keyboard := _key(KEY_SPACE)
			keyboard.pressed = true
			event = keyboard
		_dispatch_id_event(entry, event)
		triggered.append(zone.modal_id)
		entry._runtime.modal_state = 0
		zone.modal_id = 0
	assert_eq(triggered, [278, 278], "空格和 X 都触发好友页可见中键的删除确认，不选中对手")
	var field := FooterField.new()
	var extra := InputEventJoypadButton.new()
	extra.button_index = JOY_BUTTON_X
	extra.pressed = true
	field.handle_key(extra)
	assert_eq(field.keys, [KEY_SPACE], "野外服务窗口的 X 也沿用空格中键动作")
	var dialog: Control = WindowScene.instantiate()
	dialog.kind = WindowTransition.BoxKind.BOX2
	dialog.hide()
	add_child_autofree(dialog)
	dialog.open_window()
	assert_true(dialog.window_open(), "确认框须通过开窗流程登记")
	assert_false(UiWindows.footer_available(WindowTransition.FooterSlot.MIDDLE),
		"确认框开窗时禁止触发下层窗口的中键")
	dialog.advance_transition(1.0)
	assert_false(UiWindows.footer_available(WindowTransition.FooterSlot.MIDDLE),
		"确认框稳态时禁止触发下层窗口的中键")
	assert_false(entry._handle_prime_key_event(extra), "确认框打开时手柄 X 不触发下层中键")
	dialog.close_window()
	dialog.advance_transition(1.0)
	assert_true(UiWindows.footer_available(WindowTransition.FooterSlot.MIDDLE),
		"确认框关闭后恢复窗口中键")
	assert_true(window.set_footer_options([]))
	assert_false(entry._handle_prime_key_event(extra), "没有中键时 X 不冒充 OK")
	entry.free()
	field.free()


func _dispatch_id_event(entry: Entry, event: InputEvent) -> void:
	assert_true(entry._handle_prime_key_event(event))
	entry._runtime._dispatch_key(entry._runtime._keys.pop_front())


func test_id_add_bindings_for_keyboard_and_gamepad() -> void:
	for friend in [true, false]:
		for gamepad in [false, true]:
			var context := Prime.new()
			context.scene = context.NETWORK
			context.window_state = 4
			var zone := context.battle_zone_runtime
			var island := context.island_runtime
			if friend:
				zone.network_battle_zone = true
				zone.page = zone.Page.FRIENDLY
				zone.friend_input = true
				zone.own_username = "01123456789"
			else:
				island.open = true
				island.page = island.Page.FAVORITE
				island.input_open = true
				island.my = {"id": "01123456789"}
			var entry := Entry.new()
			add_entry_overlay_fixture(entry)
			entry._runtime = context
			var unrelated := _key(KEY_W)
			unrelated.pressed = true
			assert_false(entry._handle_prime_key_event(unrelated), "野外飞艇快捷键 W 不提交编号")
			var events := _id_add_events(gamepad)
			for index in 5:
				_dispatch_id_event(entry, events[index])
			var input_text: String
			if friend:
				input_text = zone.friend_name
			else:
				input_text = island.input_text
			assert_eq(input_text, "2",
				"方向选数字，空格/X 输入，退格/Y 删除一位")
			if friend:
				zone.friend_name = "01987654321"
			else:
				island.input_text = "01987654321"
			_dispatch_id_event(entry, events[5])
			if friend:
				assert_true(zone.friend_submit_selected)
			else:
				assert_true(island.input_submit_selected)
			_dispatch_id_event(entry, events[6])
			if friend:
				assert_true(not zone.friend_input and zone.modal_id == 271,
					"满 11 位后 Enter/A 触发好友添加确认")
			else:
				assert_eq(context._pending_effects.back().action,
					{"kind": "island-favorite-add", "id": "01987654321"},
					"满 11 位后 Enter/A 提交喜欢岛编号")
			entry.free()


func _id_add_events(gamepad: bool) -> Array[InputEvent]:
	var events: Array[InputEvent] = []
	for binding in [[KEY_ENTER, JOY_BUTTON_A], [KEY_RIGHT, JOY_BUTTON_DPAD_RIGHT],
			[KEY_SPACE, JOY_BUTTON_X], [KEY_BACKSPACE, JOY_BUTTON_Y],
			[KEY_SPACE, JOY_BUTTON_X], [KEY_ENTER, JOY_BUTTON_A], [KEY_ENTER, JOY_BUTTON_A]]:
		if gamepad:
			var event := InputEventJoypadButton.new()
			event.button_index = binding[1]
			event.pressed = true
			events.append(event)
		else:
			var event := _key(binding[0])
			event.pressed = true
			events.append(event)
	return events


func test_gamepad_auto_hint_follows_battle_until_victory() -> void:
	var entry := Entry.new()
	var field := FieldRuntime.new()
	var battle := preload("res://game/battle/presentation/battle_view/battle_view.gd").new()
	entry._gamepad_hints = GamepadHints
	entry._field = field
	field.battle_view = battle
	var hints := []
	for phase in ["action", "victory_exit", "result_opening", "result"]:
		battle.phase = phase
		entry._update_gamepad_hints()
		hints.append(GamepadHints._label.text.contains("Y:自动"))
	assert_eq(hints, [true, false, false, false])
	battle.free()
	field.free()
	entry.free()


func test_gamepad_hints_are_global_and_show_id_add_action() -> void:
	await get_tree().process_frame
	var button := InputEventJoypadButton.new()
	button.button_index = JOY_BUTTON_BACK
	button.pressed = true
	var expanded: bool = GamepadHints._expanded
	Input.parse_input_event(button)
	Input.flush_buffered_events()
	assert_true(GamepadHints.get_parent() == get_tree().root and GamepadHints._expanded != expanded,
		"没有野外或 Main 实例时，全局提示仍接收 VIEW")
	var released := button.duplicate() as InputEventJoypadButton
	released.pressed = false
	Input.parse_input_event(released)
	var entry := Entry.new()
	entry._gamepad_hints = GamepadHints
	entry._runtime = Prime.new()
	entry._runtime.scene = entry._runtime.NETWORK
	entry._runtime.window_state = 4
	entry._runtime.network_battle_zone = true
	entry._runtime.battle_zone_runtime.page = entry._runtime.battle_zone_runtime.Page.FRIENDLY
	entry._runtime.battle_zone_runtime.friend_input = true
	entry._update_gamepad_hints()
	assert_eq(GamepadHints._label.text, "A:进入输入  B:返回  VIEW:提示",
		"选中状态只提示进入输入")
	entry._runtime.battle_zone_runtime.dispatch(entry._runtime, TouchCode.Key.OK)
	entry._update_gamepad_hints()
	assert_eq(GamepadHints._label.text,
		"方向:选数字  X:输入  Y:删除  A:完成  B:取消  VIEW:提示",
		"编辑状态提示满位添加和空时退出")
	GamepadHints._set_expanded(false)
	GamepadHints._animation.advance(0.2)
	entry.free()


func test_airship_shortcuts_route_to_the_field_button() -> void:
	var field := AirshipField.new()
	var airship := _key(KEY_W)
	airship.pressed = true
	var legacy := _key(KEY_N)
	legacy.pressed = true
	var airship_button := InputEventJoypadButton.new()
	airship_button.button_index = JOY_BUTTON_X
	airship_button.pressed = true
	field.handle_key(airship)
	field.handle_key(legacy)
	field.handle_key(airship_button)
	assert_eq(field.received_keys, [field.FieldKey.NETWORK,
		field.FieldKey.NETWORK], "W 和手柄 X 走相同的飞艇入口，N 不再触发")
	var auto := _key(KEY_A)
	auto.pressed = true
	field.handle_key(auto)
	airship_button.pressed = false
	field.handle_key(airship_button)
	field.focused = false
	field.handle_key(airship)
	assert_eq(field.received_keys.size(), 2, "A、松开或失焦不触发入口")
	field.free()
