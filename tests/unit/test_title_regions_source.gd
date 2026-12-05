extends "res://tests/unit/gut_case.gd"

## 标题页的命中区由运行时自己产出（`title_runtime.prepare_paint`）：
## 菜单未开时是一整块「TOUCH THE SCREEN」，开了才有逐项区域。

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
	overlay.present({"scene": 10, "menu_open": false, "title_time_s": 0.875})
	assert_true(overlay.prompt.visible)
	assert_almost_eq(overlay.prompt.modulate.a, 0.125, 0.001)
	overlay.present({"scene": 10, "menu_open": false, "title_time_s": 1.075})
	assert_almost_eq(overlay.prompt.modulate.a, 0.875, 0.001)


func test_open_menu_exposes_item_regions_once_interactive() -> void:
	var context := _context()
	var title: RefCounted = TitleRuntime.new()
	title.menu_open = true
	var first: Dictionary = title.prepare_paint(context, 0.02)
	assert_true(first.regions.is_empty(), "入场刚开始还没到可交互")
	var regions: Array = []
	for _step in range(30):
		regions = title.prepare_paint(context, 0.02).regions
	assert_eq(regions.size(), 5, "入场时间过去后五个菜单项各自命中")


func test_title_menu_entrance_uses_sine_interpolation() -> void:
	for fraction in [0.25, 0.75]:
		var title: RefCounted = TitleRuntime.new()
		title.menu_open = true
		title.menu_time_s = TitleRuntime.MENU_STEP_S * 3.0
		var paint: Dictionary = title.prepare_paint(_context(), TitleRuntime.MENU_STEP_S * fraction)
		var before: Array = TitleRuntime.title_layout(0, 3, 0).items
		var after: Array = TitleRuntime.title_layout(0, 4, 0).items
		var eased: float = (1.0 - cos(PI * fraction)) / 2.0
		for index in range(5):
			var expected := lerpf(float(before[index].y), float(after[index].y), eased)
			assert_almost_eq(float(paint.items[index].y), expected, 0.001, "五个按钮都使用正弦缓动")
		assert_true(paint.regions.is_empty(), "帧间插值不提前启用输入")
	var title: RefCounted = TitleRuntime.new()
	title.menu_open = true
	title.menu_time_s = TitleRuntime.MENU_STEP_S * 2.0
	var paint: Dictionary = title.prepare_paint(_context(), TitleRuntime.MENU_STEP_S * 0.25)
	var eased := (1.0 - cos(PI * 0.25)) / 2.0
	assert_almost_eq(float(paint.items[0].opacity), lerpf(0.5, 1.0, eased), 0.001)


func test_escape_keeps_the_title_menu_open() -> void:
	var context: RefCounted = PrimeRuntime.new()
	context.scene = RuntimeConstants.TITLE
	context.key_down(TouchCode.Key.OK)
	context.tick(0.5)
	context.key_up()
	context.tick(0.0)
	var event := InputEventKey.new()
	event.keycode = KEY_ESCAPE
	event.pressed = true
	context.key_down(PrimeRuntime.keycode_to_native(GameKeys.keycode_of(event)))
	var paint: Dictionary = context.tick(0.02).paint
	assert_true(context.menu_open, "ESC 不应将主菜单退回点击进入画面")
	assert_eq(paint.regions.size(), 5, "主菜单仍保留五个可交互的菜单项")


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
	var context := _context()
	var title: RefCounted = TitleRuntime.new()
	title.menu_open = true
	var paint: Dictionary = {}
	for _step in range(30):
		paint = title.prepare_paint(context, TitleRuntime.MENU_STEP_S)
	assert_eq(_selected_item(paint).get("flash_phase"), -1, "入场跑完后闪光已停")
	title.menu_open = false
	title.prepare_paint(context, TitleRuntime.MENU_STEP_S)
	title.dispatch(context, TouchCode.Key.OK)
	for _step in range(TitleRuntime.MENU_INTERACTIVE_STEP + 1):
		paint = title.prepare_paint(context, TitleRuntime.MENU_STEP_S)
	assert_eq(_selected_item(paint).get("flash_phase"), 0, "重开后闪光从第 0 帧重新走")
	title.skip_menu_entrance()
	paint = title.prepare_paint(context, TitleRuntime.MENU_STEP_S)
	assert_eq(_selected_item(paint).get("flash_phase"), 0, "从子页回标题同样重走")


func _selected_item(paint: Dictionary) -> Dictionary:
	for item: Dictionary in paint.items:
		if bool(item.selected):
			return item
	return {}
