extends Resource

## 动态地图遭遇：每个等级档的一行物种稀有度权重。
const LEVEL_ROWS := 10
const RARITY_COLUMNS := 6

@export var rows: Array = []


func validation_error() -> String:
	if rows.size() != LEVEL_ROWS:
		return "动态遭遇权重表行数无效"
	for row: Variant in rows:
		if not row is Array or row.size() != RARITY_COLUMNS:
			return "动态遭遇权重表列数无效"
		var total := 0
		for weight: Variant in row:
			if not weight is int or weight < 0:
				return "动态遭遇权重无效"
			total += weight
		if total == 0:
			return "动态遭遇权重行为空"
	return ""
