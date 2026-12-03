extends Resource
## 合成石定义号与成功率倍率；编号范围沿用物品定义号的编码。

@export var scales: Dictionary[int, int] = {}


func validation_error() -> String:
	for stone_id: int in scales:
		if stone_id < 0 or stone_id >= ItemKind.ID_SCALE or scales[stone_id] <= 0:
			return "Invalid monster mix stone scale: %d" % stone_id
	return ""
