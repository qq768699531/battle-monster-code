extends RefCounted
## 怪物记录的 BRAIN 初值与性格规则，由剧情建档、存档迁移和战斗共用。
##
## `Ball_stdSet` 将 brain_limit 设为 99；事件建怪时 brain_current 为 0。
## `Ball_stdNickAbils` 的性格表按 atk1／def1／atk2／def2／HP／速度六列排列。

const BRAIN_LIMIT := 99
const BRAIN_CURRENT_INITIAL := 0
const NICKNAMES := [
	[0, 0, 0, 0, 0, 0], [1, -1, 0, 0, 0, 0], [-1, 1, 0, 0, 0, 0],
	[0, 0, 1, -1, 0, 0], [0, 0, -1, 1, 0, 0], [0, 0, 0, 0, -1, 1],
	[0, 0, 0, 0, 1, -1],
]
## `Ball_stdSet` 的负数表示未指定，建档时掷骰后不留负数。
const NICKNAME_UNSPECIFIED := -1


## 原生 `EFC_mainGetRAND() % 7`。
static func roll_nickname(roll: Callable) -> int:
	return int(roll.call(NICKNAMES.size()))


## `Ball_stdSet`：非负值原样保存，负值随机生成。
static func nickname_or_roll(nickname: int, roll: Callable) -> int:
	if nickname >= 0:
		return nickname
	return roll_nickname(roll)


## `Ball_stdNickAbils`：越界性格回落第 0 行，不夹到末行。
static func nickname_bias_row(nickname: int) -> Array:
	if nickname >= 0 and nickname < NICKNAMES.size():
		return NICKNAMES[nickname]
	return NICKNAMES[0]
