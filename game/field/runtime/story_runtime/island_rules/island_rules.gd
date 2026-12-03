extends Resource
class_name UnknownIslandRules

## 未知岛的地图范围、日界、货架分类和宝箱例外等内容规则。

@export var map_first: int = -1
@export var map_last: int = -1
@export var interior_map_id: int = -1
@export var stock_size: int = 0
@export var day_shift_seconds: int = 0
@export var day_seconds: int = 0
@export var item_group_equipment: int = -1
@export var item_group_book: int = -1
@export var shelf_group_equipment: int = -1
@export var shelf_group_books: int = -1
@export var shelf_book_grade: int = -1
@export var forced_missing_box_ids: Array[int] = []


static func validate_island_rules(resource: Resource) -> String:
	var rules: UnknownIslandRules = resource as UnknownIslandRules
	if rules == null:
		return "未知岛规则类型无效"
	if rules.map_first < 0 or rules.map_last < rules.map_first:
		return "未知岛地图范围无效"
	if rules.interior_map_id < 0 or \
			(rules.interior_map_id >= rules.map_first and rules.interior_map_id <= rules.map_last):
		return "未知岛民居地图无效"
	if rules.stock_size <= 0:
		return "未知岛货架数量无效"
	if rules.day_seconds <= 0 or rules.day_shift_seconds < 0 or \
			rules.day_shift_seconds >= rules.day_seconds:
		return "未知岛日界配置无效"
	if rules.item_group_equipment < 0 or rules.item_group_book < 0 or \
			rules.item_group_equipment == rules.item_group_book:
		return "未知岛道具分类无效"
	if rules.shelf_group_equipment < 0 or rules.shelf_group_books < 0 or \
			rules.shelf_group_equipment == rules.shelf_group_books or rules.shelf_book_grade < 0:
		return "未知岛货架分类无效"
	var seen: Dictionary = {}
	for map_id: int in rules.forced_missing_box_ids:
		if map_id < rules.map_first or map_id > rules.map_last or seen.has(map_id):
			return "未知岛强制缺失宝箱列表无效"
		seen[map_id] = true
	return ""
