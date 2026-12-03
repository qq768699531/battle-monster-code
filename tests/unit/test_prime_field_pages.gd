extends "res://tests/unit/gut_case.gd"

const Entry = preload("res://game/prime/entry/entry.gd")
const MainScene = preload("res://main.tscn")
const MenuView = preload("res://game/menu/screen/menu_view/menu_view.gd")
const Prime = preload("res://game/prime/title/prime_title_runtime/prime_title_runtime.gd")


class FieldPageEntry extends Entry:
	func _ready() -> void:
		# 只初始化共享页面，不启动预载、网络及用户存档迁移。
		_runtime = PrimeTitleRuntime.new()
		_prime_view.region_pressed.connect(_on_region_pressed)
		_prime_view.region_released.connect(_on_region_released)
		_prime_view_configured = _prime_view.configure(AssetCatalog)
		_load_prime_pages()
		set_process(false)
		set_process_input(false)


class FieldHost extends Node2D:
	var menu_open := true
	var menu_view: Control
	var focused := true

	func set_focused(value: bool) -> void:
		focused = value


func _entry() -> Node2D:
	var entry: Node2D = MainScene.instantiate()
	entry.set_script(FieldPageEntry)
	add_child_autofree(entry)
	var field := FieldHost.new()
	autofree(field)
	field.menu_view = MenuView.new()
	autofree(field.menu_view)
	field.menu_view.shared_page_requested.connect(entry._open_field_page)
	entry._field = field
	assert_true(entry._prime_view_configured)
	return entry


func _close_page(entry: Node2D) -> void:
	entry._runtime.key_repeat(TouchCode.Key.BACK, 1)
	for _frame in range(8):
		var tick: Dictionary = entry._runtime.tick(0.05)
		if entry._runtime.scene == Prime.TITLE:
			entry._finish_field_page()
			return
		entry._render(tick.paint)
	fail_test("共享页面未在有限帧内关闭")


func test_field_option_settings_remains_visible_and_returns_to_menu() -> void:
	var entry := _entry()
	entry._field.menu_view._activate_option(1)
	assert_true(entry._prime_view.is_visible_in_tree(), "野外存在时仍应显示主动打开的设置")
	entry._runtime.window_state = 4
	entry._render(entry._runtime._paint(0.0))
	assert_false(entry._prime_view.regions.is_empty(), "设置页保留触控命中区")
	entry._runtime.key_repeat(TouchCode.Pad.DOWN, 1)
	entry._runtime.tick(0.0)
	assert_eq(entry._runtime.settings_selected, 1, "设置页可移动选中行")
	_close_page(entry)
	assert_eq([entry._prime_view.visible, entry._field.focused,
		entry._field.menu_view.settings_open], [false, true, false])


func test_field_option_help_remains_visible_and_returns_to_menu() -> void:
	var entry := _entry()
	var lines: Array = []
	lines.resize(20)
	lines.fill("text")
	entry._runtime.set_pages(Prime.METHOD, [
		{"title": "First", "lines": lines},
		{"title": "Second", "lines": ["text"]},
	])
	entry._field.menu_view._activate_option(2)
	assert_true(entry._prime_view.is_visible_in_tree(), "野外存在时仍应显示主动打开的帮助")
	entry._runtime.window_state = 4
	entry._render(entry._runtime._paint(0.0))
	_click(Vector2(290, 197))
	entry._runtime.tick(0.0)
	assert_eq(entry._runtime.page_scroll, 1, "点击下箭头滚动一行")
	entry._render(entry._runtime._paint(0.0))
	_click(Vector2(290, 65))
	entry._runtime.tick(0.0)
	assert_eq(entry._runtime.page_scroll, 0, "点击上箭头滚回一行")
	_click(Vector2(305, 120))
	entry._runtime.tick(0.0)
	assert_eq(entry._runtime.page_index, 1, "点击角标可翻页一次")
	entry._render(entry._runtime._paint(0.0))
	_click(Vector2(289, 215))
	entry._runtime.tick(0.0)
	assert_lt(entry._runtime.window_state, 0, "点击 BACK 开始关窗")
	_close_page(entry)
	assert_eq([entry._prime_view.visible, entry._field.focused,
		entry._field.menu_view.help_open], [false, true, false])


func _click(point: Vector2) -> void:
	for pressed in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = pressed
		event.position = point
		event.global_position = point
		get_tree().root.push_input(event, true)


func test_field_without_shared_page_keeps_stale_prime_overlay_hidden() -> void:
	var entry := _entry()
	entry._runtime.scene = Prime.NETWORK
	entry._runtime.modal_state = -1
	entry._runtime.set_notice(Prime.NETWORK, entry._prime_view.notice_resource(Prime.NETWORK))
	entry._render(entry._runtime._paint(0.0))
	assert_false(entry._prime_view.visible, "普通野外仍压住网络回包遗留的 Prime 收框层")
