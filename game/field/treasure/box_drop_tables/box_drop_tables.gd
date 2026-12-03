extends Resource

## 室外与室内宝箱的可选奖励，条目为 [道具号, 数量]；开箱前校验两张表。
@export var outdoor: Array = []
@export var interior: Array = []


func validation_error() -> String:
	for table: Array in [outdoor, interior]:
		if table.is_empty():
			return "宝箱奖励表为空"
		for row: Variant in table:
			if not row is Array or row.size() != 2 or not row[0] is int or \
					not row[1] is int or row[0] < 0 or row[1] <= 0:
				return "宝箱奖励表条目无效"
	return ""
