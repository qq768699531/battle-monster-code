extends Resource
class_name IslandRules

## 未知岛的地图范围、日界、货架分类和宝箱例外等内容规则。

@export var map_first: int = -1
@export var map_last: int = -1
@export var stock_size: int = 0
@export var day_shift_seconds: int = 0
@export var day_seconds: int = 0
@export var item_group_equipment: int = -1
@export var item_group_book: int = -1
@export var shelf_group_equipment: int = -1
@export var shelf_group_books: int = -1
@export var shelf_book_grade: int = -1
@export var forced_missing_box_ids: Array[int] = []


func validation_error() -> String:
	if map_first < 0 or map_last < map_first:
		return "未知岛地图范围无效"
	if stock_size <= 0:
		return "未知岛货架数量无效"
	if day_seconds <= 0 or day_shift_seconds < 0 or day_shift_seconds >= day_seconds:
		return "未知岛日界配置无效"
	if item_group_equipment < 0 or item_group_book < 0 or \
			item_group_equipment == item_group_book:
		return "未知岛道具分类无效"
	if shelf_group_equipment < 0 or shelf_group_books < 0 or \
			shelf_group_equipment == shelf_group_books or shelf_book_grade < 0:
		return "未知岛货架分类无效"
	var seen: Dictionary = {}
	for map_id: int in forced_missing_box_ids:
		if map_id < map_first or map_id > map_last or seen.has(map_id):
			return "未知岛强制缺失宝箱列表无效"
		seen[map_id] = true
	return ""
