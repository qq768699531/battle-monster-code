extends Resource
## 战斗掉落规则需要的物品索引表；具体值由内容资源提供。

@export var item1_grade: Array[int] = []
@export var item1_high: Array[int] = []
@export var item1_rare: Array[int] = []
@export var item2_low: Array[int] = []
@export var item2_middle: Array[int] = []
@export var item2_high: Array[int] = []
@export var item2_special: Array[int] = []
@export var books: Array = []
@export var equipment: Array = []
## `Battle_Drop_RANKING` 的 7 个第七组道具索引。
@export var ranking: Array[int] = []


func validation_error() -> String:
	if not _indices_valid(ranking, 7):
		return "战斗排名掉落表无效"
	if not _indices_valid(item1_grade, 36, true) or not _indices_valid(item1_high, 8) or \
			not _indices_valid(item1_rare, 3):
		return "战斗掉落 ITEM1 表无效"
	for table: Array in [item2_low, item2_middle, item2_high, item2_special]:
		if not _indices_valid(table, 6):
			return "战斗掉落 ITEM2 表无效"
	if books.size() != 4:
		return "战斗掉落技能书表无效"
	for grade: Variant in books:
		if not grade is Array or grade.size() != 3:
			return "战斗掉落技能书表无效"
		for row: Variant in grade:
			if not row is Array or not _indices_valid(row, -1):
				return "战斗掉落技能书表无效"
	if equipment.size() != 6:
		return "战斗掉落装备表无效"
	var sizes := [1, 2, 3, 4, 8, 8]
	for grade in sizes.size():
		if not equipment[grade] is Array or equipment[grade].size() != sizes[grade]:
			return "战斗掉落装备表无效"
		for row: Variant in equipment[grade]:
			if not row is Array or not _indices_valid(row, 6):
				return "战斗掉落装备表无效"
	return ""


func _indices_valid(values: Array, count: int, allow_missing := false) -> bool:
	if values.is_empty() or (count >= 0 and values.size() != count):
		return false
	var minimum := 0
	if allow_missing:
		minimum = -1
	for value: Variant in values:
		if not value is int or value < minimum or value >= ItemKind.ID_SCALE:
			return false
	return true
