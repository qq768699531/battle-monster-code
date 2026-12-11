extends "res://tests/unit/gut_case.gd"

## 窗口页的 `Body` 只是布局载体（铺满页面坐标系），必须让出鼠标：它默认 STOP 会把盖在下面的
## 触控面板（十字／OK／CLR）的点击全部吃掉，表现成「窗口按钮能点、面板按不动」。

const MonsterAcquisition = preload("res://game/monsters/monster_acquisition/monster_acquisition.gd")
const SERVICE_PAGES := [
	"res://game/field/guild/guild_challenge/guild_challenge.tscn",
	"res://game/field/guild/guild_info/guild_info.tscn",
	"res://game/field/guild/guild_menu/guild_menu.tscn",
	"res://game/field/map/warp_world/warp_world.tscn",
	"res://game/field/monsters/mastery_view/mastery_view.tscn",
	"res://game/field/monsters/monster_enchant/monster_enchant.tscn",
	"res://game/field/monsters/monster_menu/monster_menu.tscn",
	"res://game/field/monsters/monster_mix/monster_mix.tscn",
	"res://game/field/quests/quest_detail/quest_detail.tscn",
	"res://game/field/shops/food_shop/food_shop.tscn",
	"res://game/field/shops/shop_goods/shop_goods.tscn",
	"res://game/field/shops/shop_list/shop_list.tscn",
	"res://game/field/shops/shop_select/shop_select.tscn",
]

## 触控面板按钮的大致中心：左侧十字、右侧 OK、CLR。
const PANEL_POINTS := [Vector2(50, 190), Vector2(368, 190), Vector2(378, 120)]


func test_bodies_ignore_mouse() -> void:
	var filters: Array = []
	for path: String in SERVICE_PAGES:
		# 只在场景层读：进树后基类会把 Body 交给窗口内容区，页面根下就没有 `Body` 了。
		var page: Control = load(path).instantiate()
		filters.append((page.get_node("Body") as Control).mouse_filter)
		page.free()
	assert_eq(filters, _filled(SERVICE_PAGES.size(), Control.MOUSE_FILTER_IGNORE),
		"窗口页的 Body 整层让出鼠标，触控面板才收得到点击")


func test_mix_page_does_not_cover_the_panel() -> void:
	var view: Control = load(SERVICE_PAGES[7]).instantiate()
	add_child_autofree(view)
	var story := _story()
	view.present(story, AssetCatalog)
	view.stop_transition()
	var blocked: Array = []
	for phase in [0, 1, 2]:
		view.sub_state = phase
		view._refresh()
		await get_tree().process_frame
		for point: Vector2 in PANEL_POINTS:
			blocked.append(_blockers(view, point).size())
	assert_eq(blocked, _filled(blocked.size(), 0), "合成页三个子状态都不盖住面板")


func _story() -> RefCounted:
	var story := FakeStory.new()
	story.progress = {
		"monsters": [{"species": 1, "level": 2, "brainCurrent": 0, "brainLimit": 99,
			"nickname": 0, "nativeArguments": [1, 5, 0, -1, 0]}],
		"inventory": {"7004": 2},
		"partyOrder": [],
		"monsterCapacity": 20,
		"itemCapacity": [99, 99, 99, 99, 99, 99],
		"parameter": {"moneyBalance": 1867, "preferredMastery": 1, "development": {}},
		"quests": {"slots": []},
	}
	return story


func _blockers(view: Control, point: Vector2) -> Array:
	var result: Array = []
	for node in view.find_children("*", "Control", true, false):
		var control := node as Control
		if not control.visible or control.mouse_filter != Control.MOUSE_FILTER_STOP:
			continue
		if control.get_global_rect().has_point(point):
			result.append(control)
	return result


func _filled(count: int, value: Variant) -> Array:
	var result: Array = []
	for index in range(count):
		result.append(value)
	return result


class FakeStory extends RefCounted:
	var progress: Dictionary = {}

	func capture_monster(_record: Dictionary) -> MonsterAcquisition.Outcome:
		return MonsterAcquisition.Outcome.OBTAINED
