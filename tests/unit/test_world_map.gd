extends "res://tests/unit/gut_case.gd"

## 世界地图窗口的打开路径：`open()` 先让画布装好节点表，再标页脚，最后 `show()`＋`open_window()`。
## 曾经页脚调用已被换掉的 `footer.configure()`（现为 `configure_option`），GDScript 在标页脚时
## 抛 Invalid call 直接中断 `open()`，窗口永远不会出现。

const WorldMapScene = preload("res://game/menu/world_map/world_map.tscn")
const WorldMapData = preload("res://content/world_map/world-map.tres")
const WorldMapDataScript = preload("res://engine/data/world_map/world_map_data.gd")
const WorldMapRules = preload("res://game/field/map/world_map_rules/world_map_rules.gd")
const WorldMapCanvas = preload("res://game/menu/world_map/world_map_canvas/world_map_canvas.gd")
const WindowTransition = preload("res://engine/ui/window_transition/window_transition.gd")

var _window: Control


class RecordingCanvas extends WorldMapCanvas:
	var lines: Array = []

	func _line(from: Vector2, to: Vector2) -> void:
		lines.append([from, to])


func test_node_returns_only_dictionary_records() -> void:
	var data := WorldMapDataScript.new()
	data.nodes = {1: {"column": 2}, 2: "invalid"}
	assert_eq(data.node(1), {"column": 2})
	assert_eq(data.node(2), {})
	assert_eq(data.node(3), {})


func test_world_map_projection_preserves_layer_and_duplicate_selection() -> void:
	var data := WorldMapDataScript.new()
	data.nodes = {
		1: {"column": 1, "row": 2, "links": []},
		2: {"column": 1, "row": 2, "links": [3]},
		3: {"column": 3, "row": 0, "links": [2]},
		4: {"column": 101, "row": 1, "links": [4]},
		5: {"column": 99, "row": 99, "links": []},
		6: {"column": 0, "row": 0, "links": []},
	}
	assert_eq(WorldMapRules.layer_ids(data, false), [2, 3])
	assert_eq(WorldMapRules.extents(data, false), Vector2i(4, 3))
	assert_true(WorldMapRules.interior(data, 4))
	assert_eq(WorldMapRules.layer_ids(data, true), [4])


func test_links_and_labels_only_include_original_visible_nodes() -> void:
	var data := WorldMapDataScript.new()
	data.nodes = {
		0: {"column": 1, "row": 0, "links": [1]},
		1: {"column": 1, "row": 1, "links": [0]},
		2: {"column": 0, "row": 0, "links": []},
		3: {"column": 100, "row": 0, "links": [4]},
		4: {"column": 101, "row": 0, "links": [3]},
		5: {"column": 2, "row": 0, "links": [2]},
	}
	var canvas := RecordingCanvas.new()
	canvas._map_layer = _window._canvas._map_layer
	canvas._data = data
	canvas._layer = WorldMapRules.layer_ids(data, false)
	canvas._draw_links()
	assert_eq(canvas.lines.size(), 6, "只连接本层有效节点，每条连接绘制三条实线")
	canvas.free()
	assert_false(WorldMapRules.layer_ids(WorldMapData, false).has(147), "民居没有邻接，不是世界地图节点")
	for interior in [false, true]:
		for map_id: int in WorldMapRules.layer_ids(WorldMapData, interior):
			assert_ne(AssetCatalog.text_message("map/m%d.mif" % map_id, "name"), "",
				"每个有效节点都应有地名")


func before_each() -> void:
	super()
	_window = WorldMapScene.instantiate()
	add_child_autofree(_window)


func test_normal_map_has_ok_and_back_only_after_opening() -> void:
	var map_id := int(WorldMapData.nodes.keys()[0])
	assert_true(_window.open(AssetCatalog, WorldMapData, map_id, {}, {}), "世界地图窗能打开")
	assert_true(_window.visible, "打开后窗口要露出来")
	for slot in [WindowTransition.FooterSlot.LEFT, WindowTransition.FooterSlot.RIGHT]:
		assert_false(_window.window.footer_available(slot))
	_window.window.advance_transition(0.3)
	for slot in [WindowTransition.FooterSlot.LEFT, WindowTransition.FooterSlot.RIGHT]:
		assert_true(_window.window.footer_available(slot))


func test_common_footer_buttons_receive_mouse_input() -> void:
	var map_id := int(WorldMapData.nodes.keys()[0])
	assert_true(_window.open(AssetCatalog, WorldMapData, map_id, {}, {}))
	_window.window.advance_transition(0.3)
	var pressed_slots: Array[int] = []
	_window.window.footer_input.connect(func(slot: int, event: InputEvent) -> void:
		if event is InputEventMouseButton and event.pressed:
			pressed_slots.append(slot))
	for slot in [WindowTransition.FooterSlot.LEFT, WindowTransition.FooterSlot.RIGHT]:
		var point := Vector2(_window.window.footer_rect(slot).get_center())
		for pressed in [true, false]:
			var event := InputEventMouseButton.new()
			event.button_index = MOUSE_BUTTON_LEFT
			event.pressed = pressed
			event.position = point
			event.global_position = point
			get_tree().root.push_input(event, true)
	assert_eq(pressed_slots, [WindowTransition.FooterSlot.LEFT, WindowTransition.FooterSlot.RIGHT])


func test_phase_animation_resets_on_reopen_and_stops_on_close() -> void:
	var map_id := int(WorldMapData.nodes.keys()[0])
	assert_true(_window.open(AssetCatalog, WorldMapData, map_id, {}, {}))
	var player: AnimationPlayer = _window._phase_player
	player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	player.advance(0.1)
	assert_eq(floori(_window._canvas.phase_progress), 2)
	_window.close()
	assert_false(player.is_playing())
	assert_true(_window.open(AssetCatalog, WorldMapData, map_id, {}, {}))
	assert_eq(floori(_window._canvas.phase_progress), 0)


func test_direction_switch_keeps_camera_on_the_map_across_instances() -> void:
	assert_true(_window.open(AssetCatalog, WorldMapData, 2, {}, {}))
	var canvas: WorldMapCanvas = _window._canvas
	var player: AnimationPlayer = canvas._camera_player
	player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	_window.handle_key("ArrowRight")
	player.advance(0.05)
	assert_eq(canvas.camera(), Vector2i(38, 57), "镜头按场景曲线先移动一半")
	assert_eq(canvas._marker.global_position - canvas.global_position, canvas.node_center(2))
	canvas._sync_display()
	canvas._sync_display()
	assert_eq(canvas.focus_id(), 4, "刷新不改变导航目标")
	_window.handle_key("ArrowLeft")
	assert_eq(canvas.camera(), Vector2i(38, 57), "途中反向不跳回起点")
	player.advance(0.4)
	assert_eq(canvas.camera(), canvas.centered_camera(2), "反向后回到原地图")
	_window.handle_key("ArrowRight")
	player.advance(0.4)
	assert_eq(canvas.camera(), canvas.centered_camera(4), "方向切换后镜头应落在目标地图")
	canvas.recenter()
	player.advance(0.4)
	canvas.recenter()

	var second: Control = WorldMapScene.instantiate()
	add_child_autofree(second)
	assert_true(second.open(AssetCatalog, WorldMapData, 2, {}, {}))
	var other: WorldMapCanvas = second._canvas
	other._camera_player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	assert_same(player.get_animation(&"camera_move"),
		other._camera_player.get_animation(&"camera_move"), "地图实例共用镜头动画资源")
	second.handle_key("ArrowRight")
	other._camera_player.advance(0.4)
	assert_eq(other.camera(), other.centered_camera(4), "新地图窗口的镜头不能受上一实例影响")


func test_map_content_is_clipped_above_the_footer_during_transition() -> void:
	var map_id := int(WorldMapData.nodes.keys()[0])
	assert_true(_window.open(AssetCatalog, WorldMapData, map_id, {}, {}))
	var frame: Control = _window.window
	var clip: Control = frame.get_node("Bounds/Content")
	assert_true(clip.clip_contents)
	assert_eq(_window._viewport.size.y, 176.0, "裁剪不能改变地图视口及镜头尺寸")
	for _sample in range(3):
		frame.advance_transition(0.05)
		assert_almost_eq(clip.get_global_rect().end.y, frame.window_rect().end.y - 15.0, 0.01)
	frame.close_window()
	for _sample in range(3):
		frame.advance_transition(0.05)
		assert_almost_eq(clip.get_global_rect().end.y, frame.window_rect().end.y - 15.0, 0.01)
