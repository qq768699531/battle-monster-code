extends "res://tests/unit/gut_case.gd"

const SettingsScene = preload("res://game/prime/settings/settings_view/settings_view.tscn")
const SettingsStore = preload("res://game/prime/settings/prime_settings_store/prime_settings_store.gd")
const TouchControls = preload("res://game/field/runtime/touch_controls/touch_controls.gd")
const Msg = preload("res://engine/ui/msg/msg.gd")

## 环境设定页：内容挂在通用窗口的 `Content` 下，而 `Content` 的显隐挂在窗口自己的 `open` 动画轨道上。
## 页面只负责在跨过 0 的那一帧播 `open_window()`——不手写 `Content.visible`，也不逐相位改 `phase`。
## 命中区是拼坐标的，所以页面里的 Control 必须整层让出鼠标（IGNORE），点击才能落到 `entry` 的
## `_unhandled_input`；`Body` 铺满 400×240，没让出时所有按钮都点不到。
func test_present_open_phase_shows_window_content() -> void:
	var view: Control = SettingsScene.instantiate()
	add_child_autofree(view)
	var catalog: Node = get_tree().root.get_node("AssetCatalog")
	assert_true(view.configure(catalog), "设定页配置成功")
	view.present({"scene": 12, "window_state": 4, "settings": SettingsStore.load_settings(),
		"settings_selected": 0, "settings_touch_style": TouchControls.Style.PRIME_WINDOW})
	assert_true(view.window.is_transitioning(), "present 触发通用窗口的 open 动画")
	# 动画 0.15 s；用例里直接推到尾，不真等——内容显隐就在这条轨道上。
	(view.window.get_node("AnimationPlayer") as AnimationPlayer).advance(0.2)
	var body: Control = view.get_node("Window/Content/Body")
	assert_eq([view.window.get_node("Content").visible, body.mouse_filter],
		[true, Control.MOUSE_FILTER_IGNORE], "开窗后内容可见，且整页不吃鼠标")
