extends "res://tests/unit/gut_case.gd"

const SettingsScene = preload("res://game/prime/settings/settings_view/settings_view.tscn")
const SettingsStore = preload("res://game/prime/settings/prime_settings_store/prime_settings_store.gd")
const TouchControls = preload("res://game/field/runtime/touch_controls/touch_controls.gd")
const Context = preload("res://game/prime/data/runtime_state/runtime_state.gd")


func _present(view: Control, context: RefCounted) -> void:
	view.present({"scene": 12, "window_state": context.window_state,
		"settings": SettingsStore.load_settings(),
		"settings_selected": 0, "settings_touch_style": TouchControls.Style.PRIME_WINDOW})


## 首次打开的第一帧就要有字：标题与六行文字不能等 `window_state` 爬到 4 才填（那时窗已经淡入了）。
func test_first_frame_fills_row_text() -> void:
	var view: Control = SettingsScene.instantiate()
	add_child_autofree(view)
	var catalog: Node = get_tree().root.get_node("AssetCatalog")
	assert_true(view.configure(catalog), "设定页配置成功")
	var context := Context.new()
	context.window_state = 1
	_present(view, context)
	var caption = view.get_node("Window/Bounds/Content/Layout/Rows/Row0/Content/Caption")
	assert_true(view.window.is_transitioning(), "首帧就开始播通用窗口的 open 动画")
	assert_eq([view.window.get_node("Bounds/Title").text, caption.text], ["环境设定", "速度"],
		"首帧标题与行文字都已填好")


## 内容挂在通用窗口的 `Content` 下，显隐由窗口自己的 `open` 轨道决定；页面只在跨过 0 时播一次。
## 命中区是拼坐标的，所以页面里的 Control 必须整层让出鼠标（IGNORE），点击才能落到 `entry`。
func test_open_phase_shows_window_content() -> void:
	var view: Control = SettingsScene.instantiate()
	add_child_autofree(view)
	var catalog: Node = get_tree().root.get_node("AssetCatalog")
	view.configure(catalog)
	var context := Context.new()
	context.window_state = 1
	_present(view, context)
	view.window.advance_transition(0.2)
	_present(view, context)
	var body: Control = view.get_node("Window/Bounds/Content/Layout/Body")
	assert_eq([view.window.content_visible(), body.mouse_filter],
		[true, Control.MOUSE_FILTER_IGNORE], "开窗后内容可见，且整页不吃鼠标")


func test_settings_content_and_footer_follow_window_transition() -> void:
	var view: Control = SettingsScene.instantiate()
	add_child_autofree(view)
	var catalog: Node = get_tree().root.get_node("AssetCatalog")
	assert_true(view.configure(catalog))
	var context := Context.new()
	context.window_state = 1
	_present(view, context)
	var body := view.get_node("Window/Bounds/Content/Layout/Body") as Control
	var accept := view.get_node("Window/Bounds/FooterLeft") as Control
	var row := view.get_node("Window/Bounds/Content/Layout/Rows/Row0") as Node2D
	var clip := view.get_node("Window/Bounds/Content") as Control
	assert_true(clip.clip_contents)
	assert_almost_eq(clip.get_global_rect().end.y,
		view.window.window_rect().end.y + view.window.get_node("Bounds/Body").offset_bottom, 0.01)
	assert_true(accept.global_position.y >= clip.get_global_rect().end.y)
	assert_true(body.is_visible_in_tree())
	assert_false(accept.is_visible_in_tree())
	assert_almost_eq(accept.global_position.y, view.window.window_rect().end.y - 15.0, 0.01)
	assert_almost_eq(row.global_position.y, view.window.window_rect().position.y + 27.0, 0.01)
	view.window.advance_transition(0.1)
	_present(view, context)
	assert_almost_eq(clip.get_global_rect().end.y,
		view.window.window_rect().end.y + view.window.get_node("Bounds/Body").offset_bottom, 0.01)
	assert_true(body.is_visible_in_tree())
	assert_false(accept.is_visible_in_tree())
	assert_almost_eq(accept.global_position.y, view.window.window_rect().end.y - 15.0, 0.01)
	view.window.advance_transition(0.05)
	_present(view, context)
	assert_true(body.is_visible_in_tree())
	assert_true(accept.is_visible_in_tree())
	var rows: Array = view._rows.get_children()
	assert_eq(rows.size(), SettingsStore.DEFAULTS.size())
	var last: Node2D = rows.back()
	var center: Vector2 = (row.global_position + last.global_position) * 0.5 + row.panel.size * 0.5
	assert_almost_eq(center, view.window.window_rect().get_center(), Vector2.ONE, "六行整体居中")
	assert_lt(last.global_position.y + last.panel.size.y, accept.global_position.y, "末行不遮住页脚")
	context.window_state = -1
	_present(view, context)
	assert_true(body.is_visible_in_tree())
	assert_false(accept.is_visible_in_tree())
	view.window.advance_transition(0.075)
	_present(view, context)
	assert_almost_eq(clip.get_global_rect().end.y,
		view.window.window_rect().end.y + view.window.get_node("Bounds/Body").offset_bottom, 0.01)
	assert_almost_eq(accept.global_position.y, view.window.window_rect().end.y - 15.0, 0.01)
	view.window.advance_transition(0.075)
	_present(view, context)
	assert_false(body.is_visible_in_tree())
