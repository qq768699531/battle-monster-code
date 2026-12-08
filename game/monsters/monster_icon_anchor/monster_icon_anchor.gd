extends RefCounted
## 图鉴、战斗结算与市场的图标锚点：原生将物种记录编码为 x * 100 + y。
## 未登记的物种沿用导出表最常见的 (12, 31)；见 Menu_mon_DrawBookList。

const DEFAULT_ANCHOR := Vector2(12, 31)


static func of(definition: MonsterDefinition) -> Vector2:
	var value := 0
	if definition != null:
		value = int(definition.prime_portrait_position)
	if value != 0:
		return Vector2(value / 100, absi(value) % 100)
	return DEFAULT_ANCHOR
