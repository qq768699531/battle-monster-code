extends RefCounted
class_name StatusEffect
## 战斗状态码（`ball.statuses` 的键）与它们在 `obj/b_effect` 上的图标动作。
##
## 状态码是原生 `Param_*`／`Battle_Monster_procCurr` 里直接比较的数值；
## 图标按原版后继／循环表播放；变形烟雾为一次性动作，主体另画青蛙替身。
##
## 状态码同时是**主动效果槽**的下标：槽地址 = 球记录 + 60 + 12 × 状态码，12 字节一槽
## （`Param_activeSet` 写、`Param_activeInit` 清）：
##   +0 id（`int16`）：remaining，相性有利 3，否则 −3。普通状态在行动时推进，中毒在结算时推进。
##   +2 层数（`int16`）：每次施加 +1；
##   +4 图标动作号加一（`int16`），不表示剩余回合；
##   +6 保留；
##   +8 强度值（`int32`）：`max(旧值, 本次参数)`，只有中毒槽会用（命中伤害池）。
## `ball.statuses[码]` 就是这一槽的 `{stacks, remaining, value}` 表示。

enum Code {
	CONFUSION = 1,    ## 混乱：`Ball_stdUse` 的「混乱治疗」清的就是这一槽
	PETRIFY = 6,      ## 石化：受击伤害压到 1（`Param_dmg1BASIC`／`dmg2BASIC` 看 +132 槽）
	SEAL = 7,         ## 沉默／封印：技能不可用（`battle.gd` 的 `skill_available`）
	CHARM = 8,        ## 诱惑：目标选择被改指（`Battle_objARMY`／`ENEMY` 看 +156 槽）
	SLEEP = 10,       ## 睡眠：槽 9–11
	WEAKNESS = 21,    ## 弱点：按层数与剩余档降低攻击力
	POISON_HIGH = 27, ## 中毒一段（`Param_dmgPOISON` 的第 1 槽）
	POISON_MID = 28,  ## 中毒二段
	POISON_LOW = 29,  ## 中毒三段
	DEFENCE = 33,     ## 防御：`Battle_Defence_init` 写的那一槽，防御力 +100% 每层
}

## 中毒的三段槽，下标与 `battle.gd` 的 `POISON_PERCENT` 对应。
const POISON_CODES := [Code.POISON_HIGH, Code.POISON_MID, Code.POISON_LOW]
## Param_activeIsEffAni 的入场和循环动作 3/4、7/8、14/15 对应冻结、石化和睡眠。
const FROZEN_CODES := [2, 3, 4, 5]
const CONTROL_POSE_CODES := [2, 3, 4, 5, 6, 9, 10, 11]

## `Battle_Character_init` 逐槽检查，命中就按行动类型 9 消费延迟并重新选人。
const ACTION_BLOCKING_CODES := [2, 3, 4, 5, 6, 9, 10, 11, 24, 25, 26]
## `Object_drawSPRITE` 的槽 24–26 改画 `Battle_Frog_resLOAD` 加载的替身。
const TRANSFORM_CODES := [24, 25, 26]
const TRANSFORM_IDENTITY := "special/monster_transform"

## `Param_activeIsNext`／`Param_activeIsContinue` 的字节表；34 是一次性变形烟雾，
## 不接 35（技能攻击增益），持续变形由主体替身负责。
const ICON_NEXT_ACTIONS := [3, 7, 10, 12, 14, 17, 19, 21, 23, 30, 32, 35]
const ICON_LOOP_ACTIONS := [4, 8, 11, 13, 15, 18, 20, 22, 24, 31, 33, 36]

## Ball_stdUse 的八组小端字节（1907739/6/8/1/723465/84148994/7/1710360）。
## 道具 16 和 Param_dmg2SKILL 的技能 35 清除同一组 17 个槽。
const CURE_SLOTS := [POISON_CODES, [Code.PETRIFY], [Code.CHARM], [Code.CONFUSION],
	[9, 10, 11], FROZEN_CODES, [Code.SEAL], TRANSFORM_CODES]

## 槽的语义：6 石化、7 沉默、8 诱惑、1 混乱、9–11 睡眠、27–29 中毒——这组由
## `Ball_stdUse` 的 `CURE_SLOTS`（治疗道具清哪几槽）与 `common/msg.fxt` 417–424 的状态名对上；
## 其余按 `Param_atk1/2ACTIVE`／`Param_def1/2ACTIVE` 的读取点命名，只用于本工程的说明文字。
## 原生没有给这些槽起名。
const LABELS := {
	1: "混乱", 2: "气绝", 3: "气绝", 4: "气绝", 5: "气绝", 6: "石化", 7: "沉默", 8: "诱惑",
	9: "睡眠", 10: "睡眠", 11: "睡眠", 12: "攻击↑", 13: "攻击↑",
	14: "技能攻击↑", 15: "技能攻击↑", 16: "技能攻击↑", 17: "技能攻击↑",
	18: "防御↑", 19: "防御↑", 20: "防御↑",
	21: "弱点",
	22: "攻击↓", 23: "攻击↓",
	24: "变蛙", 25: "变蛙", 26: "变蛙",
	27: "中毒", 28: "中毒", 29: "中毒",
	30: "狂暴", 31: "狂暴", 32: "狂暴",
	33: "防御",
	38: "减速", 39: "减速", 40: "减速",
}

enum Icon {
	FAINT = 3,       ## `Param_dmg2SKILL` 的 case 2–5（气绝系）
	PETRIFY = 7,     ## case 6：槽 6，受击伤害压到 1
	POISON = 10,     ## case 0x1B–0x1D：毒 27／28／29
	CONFUSION = 12,  ## case 1：槽 1
	SLEEP = 14,      ## case 9–11：睡眠
	CHARM = 19,      ## case 8：槽 8
	WEAKNESS = 23,
	SEAL = 32,
}

## 槽号 → `b_effect` 图标动作（原生 `Param_activeSet` 的第三个参数）。
## 对应关系来自 `Param_dmg2SKILL` 的 switch case（case 号 = 槽号）：
## 1→12；2–5→3；6→7；7→32；8→19；9–11→14；12–13→21；14–17→35；18–20→17；
## 21–23→23；24–26→34；27–29→10；30–32→30；33→17（`case 0x21`）；38–40→16。
const ICONS := {
	1: Icon.CONFUSION, 2: Icon.FAINT, 3: Icon.FAINT, 4: Icon.FAINT, 5: Icon.FAINT,
	6: Icon.PETRIFY, 7: Icon.SEAL, 8: Icon.CHARM,
	9: Icon.SLEEP, 10: Icon.SLEEP, 11: Icon.SLEEP,
	12: 21, 13: 21,
	14: 35, 15: 35, 16: 35, 17: 35,
	18: 17, 19: 17, 20: 17,
	21: Icon.WEAKNESS, 22: 23, 23: 23,
	24: 34, 25: 34, 26: 34,
	27: Icon.POISON, 28: Icon.POISON, 29: Icon.POISON,
	30: 30, 31: 30, 32: 30,
	33: 17,
	38: 16, 39: 16, 40: 16,
}

## 槽号 → `common/msg.fxt` 的状态名（`Ball_stdUse` 的治疗文案用它拼 `%s治疗`）。
const NAMES := {
	1: 420, 2: 422, 3: 422, 4: 422, 5: 422, 6: 418, 7: 423, 8: 419,
	9: 421, 10: 421, 11: 421, 24: 424, 25: 424, 26: 424,
	27: 417, 28: 417, 29: 417,
}


## 变蛙由 Object_drawCOPY 画替身，控制图标不改变原对象的动作。
static func uses_control_pose(statuses: Dictionary) -> bool:
	return CONTROL_POSE_CODES.any(func(code: int) -> bool: return statuses.has(code)) and \
		not TRANSFORM_CODES.any(func(code: int) -> bool: return statuses.has(code))


static func cure(statuses: Dictionary, groups: Array = CURE_SLOTS) -> int:
	var cleared := 0
	for group: Array in groups:
		for code: int in group:
			if statuses.erase(code):
				cleared += 1
	return cleared
