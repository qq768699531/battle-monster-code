extends "res://tests/unit/gut_case.gd"

const INFO_SCENE := preload("res://game/field/guild/guild_info/guild_info.tscn")


func test_opens_real_advice_pages() -> void:
	var view = INFO_SCENE.instantiate()
	add_child_autofree(view)
	view.present(AssetCatalog)
	assert_true(view.visible, "会长的建议页应正常打开")
	assert_gt(view.page_count, 0, "原版建议正文应被加载")


func test_long_page_scrolls_and_page_change_resets_scroll() -> void:
	var assets := FakeAssets.new()
	add_child_autofree(assets)
	var view = INFO_SCENE.instantiate()
	add_child_autofree(view)
	view.present(assets)
	view.window.stop_transition()
	view.handle_key("ArrowDown")
	assert_eq(view.scroll, 1, "长正文可以向下滚动")
	view.handle_key("ArrowRight")
	assert_eq([view.page, view.scroll], [1, 0], "翻页后回到正文首行")


func test_navigation_icons_exist() -> void:
	var state := INFO_SCENE.get_state()
	var icons := {}
	for index in range(state.get_node_count()):
		var node_name := str(state.get_node_name(index))
		if node_name in ["PreviousArrow", "NextArrow", "Back"]:
			icons[node_name] = state.get_node_instance(index) != null
	assert_eq(icons, {"PreviousArrow": true, "NextArrow": true, "Back": true},
		"左右角标和 BACK 页脚均有视觉资源")


func test_mouse_navigation_and_scrollbar() -> void:
	var assets := FakeAssets.new()
	add_child_autofree(assets)
	var view = INFO_SCENE.instantiate()
	add_child_autofree(view)
	view.present(assets)
	view.window.stop_transition()
	await get_tree().process_frame
	_click(Vector2(289, 190))
	assert_eq(view.scroll, 1, "点击下滚动箭头")
	_click(Vector2(289, 90))
	assert_eq(view.scroll, 0, "点击上滚动箭头")
	_click(Vector2(273, 175))
	assert_eq(view.scroll, 1, "点击下箭头的扩展触控区域")
	_click(Vector2(273, 105))
	assert_eq(view.scroll, 0, "点击上箭头的扩展触控区域")
	_click(Vector2(305, 120))
	assert_eq(view.page, 1, "点击右角标翻到下一页")
	_click(Vector2(95, 120))
	assert_eq(view.page, 0, "点击左角标翻回上一页")
	watch_signals(view)
	_click(Vector2(289, 215))
	await get_tree().create_timer(0.3).timeout
	assert_signal_emitted(view, "closed", "点击 BACK 关闭窗口")


func _click(point: Vector2) -> void:
	for pressed in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = pressed
		event.position = point
		event.global_position = point
		get_tree().root.push_input(event, true)


class FakeAssets extends Node:
	func has_text(_source: String) -> bool:
		return true

	func text_messages(_source: String) -> Dictionary:
		return {0: "First", 1: "A ".repeat(200), 2: "Second", 3: "Short"}

	func text_message(_source: String, _record: int) -> String:
		return "Advice"

	func load_sprite(id: String) -> Texture2D:
		return AssetCatalog.load_sprite(id)
