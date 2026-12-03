extends "res://tests/unit/gut_case.gd"

## 标题页的命中区由运行时自己产出（`title_runtime.prepare_paint`）：
## 菜单未开时是一整块「TOUCH THE SCREEN」，开了才有逐项区域。

const TitleRuntime = preload("res://game/prime/title/title_runtime/title_runtime.gd")
const PrimeRuntime = preload("res://game/prime/title/prime_title_runtime/prime_title_runtime.gd")
const Context = preload("res://game/prime/data/runtime_state/runtime_state.gd")
const RuntimeConstants = preload("res://game/prime/data/runtime_constants/runtime_constants.gd")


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
