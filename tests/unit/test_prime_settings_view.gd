extends "res://tests/unit/gut_case.gd"

const SettingsScene = preload("res://game/prime/settings/settings_view/settings_view.tscn")
const SettingsStore = preload("res://game/prime/settings/prime_settings_store/prime_settings_store.gd")
const TouchControls = preload("res://game/field/runtime/touch_controls/touch_controls.gd")
const Msg = preload("res://engine/ui/msg/msg.gd")

## 环境设定页：`Body` 由 `set_content()` 挪进 `Window/Content`，页脚路径要能解析到。
## 曾经的 bug 是 `$Content.visible` 指向一个不存在的节点，开页时崩在 null 上。
func test_present_open_phase_resolves_footer_nodes() -> void:
	var view: Control = SettingsScene.instantiate()
	add_child_autofree(view)
	var catalog: Node = get_tree().root.get_node("AssetCatalog")
	assert_true(view.configure(catalog, catalog.text_messages(Msg.SOURCE)), "设定页配置成功")
	view.present({"scene": 12, "window_state": 4, "settings": SettingsStore.load_settings(),
		"settings_selected": 0, "settings_touch_style": TouchControls.Style.PRIME_WINDOW})
	assert_true(view.visible, "相位 4 时整页可见")
	assert_eq(view.window.phase, 4, "窗口开到位")
