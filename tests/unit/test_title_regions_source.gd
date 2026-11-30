extends "res://tests/unit/gut_case.gd"

## 标题页的命中区由运行时自己产出（`title_runtime.prepare_paint`）：
## 菜单未开时是一整块「TOUCH THE SCREEN」，开了才有逐项区域。

const TitleRuntime = preload("res://game/prime/title/title_runtime/title_runtime.gd")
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


## 关掉菜单要回到「整屏任意点」那一块：原先是 `test_title_hit_areas` 用真实场景点五下再按
## BACK 验的，与这条是同一份 `prepare_paint` 数据，这里直接断言产出。
func test_closing_the_menu_restores_the_full_screen_region() -> void:
	var context := _context()
	var title: RefCounted = TitleRuntime.new()
	title.menu_open = true
	for _step in range(30):
		title.prepare_paint(context, 0.02)
	title.menu_open = false
	var regions: Array = title.prepare_paint(context, 0.02).regions
	assert_eq(regions.size(), 1, "菜单关掉后命中区回到一块")
	var region: Dictionary = regions[0]
	assert_eq([region.x, region.y, region.width, region.height, region.key],
		[0, 0, 400, 240, TouchCode.Key.OK], "整屏 400×240、确认键")
