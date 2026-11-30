extends "res://tests/unit/gut_case.gd"

const SettingsScene = preload("res://game/prime/settings/settings_view/settings_view.tscn")
const SettingsStore = preload("res://game/prime/settings/prime_settings_store/prime_settings_store.gd")
const TouchControls = preload("res://game/field/runtime/touch_controls/touch_controls.gd")


func _present(view: Control, state: int) -> void:
	view.present({"scene": 12, "window_state": state, "settings": SettingsStore.load_settings(),
		"settings_selected": 0, "settings_touch_style": TouchControls.Style.PRIME_WINDOW})


## 首次打开的第一帧就要有字：标题与五行文字不能等 `window_state` 爬到 4 才填（那时窗已经淡入了）。
func test_first_frame_fills_row_text() -> void:
	var view: Control = SettingsScene.instantiate()
	add_child_autofree(view)
	var catalog: Node = get_tree().root.get_node("AssetCatalog")
	assert_true(view.configure(catalog), "设定页配置成功")
	_present(view, 1)
	var caption = view.get_node("Window/Content/Body/Row0/Content/Caption")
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
	_present(view, 4)
	# 动画 0.15 s；用例里直接推到尾，不真等——内容显隐就在这条轨道上。
	(view.window.get_node("AnimationPlayer") as AnimationPlayer).advance(0.2)
	var body: Control = view.get_node("Window/Content/Body")
	assert_eq([view.window.get_node("Content").visible, body.mouse_filter],
		[true, Control.MOUSE_FILTER_IGNORE], "开窗后内容可见，且整页不吃鼠标")
