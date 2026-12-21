extends "res://tests/unit/gut_case.gd"

## 菜单未开时命中区由运行时提供，菜单展开后由场景播放器与按钮实际位置共同决定。

const TitleRuntime = preload("res://game/prime/title/title_runtime/title_runtime.gd")
const PrimeRuntime = preload("res://game/prime/title/prime_title_runtime/prime_title_runtime.gd")
const Context = preload("res://game/prime/data/runtime_state/runtime_state.gd")
const RuntimeConstants = preload("res://game/prime/data/runtime_constants/runtime_constants.gd")
const TitleVisual = preload("res://game/prime/title/title_visual/title_visual.tscn")
const TitleOverlay = preload("res://game/prime/title/title_view/title_view.tscn")


func _context() -> RefCounted:
	var context: RefCounted = Context.new()
	context.scene = RuntimeConstants.TITLE
	return context


func test_title_version_uses_project_setting() -> void:
	var key := "application/config/version"
	var original: String = ProjectSettings.get_setting(key)
	assert_false(original.is_empty())
	ProjectSettings.set_setting(key, "2.3.4")
	var overlay := TitleOverlay.instantiate()
	add_child_autofree(overlay)
	ProjectSettings.set_setting(key, original)
	overlay.present({"scene": 10, "menu_open": true})
	assert_eq(overlay.version.text, "V2.3.4")
	assert_true(overlay.version.visible)


func test_closed_menu_is_one_full_screen_region() -> void:
	var context := _context()
	var title: RefCounted = TitleRuntime.new()
	var paint: Dictionary = title.prepare_paint(context, 0.016)
	assert_eq(paint.regions.size(), 1, "菜单未开只有一块「任意位置」命中区")
	var region: Dictionary = paint.regions[0]
	assert_eq([region.x, region.y, region.width, region.height, region.key],
		[0, 0, 400, 240, TouchCode.Key.OK], "整屏 400×240、确认键")


func test_title_prompt_fades_between_native_samples() -> void:
	var overlay := TitleOverlay.instantiate()
	add_child_autofree(overlay)
	overlay.present({"scene": 10, "menu_open": false})
	overlay._player.advance(0.875)
	assert_true(overlay.prompt.visible)
	assert_almost_eq(overlay.prompt.modulate.a, 0.125, 0.001)
	overlay._player.advance(0.2)
	assert_almost_eq(overlay.prompt.modulate.a, 0.875, 0.001)
	overlay._player.advance(0.175)
	assert_eq(overlay._player.current_animation, &"prompt_loop")
	overlay._player.advance(0.1)
	assert_almost_eq(overlay.prompt.modulate.a, 0.5, 0.001)
	overlay.present({"scene": 10, "menu_open": false})
	assert_eq(overlay._player.current_animation, &"prompt_loop", "重复绘制不能重启动画")
	overlay.present({"scene": 10, "menu_open": true})
	assert_false(overlay.prompt.visible)
	overlay.present({"scene": 10, "menu_open": false})
	overlay._player.advance(0.1)
	assert_false(overlay.prompt.visible, "重新进入时先等待提示入场")


func test_open_menu_exposes_item_regions_once_interactive() -> void:
	var title = _menu_visual()
	var paint := _menu_paint()
	title.present(paint)
	title._menu_player.advance(0.1)
	title.present(paint)
	assert_true(title.menu_regions(0).is_empty(), "入场刚开始还没到可交互")
	assert_eq(title.get_node("Menu").get_children().filter(func(item: Node) -> bool:
		return item.visible).size(), 1, "首个原生入场阶段只显示一项")
	title._menu_player.advance(0.05)
	title.present(paint)
	assert_eq(title.get_node("Menu").get_children().filter(func(item: Node) -> bool:
		return item.visible).size(), 6)
	title._menu_player.advance(0.2)
	title.present(paint)
	assert_eq(title.menu_regions(0).size(), 6, "播放器结束后六个菜单项各自命中")


func test_title_presentation_does_not_change_runtime_interactivity() -> void:
	var title = _menu_visual()
	var context := PrimeRuntime.new()
	title.menu_ready_changed.connect(func(ready: bool) -> void:
		context.title_runtime.menu_interactive = ready)
	watch_signals(title)
	var paint := _menu_paint()
	title.present(paint)
	assert_signal_not_emitted(title, "menu_ready_changed")
	title._menu_player.advance(0.35)
	assert_true(context.title_runtime.menu_interactive, "入场动画结束后开放输入")
	assert_signal_emit_count(title, "menu_ready_changed", 1)
	context.title_runtime.skip_menu_entrance()
	title.present({"scene": PrimeRuntime.SETTINGS, "menu_open": true, "items": []})
	paint["skip_menu_entrance"] = true
	title.present(paint)
	assert_true(context.title_runtime.menu_interactive, "返回标题保持可交互")
	assert_signal_emit_count(title, "menu_ready_changed", 1, "渲染不能改变流程状态")


func test_six_menu_rows_expand_symmetrically_about_screen_center() -> void:
	var title = _menu_visual()
	title.present(_menu_paint())
	title._menu_player.advance(0.1)
	for phase in range(3, 8):
		title._menu_player.advance(0.05)
		var rows := [title.menu_y0, title.menu_y1, title.menu_y2, title.menu_y3, title.menu_y4, title.menu_y5]
		for index in 3:
			assert_almost_eq(float(rows[index] + rows[5 - index]) / 2.0 + 11.0, 120.0, 0.001)
	title.present(_menu_paint())
	var hits: Array = title.menu_regions(0)
	for index in range(1, 6):
		assert_eq(int(hits[5 - index].y), 39 + index * 28 - 3)


func test_title_menu_entrance_uses_sine_interpolation() -> void:
	var title = _menu_visual()
	title.present(_menu_paint())
	title._menu_player.advance(0.1625)
	var before: Array = TitleRuntime.title_layout(0, 3, 0).items
	var after: Array = TitleRuntime.title_layout(0, 4, 0).items
	var ys := [title.menu_y0, title.menu_y1, title.menu_y2, title.menu_y3, title.menu_y4, title.menu_y5]
	var eased := (1.0 - cos(PI * 0.25)) / 2.0
	for index in range(6):
		var first: Dictionary = before[index]
		var second: Dictionary = after[index]
		assert_almost_eq(float(ys[first.index]), lerpf(float(first.y), float(second.y), eased), 0.001)
	assert_true(title.menu_regions(0).is_empty(), "帧间插值不提前启用输入")


func test_escape_keeps_the_title_menu_open() -> void:
	var context: RefCounted = PrimeRuntime.new()
	context.scene = RuntimeConstants.TITLE
	context.key_down(TouchCode.Key.OK)
	context.tick(0.5)
	context.title_runtime.menu_interactive = true
	context.key_up()
	context.tick(0.0)
	var event := InputEventKey.new()
	event.keycode = KEY_ESCAPE
	event.pressed = true
	context.key_down(PrimeRuntime.keycode_to_native(GameKeys.keycode_of(event)))
	var paint: Dictionary = context.tick(0.02).paint
	assert_true(context.menu_open, "ESC 不应将主菜单退回点击进入画面")
	assert_eq(paint.regions.size(), 6, "主菜单仍保留六个可交互的菜单项")


func test_menu_input_waits_for_scene_entrance() -> void:
	var context: RefCounted = PrimeRuntime.new()
	context.scene = RuntimeConstants.TITLE
	context.key_repeat(TouchCode.Key.OK, 1)
	context.tick(0.0)
	context.key_repeat(TouchCode.Pad.DOWN, 1)
	context.key_repeat(TouchCode.Key.OK, 1)
	context.tick(0.0)
	assert_eq(context.scene, RuntimeConstants.TITLE)
	assert_eq(context.selected, 0)
	context.title_runtime.menu_interactive = true
	context.key_repeat(TouchCode.Pad.DOWN, 1)
	context.tick(0.0)
	assert_eq(context.selected, 1)


func test_title_loop_is_composited_and_captured_with_its_animation() -> void:
	var title = TitleVisual.instantiate()
	add_child_autofree(title)
	title.present({"scene": PrimeRuntime.TITLE, "menu_open": true, "items": []})
	title._player.advance(0.01)
	var containers := title.find_children("*", "SubViewportContainer", true, false)
	assert_eq(containers.size(), 1, "标题循环立绘应整体合成")
	if containers.size() != 1:
		return
	var container: SubViewportContainer = containers[0]
	var viewport: SubViewport = container.get_child(0)
	assert_eq(viewport.size, Vector2i(400, 240), "先按逻辑分辨率合成")
	assert_true(viewport.transparent_bg, "合成图层不得遮挡其他标题元素")
	assert_eq(container.texture_filter, CanvasItem.TEXTURE_FILTER_NEAREST, "整体缩放保持像素清晰")
	var player: AnimationPlayer = viewport.find_children("*", "AnimationPlayer", true, false)[0]
	assert_eq(player.current_animation, &"action_001", "菜单动画应驱动循环立绘")
	title._capture_title()
	var copies: Array[Node] = title._capture_viewport.find_children("*", "SubViewportContainer", true, false)
	assert_eq(copies.size(), 1, "标题快照保留循环立绘")
	if copies.size() == 1:
		var captured_viewport: SubViewport = copies[0].get_child(0)
		assert_ne(captured_viewport.world_2d, viewport.world_2d, "快照与实时画面使用独立画布")
		var captured_players: Array[Node] = copies[0].find_children("*", "AnimationPlayer", true, false)
		assert_eq(captured_players.size(), 1)
		if captured_players.size() == 1:
			assert_eq(captured_players[0].assigned_animation, player.current_animation, "快照保留动画状态")


## 选中项的弹跳／闪光按 50 ms 一步走；关菜单再打开、从子页回标题都要从第 0 步重来
## （原生 `Prime_Title_mKeyPressed` 与 `PrimeCanvas_SetNext` 都清 `run_counter+4`）。
func test_reopened_or_returned_menu_restarts_the_selected_item_flash() -> void:
	var title = _menu_visual()
	var paint := _menu_paint()
	title.present(paint)
	title._menu_player.advance(0.35)
	title.present(paint)
	var selected = title.get_node("Menu/Item0")
	selected.get_node("AnimationPlayer").advance(0.2)
	assert_eq(selected.flash_phase, -1, "闪光结束")
	title.present({"scene": PrimeRuntime.SETTINGS, "menu_open": true, "items": []})
	paint["skip_menu_entrance"] = true
	title.present(paint)
	assert_true(title.menu_ready, "返回标题立即恢复菜单输入")
	assert_eq(title.menu_count, 6, "返回标题显示全部菜单项")
	assert_eq(title.menu_y0, 39.0, "返回标题使用场景中的最终菜单位置")
	assert_eq(title.menu_y5, 179.0)
	assert_eq(title.menu_y4, 151.0, "返回标题使用场景中的最终菜单位置")
	assert_eq(title.menu_opacity, 1.0, "返回标题使用场景中的最终透明度")
	selected.get_node("AnimationPlayer").advance(0.001)
	assert_eq(selected.flash_phase, 0, "从子页回标题重走闪光")
	selected.get_node("AnimationPlayer").advance(0.1)
	title.present(paint)
	assert_eq(selected.flash_phase, 2, "重复绘制不重启选中动画")
	paint.items = TitleRuntime.title_layout(1, 7, 4).items
	title.present(paint)
	var next = title.get_node("Menu/Item1")
	next.get_node("AnimationPlayer").advance(0.001)
	assert_eq(next.flash_phase, 0, "切换选中项从首个闪光关键帧开始")


func _menu_visual() -> Node:
	var title = TitleVisual.instantiate()
	add_child_autofree(title)
	title._menu_text.assign(["0", "1", "2", "3", "4", "在线存档"])
	title._title_textures.assign([GradientTexture2D.new(), GradientTexture2D.new()])
	return title


func _menu_paint() -> Dictionary:
	return {"scene": PrimeRuntime.TITLE, "menu_open": true,
		"items": TitleRuntime.title_layout(0, 7, 4).items}
