extends RefCounted

## 命中区使用页面场景的布局；场景加载归这里，避免页面脚本预加载自身场景。
const UI = preload("res://game/prime/ui/layout/layout.gd")
const Common = preload("res://game/prime/pages/market_common/market_common.gd")
const Page = preload("res://game/prime/pages/market_buy_attr/market_buy_attr.gd")
const TEMPLATE := preload("res://game/prime/pages/market_buy_attr/market_buy_attr.tscn")
const ATTR_COUNT := 6

static var _scene_geometry: Dictionary = {}


static func geometry() -> Dictionary:
	if _scene_geometry.is_empty():
		var page: Page = TEMPLATE.instantiate()
		_scene_geometry = page.layout_geometry()
		page.free()
	return _scene_geometry


static func regions(paint: Dictionary) -> Array[Dictionary]:
	var data := geometry()
	var state := int(paint.get("window_state", UI.WINDOW_PHASE.HIDDEN))
	var result: Array[Dictionary] = []
	if paint.get("network_market_waiting", false) or state != UI.WINDOW_PHASE.STABLE:
		return result
	result.append_array(Common.grid_regions(data.cells,
		int(paint.get("network_market_attr", 0)), ATTR_COUNT))
	result.append(UI._region(TouchCode.Key.OK, data.footers[0]))
	result.append(UI._region(TouchCode.Key.BACK, data.footers[1]))
	return result
