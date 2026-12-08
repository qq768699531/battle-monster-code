extends Resource

## 野外怪物携带技能按稀有度与概率档选择的索引。
@export var books: Array = []


func validation_error() -> String:
	if books.size() != 4:
		return "野怪技能表品级数无效"
	for grade: Variant in books:
		if not grade is Array or grade.size() != 3:
			return "野怪技能表概率档无效"
		for row: Variant in grade:
			if not row is Array or row.is_empty():
				return "野怪技能表为空"
			if not _valid_skill_ids(row):
				return "野怪技能编号无效"
	return ""


func _valid_skill_ids(row: Array) -> bool:
	for value: Variant in row:
		if not value is int or value < 0 or value >= ItemKind.ID_SCALE:
			return false
	return true
