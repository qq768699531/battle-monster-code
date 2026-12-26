extends "res://game/monsters/monster_traits/monster_traits.gd"
class_name BattleModel
## Battle60 战斗模型（纯逻辑）：出战队伍、行动、伤害与胜负判定。
## 不持有任何视图；界面由 battle_view 消费这里的结果。

signal evolution_requested(species: int, nickname: int)
signal passive_activated(owner: int, effect: int)
signal capture_save_requested

const Passives = preload("res://game/battle/combat/passives/passives.gd")
const BattleActionProfile = preload("res://game/battle/combat/battle_action_profile/battle_action_profile.gd")
const DropTables = preload("res://game/battle/combat/battle_drop_tables/battle_drop_tables.gd")
const CaptureBall = preload("res://game/inventory/capture_ball/capture_ball.gd")
const MemberState = preload("res://game/monsters/battle_member_state/battle_member_state.gd")

## BattleData 的战斗类型，公会与联网战胜利后由 Battle_Win_mRun 回满队伍。
enum Kind {
	STANDARD = 0, WILD = 2, GUILD = 3, GUILD_EVENT = 4,
	QUICK = 5, RANKED = 6, FRIENDLY = 7, CHALLENGE = 8, REMATCH = 9,
	ISLAND = 10,
}

## 战斗里真正会被读到的被动效果编号。原生把效果号当 `extended_state + 468 + 编号` 的字节下标
## （`Param_passiveSet` 一次写 66 字节），读取点：
##   `Param_atk1PASSIVE`（普攻加成）：0／1 = 目标属性 0／1、2 = 自身 HP < 30%、
##   3 = 连击（`passives[3] + extended_state[537] − 1`，门见下，537 无写点恒不生效）；
##   `Param_atk2PASSIVE`（技能加成）：4／5 = 目标属性 0／1、6 = 自身 HP < 30%、
##   7 = 连击（同 3，门是 537）；
##   `Param_def1PASSIVE`（普攻防守）：12／13 = 攻击方属性 0／1、14 = 我方属性被克、
##   15 = 自身 HP < 30%；
##   `Param_def2PASSIVE`（技能防守）：16／17／18／19 同上；
##   `Param_dmg1PASSIVE`（命中附状态与抗性）：25–29 依次附状态 27／38／9／7／8，
##   48／49／50／53／54 是这五个状态的抗性（抵抗时把状态反弹回攻击者）；
##   暴击 8／9／10／11、暴击倍率 60、封印抗性 53、经验 23、金钱 61、逃跑 63、HP 上限 20、
##   逃跑 63、HP 上限 20、SP 上限 22 由本模型直接读（明细见各函数）。
## `Param_dmg1PASSIVE` 的 25–29（附状态）与 48／49／50／53／54（这五个状态的抗性／反弹）
## 也已经在 `_passive_status` 里读；发动事件携带实际效果及持有者，交由界面逐次提示。
## 曾按未接通用 `support_error()` 挡住、挂在 `bm-P0-9`（已闭环）上的 9 个残留编号
## 已逐个处置：3／7 按该条的判定**不建模**（门 `extended_state[537] != 0` 恒不成立，537 全库无写入点，
## 见 `wiki\battle\passive-residue.md` §2.1／§2.2）；21 是 `ItemEffect` 的 `FEEL_PASSIVE`、57 是
## `POISON_HEAL_PASSIVE`、59 是 `PRIORITY_PASSIVE`、64 是 `SKILL_BACKOFF_PASSIVE`，46／51／52 是
## `_skill_status_hit` 的 `SKILL_REFLECT_PASSIVES`。因此 `SUPPORTED_PASSIVE_EFFECTS` 现覆盖 0–65
## 全表，`support_error()` 的被动闸不再挡住任何编号。
## 普攻侧的 30（吸血）／31／32／33（无效化）／35／36（被打后立即反击）／37／38／39（必杀）／
## 47（必杀反噬）／55（反吸血）由 `_physical_passives` 读，技能侧的 34（相性不利闪避）与 40–45
## （按攻击方属性的六档免疫）由 `_skill_passives` 读；46、48–54 是技能附状态时「受方掷中就把这条
## 状态改附给施术者」的反弹，在 `_skill_status_hit` 里读（`Param_dmg2SKILL`）；
## 56／62 是战後结算（回 HP／回满 SP）、
## 65 是行动后不减速、59 是开场抢在所有人之前行动（`Battle_Ready_Set`，见 `PRIORITY_PASSIVE`）。
## 64 是 `Battle_Delay_init` 的 `0x34dfe`：技能这一手把 `ext[536]` 写成目标组
## （见 `AiTargetGroup`），被动掷中就把刚写的清回 0，对应球的 `ai_target_group`。
## 3／7 是**已确证的空操作**：门是 `extended_state[537] != 0`（`Param_atk1PASSIVE` 的
## `0x79654`、`Param_atk2PASSIVE` 的 `0x78e08`），而 `537`（`=0x219`）全库只有这两条读，
## 没有任何写点；对象创建 `Object_sttCreate` 对 544 字节的 `extended_state` 池块按 `0x220`
## `memset` 清零。出货二进制里这两支永远进不去，所以按「不支持＝空操作」放行，不实现
## `passives[3] + ext[537] − 1` 那条公式（本工程也没有连击段这个状态）。21 与 57 见各自的常量。
const SUPPORTED_PASSIVE_EFFECTS := [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16,
	17, 18, 19, 20, 21, 22, 23, 24, 25, 26, 27, 28, 29, 30, 31, 32, 33, 34, 35, 36, 37, 38, 39,
	40, 41, 42, 43, 44, 45, 46, 47, 48, 49, 50, 51, 52, 53, 54, 55, 56, 57, 58, 59, 60, 61, 62,
	63, 64, 65]
## 原生 `Param_dmg1PASSIVE`（由 `Param_dmgBASIC1` 在满命中时调用）：
## 按 25 → 26 → 27 → 28 → 29 依次掷攻击方被动，第一个命中的给目标附上对应状态——
## 25 → 中毒 27、26 → 减速 38、27 → 状态 9、28 → 封印 7、29 → 状态 8；目标的被动
## 48／49／50／53／54 掷中时把状态**反弹回攻击者**。入口条件里还有一条
## `PINFO[目标][1] >= 目标 HP` 就直接返回——`PINFO[1]` 就是 `Param_dmg1BASIC` 刚算出的
## 本次伤害，所以「一击必杀时不附状态」。
const INFLICT_PASSIVES := [[25, 27, 48], [26, 38, 49], [27, 9, 50], [28, 7, 53], [29, 8, 54]]
## 命中带状态、而且本工程已经建模的状态码：其余状态码的生效方式属于主动效果槽
## （`Param_activeSet`），现在按普通伤害结算；槽规则与写入点见已闭环的 `bm-P1-8`。
## 原生 `Param_dmg2SKILL` 的 `switch` 里，1、6、7、9–32 与 38–40 这几支**不兑现伤害**，
## 所以它们走「只施加状态」的分支：1（槽 1）、6（槽 6）、7、攻／防／受伤／中毒加成的 9–32、
## 减速度 38–40。35（全清）、36／37（`LABEL_21` 会打伤害并反伤自己）等分支
## 本工程未建模，仍按普通伤害结算（建模范围与「不建模」理由见已闭环的 `bm-P1-8`）。
## 注 1／6 确实一点伤害都不打——伤害在这条链上是「先预算、后按命中帧兑现」两段：
##   `Battle_Skill_init`（`0x349BC` 的同型循环）只调 `Param_dmg2BASIC`，
##   而它只写 `PINFO[1..4]`（`0x78ffc`／`0x78ffe`／`0x79000`／`0x79010`–`0x79034`），
##   从不调 `Param_dmgBASIC`／`Param_dmgNUMBER`，所以那时只是「算出池子」；
##   真正扣血只有 `Param_dmgBASIC` 的 `Param_dmgNUMBER`（`0x79f88`），调用点只有三处：
##   `0x7a04a`（`Param_dmgBASIC2`）、`0x7a5f0`（`LABEL_76`，`n100` 恒 0）、
##   `0x7a93c`（普攻的 `Param_dmgBASIC1`）；而 `Param_dmgBASIC2` 只被 `0x7a1a4`／`0x7a1ba`
##   （`LABEL_20`／`LABEL_21`）调用。`case 1`（`0x7a228`–`0x7a25e`／`0x7a6ac`）与
##   `case 6`（`0x7a348`–`0x7a380`／`0x7a6c6`）附完状态就 `break`，两头都不到，
##   所以它们的前置门 `if (v8[2] <= 0)` 读的是「预算出的池子」——池子为 0（被闪避／无效化）
##   才连状态一起跳过，池子 > 0 也只附状态、不扣血。
##   两支的其余副作用只有 `Param_atkPASSIVE(受方, 0, 46／52)` 的「被动发动」提示（纯显示）。
const MODELED_STATUS := [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18,
	19, 20, 21, 22, 23, 24, 25, 26, 27, 28, 29, 30, 31, 32, 33, 35, 38, 39, 40]
## 技能码 1 的受方反弹被动：`Param_dmg2SKILL` 的 `case 1` 掷受方 `ext[514]`（`0x7a23e`）。
const REFLECT_SKILL_1_PASSIVE := 46
## 技能码 6 的受方反弹被动：同函数的 `case 6` 掷受方 `ext[520]`（`0x7a360`）。
const REFLECT_SKILL_6_PASSIVE := 52
## 技能码 24／25／26 的受方反弹被动：同函数的 `case 0x18／0x19／0x1A` 掷受方 `ext[519]`
## （`0x7a436`）。
const REFLECT_SKILL_18_PASSIVE := 51
## `Param_dmg2SKILL` 的反弹按技能码选择受方被动，反弹时施加到施术者。
const SKILL_REFLECT_PASSIVES := {1: REFLECT_SKILL_1_PASSIVE, 6: REFLECT_SKILL_6_PASSIVE,
	7: 53, 8: 54, 9: 50, 10: 50, 11: 50,
	24: REFLECT_SKILL_18_PASSIVE, 25: REFLECT_SKILL_18_PASSIVE, 26: REFLECT_SKILL_18_PASSIVE,
	27: 48, 28: 48, 29: 48, 38: 49, 39: 49, 40: 49}
## 状态码 38／39／40（原生 `Param_dmg2SKILL` 的 `case 0x26…0x28`）：不打伤害，按 30／50／70
## 减一次速度（`Ball_stdSPEED(ball, 0, -v)`）。反弹分别由普攻侧的 `_passive_status`
## 与技能侧的 `_skill_status_hit` 判定，这里只管减速本身。
const SLOW_CODES := [38, 39, 40]
const SLOW_VALUES := [30, 50, 70]
## 状态码 35（原生 `case 0x23`）：不打伤害，把**目标**的这 17 个槽清空（毒 27–29、6、8、1、
## 护盾 9–11、回复 2–5、封印 7、减伤 24–26），随后给槽 0 写一条「持续 29」的计数。
## 槽 0 的消费者没定位到，所以这里只做清槽。
const CLEAR_STATUS := 35
const CLEAR_CODES := [27, 28, 29, 6, 8, 1, 9, 10, 11, 2, 3, 4, 5, 7, 24, 25, 26]
## `Param_dmg2BASIC` 的技能吸血比例，按技能码 41–44 排列。
const SKILL_DRAIN_PERCENT := [50, 60, 70, 80]
const SKILL_DRAIN_FIRST := 41
## `Param_dmg2BASIC` 的技能必杀概率，按技能码 45–48 排列。
const SKILL_LETHAL_PERCENT := [10, 15, 20, 25]
const SKILL_LETHAL_FIRST := 45
## 技能码 49 在消费伤害／治疗池前翻转目标朝向。
const FLIP_DIRECTION := 49
## `Param_dmgPOISON` 的等级 → 百分比表（行 = 三段槽 27／28／29，列 = |槽 id| 1／2／3）：
## 第一段 10／30／50、第二段 20／40／60、第三段 20／40／70。
const POISON_PERCENT := [[10, 30, 50], [20, 40, 60], [20, 40, 70]]
## Param_def1ACTIVE:21–62／Param_def2ACTIVE:30–71，按小端字节取防御增减百分比。
## 槽 18–20 用 0x643C1E00，槽 24–26 分别用 0x1E140A00、0x281E1400、0x32281E00。
const TAKEN_UP_TABLE := [0, 30, 60, 100]
const TAKEN_DOWN_TABLE := [[0, 10, 20, 30], [0, 20, 30, 40], [0, 30, 40, 50]]
## `Param_dmgFREEZE`：正伤害池会清掉槽 2–5 和护盾 9–11；槽 2–5 按层数增加伤害池。
## 防御槽 33 无论伤害池是否为零都清除。
const FROZEN_SLOTS := [2, 3, 4, 5, 9, 10, 11]
const REGEN_PERCENT := {2: 50, 3: 100, 4: 150, 5: 200}
## 原生 `Battle_Defence_mRun`：每帧 `Object_procRUN` 之后 `if (run_counter > 20)` 才
## `BattleCanvas_SetNext(BATTLE_STATE_POSITION)`，所以防御指令整段 21 帧（0.05 秒/帧 ≈ 1.05 秒，
## 正好是防御图标 `b_effect` 动作 17 的长度），图标在这段时间里从第 0 帧开始播。
const DEFENCE_FRAMES := 21
## 复活道具：`Battle_Die_init` 用 `Item_fndCount(ITEM_KIND_UNKNOWN_7, 23)` 判有没有
## （第 7 组第 23 号，`item_basic.group.7.entry.23.name`＝妖姬之眼）。
const REVIVE_ITEM_GROUP := ItemKind.Kind.CASH_ITEM
const REVIVE_ITEM_INDEX := 23

## 原版用物种号偏移表示觉醒；本工程保留完整物种号，觉醒由 feel_state 单独表示。
## 被动 57（`extended_state + 525`）：`Battle_Poison_init` 的 `0x385d6` 读 `ext[525]`，
## `v3 > 0` 时先 `Ball_stdHP(球, 0, v3)`（`Ball_stdHP`：`hp += 0 + 上限 × v3 / 100`，夹到 `[0, 上限]`），
## 之后才 `Param_dmgPOISON(球)` 结算毒伤——所以是毒回合先回血再掉血。
const POISON_HEAL_PASSIVE := 57
const REVIVE_PASSIVE := 58
## 被动 59（`extended_state + 527`）：`Battle_Ready_Set` 开场逐只掷
## `rand()%100 < passives[59]`（`0x33126`／`0x33178`），命中就把自己的 `ext[539]` 写成 100
## （`0x331ac`／`0x331dc`）并把 `obj+264` 写成对方阵营的随机序号（`0x331c4`／`0x331f2`）。
## 两条阵营链共用一个「上一只命中者」寄存器，后命中的会把它清 0（`0x331d2`／`0x33200`），
## 所以整场只有最后一只保留先手。
const PRIORITY_PASSIVE := 59
## `ext[539]` 的「抢在所有人之前行动」标志值（`Battle_Ready_Set` 写的 100）。
const PRIORITY_BOOST := 100
## `Battle_Character_init` 的行动值 `100000 × ext[539] + speed(u16@+24)`
## （`0x353ee`／`0x353f4`／`0x3557c`），所以 539 非 0 的球一定排在所有人前面。
const PRIORITY_WEIGHT := 100000
## 被动 36 叠加进 `ext[539]` 时的上限（`Param_dmg1BASIC` 的 `0x79ab0`：相加超过 255 写 −1）。
const PRIORITY_LIMIT := 255
## 被动 35（`extended_state + 503` = `ext + 468 + 35`）／36（`+504`）：受方被普攻打中后把**自己**的
## `ext[539]` 置成 35 的值、`obj+264` 指向攻击方（`0x79938`）；相性不利时再把 36 加上去（`0x79ab0`）。
## 于是下一回合它抢先行动、这一击锁定那个攻击方，伤害按 `539%` 结算——是「立即反击」，
## 不是「蓄力缩放自己下一次出手」。
const COUNTER_PRIORITY_PASSIVE := 35
const COUNTER_DISADVANTAGE_PASSIVE := 36
## `Param_attrStrength` 的三档返回值（1 有利、−1 不利、0 无关）在 `CSWTCH.95_0` 里各占一列，
## 表项是 0／1：普攻 `Param_dmg1BASIC:68-69` 取到的两列**只当闸门**（有利才掷攻击方被动 39、
## 不利才掷受方被动 33／36），不参与伤害算术；技能的 `Param_dmg2BASIC:98-105` 才按同一张表
## 缩放伤害——有利用 `+40%`、不利用 `−60%`。逐行取证见 `wiki\battle\battle-field.md`「普攻的相性倍率」。
const SKILL_ADVANTAGE_DAMAGE_PERCENT := 40
const SKILL_DISADVANTAGE_DAMAGE_PERCENT := 60
## 相性有利时暴击率多加的百分点（`Param_atk1CRITICAL:31`／`Param_atk2CRITICAL:27`：
## `n5 = 10 × 该列 + 20／30`，该列就是 `CSWTCH.95_0` 的有利标志）。
const ADVANTAGE_CRITICAL_PERCENT := 10
## 出战槽位布局：0–2 敌方、3–5 我方（原生 `Battle_objFIND` 的 0–5 槽；敌方链在 `+20654`、
## 我方链在 `+20650`，所以两边的指定目标基址正好相反）。
const ENEMY_SLOTS := 3
## 「没有指定目标」，对应原生 `obj+264` 只在 `ext[539] != 0` 时才被读取的空位。
const NO_TARGET := -1
## 原生 `extended_state[536]`：AI 这一手技能用掉的目标组，非 0 时 `Battle_Menu_Auto`
## 不再选技能（`0x30eaa` 与函数末尾同型的那处判断）、只打普攻。写入点在
## `Battle_Delay_init`：本回合是技能（`+20668 == 2`）时取
## `Battle_Monster_procTarget(obj, 2) & 0x60`，`0x20` 写 1（`0x34e16`）、`0x40` 写 2（`0x34de8`）；
## `Battle_Delay_Proc` 每次出手自减（`0x34b22`），`Battle_Die_Revival` 复活时清 0
## （`0x31bfe`）。两档对应的就是 `Battle_Skill_init` 里那两支：`& 0x60 == 0x20` 只对
## `BattleData + 20676` 那只结算一次，`== 0x40` 按 `+20706` 的个数逐个 `Param_dmg2BASIC`——
## 即单体技能之后补 1 手普攻、全体技能之后补 2 手。
enum AiTargetGroup {
	NONE = 0,
	SINGLE = 1,
	ALL = 2,
}
## 被动 64（`extended_state + 532`）：`Battle_Delay_init` 的技能那一支里掷
## `rand()%100 < passives[64]`（`0x34dfe`），命中就把同一支刚写的 `ext[536]` 清回 0
## （`0x34e20`）——「这一手技能不用补普攻」，AI 因此可以连着放技能。
const SKILL_BACKOFF_PASSIVE := 64
## `native_arguments` 就是 `Ball_stdSet` 的十项构造实参（`make_ball` 的 `args` 逐项拆开）：
## `+6` 是标准被动号（被动槽 0 的 `definition_id`）、`+7` 是它的等级。
## 原生 `Param_atkPASSIVE` 的「被动发动」提示要用这个号查被动记录名（`Item_datBasic` 类型 31
## 的 `name_text`，正文在 `common/item_skill.dat` 的 `item_skill.group.<号>.name`）。
const ARGUMENT_PASSIVE_ID := 6
const ARGUMENT_PASSIVE_LEVEL := 7


## 这只球的被动记录号（`Param_passiveSet` 写 66 字节效果表时读的就是它）。
## 被动等级为 0（没有被动）时仍是记录号，调用方自己按需要判空。
static func passive_id_of(ball: Dictionary) -> int:
	return int(ball.native_arguments[ARGUMENT_PASSIVE_ID])


## 每个物种的动作分段（`animation_id` 序列、命中帧、分身）来自其
## `MonsterDefinition.battle_profile`；模型这边不按物种写死。

var balls: Array[Dictionary] = []
## 开场先手判定最后命中的对象；表现层入栈一次后消费。
var opening_passive_owner: int = NO_TARGET
## 捕获从在场槽移到这里，保留原体力供结算；只有阵亡者留在场上显示墓碑。
var _captured_enemies: Dictionary[int, Dictionary] = {}
var _capture_save_pending := false
## 逃走与捕获都只移除战场对象，Battle_Win_SetResult 仍读取原敌人记录。
var _escaped_enemies: Dictionary[int, Dictionary] = {}
var actor := -1
var result: Variant = null
var turns := 0
var log: Array[String] = []
var _random: Callable
var _deferred_action: Dictionary = {}
var unavailable := ""
var allow_flee := false
var allow_awakened_capture := false
var kind: Kind = Kind.STANDARD
var hero_level := 0
## 捕获需要的主角参数（原生 `ParamData.ability_values[2]`、`preferred_mastery_index`）与
## `standard_progress` 换算出的等级（`Param_stdSET`）。`standard_level < 0` 表示未记录。
var hero_ability := 0
var preferred_mastery := -1
var standard_level := 0
## 觉醒（`Ball_stdFeel`）要用 `Ball_stdBasic` 按新物种重算六项数值与上限，
## 模型自己不带物种表：由构造方注入（`wild_encounters.battle_entry`／脚本战斗／公会战）。
var catalog: GameplayData = null


## `Ball_stdPassive` 的槽表：0–5 号槽各一对「被动号、等级」，等级 0 是空槽。
## 记录里没有存过槽（旧存档）时，按构造参数的 `passive_id`／`passive_level` 落到 0 号槽。
static func member_passive_slots(member: Dictionary) -> Array:
	var stored: Variant = member.get("passiveSlots")
	if stored is Array and stored.size() == ItemEffect.PASSIVE_SLOT_COUNT:
		return stored.duplicate(true)
	var slots: Array = []
	for _slot: int in range(ItemEffect.PASSIVE_SLOT_COUNT):
		slots.append([0, 0])
	var args: Variant = member.get("nativeArguments")
	if args is Array and args.size() > ItemEffect.PASSIVE_SLOT_COUNT + 1:
		slots[0] = [int(args[6]), int(args[7])]
	return slots


## 存档成员和各类战斗共用同一组 Ball_stdSet 参数；强化等级独立于普通等级和觉醒档。
static func member_constructor_arguments(member: Dictionary) -> Array:
	var args: Array = member["nativeArguments"]
	return [args[0], args[1], -1, int(member["brainCurrent"]), int(member.get("feel", 0)), args[2], 0, 0, args[3], -1]


static func passive_slot_table(args: Array, slots: Array) -> Array:
	var complete := slots.size() == ItemEffect.PASSIVE_SLOT_COUNT
	if complete:
		for entry: Variant in slots:
			if not entry is Array or entry.size() != 2 or not entry.all(
					func(value: Variant) -> bool: return value is int):
				complete = false
				break
	if complete:
		var stored: Array = []
		for entry: Array in slots:
			stored.append([int(entry[0]), int(entry[1])])
		return stored
	var table: Array = [[int(args[ARGUMENT_PASSIVE_ID]), int(args[ARGUMENT_PASSIVE_LEVEL])]]
	for _slot: int in range(1, ItemEffect.PASSIVE_SLOT_COUNT):
		table.append([0, 0])
	return table


## `Param_passiveSet`：把 0–5 槽重算成 66 项效果表，同效果取最后一个等级 > 0 的槽。
static func make_ball(catalog: GameplayData, args: Array, nickname: int,
		passive_slots: Array = [], parameter: Dictionary = {}) -> Dictionary:
	# 原生对 `nickname_code` 是「照存 + 消费方回落」（`Ball_stdNickAbils` 越界取第 0 行、
	# `Ball_stdNickText` 越界返回空串），所以越界正数照存不报错。负值本该由 `Ball_stdSet`
	# 换成掷出的 0..6（`nickname_or_roll`），走到这里说明构造方漏了那一步：回落第 0 行并报一次错。
	if nickname < 0:
		push_error("个体性格 %d 非法：Ball_stdSet 只写 0..%d，缺省 %d 应先经 Battle.nickname_or_roll 掷；按 Ball_stdNickAbils 回落第 0 行" %
			[nickname, NICKNAMES.size() - 1, NICKNAME_UNSPECIFIED])
	var species_id: int = args[0]
	var level: int = args[1]
	var growth: int = args[2]
	# 原生 `Ball_stdBasic` 的 `brain_current`（+0x2B）：六项数值里都按 `level + brain_current`。
	var brain_current: int = args[3]
	var awakening_value: int = args[4]
	var awakened: int = args[5]
	var equipment: int = args[8]
	var species: MonsterDefinition = catalog.monster(species_id)
	if awakened == 1 and not species.awakened_data.is_empty():
		species = species.awakened_variant()

	var ability: Array = species.ability_inputs
	var attributes: Array = species.attribute_inputs
	var nickname_values: Array = nickname_bias_row(nickname)
	var slot_table := passive_slot_table(args, passive_slots)
	var passives := Passives.effect_table(catalog, slot_table)

	var awakening := 3 * awakened
	var extra := 0
	if awakening == 3:
		extra = int(awakening_value / 100)
	var growth_level := growth
	# Ball_stdBasic：负数表示沿用对应属性的流派等级。没有主角数据的独立构造使用初始等级。
	if growth < 0:
		var levels: Variant = parameter.get("development", {}).get("growth")
		var attribute := int(species.attribute_group) - 1
		growth_level = 1
		if levels is Array and attribute >= 0 and attribute < levels.size() and levels[attribute] is int:
			growth_level = int(levels[attribute])
			# 战斗中觉醒重算也要沿用本场的流派等级。
			args = args.duplicate()
			args[2] = growth_level
	var stats: Array[int] = [
		2 * (int(int(ability[0]) / 2) +
			2 * (extra + growth_level + int(attributes[0]) +
			2 * (int(nickname_values[0]) + awakening) + level + brain_current)),
		2 * (extra + int(attributes[1]) + int(int(ability[1]) / 4) + level + brain_current +
			2 * (int(nickname_values[1]) + awakening)),
		2 * (int(int(ability[2]) / 2) +
			2 * (extra + growth_level + int(attributes[2]) +
			2 * (int(nickname_values[2]) + awakening) + level + brain_current)),
		2 * (int(int(ability[3]) / 4) + extra + int(attributes[3]) + level + brain_current +
			2 * (int(nickname_values[3]) + awakening)),
		int(3 * (4 * (int(nickname_values[4]) + extra + growth_level + awakening +
			5 * int(attributes[4]) + level + brain_current) + int(int(ability[4]) / 2)) / 2),
		0,
	]
	var speed_base := int((int(ability[5]) + int(attributes[5])) / 2) + extra + level + \
		brain_current + int(nickname_values[5]) + 2 * awakening
	stats[5] = 10 * speed_base + int(nickname_values[5]) * int(speed_base / 2)

	var hp_percent := passives[20]
	var percentages: Array[int] = [0, 0, 0, 0]
	if equipment >= 0:
		var item: ItemDefinition = null
		for entry: ItemDefinition in catalog.items:
			if entry.type == ItemKind.Kind.EQUIPMENT and entry.index == equipment:
				item = entry
				break
		var equipment_values: Array = item.detail_slots
		for index in range(4):
			percentages[index] = int(equipment_values[10 + index])
		stats[5] += int((int(equipment_values[5]) * stats[5] + 99) / 100)
		hp_percent += int(equipment_values[8])

	var hp_base := stats[4] + 30 + int(nickname_values[4]) * int(stats[4] / 20)
	var max_hp := hp_base + int((hp_base * hp_percent + 99) / 100)
	# Ball_stdSPS:5–8 觉醒时基础 SP 从 5 变为 10。
	var max_sp: int = passives[22] + (10 if awakening == 3 else 5)
	var feel_state := ItemEffect.FeelState.NORMAL
	if awakened == 1:
		feel_state = ItemEffect.FeelState.AWAKENED
	return {
		"species": species_id,
		"level": level,
		"nickname": nickname,
		"attribute": int(species["attribute_group"]) - 1,
		"kind": int(species["kind"]),
		# 原生 `MonsterState` 的 byte 0x84（`kind_specific_84_bits`），捕获率按它分档。
		"grade": int(species["attribute_entry"]),
		"stats": stats,
		"percentages": percentages,
		"passives": passives,
		"passive_slots": slot_table,
		"hp": max_hp,
		"max_hp": max_hp,
		"sp": max_sp,
		"max_sp": max_sp,
		"speed": stats[5],
		"direction": 0,
		"statuses": {},
		# 原生 `Ball_stdSet...` 把 `feel_value` 取记录值、`food_value` 写死 100；
		# 战斗内食物道具改这两个字段，结算页（`Battle_Win_SetResult`）的战後变化也写它们。
		"feel": 0,
		"food": ItemEffect.FOOD_MAX,
		# `Ball_stdSet` 的 `feel_state_code = 3 × a7`：觉醒档直接决定状态码。
		"feel_state": feel_state,
		# `Ball_stdSet` 之后的记录同样带着 `brain_current` 与固定的 `brain_limit` 99，
		# 捕获时整份记录 memcpy 入包（`Ball_stdAddEx`），所以这两项跟着球走。
		"brain_current": brain_current,
		"brain_limit": BRAIN_LIMIT,
		# 原生 `PINFO[3]`（吸血池，被动 30 写入、受伤时按池回血）。
		"drain": 0,
		# 原生 `extended_state[539]`（抢先行动权重：59 开场写 100、35／36 被打时写值，
		# 行动后由 `Battle_Delay_Proc` 消费清零）与 `obj+264`（这一击的指定目标序号）。
		"priority": 0,
		"designated_target": NO_TARGET,
		# 原生 `extended_state[536]`（见 `AiTargetGroup`）：上一手技能留给 AI 的「补普攻」计数。
		"ai_target_group": AiTargetGroup.NONE,
		"pending": 0,

		"native_arguments": args.duplicate(),
	}

static func is_awakened(ball: Dictionary) -> bool:
	return int(ball.get("feel_state", ItemEffect.FeelState.NORMAL)) == ItemEffect.FeelState.AWAKENED


func is_captured(index: int) -> bool:
	return _captured_enemies.has(index)


func settlement_enemy(index: int) -> Dictionary:
	if is_captured(index):
		return _captured_enemies[index]
	if _escaped_enemies.has(index):
		return _escaped_enemies[index]
	return balls[index]


func bind_party(progress: Dictionary, order: Array) -> void:
	if not unavailable.is_empty():
		return
	for slot in order.size():
		# Battle_Capture_Sort:7–16，某个位置没有战斗对象时仍保留后续位置的原始下标。
		var index := slot + ENEMY_SLOTS
		if index < balls.size() and not balls[index].is_empty():
			MemberState.bind(balls[index], progress.monsters[int(order[slot])])


## 胜利时先写回当前 HP／SP，公会与联网战由结算按最终上限回满。允许败北的流程可直接回满。
func commit_party_vitals(full := false) -> void:
	for index in range(ENEMY_SLOTS, balls.size()):
		var ball: Dictionary = balls[index]
		if ball.is_empty() or not ball.has(MemberState.RECORD_KEY):
			continue
		var member: Dictionary = ball[MemberState.RECORD_KEY]
		if full:
			member["hp"] = int(ball["max_hp"])
			member["sp"] = int(ball["max_sp"])
		else:
			member["hp"] = int(ball["hp"])
			member["sp"] = int(ball["sp"])


func presentation_balls() -> Array[Dictionary]:
	var shown: Array[Dictionary] = []
	for ball: Dictionary in balls:
		shown.append(MemberState.snapshot(ball))
	return shown


## 复活道具的原生道具号（`type * 1000 + index`，见 `ItemKind`）。
static func revive_item_id() -> int:
	return ItemKind.id_of(REVIVE_ITEM_GROUP, REVIVE_ITEM_INDEX)


## 原生 `Battle_Die_Revival` 的 0 档（有复活道具那一支）：`Ball_stdInit(state, -1,
## 100, 100, 100, 100)` 把流派按 -1 保留、速度／HP／SP 都按 100% 回满，再 `Object_objANI(obj, 0)`
## 回待机；`Battle_Die_mRun` 的 4／8 段随后 `BattleCanvas_SetNext(BATTLE_STATE_POSITION)`，
## 也就是「复活后这场战斗继续」，而不是回标题。`Ball_stdInit` 不碰 `Param` 效果槽，所以这里
## 也不清 `guard`。
func revive() -> bool:
	if result != "lost":
		return false
	for index in range(3, balls.size()):
		var ball: Dictionary = balls[index]
		if ball.is_empty():
			continue
		MemberState.set_value(ball, "hp", int(ball.max_hp))
		MemberState.set_value(ball, "sp", int(ball.max_sp))
		ball.speed = int(ball.stats[5])
		# `Battle_Die_Revival` 的 `0x31bfe` 在按模式重置之前先清 `ext[536]`。
		ball["ai_target_group"] = AiTargetGroup.NONE
	result = null
	select_actor()
	return true


static func drop_table_error() -> String:
	var tables := AssetCatalog.battle_drop_tables as DropTables
	if tables == null:
		return "战斗掉落表未配置或类型无效"
	return tables.validation_error()


func support_error() -> String:
	var table_error := drop_table_error()
	if not table_error.is_empty():
		return table_error
	for ball: Dictionary in balls:
		if ball.is_empty():
			continue
		if MemberState.value(ball, "hp") == null or not ball.has("stats"):
			return "旧阵容没有记录完整的原生数值；请返回地图重新遭遇。"
		if not BattleActionProfile.has(int(ball.species)):
			return "怪物%d的动作分段尚未导出。" % int(ball.species)
		for effect in ball.passives.size():
			if int(ball.passives[effect]) != 0 and not SUPPORTED_PASSIVE_EFFECTS.has(effect):
				return "被动效果%d尚未还原；没有忽略该效果继续战斗。" % effect
	return ""


## 战斗内用道具：原生 `Battle_Target_mKeyPressed` 确认目标后调 `Ball_stdUseEx`，
## 效果与扣道具都在 `Ball_stdUse` 里——分派只有 `ItemEffect.apply` 一份，菜单侧
## （`MenuModel.use_item`）走同一个入口，这里只绑目标校验与觉醒 callback。
## 返回的 `code` 是原生返回码，视图据此选 `msg.fxt` 480–508 与 `b_effect` 的动作号。
func use_item(item: Dictionary, target: int) -> Dictionary:
	if target < 3 or target >= balls.size() or balls[target].is_empty():
		return {"ok": false, "error": "道具目标不是场上的我方对象"}
	var ball: Dictionary = balls[target]
	var slots: Array = ball.passive_slots.duplicate(true)
	var feel_passive := int(ball.passives[ItemEffect.FEEL_PASSIVE]) > 0
	var response: Dictionary = ItemEffect.apply(ball, item, _awaken, {"catalog": catalog})
	if response.get("ok", false) and item_starts_action(int(response.get("code", -1))):
		# Battle_Target_mKeyPressed:94 的类型 1 复活只清除技能目标组。
		if response.code == ItemEffect.Code.REVIVED:
			ball.ai_target_group = AiTargetGroup.NONE
		# Battle_Target_Next:15–17，进入 ITEM2 时消耗使用者的行动。
		if int(balls[actor].priority) == 0:
			_tick_statuses(actor, 5)
		_delay(balls[actor])
	if bool(response.get("ok", false)) and feel_passive and \
			int(response.get("code", -1)) in [ItemEffect.Code.FEEL_GOOD, ItemEffect.Code.FEEL_BAD]:
		response["passive_slots_before"] = slots
	return response


static func item_starts_action(code: int) -> bool:
	return code in [ItemEffect.Code.HP, ItemEffect.Code.SP, ItemEffect.Code.BOTH, ItemEffect.Code.REVIVED,
		ItemEffect.Code.CURED, ItemEffect.Code.FEEL_GOOD, ItemEffect.Code.FEEL_BAD, ItemEffect.Code.FOOD_RESTORED]


## 只在实际战斗觉醒时发事件；菜单预演也调用 awaken_ball，但不能由预演入队。
func _awaken(ball: Dictionary) -> String:
	var failure := awaken_ball(ball, catalog)
	if failure.is_empty():
		if ball.has(MemberState.RECORD_KEY):
			var member: Dictionary = ball[MemberState.RECORD_KEY]
			member["nativeArguments"][2] = int(ball["native_arguments"][5])
		log.append("%d 觉醒为 %d" % [int(ball["native_arguments"][0]), int(ball["species"])])
		evolution_requested.emit(int(ball["native_arguments"][0]), int(ball["nickname"]))
	return failure


## 原生 `Ball_stdFeel` 的 LABEL_5：`feel_state_code = 3`、`feel_value` 退回旧状态码
## （必为 0，所以觉醒后心情从 0 重新累计）、清标准被动槽 2–5、
## `Game_Evolve_Set`（进进化队列 ＋ EFC 特效 119）、`Ball_stdBasic` 按新物种重算、
## `Ball_stdHP(ball, 0, 100)`／`Ball_stdSP(ball, 0, 100)` 把 HP／SP 按 100% 回满。
## 返回空串表示成功；演出入队由实际提交方负责。
## 战斗（`_awaken`）与菜单（`MenuModel.use_item`）都调这一处，避免两份觉醒规则。
static func awaken_ball(ball: Dictionary, catalog: GameplayData) -> String:
	if catalog == null:
		return "缺少物种数据，无法按 Ball_stdBasic 重算觉醒后的数值"
	var args: Array = ball.get("native_arguments", []).duplicate()
	if args.size() < 10:
		return "这只球没有原始参数，无法按新物种重算觉醒后的数值"
	args[3] = int(MemberState.value(ball, "brain_current"))
	args[4] = 0
	args[5] = 1
	var slots: Array = ball["passive_slots"]
	clear_awakened_passive_slots(slots)
	var evolved := make_ball(catalog, args, int(ball["nickname"]), slots)
	for field: String in ["species", "attribute", "kind", "grade", "stats", "percentages",
			"passives", "max_hp", "max_sp", "speed"]:
		ball[field] = evolved[field]
	ball["native_arguments"] = args
	MemberState.set_value(ball, "feel", 0)
	ball["feel_state"] = ItemEffect.FeelState.AWAKENED
	MemberState.set_value(ball, "hp", int(ball["max_hp"]))
	MemberState.set_value(ball, "sp", int(ball["max_sp"]))
	return ""


## `Ball_stdFeel` 清的是槽位 2–5，而非被动定义号；原地修改以保留存档绑定。
static func clear_awakened_passive_slots(slots: Array) -> void:
	for index in range(2, ItemEffect.PASSIVE_SLOT_COUNT):
		slots[index] = [0, 0]


static func effective_stat(ball: Dictionary, index: int) -> int:
	var value := int(ball["stats"][index])
	return value + int((value * int(ball["percentages"][index]) + 99) / 100) + \
		int(value * int(nickname_bias_row(int(ball["nickname"]))[index]) / 20)


func _init(enemies: Array, party: Array, random: Callable = Callable()) -> void:
	_random = random
	if not random.is_valid():
		_random = Callable(self, "_default_random")
	balls.assign(enemies + party)
	for ball: Dictionary in balls:
		if ball.is_empty():
			continue
		if not ball.has("statuses"):
			ball.statuses = {}
		# `ext[539]` 与 `obj+264` 是后补的运行时字段，旧存档的球没有它们。
		if not ball.has("priority"):
			ball["priority"] = 0
		if not ball.has("designated_target"):
			ball["designated_target"] = NO_TARGET
		# 同上：`ext[536]` 的目标组计数也是后补字段。
		if not ball.has("ai_target_group"):
			ball["ai_target_group"] = AiTargetGroup.NONE
		# `feel_state_code`（`Ball_stdSet` 的 `3 × 觉醒档`）同样是后补字段。
		if not ball.has("feel_state"):
			ball["feel_state"] = ItemEffect.FeelState.NORMAL
	unavailable = support_error()
	if not unavailable.is_empty():
		return
	_roll_opening_priority()
	select_actor()


func _default_random(limit: int) -> int:
	return randi_range(0, limit - 1)


func _roll(limit: int) -> int:
	var value := int(_random.call(limit))
	return value


## 原生 `Battle_Ready_Set`：开场先扫敌方链（`+20654`／`+20657`）、再扫我方链
## （`+20650`／`+20653`），逐只掷 `rand()%100 < passives[59]`；命中就写 `ext[539] = 100` 并把
## `obj+264` 指成对方阵营的随机序号（敌方链 `rand()%我方数 + 3`、我方链 `rand()%敌方数`）。
## 两条链共用同一个「上一只命中者」寄存器，所以只有最后一只保留 539。
func _roll_opening_priority() -> void:
	var previous := NO_TARGET
	for index in range(balls.size()):
		var ball: Dictionary = balls[index]
		if ball.is_empty():
			continue
		if _roll(100) >= int(ball.passives[PRIORITY_PASSIVE]):
			continue
		# 敌方（槽 0–2）锁我方、我方锁敌方，序号基址与本方阵营相反。
		var hostile_base := 0
		if index < ENEMY_SLOTS:
			hostile_base = ENEMY_SLOTS
		ball["priority"] = PRIORITY_BOOST
		ball["designated_target"] = hostile_base + _roll(ENEMY_SLOTS)
		if previous != NO_TARGET:
			balls[previous]["priority"] = 0
		previous = index
	opening_passive_owner = previous


## 原生 `Battle_Character_init` 读 `obj+264` 前先用 `Battle_objFIND` 取对象，要求它存在、
## 有 `PINFO`（`obj+124`）且 `PINFO` 的 HP（word@+26）非 0，否则把 `ext[539]` 清 0（`0x35522`）。
func _designated_alive(ball: Dictionary) -> bool:
	var index := int(ball["designated_target"])
	return index >= 0 and index < balls.size() and not balls[index].is_empty() and \
		int(MemberState.value(balls[index], "hp")) > 0


## 原生 `Param_dmg1BASIC` 的 `0x79938` 用 `Battle_objINDEX(攻击方)` 写 `obj+264`。
## Godot 的字典 `==` 是按值比较，同种同级的球会互相认错，所以这里按引用（`is_same`）找槽位。
func _ball_index(ball: Dictionary) -> int:
	for index in range(balls.size()):
		if is_same(balls[index], ball):
			return index
	return NO_TARGET


func _notice_passive(ball: Dictionary, effect: int) -> void:
	passive_activated.emit(_ball_index(ball), effect)


func get_manual() -> bool:
	return actor >= 3 and result == null


func targets() -> Array[int]:
	var output: Array[int] = []
	for index in range(balls.size()):
		if not balls[index].is_empty() and int(MemberState.value(balls[index], "hp")) > 0 and (index < 3) != (actor < 3):
			output.append(index)
	return output


## `Battle_Target_init` 用目标标志选敌／友，诱惑会交换阵营；友方列表始终包含行动者。
func action_targets(action: String) -> Array[int]:
	var flags := BattleActionProfile.DEFAULT_SKILL_TARGET_FLAGS
	if action == "skill":
		flags = BattleActionProfile.skill_target_flags(int(balls[actor]["species"]), is_awakened(balls[actor]))
	var friendly := (flags & 0x1f) == 2
	var charmed: bool = balls[actor].get("statuses", {}).has(StatusEffect.Code.CHARM)
	var output: Array[int] = []
	for index in range(balls.size()):
		if balls[index].is_empty() or int(MemberState.value(balls[index], "hp")) <= 0:
			continue
		var same_side := (index < 3) == (actor < 3)
		if same_side == (friendly != charmed):
			if friendly or index != actor:
				output.append(index)
	if friendly and not output.has(actor):
		output.append(actor)
	if not friendly and output.is_empty() and charmed:
		for index in range(balls.size()):
			if not balls[index].is_empty() and int(MemberState.value(balls[index], "hp")) > 0 and \
					(index < 3) != (actor < 3):
				output.append(index)
	return output


func select_actor() -> void:
	if balls.slice(3).all(func(ball: Dictionary) -> bool: return ball.is_empty() or int(MemberState.value(ball, "hp")) == 0):
		result = "lost"
		return
	if balls.slice(0, 3).all(func(ball: Dictionary) -> bool: return ball.is_empty() or int(MemberState.value(ball, "hp")) == 0):
		result = "won"
		return
	var choose := func() -> int:
		var best_value := 0
		var selected := -1
		for index in range(balls.size()):
			var ball: Dictionary = balls[index]
			if ball.is_empty():
				continue
			var value := int(ball["speed"])
			if int(MemberState.value(ball, "hp")) <= 0:
				continue
			# 原生 `Battle_Character_init`：行动值 = `100000 × ext[539] + speed`，
			# 539 非 0 时先校验 `obj+264` 指向的对象还活着（`0x353f4`／`0x35522`），死了就清 0。
			if int(ball["priority"]) > 0 and not _designated_alive(ball):
				ball["priority"] = 0
			value += PRIORITY_WEIGHT * int(ball["priority"])
			if value > best_value:
				selected = index
				best_value = value
		return selected
	while true:
		actor = choose.call()
		if actor < 0:
			_reset_living_speed()
			actor = choose.call()
		var ball: Dictionary = balls[actor]
		if not StatusEffect.ACTION_BLOCKING_CODES.any(
				func(code: int) -> bool: return ball.statuses.has(code)):
			return
		# 原生以类型 9 消费受控单位的这一手，不执行攻击／技能，也不消耗专属增益。
		var priority := int(ball["priority"]) > 0
		_delay(ball)
		if not priority:
			_tick_statuses(actor, 9)


func _reset_living_speed() -> void:
	for ball: Dictionary in balls:
		if not ball.is_empty() and int(MemberState.value(ball, "hp")) > 0:
			ball["speed"] = int(ball["stats"][5])


## 原生 `Battle_Menu_Auto`：诱惑、混乱和玩家的立即行动不等待手动指令。
func forced_auto() -> bool:
	var ball: Dictionary = balls[actor]
	return ball.statuses.has(StatusEffect.Code.CHARM) or \
		ball.statuses.has(StatusEffect.Code.CONFUSION) or int(ball.priority) > 0


## 原生 `Battle_Menu_Auto`：诱惑优先随机技能／普攻；否则混乱随机防御／普攻，
## 玩家 AUTO 或立即行动直接普攻，敌方按技能条件随机选招。
func auto_action(player_controlled := false) -> Dictionary:
	# Battle_Menu_Auto:8–10，行动者可能已在指令轮盘入场期间离场。
	if actor < 0 or actor >= balls.size() or balls[actor].is_empty():
		return {}
	var ball: Dictionary = balls[actor]
	var charmed: bool = ball.statuses.has(StatusEffect.Code.CHARM)
	if not charmed and ball.statuses.has(StatusEffect.Code.CONFUSION):
		var confused_targets := action_targets("attack")
		if confused_targets.is_empty():
			skip_missing_target()
			return {}
		var confused_action := "attack"
		if _roll(2) != 0:
			confused_action = "guard"
		return {"action": confused_action,
			"target": confused_targets[_roll(confused_targets.size())]}
	# 原生 `Battle_Menu_Auto` 的技能那一支还要求 `ext[536] == 0`（`0x30eaa`），
	# 所以上一手技能留下的「补普攻」计数用光之前不会再选技能。
	var may_cast := (not player_controlled or charmed) and skill_available(ball) and \
		int(ball.statuses.get(StatusEffect.Code.SEAL, {}).get("remaining", 0)) == 0
	var action := "attack"
	if may_cast and _roll(2) != 0:
		action = "skill"
	var candidates := action_targets(action)
	if candidates.is_empty():
		skip_missing_target()
		return {}
	return {
		"action": action,
		"target": candidates[_roll(candidates.size())],
	}


## Battle_Target_init:234–237，候选全部离场时动作码 9 直接回位。
## 调用方与行动者已离场的路径共用 select_actor，不能再从空表抽取。
func skip_missing_target() -> void:
	_delay(balls[actor])
	turns += 1


func _strength(attacker: Dictionary, defender: Dictionary) -> int:
	var difference := (int(attacker["attribute"]) + 1) % 6
	if difference == int(defender["attribute"]):
		return 1
	if (int(attacker["attribute"]) + 5) % 6 == int(defender["attribute"]):
		return -1
	return 0


## 主动效果槽的读法：层数 = `+2`、id = `+0`（`6 × 相性档 − 3`，公式里只用到绝对值）。
## 原生按 `|id|` 直接索引 rodata 表，这里夹到 `0..3`（表长 4），避免异常 id 越界。
static func _slot_count(ball: Dictionary, code: int) -> int:
	var statuses: Dictionary = ball.get("statuses", {})
	# Param_atk1ACTIVE、Param_atk2ACTIVE 先检查强度非零，残留层数不能单独生效。
	if statuses.has(code) and int(statuses[code].get("remaining", 1)) != 0:
		return int(statuses[code].stacks)
	return 0


static func _slot_tier(ball: Dictionary, code: int) -> int:
	return mini(absi(int(ball.statuses[code].remaining)), 3)


## `Param_atk1ACTIVE`（普攻）／`Param_atk2ACTIVE`（技能）：攻击力百分比。
## 普攻读槽 12／13（每层 `× (rand%2 + 2)`／`× (rand%3 + 2)`），技能读槽 14（`100 × 层数 + 100`）／
## 15（`+150`）／16（`+200`）／17（`+250`）；两组都读弱点 21（`20 × (1 − |id|) − 10` 每层）、
## 22（`−20 × |id|` 每层）、23（`20 × (1 − |id|) − 40` 每层）与 30／31／32（各 +30 每层）。
func _active_attack(ball: Dictionary, skill: bool) -> int:
	var percent := 100
	if skill:
		percent = 100 * _slot_count(ball, 14) + 100
		percent += 150 * _slot_count(ball, 15)
		percent += 200 * _slot_count(ball, 16)
		percent += 250 * _slot_count(ball, 17)
	else:
		for stack in _slot_count(ball, 12):
			percent *= _roll(2) + 2
		for stack in _slot_count(ball, 13):
			percent *= _roll(3) + 2
	var weak := _slot_count(ball, StatusEffect.Code.WEAKNESS)
	if weak > 0:
		percent += weak * (20 * (1 - _slot_tier(ball, StatusEffect.Code.WEAKNESS)) - 10)
	var down := _slot_count(ball, 22)
	if down > 0:
		percent -= 20 * down * _slot_tier(ball, 22)
	var heavy := _slot_count(ball, 23)
	if heavy > 0:
		percent += heavy * (20 * (1 - _slot_tier(ball, 23)) - 40)
	for code: int in [30, 31, 32]:
		percent += 30 * _slot_count(ball, code)
	return maxi(0, percent)


## `Param_def1ACTIVE`／`Param_def2ACTIVE`：防御力百分比（普攻与技能读同一批槽）。
## 槽 9／10／11 每层 `−50／−60／−70`，18／19／20 按 `|id|` 查 `TAKEN_UP_TABLE` 加防御，
## 24／25／26 按 `|id|` 查 `TAKEN_DOWN_TABLE` 减防御，30／31／32 每层 `−50／−60／−70`，
## 槽 33（防御）每层 `+100`。
func _active_defense(ball: Dictionary) -> int:
	var percent := 100 - 50 * _slot_count(ball, 9) - 60 * _slot_count(ball, 10) - \
		70 * _slot_count(ball, 11)
	for code: int in [18, 19, 20]:
		var count := _slot_count(ball, code)
		if count > 0:
			percent += count * int(TAKEN_UP_TABLE[_slot_tier(ball, code)])
	for slot in TAKEN_DOWN_TABLE.size():
		var code: int = 24 + slot
		var count := _slot_count(ball, code)
		if count > 0:
			percent -= count * int(TAKEN_DOWN_TABLE[slot][_slot_tier(ball, code)])
	percent -= 50 * _slot_count(ball, 30) + 60 * _slot_count(ball, 31) + \
		70 * _slot_count(ball, 32)
	percent += 100 * _slot_count(ball, StatusEffect.Code.DEFENCE)
	return maxi(0, percent)


func _base_damage(attacker: Dictionary, defender: Dictionary, skill: bool, skill_code := 0) -> int:
	var level_difference := int(attacker["level"]) - int(defender["level"])
	var threshold := 850
	if level_difference > 10:
		threshold = 1000
	elif level_difference >= -9:
		threshold = 950
	elif level_difference >= -19:
		threshold = 900
	var hit := _roll(1000) < threshold
	if not hit and not skill:
		return 0
	var offset := 0
	if skill:
		offset = 2
	var attacker_stats: Array = attacker["stats"]
	var attacker_value := effective_stat(attacker, offset) + \
		int(int(attacker_stats[offset]) * _roll(3) / 100)
	var attack_passives: Array = attacker.passives
	var attack_percent := _active_attack(attacker, skill)
	if int(defender.kind) in [0, 1]:
		var effect := 2 * offset + int(defender.kind)
		attack_percent += int(attack_passives[effect])
		if int(attack_passives[effect]) > 0:
			_notice_passive(attacker, effect)
	if int(MemberState.value(attacker, "hp")) < int(30 * int(attacker.max_hp) / 100):
		attack_percent += int(attack_passives[2 * offset + 2])
		if int(attack_passives[2 * offset + 2]) > 0:
			_notice_passive(attacker, 2 * offset + 2)
	# 原生 `Param_dmg1BASIC`／`Param_dmg2BASIC`：攻击方饱食度 0 时把
	# `atk1／atk2` 的「`active + passive` 之和」减半，防御方饱食度 0 时把 `def1／def2` 减半。
	if int(MemberState.value(attacker, "food", ItemEffect.FOOD_MAX)) == 0:
		attack_percent /= 2
	attacker_value = int(attacker_value * maxi(0, attack_percent) / 100)
	var defense_index := offset + 1
	var defense := effective_stat(defender, defense_index)
	var passive_values: Array = defender["passives"]
	var passive_defense := 0
	if int(attacker.kind) in [0, 1]:
		passive_defense = int(passive_values[12 + 2 * offset + int(attacker["kind"])])
		if passive_defense > 0:
			_notice_passive(defender, 12 + 2 * offset + int(attacker.kind))
	if _strength(attacker, defender) == -1:
		passive_defense += int(passive_values[14 + 2 * offset])
		if int(passive_values[14 + 2 * offset]) > 0:
			_notice_passive(defender, 14 + 2 * offset)
	if int(MemberState.value(defender, "hp")) < int(30 * int(defender.max_hp) / 100):
		passive_defense += int(passive_values[15 + 2 * offset])
		if int(passive_values[15 + 2 * offset]) > 0:
			_notice_passive(defender, 15 + 2 * offset)
	var defense_percent := _active_defense(defender) + passive_defense
	if int(MemberState.value(defender, "food", ItemEffect.FOOD_MAX)) == 0:
		defense_percent /= 2
	var damage := maxi(0, attacker_value - maxi(0, int(defense * defense_percent / 100)))
	# 相性倍率只落在技能这一支（`Param_dmg2BASIC:98-105`）；普攻取到的同一张表只当闸门、
	# 不缩放伤害，见 `_physical_passives` 与 `wiki\battle\battle-field.md`「普攻的相性倍率」。
	if skill:
		var relation := _strength(attacker, defender)
		if relation == 1:
			damage += int(SKILL_ADVANTAGE_DAMAGE_PERCENT * damage / 100)
		elif relation == -1:
			damage += int(SKILL_DISADVANTAGE_DAMAGE_PERCENT * damage / -100)
		if not hit:
			damage = 0
		damage = _skill_passives(attacker, defender, damage, skill_code)
		var drain_index := skill_code - SKILL_DRAIN_FIRST
		if drain_index >= 0 and drain_index < SKILL_DRAIN_PERCENT.size() and damage > 0:
			damage = _skill_drain(attacker, defender, damage, relation, SKILL_DRAIN_PERCENT[drain_index])
		var lethal_index := skill_code - SKILL_LETHAL_FIRST
		if lethal_index >= 0 and lethal_index < SKILL_LETHAL_PERCENT.size() and damage > 0:
			damage = _skill_lethal(attacker, defender, damage, relation, SKILL_LETHAL_PERCENT[lethal_index])
	else:
		if defender.statuses.has(StatusEffect.Code.PETRIFY):
			damage = 1
		else:
			damage = _physical_passives(attacker, defender, damage)
	# 原生 `Param_dmg1BASIC` 的 `v6[1] = max(伤害, PINFO[1])`：`PINFO[1]` 是被 47／55 反噬时
	# 写进攻击方的残值，攻击方自己挨打时至少吃这么多伤害；`Param_dmgBASIC` 按 `n100%` 消费后扣减，
	# 所以这里用一次就清掉。
	var pending := int(defender.get("pending", 0))
	if pending > damage:
		damage = pending
	# 原生 `Param_dmg1BASIC` 在算完伤害之后读攻击方的 `extended_state[539]`（59 抢到的 100
	# 或 35／36 写进去的值），把这**一击**的伤害按 `539%` 缩放（`0x7972a`／`0x79794`）。
	if int(attacker["priority"]) > 0:
		damage = damage * int(attacker["priority"]) / 100
	return damage


func _skill_drain(attacker: Dictionary, defender: Dictionary, damage: int, relation: int, percent: int) -> int:
	if _roll(100) < int(defender.passives[55]):
		_notice_passive(defender, 55)
		attacker["pending"] = maxi(int(attacker.get("pending", 0)), damage)
		if relation == -1:
			percent += 20
		var reflected := damage * percent / 100
		defender["drain"] = maxi(int(defender.get("drain", 0)), reflected)
		return 0
	if relation == 1:
		percent += 20
	var drain := damage * percent / 100
	attacker["drain"] = maxi(int(attacker.get("drain", 0)), drain)
	return damage


func _skill_lethal(attacker: Dictionary, defender: Dictionary, damage: int, relation: int, percent: int) -> int:
	if _roll(100) < int(defender.passives[47]):
		_notice_passive(defender, 47)
		if relation == -1:
			percent += 5
		if _roll(100) < percent:
			attacker["pending"] = maxi(int(attacker.get("pending", 0)),
				int(MemberState.value(attacker, "hp")))
		return 0
	if relation == 1:
		percent += 5
	if _roll(100) < percent:
		return int(MemberState.value(defender, "hp"))
	return damage / 2


## `Param_dmg2BASIC` 的友方目标把技能攻击值写入治疗池，不走命中掷骰或防御扣减。
func _skill_healing(attacker: Dictionary, defender: Dictionary) -> int:
	var stats: Array = attacker["stats"]
	var value := effective_stat(attacker, 2) + int(int(stats[2]) * _roll(3) / 100)
	var percent := _active_attack(attacker, true)
	if int(defender.kind) in [0, 1]:
		percent += int(attacker.passives[4 + int(defender.kind)])
		if int(attacker.passives[4 + int(defender.kind)]) > 0:
			_notice_passive(attacker, 4 + int(defender.kind))
	if int(MemberState.value(attacker, "hp")) < int(30 * int(attacker.max_hp) / 100):
		percent += int(attacker.passives[6])
		if int(attacker.passives[6]) > 0:
			_notice_passive(attacker, 6)
	if int(MemberState.value(attacker, "food", ItemEffect.FOOD_MAX)) == 0:
		percent /= 2
	return int(value * maxi(0, percent) / 100)


## 原生 `Param_dmg1BASIC` 里的被动分支（普攻命中时，按代码顺序）：
##   37／38 = 对「kind 0／1」目标的一击必杀率、39 = 相性有利时的必杀率（三者都把伤害
##   直接设成目标最大 HP，图标 7）；
##   31／32 = 受方对「攻击方 kind 0／1」的无效化、33 = 相性不利时的无效化（伤害归零，图标 18）；
##   30 = 吸血（伤害记进**攻击方**的吸血池 `PINFO[3]`，该对象受伤时按池回血）；
##   35／36 = 受方被打后立刻锁住攻击方抢先反击一次（见函数体开头）。
## 相性用 `Param_attrStrength`（本工程 `_strength`）：1 有利、−1 不利、0 无关；
## `CSWTCH.95_0` 里 `+72` 那列只在「有利」为 1、`+76` 那列只在「不利」为 1，两列在这条链上
## **只当闸门**（不缩放伤害，倍率只出现在 `Param_dmg2BASIC` 的技能支）。
## 目标被动 47（必杀反噬）与 55（反吸血）也在这里读，一起落地：47 在必杀那一支把攻击方的
## `pending` 残值写成它的最大 HP（必杀被反噬成 0 伤害），55 在吸血那一支把这一击的伤害改写成
## 攻击方的 `pending`（反噬攻击者，吸血池不增）。
func _physical_passives(attacker: Dictionary, defender: Dictionary, damage: int) -> int:
	var kind := int(defender.kind)
	if kind in [0, 1] and _roll(100) < int(attacker.passives[37 + kind]):
		_notice_passive(attacker, 37 + kind)
		damage = _physical_lethal(attacker, defender)
	if _strength(attacker, defender) == 1 and _roll(100) < int(attacker.passives[39]):
		_notice_passive(attacker, 39)
		damage = _physical_lethal(attacker, defender)
	var attacker_kind := int(attacker.kind)
	if attacker_kind in [0, 1] and \
			_roll(100) < int(defender.passives[31 + attacker_kind]):
		_notice_passive(defender, 31 + attacker_kind)
		damage = 0
	if _strength(attacker, defender) == -1 and _roll(100) < int(defender.passives[33]):
		_notice_passive(defender, 33)
		damage = 0
	if _roll(100) < int(attacker.passives[30]):
		_notice_passive(attacker, 30)
		if _roll(100) < int(defender.passives[55]):
			_notice_passive(defender, 55)
			attacker["pending"] = maxi(int(attacker.get("pending", 0)), damage)
			damage = 0
		else:
			attacker["drain"] = maxi(int(attacker.get("drain", 0)), damage)
	var attacker_index := _ball_index(attacker)
	var counter := int(defender.passives[COUNTER_PRIORITY_PASSIVE])
	if counter > 0:
		defender["priority"] = counter
		defender["designated_target"] = attacker_index
		_notice_passive(defender, COUNTER_PRIORITY_PASSIVE)
	if _strength(attacker, defender) == -1:
		var disadvantage := int(defender.passives[COUNTER_DISADVANTAGE_PASSIVE])
		if disadvantage > 0:
			defender["priority"] = mini(PRIORITY_LIMIT, disadvantage + int(defender["priority"]))
			defender["designated_target"] = attacker_index
			_notice_passive(defender, COUNTER_DISADVANTAGE_PASSIVE)
	return damage


func _physical_lethal(attacker: Dictionary, defender: Dictionary) -> int:
	if _roll(100) < int(defender.passives[47]):
		_notice_passive(defender, 47)
		attacker["pending"] = maxi(int(attacker.get("pending", 0)), int(attacker.max_hp))
		return 0
	return int(defender.max_hp)


## 原生 `Param_dmg2BASIC` 的两支：
##   34 = 相性不利时受方闪避（`v44 == 1` 即不利，`rand()%100 < 受方被动值` → 伤害归零）；
##   40–45 = `case 0`（普通技能伤害）里按**攻击方属性**取的六档免疫
##   （`*(&n40 + 攻击方属性)`，`rand()%100 < 受方被动值` → 伤害归零）。
func _skill_passives(attacker: Dictionary, defender: Dictionary, damage: int,
		skill_code := 0) -> int:
	if _strength(attacker, defender) == -1 and _roll(100) < int(defender.passives[34]):
		damage = 0
		_notice_passive(defender, 34)
	if skill_code == 0 and defender.get("statuses", {}).has(StatusEffect.Code.PETRIFY):
		return 1
	var attribute := int(attacker.get("attribute", -1))
	if skill_code == 0 and attribute >= 0 and attribute < 6 and \
			_roll(100) < int(defender.passives[40 + attribute]):
		_notice_passive(defender, 40 + attribute)
		return 0
	return damage


## 原生 `Param_dmgBASIC`：受伤时先按自己的吸血池回血（`n100 × 池 / 100`）再把池扣掉。
static func _absorb_drain(ball: Dictionary) -> void:
	var pool := int(ball.get("drain", 0))
	if pool <= 0:
		return
	ball["drain"] = 0
	MemberState.set_value(ball, "hp", mini(int(ball.max_hp), int(MemberState.value(ball, "hp")) + pool))


func _attack_hit(attacker_index: int, target_index: int, percent: int,
		pool: Dictionary, reverse: bool) -> Dictionary:
	var attacker: Dictionary = balls[attacker_index]
	var defender: Dictionary = balls[target_index]
	var remaining := int(pool[target_index])
	var strength := _strength(attacker, defender)
	var critical := _roll(100) < _critical_chance(attacker, defender, strength)
	var attacker_passives: Array = attacker["passives"]
	if reverse:
		if int(defender["direction"]) == 0:
			defender["direction"] = 1
		else:
			defender["direction"] = 0
	remaining = _freeze(defender, remaining)
	var portion := int(remaining * percent / 100)
	pool[target_index] = remaining - portion
	# 原生 `Param_dmgBASIC1` 只在满命中（`n100 == 100`）且本次伤害 > 0 时抽查被动附状态；
	# 技能的附加状态来自物种定义中的 `_procSkill` 返回值，不走这一条。
	var passive_status: Dictionary = {}
	if percent == 100:
		passive_status = _passive_status(attacker_index, target_index, portion,
			int(pool.get(attacker_index, attacker.get("pending", 0))))
	var damage := portion
	if critical:
		var critical_percent := 50
		if int(attacker_passives[60]) > 0:
			_notice_passive(attacker, 60)
		damage += int(portion * (critical_percent + int(attacker_passives[60])) / 100)
	# Param_dmg1BASIC:61–102 在通过命中判定后才把石化目标的伤害池设为 1。
	# 此处只消费本段份额，未命中或已耗尽的伤害池不能再次扣血。
	var previous := int(MemberState.value(defender, "hp"))
	MemberState.set_value(defender, "hp", maxi(0, previous - damage))
	_feel_on_death(defender, previous)
	_absorb_drain(defender)
	defender["pending"] = 0
	# `skill` 随命中带出去：相克提示只有技能那一支会推（原生 `Param_dmg2BASIC`
	# 的 `0x79056`，而它只被 `Battle_Skill_init` 调用；普攻走 `Param_dmg1BASIC`）。
	var hit := {"target": target_index, "damage": damage, "critical": critical, "speed_loss": 0,
		"strength": strength, "skill": false, "statuses": defender.statuses.duplicate(true)}
	if not passive_status.is_empty():
		hit["passive_status"] = passive_status
	return hit


func _critical_chance(attacker: Dictionary, defender: Dictionary, strength: int) -> int:
	var level_difference := int(attacker["level"]) - int(defender["level"])
	var advantage := 0
	if strength == 1:
		advantage = 1
	var bonus := ADVANTAGE_CRITICAL_PERCENT * advantage
	var chance := 1
	if level_difference > 5:
		chance = 30 + bonus
	elif level_difference >= -2:
		chance = 20 + bonus
	elif level_difference >= -8:
		chance = 5
	var attacker_passives: Array = attacker["passives"]
	if int(defender.kind) in [0, 1]:
		chance += int(attacker_passives[8 + int(defender.kind)])
		if int(attacker_passives[8 + int(defender.kind)]) > 0:
			_notice_passive(attacker, 8 + int(defender.kind))
	if advantage == 1:
		chance += int(attacker_passives[10])
		if int(attacker_passives[10]) > 0:
			_notice_passive(attacker, 10)
	if int(MemberState.value(attacker, "hp")) < int(30 * int(attacker.max_hp) / 100):
		chance += int(attacker_passives[11])
		if int(attacker_passives[11]) > 0:
			_notice_passive(attacker, 11)
	return chance


## 附状态和反弹都经过技能状态结算，后者可能再触发受方的抗性。
func _passive_status(attacker_index: int, target_index: int, damage: int,
		attacker_pool := 0) -> Dictionary:
	var attacker: Dictionary = balls[attacker_index]
	var defender: Dictionary = balls[target_index]
	if damage <= 0 or damage >= int(MemberState.value(defender, "hp")):
		return {}
	for entry: Array in INFLICT_PASSIVES:
		if _roll(100) >= int(attacker.passives[entry[0]]):
			continue
		var code: int = entry[1]
		_notice_passive(attacker, int(entry[0]))
		var status_hit: Dictionary
		if _roll(100) < int(defender.passives[entry[2]]):
			status_hit = _skill_status_hit(target_index, attacker_index, code, code, attacker_pool)
			_notice_passive(defender, int(entry[2]))
		else:
			status_hit = _skill_status_hit(attacker_index, target_index, code, code, damage)
		return {"hit": status_hit}
	return {}


## 原生 `Param_dmgNUMBER`：扣血后 HP 归零、且原来非 0 时 `Ball_stdFeel(ball, -20)`。
## 同一函数还带一个「对战类型 − 4 > 5」的闸（联网／公会战不扣心情），本工程没有那些类型。
func _feel_on_death(ball: Dictionary, previous_hp: int) -> void:
	# Param_dmgNUMBER:20，类型 4–9 的战斗不扣阵亡心情。
	if kind >= Kind.GUILD_EVENT and kind <= Kind.REMATCH:
		return
	if previous_hp > 0 and int(MemberState.value(ball, "hp")) == 0:
		MemberState.set_value(ball, "feel", maxi(0, int(MemberState.value(ball, "feel", 0)) - 20))


## Battle_Menu_mKeyPressed：技能间隔与封印槽取较大者。负槽值按位取反，
## 因此 −1 在手动菜单中已可选，Battle_Menu_Auto 仍要求封印槽为零。
static func skill_wait_turns(ball: Dictionary) -> int:
	var seal: int = ball.get("statuses", {}).get(StatusEffect.Code.SEAL, {}).get("remaining", 0)
	return maxi(int(ball["ai_target_group"]), ~seal if seal < 0 else seal)


static func skill_available(ball: Dictionary) -> bool:
	return skill_wait_turns(ball) == 0 and int(MemberState.value(ball, "sp")) > 0


## 原生 `Param_activeSet`：`id = 槽 +0`、层数 `+1`、强度 = `max(旧值, 本次)`。
static func _apply_slot(ball: Dictionary, code: int, id: int, value := 0) -> void:
	var statuses: Dictionary = ball.statuses
	var status: Dictionary = statuses.get(code, {"stacks": 0})
	status.stacks += 1
	status.remaining = id
	status["value"] = maxi(int(status.get("value", 0)), value)
	statuses[code] = status


func _status_hit(attacker_index: int, target_index: int, code: int, poison_power := -1) -> Dictionary:
	if SLOW_CODES.has(code):
		# Ball_stdSPEED:13 按速度上限的百分比扣减，展示层只回放实际减少量。
		var target: Dictionary = balls[target_index]
		var percent: int = SLOW_VALUES[SLOW_CODES.find(code)]
		var slow := mini(int(target.speed), int(target.stats[5]) * percent / 100)
		target.speed -= slow
		return {"target": target_index, "damage": 0, "critical": false, "speed_loss": slow,
			"status": code, "statuses": balls[target_index].statuses.duplicate(true)}
	if code == CLEAR_STATUS:
		for slot_code: int in CLEAR_CODES:
			balls[target_index].statuses.erase(slot_code)
		return {"target": target_index, "damage": 0, "critical": false, "speed_loss": 0,
			"status": code, "statuses": balls[target_index].statuses.duplicate(true)}
	var receiver := target_index
	var ball: Dictionary = balls[receiver]
	# 友方增益 12–17 固定 id 1，18–20 固定 id 3；其他状态按相性取档。
	var status_id := -3
	if (code >= 12 and code <= 17) or code == StatusEffect.Code.DEFENCE:
		status_id = 1
	elif code >= 18 and code <= 20:
		status_id = 3
	elif _strength(balls[attacker_index], balls[receiver]) == 1:
		status_id = 3
	var value := 0
	if StatusEffect.POISON_CODES.has(code):
		value = poison_power
		if poison_power < 0:
			value = int(MemberState.value(ball, "hp"))
	_apply_slot(ball, code, status_id, value)
	var tick := 0
	if StatusEffect.POISON_CODES.has(code):
		# 施加中毒的同一帧原生就调一次 `Param_dmgPOISON(obj)`（`Param_dmg2SKILL` 的毒分支直接调用，
		# 不经过状态 12），所以会立刻掉一次血、但不触发被动 57 的回血。
		tick = int(settle_poison(receiver, false).get("damage", 0))
	return {"target": receiver, "damage": tick, "critical": false, "speed_loss": 0,
		"status": code, "statuses": ball.statuses.duplicate(true), "poison": tick > 0}


## 原生 `Param_dmg2SKILL` 的技能附状态：受方被动掷中时把这条状态改附给施术者
## （见 `SKILL_REFLECT_PASSIVES`），掷不中或没有这条被动就照常附给受方。两支都由 `_status_hit`
## 结算、只是角色对调——它按 `6 × 相性档 − 3` 取强度档，对调后算出的正好是原生的 `v33`
## （攻击方相性不利才 +3），照常附给受方时是 `v14`（攻击方相性有利才 +3）。
## 技能码没有记录（老数据）时不做反弹判定。
func _skill_status_hit(attacker_index: int, target_index: int, code: int, skill_code: int,
		damage_pool := -1) -> Dictionary:
	# 原生每次技能结算都先掷暴击；状态技能不使用结果，但后续随机数必须保持顺序。
	var critical_roll := _roll(100)
	var attacker: Dictionary = balls[attacker_index]
	if critical_roll < _critical_chance(attacker, balls[target_index],
			_strength(attacker, balls[target_index])) and int(attacker.passives[60]) > 0:
		_notice_passive(attacker, 60)
	var requires_damage := (code >= 1 and code <= 11) or (code >= 21 and code <= 32) or \
		SLOW_CODES.has(code)
	if requires_damage and damage_pool == 0:
		return {"target": target_index, "damage": 0, "critical": false, "speed_loss": 0}
	var reflect := int(SKILL_REFLECT_PASSIVES.get(skill_code, 0))
	if reflect > 0 and _roll(100) < int(balls[target_index].passives[reflect]):
		_notice_passive(balls[target_index], reflect)
		return _status_hit(target_index, attacker_index, code, damage_pool)
	return _status_hit(attacker_index, target_index, code, damage_pool)


## 原生的目标解析：`Battle_objARMY(n2, n2_1)` 在 `+156`（槽 8）非 0 时返回
## `n2_1 + 3` 或 `n2_1`——也就是「同一侧」的那一只；本工程按
## 0–2 敌方、3–5 我方 编号，所以诱惑把目标在 `±3` 上翻边。
## `Battle_Delay_Proc` 的逐槽递减：id −3 → −2，3 → 2 → 1，其余（1／−2 等）直接清槽。
## `kind` 是行动类型（1 普攻、2 技能、3 防御）；槽 12／13 只在普攻后 tick，14–17 只在技能后 tick，
## 位掩码 `0x238000` 的位号以槽 12 为起点：27–29 与 33 不在这里 tick。
const STATUS_TICK_OLD := [27, 28, 29, 33]

func _tick_statuses(actor_index: int, kind: int) -> void:
	if actor_index < 0 or actor_index >= balls.size() or balls[actor_index].is_empty():
		return
	var statuses: Dictionary = balls[actor_index].statuses
	for code: int in statuses.keys().duplicate():
		if STATUS_TICK_OLD.has(code):
			continue
		if code in [12, 13] and kind != 1:
			continue
		if code in [14, 15, 16, 17] and kind != 2:
			continue
		_tick_slot(statuses, code)


static func _tick_slot(statuses: Dictionary, code: int) -> void:
	if not statuses.has(code):
		return
	var status: Dictionary = statuses[code]
	var remaining := int(status.remaining)
	if remaining == -3:
		status.remaining = -2
	elif remaining in [2, 3]:
		status.remaining = remaining - 1
	else:
		statuses.erase(code)


func _charm_target(actor_index: int, target: int) -> int:
	var next := target
	if actor_index < 3 and target >= 3:
		next = target - 3
	elif actor_index >= 3 and target < 3:
		next = target + 3
	if next == target:
		return target
	# 同侧目标已经空／倒下时，原生拿同一侧最近的一只；拿不到则保持原目标。
	var first := 3
	if actor_index < 3:
		first = 0
	if next < 0 or next >= balls.size() or balls[next].is_empty() or int(MemberState.value(balls[next], "hp")) <= 0:
		for index in range(first, first + 3):
			if index < balls.size() and not balls[index].is_empty() and int(MemberState.value(balls[index], "hp")) > 0:
				return index
		return target
	return next


## 状态 12 只在中毒时被选中（`Battle_Poison_init` 的入口是毒回合），所以被动 57 的回血也只随
## 毒槽发生：没有任何毒槽时不回血。
static func _has_poison(statuses: Dictionary) -> bool:
	for code: int in StatusEffect.POISON_CODES:
		if statuses.has(code):
			return true
	return false


## 原生状态 12 POISON 的结算：`Battle_Poison_init` → `Param_dmgPOISON`。
## 三段毒槽（27／28／29）各按「强度 × 等级百分比 × 层数 / 100」求和，三段的和一次
## `Param_dmgNUMBER(obj, -和, 0)` 出红字并扣 HP；槽的 id 每回合递减（3 → 2 → 1 → 清槽，
## 负数 −3 → −2 → 清），所以中毒伤害逐回合减弱。
## 被动 57 只在中毒回合（状态 12 的 init）生效：先按上限的 `值%` 回血再结算；施毒当帧
## （`Param_dmg2SKILL` 的毒分支直接调 `Param_dmgPOISON`）不经过状态 12，`poison_state_init`
## 那时传 `false`。
## 返回伤害、死亡状态及毒回合回血被动是否发动。
func settle_poison(index: int, poison_state_init := true) -> Dictionary:
	var ball: Dictionary = balls[index]
	if ball.is_empty():
		return {"damage": 0}
	var statuses: Dictionary = ball.statuses
	var previous := int(MemberState.value(ball, "hp"))
	var passive_healed: bool = false
	if poison_state_init and _has_poison(statuses):
		passive_healed = int(ball.passives[POISON_HEAL_PASSIVE]) > 0
		MemberState.set_value(ball, "hp", ItemEffect.restored(int(ball.max_hp), previous, 0,
			int(ball.passives[POISON_HEAL_PASSIVE])))
		previous = int(MemberState.value(ball, "hp"))
	var total := 0
	for slot in StatusEffect.POISON_CODES.size():
		var code: int = StatusEffect.POISON_CODES[slot]
		if not statuses.has(code):
			continue
		var status: Dictionary = statuses[code]
		var tier := clampi(absi(int(status.remaining)), 0, POISON_PERCENT[slot].size())
		if tier > 0:
			total += int(status.get("value", 0)) * int(POISON_PERCENT[slot][tier - 1]) * \
				int(status.stacks) / 100
		if int(status.remaining) == -3:
			status.remaining = -2
		elif int(status.remaining) in [3, 2]:
			status.remaining -= 1
		else:
			statuses.erase(code)
	if total <= 0:
		return {"damage": 0, "passive_healed": passive_healed}
	MemberState.set_value(ball, "hp", maxi(0, previous - total))
	_feel_on_death(ball, previous)
	return {"damage": total, "died": int(MemberState.value(ball, "hp")) == 0,
		"passive_healed": passive_healed}


## 行动后的速度／冷却结算。原生没有「状态按回合递减」这一环：槽的 `+4` 持续值只被写、没有任何
## 递减点（`Param_activeIsNext/IsContinue/IsEffAni` 只服务绘制），槽只会被治疗道具（`Ball_stdUse`
## 的 `Param_activeInit`）、`0x23` 全清、阵亡清理（`Battle_objNextPosition`）与 `Param_dmgFREEZE`
## 清掉；中毒档位由 `Param_dmgPOISON` 自己递减。所以这里不再逐回合动 `ball.statuses`。
## `Param_dmgBASIC2` 消费目标的 PINFO 伤害／治疗池；施术者的池非空时也消费一次。
## `Param_dmgBASIC`／`Param_dmgNUMBER` 用完整伤害生成数字和命中特效；
## `Ball_stdHP` 只夹取实际 HP，不能用扣血差值截断过量伤害或把后续命中变成 MISS。
func _percent_hp_hit(attacker_index: int, target_index: int, code: int, percent: int,
		pool: Dictionary, healing_pool: Dictionary) -> Array:
	var attacker: Dictionary = balls[attacker_index]
	var defender: Dictionary = balls[target_index]
	var critical := _roll(100) < _critical_chance(attacker, defender, _strength(attacker, defender))
	var critical_bonus := 0
	if critical:
		critical_bonus = 20 + maxi(0, int(attacker.passives[60]))
		if int(attacker.passives[60]) > 0:
			_notice_passive(attacker, 60)
	if code == FLIP_DIRECTION:
		if int(defender["direction"]) == 0:
			defender["direction"] = 1
		else:
			defender["direction"] = 0
	var output: Array = []
	var native_success := false
	for pass_index in 2:
		var index := attacker_index
		if pass_index == 0:
			index = target_index
		var damage_budget := int(pool.get(index, balls[index].get("pending", 0)))
		var healing_budget := int(healing_pool.get(index, balls[index].get("drain", 0)))
		if pass_index == 1 and damage_budget <= 0 and healing_budget <= 0:
			continue
		var ball: Dictionary = balls[index]
		damage_budget = _freeze(ball, damage_budget)
		var damage_base := damage_budget * absi(percent) / 100
		var healing_base := healing_budget * absi(percent) / 100
		native_success = damage_base > 0 or healing_base > 0
		var bonus := 0
		if pass_index == 0:
			bonus = critical_bonus
		var damage := damage_base + damage_base * bonus / 100
		var healing := healing_base + healing_base * bonus / 100
		pool[index] = damage_budget - damage_base
		healing_pool[index] = healing_budget - healing_base
		ball["pending"] = int(pool[index])
		ball["drain"] = int(healing_pool[index])
		var previous := int(MemberState.value(ball, "hp"))
		MemberState.set_value(ball, "hp", maxi(0, previous - damage))
		_feel_on_death(ball, previous)
		if damage > 0:
			output.append({"target": index, "damage": damage,
				"critical": critical and pass_index == 0, "speed_loss": 0,
				"skill": pass_index == 0, "strength": _strength(attacker, defender),
				"statuses": ball.statuses.duplicate(true)})
		var after_damage := int(MemberState.value(ball, "hp"))
		MemberState.set_value(ball, "hp", mini(int(ball.max_hp), after_damage + healing))
		var healing_applied := int(MemberState.value(ball, "hp")) - after_damage
		if healing_applied > 0:
			output.append({"target": index, "damage": -healing_applied,
				"critical": critical and pass_index == 0, "speed_loss": 0,
				"statuses": ball.statuses.duplicate(true)})
		elif damage == 0:
			output.append({"target": index, "damage": 0, "critical": false, "speed_loss": 0,
				"statuses": ball.statuses.duplicate(true)})
	if not output.is_empty():
		output[0]["native_success"] = native_success
	return output


## `Param_dmgFREEZE` 在结算前放大尚未消费的伤害池，不修改生命值；只在伤害池为正时清除
## 槽 2–5 和护盾。防御槽始终清除，减伤槽 24–26 不在此处清除。
func _freeze(defender: Dictionary, damage_pool: int) -> int:
	defender.statuses.erase(StatusEffect.Code.DEFENCE)
	if damage_pool <= 0:
		return damage_pool
	var increase := 0
	for code: int in REGEN_PERCENT:
		increase += int(REGEN_PERCENT[code]) * _slot_count(defender, code)
	for code: int in FROZEN_SLOTS:
		defender.statuses.erase(code)
	return damage_pool + damage_pool * increase / 100


## 原生 `Battle_Delay_Proc`：行动后 `Ball_stdSPEED(ball, -200, 0)`，被动 65 掷中时不减速
## （`Param_atkPASSIVE(…, 65)`）。开头先消费 `ext[539]`：非 0 就清 0 并**直接返回**（`0x34ade`／
## `0x34ae2`），连 `ext[536]` 自减与 34 个主动状态槽的 tick（`0x34b16` 起）都跳过——本模型的
## 抢先行动这一手不减目标组计数。
func _delay(ball: Dictionary) -> void:
	if int(ball["priority"]) > 0:
		ball["priority"] = 0
		return
	if _roll(100) >= int(ball.passives[65]):
		ball.speed = maxi(0, int(ball.speed) - 200)
	else:
		_notice_passive(ball, 65)
	if int(ball["ai_target_group"]) > 0:
		ball["ai_target_group"] = int(ball["ai_target_group"]) - 1


## 回位第 10 帧按敌方、我方槽位顺序检查一次性复活，返回所有实际复活的对象。
func revive_by_passive() -> Array[int]:
	var revived: Array[int] = []
	for index in range(balls.size()):
		var ball: Dictionary = balls[index]
		if ball.is_empty() or int(MemberState.value(ball, "hp")) > 0 or bool(ball.get("revived_by_passive", false)):
			continue
		ball["revived_by_passive"] = true
		var percent := int(ball.passives[REVIVE_PASSIVE])
		if percent <= 0:
			continue
		# 58 走的也是 `Battle_Die_Revival` 这个入口，同一个 `0x31bfe` 会清 `ext[536]`。
		ball["ai_target_group"] = AiTargetGroup.NONE
		MemberState.set_value(ball, "hp", maxi(1, int(int(ball.max_hp) * percent / 100)))
		MemberState.set_value(ball, "sp", int(ball.max_sp))
		revived.append(index)
	# 复活使原胜负失效，但须等回位结束后才能选择下一位。
	if not revived.is_empty():
		result = null
	return revived


func flee() -> Dictionary:
	if not allow_flee or not get_manual() or not unavailable.is_empty():
		return {"ok": false, "error": "本战不能逃跑；没有改变行动。"}
	var maximum_level := 1
	for ball: Dictionary in balls.slice(0, 3):
		if not ball.is_empty():
			maximum_level = maxi(maximum_level, int(ball.level))
	var difference := hero_level - maximum_level
	var chance := 10
	if difference > 3:
		chance = 70
	elif difference >= -3:
		chance = 50
	elif difference >= -7:
		chance = 30
	for ball: Dictionary in balls.slice(3):
		if not ball.is_empty() and int(MemberState.value(ball, "hp")) > 0:
			chance += int(ball.passives[63])
			if int(ball.passives[63]) > 0:
				_notice_passive(ball, 63)
	var escaped := _roll(100) < chance
	if escaped:
		result = "escaped"
	else:
		_delay(balls[actor])
		select_actor()
	turns += 1
	return {"ok": true, "escaped": escaped}


## 原生 `Battle_Capture_Action_IsCapture` 的 `v26` 表：品级 0–5 的基础值，
## `v4 = v26[品级] - 30`。
const CAPTURE_BASE := [90, 80, 50, 30, 7, 5]
## Battle_Capture_Action_mRun:104–119，首次有机会逃走的累计失败次数。
const CAPTURE_ESCAPE_START := [8, 7, 6, 5, 2, 1]
## 同一函数里 `v16` 那 48 字节栈表的 8 行（`6 * v13 + 品级 - 6`，`v13 = (能力 - 1) / 30 + 1`）。
const CAPTURE_BONUS := [[5, 4, 3, 2, 1, 1], [6, 5, 4, 3, 1, 1], [7, 6, 5, 4, 2, 2],
	[8, 7, 6, 5, 2, 2], [9, 8, 7, 6, 3, 3], [10, 9, 8, 7, 3, 3],
	[11, 10, 9, 8, 4, 4], [12, 11, 10, 9, 4, 4]]
## 捕获演出的两段状态：`Battle_Capture_Hide_mRun` 先把非目标对象往两侧退开（6 帧，
## `run_counter > 5` 切走），`Battle_Capture_Action_mRun` 子状态 0 再空跑 6 帧才投球；
## 投球是主角对象（kind 11、`hero/h_b_01`）的 ANI 动作 18 → 导出动作 1，共 16 帧。
## 结果子状态 2（失败）／3（成功）在 `run_counter == 28`／`31` 收尾，计入第 0 帧。
## `CAPTURE_HIDE_FRAMES` = `Battle_Capture_Hide_mRun` 的 6 帧退场（`run_counter > 5` 切状态）。
const CAPTURE_HIDE_FRAMES := 6
## `Battle_Capture_Action_mRun` 子状态 0 的空跑帧数（`run_counter > 5` 才 `Object_objANI(…, 18)`）。
const CAPTURE_WAIT_FRAMES := 6
## 投球动画帧数：`hero/h_b_01` 的 ANI 动作 1（场景 `metadata/frame_count` = 16）。
const CAPTURE_THROW_FRAMES := 16
const CAPTURE_FAILURE_FRAMES := 29
const CAPTURE_SUCCESS_FRAMES := 32
## 成功时 `Ball_stdAddEx` 在结果子状态第 21 帧执行（入包、图鉴登记与 fxt478 提示）。
const CAPTURE_OBTAINED_FRAME := 21

## 结果演出里的 `Param_atkEFFECT` 动作号（`Battle_Capture_Action_mRun` 子状态 2／3 第 0 帧）：
## 成功 37、失败 38，都是 `obj/b_effect` 的动作。
const CAPTURE_EFFECT := 37
const CAPTURE_EFFECT_FAIL := 38
## `Battle_Target_Next` 的捕获行动类型，传给 `Battle_Delay_Proc` 递减状态。
const CAPTURE_ACTION_TYPE := 7
## 剩余 HP 每低一档（从 90% 起每 10%）各 +3；`v4 -= 30` 是同函数里的固定起点减值。
const CAPTURE_HP_START_PERCENT := 90
const CAPTURE_HP_STEP_PERCENT := 10
const CAPTURE_HP_STEP_BONUS := 3
const CAPTURE_BASE_OFFSET := 30
## 球对属性的加成：属性球与目标同属性 ×1.5，第 7 组 6／7 号球 ×2.2／×2.8。
const CAPTURE_ATTRIBUTE_BALL_PERCENT := 150
const CAPTURE_BALL_PERCENT := 220
const CAPTURE_STRONG_BALL_PERCENT := 280
## 目标属性与玩家流派相同（`ParamData.preferred_mastery_index`）时
## `Battle_Capture_Action_IsCapture` 的 `v6 += 2`。
const CAPTURE_PREFERRED_MASTERY_BONUS := 2

## 捕获演出的分镜号：`step.capture.stage` 取这里的值，`frame` 是该分镜内的帧号。
## 分镜与原生状态一一对应，视图（`battle_view._show_capture_stage`）按它驱动场上对象。
enum CaptureStage {
	HIDE,     ## `Battle_Capture_Hide_mRun`：非目标对象往两侧退开并淡出
	WAIT,     ## `Battle_Capture_Action_mRun` 子状态 0：目标与主角淡入
	THROW,    ## `Battle_Hero_procNext` 之前的 ANI 18 投球
	RESULT,   ## 子状态 2／3：`b_effect` 37／38 打中目标
	OBTAINED, ## 子状态 3 第 21 帧：`Ball_stdAddEx` 入包并推进 fxt478 提示
}


## 原生 `Battle_Capture_Action_IsCapture` 的 `v6`：最终判定是
## `EFC_mainGetRAND() % 1000 < 10 * v6`，即「百分之 v6」的成功率。
## - `bonus_roll` 是那支 `rand() % 100 < n10`（`n10 = 10 * v13`）：命中时按
##   `CAPTURE_BONUS[v13 - 1]` 再加值。
## - `standard_level / 40` 是 `v16.level / 0x28`（`standard_progress` 换算出的等级）。
## - 与主角擅长流派同属性再 +2；剩余 HP 每低 10%（含 90% 本身）再 +3。
## - 球：type 5 与目标同属性 ×1.5（`index - 1` 就是属性，见 `msg.fxt:428–433` 的属性球名），
##   type 7 的 6／7 号无视属性 ×2.2／×2.8（`msg.fxt:445`「可无视属性使抓捕成功率+%d%%」）。
## 原生还会在 `MonsterState.feel_state_code == 3`（觉醒）时把结果
## **最后**除以 8（`if (*(_BYTE *)(ball + 42) == 3) v6 /= 8;` 在所有倍率之后）。
static func capture_rating(target: Dictionary, item: Dictionary, bonus_roll: int,
		ability: int, preferred_mastery: int, standard_level: int) -> int:
	# 究极球只跳过概率修正（含觉醒减成），战斗资格和扣球仍由 capture 检查。
	if item.get("type") == ItemKind.Kind.CASH_ITEM and item.get("index") == CaptureBall.Index.ULTIMATE:
		return 100
	var grade := clampi(int(target.get("grade", 0)), 0, CAPTURE_BASE.size() - 1)
	var rating := int(CAPTURE_BASE[grade]) - CAPTURE_BASE_OFFSET
	var step := 1
	if ability > 0:
		step = (ability - 1) / 30 + 1
	step = mini(step, CAPTURE_BONUS.size())
	if bonus_roll < 10 * step:
		rating += int(CAPTURE_BONUS[step - 1][grade])
	rating += int(standard_level / 40)
	if preferred_mastery == int(target.get("attribute", -1)):
		rating += CAPTURE_PREFERRED_MASTERY_BONUS
	var maximum := int(target.get("max_hp", 0))
	var hp_percent := 100
	if maximum > 0:
		hp_percent = int(int(target.get("hp", 0)) * 100 / maximum)
	var threshold := CAPTURE_HP_START_PERCENT
	while hp_percent <= threshold and threshold > 0:
		threshold -= CAPTURE_HP_STEP_PERCENT
		rating += CAPTURE_HP_STEP_BONUS
	var type := int(item.get("type", -1))
	var index := int(item.get("index", -1))
	if type == ItemKind.Kind.ATTRIBUTE_BALL and index >= 1 and index <= 6 and \
			index - 1 == int(target.get("attribute", -1)):
		rating = CAPTURE_ATTRIBUTE_BALL_PERCENT * rating / 100
	elif type == ItemKind.Kind.CASH_ITEM and index == CaptureBall.Index.NORMAL:
		rating = CAPTURE_BALL_PERCENT * rating / 100
	elif type == ItemKind.Kind.CASH_ITEM and index == CaptureBall.Index.STRONG:
		rating = CAPTURE_STRONG_BALL_PERCENT * rating / 100
	if is_awakened(target):
		rating /= 8
	return rating


## 捕获成功的个体：原生 `Battle_Capture_Action_mRun` 把战斗里的 `MonsterState` 整份
## `Ball_stdInit(…, -1, 100, 100, 100, 100)` 后 `Ball_stdAddEx` 进背包——血量／SP／速度按 100、
## 成长（`mastery_value`）归 `-1` 即沿用主角流派。本工程的存档记录只保存
## `[species, level, awakened, equipment, …]`（见 `menu_model.native_member_details`），
## 所以这里同样只带这四项，其余留空。
static func capture_record(ball: Dictionary) -> Dictionary:
	var args: Array = ball.get("native_arguments", [])
	# 入包后的记录按 `Ball_stdSet` 的初值走：`food_value` 100、`feel_value` 0（捕获不改这两项）。
	return {"species": int(args[0]), "level": int(args[1]),
		"nativeArguments": [int(args[0]), int(args[1]), int(args[5]), -1, 0],
		"nickname": int(ball.get("nickname", 0)), "experience": 0,
		"feel": int(ball.get("feel", 0)), "food": int(ball.get("food", ItemEffect.FOOD_MAX)),
		# 捕获沿用战斗里那只球的 `brain_current`（原生 `Ball_stdAddEx` 整份记录入包），
		# `brain_limit` 仍是 `Ball_stdSet` 的 99。
		"brainCurrent": int(ball.get("brain_current", BRAIN_CURRENT_INITIAL)),
		"brainLimit": int(ball.get("brain_limit", BRAIN_LIMIT))}


## 记录里的觉醒档：`native_arguments[2]` 就是 `Ball_stdSet` 的 `a7`，
## 1 表示 `definition_id` 已加过 1000（记录里的物种号仍存基础号）。
static func record_awakened(member: Dictionary) -> bool:
	var args: Variant = member.get("nativeArguments")
	return args is Array and args.size() > 2 and int(args[2]) == 1


## 存档记录侧的觉醒（结算 `Battle_Win_SetResult` 的 `Ball_stdFeel` 与菜单侧
## `Ball_stdUse` 改的都是记录本身）：心情归 0（`Ball_stdFeel` 把旧状态码 0 写回 `feel_value`）、
## 觉醒档置 1，清理记录的标准被动槽 2–5。HP／SP 由调用方按重算后的上限回满。
static func awaken_record(member: Dictionary) -> void:
	member["feel"] = 0
	member["nativeArguments"][2] = 1
	if member.has("passiveSlots"):
		clear_awakened_passive_slots(member["passiveSlots"])


enum CaptureBlock { NONE, LEVEL, ISLAND_ONLY }


## Battle_Target_mKeyPressed 先比较主角与目标等级。主角最高 99 级，
## 因此 100 级目标在进入投球演出前就会被拒绝，究极球也遵守这个门槛。
func capture_block(target: Dictionary) -> CaptureBlock:
	if hero_level < int(target.level):
		return CaptureBlock.LEVEL
	if not allow_awakened_capture and is_awakened(target):
		return CaptureBlock.ISLAND_ONLY
	return CaptureBlock.NONE


## 原生 `Battle_Capture_Item_init`：捕获道具只列 `Battle_Item_Capture_Get` 的 bag 4，
## 选中后 `Battle_Capture_Hide_*` → `Battle_Capture_Action_*`（投球 ANI 18 播完才算
## `IsCapture`）。演出按 `capture_timeline()` 的 56 步走：退场 6 帧、主角就位 6 帧、
## `hero/h_b_01` 投球 16 帧、结果失败 29 帧／成功 32 帧；结果帧播 `b_effect` 的 37／38，
## msg.fxt:12／11 由视图的 Box2 结果窗显示，成功第 21 帧再推一条 fxt478 的入包提示。
## 与原生一致：**球先扣**（`Item_stdDel(item, 1, 1)` 在 `IsCapture` 里）、判定失败也照样消耗；
## `Battle_Target_Next` 的捕获分支同样调用 `Battle_Delay_init`，必须结算行动值与状态，
## 否则 `select_actor()` 会重新选中原行动者；这里的 delay 是行动值消耗，不是计时等待。
## 捕获成功的对象随即移出战斗（原生 `Object_objRemove`），留下 `record` 给调用方入包。
func capture(item: Dictionary, target_index: int, consume_item: Callable) -> Dictionary:
	if result != null:
		return {"ok": false, "error": "战斗已结束"}
	if not unavailable.is_empty():
		push_error(unavailable)
		return {}
	if not allow_flee:
		return {"ok": false, "error": "这场战斗不能捕获"}
	if standard_level < 0:
		push_error("标准进度未记录，无法确认捕获率")
		return {}
	if not targets().has(target_index):
		return {"ok": false, "error": "目标不在原有效敌方候选中"}
	if not item.get("id") is int or not item.get("type") is int or not item.get("index") is int \
			or not consume_item.is_valid():
		push_error("捕获道具记录不可用")
		return {}
	var target: Dictionary = balls[target_index]
	if not target.get("native_arguments") is Array or target.native_arguments.size() < 6:
		push_error("对手没有记录原始参数；未执行捕获")
		return {}
	var block := capture_block(target)
	if block != CaptureBlock.NONE:
		return {"ok": false, "block": block}
	var rating: int = capture_rating(target, item, _roll(100),
		hero_ability, preferred_mastery, standard_level)
	if not consume_item.call(int(item.id), 1):
		return {"ok": false, "error": "捕获道具数量不足或背包不可用"}
	if int(balls[actor]["priority"]) == 0:
		_tick_statuses(actor, CAPTURE_ACTION_TYPE)
	_delay(balls[actor])
	var caught: bool = _roll(1000) < 10 * rating
	# Battle_Capture_Action_IsCapture:99–124 原生 6、7 号球设置保存标志，究极球沿用同一规则。
	var special := CaptureBall.is_special(item.type, item.index)
	_capture_save_pending = special and caught
	var record: Dictionary = {}
	if caught:
		record = capture_record(target)
	var steps: Array[Dictionary] = capture_timeline(target_index, caught)
	var escaped := false
	if caught:
		_captured_enemies[target_index] = target
		balls[target_index] = {}
	else:
		var failures := int(target.get("capture_failures", 0)) + 1
		target.capture_failures = failures
		var grade := clampi(int(target.grade), 0, CAPTURE_ESCAPE_START.size() - 1)
		var chance := 30 * (failures + 1 - int(CAPTURE_ESCAPE_START[grade]))
		if chance >= 90:
			chance = 100
		# Battle_Capture_Action_mRun:117–119，失败也要先记下扣球，再掷逃走概率。
		if special:
			capture_save_requested.emit()
		escaped = _roll(100) < chance
		if escaped:
			_escaped_enemies[target_index] = target
			balls[target_index] = {}
	var outcome: String = "失败"
	if caught:
		outcome = "成功"
	elif escaped:
		outcome = "失败，目标逃走"
	log.append("%d 捕获%s" % [int(balls[actor]["species"]), outcome])
	turns += 1
	select_actor()
	return {"ok": true, "caught": caught, "escaped": escaped, "steps": steps,
		"record": record, "rating": rating}


## Battle_Capture_Action_mRun:47–52，成功时入包并更新图鉴后才保存。
func finish_capture_grant() -> void:
	if _capture_save_pending:
		_capture_save_pending = false
		capture_save_requested.emit()


## 捕获演出的分镜表：一帧一步，`capture.stage` 是 `CaptureStage`、`capture.frame` 是该分镜内的
## 帧号。时间线 = 退场 6 + 空跑 6 + 投球 16 + 结果失败 29／成功 32 帧；`RESULT` 第 0 帧带
## 爆开效果号，成功时结果第 21 帧改成 `OBTAINED`（原生到这一帧才 `Ball_stdAddEx`）。
func capture_timeline(target_index: int, caught: bool) -> Array[Dictionary]:
	var steps: Array[Dictionary] = []
	var hide_end := CAPTURE_HIDE_FRAMES
	var wait_end := hide_end + CAPTURE_WAIT_FRAMES
	var throw_end := wait_end + CAPTURE_THROW_FRAMES
	var total := throw_end + CAPTURE_FAILURE_FRAMES
	if caught:
		total = throw_end + CAPTURE_SUCCESS_FRAMES
	for frame in total:
		var stage := CaptureStage.RESULT
		var stage_frame := frame - throw_end
		if frame < hide_end:
			stage = CaptureStage.HIDE
			stage_frame = frame
		elif frame < wait_end:
			stage = CaptureStage.WAIT
			stage_frame = frame - hide_end
		elif frame < throw_end:
			stage = CaptureStage.THROW
			stage_frame = frame - wait_end
		elif caught and stage_frame == CAPTURE_OBTAINED_FRAME:
			stage = CaptureStage.OBTAINED
		var capture := {"stage": stage, "frame": stage_frame, "target": target_index,
			"caught": caught}
		if stage == CaptureStage.RESULT and stage_frame == 0:
			capture["effect"] = CAPTURE_EFFECT_FAIL
			if caught:
				capture["effect"] = CAPTURE_EFFECT
		steps.append({"actor": actor, "action": AniAction.Clip.IDLE, "frame": 0,
			"hits": [], "capture": capture})
	return steps


func _frame_count(frame_counts: Dictionary, species: int, action_index: int) -> int:
	var species_counts: Dictionary = frame_counts.get(species, {})
	var count := int(species_counts.get(action_index, 0))
	if count <= 0:
		return -1
	return count


## 该段在原生里的**总帧数**：原生 `procNext` 在一遍播完时可能再播同一动作，重播遍数由 ANI
## 场景的 `metadata/native_frames` 给出（见 `MonsterAnimation.segment_frames`）；缺这个元数据
## 就是播一遍 = 片段帧数；本体与分身都遵守自己的 procNext 重播守卫。
func _segment_frame_budget(segment_frames: Dictionary, species: int, action_index: int,
		count: int) -> int:
	var by_action: Dictionary = segment_frames.get(species, {})
	return maxi(count, int(by_action.get(action_index, count)))


func _frame_count_error(species: int, action_index: int) -> String:
	return "缺少有效动画帧数：species=%d action=%d" % [species, action_index]


## 原生冲刺（`Battle_Monster_00NN_procCurr` 的 `case 20／21`）：每帧 `x += dash * (n + k)`。
## 关键是 `Object_procCURR` 的调用顺序：先跑 `decode_frame_callback`＝`Battle_Monster_procPosition`
## （把 x 写回落点），再跑 `current_frame_callback`＝物种 procCurr 的这次加法。所以只要该帧的
## form 非 0，冲刺位移是**本帧单独的一项** `dash * (n + k)`，不是逐帧累加的和
## （累加会把 16／32 放大成几百像素，怪物整只飞出画面）。
## `(n + 1)`／`~n` 是 k = +1、`x -= dash * n` 是 k = 0、`(n - 1)`／`(1 - n)` 是 k = −1、
## `(n + 2)` 是 k = +2；`dash` 与 k 来自物种定义的 `battle_profile`。
## 我方（`direction == 1`）朝敌方是 −x，敌方朝我方是 +x。
static func dash_offset(direction: int, step: int, dash: int, addend: int) -> float:
	if dash <= 0:
		return 0.0
	var sign := 1
	if direction == BattleSide.Code.PLAYER:
		sign = -1
	return float(sign * dash * (step + addend))


## 该动作是否有「对所有敌方对象逐个结算」的命中（原生 `BattleData + 20676` 的循环）。
static func _hits_all(segments: Array) -> bool:
	for segment: Dictionary in segments:
		for hit: Dictionary in segment["hits"]:
			if bool(hit["all"]):
				return true
	return false


## 分身的播放计划：全局帧号 = 前面各段帧数之和 + `Object_objCreate` 那一帧。
## 返回 `String` 表示缺少该分身动作的帧数。
func _clone_plan(segments: Array, frame_counts: Dictionary, animation_species: int,
		segment_frames: Dictionary = {}, awakened := false) -> Variant:
	var plan: Array = []
	var offset := 0
	for segment: Dictionary in segments:
		var clip := BattleActionProfile.animation_action(animation_species, int(segment["animation"]), awakened)
		var count := _frame_count(frame_counts, animation_species, clip)
		if count <= 0:
			return _frame_count_error(animation_species, clip)
		for clone: Dictionary in segment["clones"]:
			var clone_clip := BattleActionProfile.animation_action(animation_species, int(clone["animation"]), awakened)
			var frames := _frame_count(frame_counts, animation_species, clone_clip)
			if frames <= 0:
				return _frame_count_error(animation_species, clone_clip)
			plan.append({"start": offset + int(clone["frame"]), "action": clone_clip,
				"frames": _segment_frame_budget(segment_frames, animation_species, clone_clip, frames),
				"dash": int(clone["dash"]),
				"dash_addend": int(clone["dash_addend"]), "all": bool(clone["all"]),
				"skip_first": bool(clone.get("skip_first", false))})
		offset += count
	return plan


## Battle_objDIRECT 按目标槽选朝向。全体分身生成时各自转向（如 0062_procCurr:61–64）。
static func direction_toward_slot(target: int) -> int:
	return BattleSide.Code.PLAYER if target < 3 else BattleSide.Code.ENEMY


## 第 `index` 帧要画的分身（原生生成时 `Object_objPOS(分身, 本体 x, 本体 y + 1, 0, -1)`：分身盖在
## 本体上，之后每帧由 `Battle_Monster_procPosition` 按该分身动作的 form／code 摆到「**自己的**目标
## 那一槽 ± a4」（已烤进精灵场景的 `BattleMotion` 轨道，与本体同一份数据），再按 `case 20／21` 逐帧
## `x += dash * (n + k)` 冲出去）。
## `all` 的分身是原生对**每个**敌人各建一具（`Battle_Monster_0062_procCurr` 按 `BattleData + 20706`
## 的循环 `Object_objCreate`），按行动开始时的 context.candidates 展开，中途阵亡不缩短名单。
## 全目标分身存在时隐藏本体；`skip_first` 的首目标由本体承担，不能隐藏本体。
func _clone_steps(plan: Array, index: int, context: Dictionary) -> Array:
	var actor_index := int(context.actor)
	var output: Array = []
	for clone: Dictionary in plan:
		var start := int(clone["start"])
		if index < start:
			continue
		var step := index - start
		if step >= int(clone["frames"]):
			continue
		var clone_targets_for_clone: Array = [context.target]
		if bool(clone["all"]):
			clone_targets_for_clone = context.candidates
		if bool(clone.get("skip_first", false)):
			clone_targets_for_clone = clone_targets_for_clone.slice(1)
		for clone_target: int in clone_targets_for_clone:
			var facing := int(balls[actor_index].direction)
			if context.face_target:
				facing = direction_toward_slot(clone_target)
			var dash := dash_offset(facing, step, int(clone["dash"]), int(clone["dash_addend"]))
			output.append({"origin": actor_index, "target": clone_target,
				"direction": facing,
				"action": int(clone["action"]), "frame": step,
				"hide_origin": bool(clone["all"]) and not bool(clone.get("skip_first", false)),
				"offset": Vector2(dash, 1)})
	return output


func _action_timeline(segments: Array, frame_counts: Dictionary, segment_frames: Dictionary,
		species: int, animation_species: int, awakened: bool) -> Variant:
	var timeline: Array[Dictionary] = []
	for segment: Dictionary in segments:
		var clip := BattleActionProfile.animation_action(animation_species, int(segment["animation"]), awakened)
		var count := _frame_count(frame_counts, animation_species, clip)
		if count <= 0:
			return _frame_count_error(species, clip)
		var needed := _segment_frame_budget(segment_frames, animation_species, clip, count)
		for hit: Dictionary in segment["hits"]:
			# 命中帧跨循环累计：same_animation_request_count * frame_count + frame_index；
			# 物种 106 的 7 帧分身动作在第 8／11 帧命中。
			needed = maxi(needed, int(hit["frame"]) + 1)
		for sound: Dictionary in segment.get("sounds", []):
			needed = maxi(needed, int(sound["frame"]) + 1)
		# 原生 procNext 将本体停在末帧，分身播完才进入 POSITION。
		var hold_until_clones := bool(segment.get("hold_until_clones", false))
		var held_clones: Array = []
		if hold_until_clones:
			held_clones = segment["clones"]
		for clone: Dictionary in held_clones:
			var clone_clip := AniAction.action_of(int(clone["animation"]))
			var clone_count := _frame_count(frame_counts, animation_species, clone_clip)
			if clone_count <= 0:
				return _frame_count_error(species, clone_clip)
			needed = maxi(needed, int(clone["frame"]) +
				_segment_frame_budget(segment_frames, animation_species, clone_clip, clone_count))
		# 最后一遍停在末帧，不能先回卷首帧再由行动时间轴切待机。
		var last_cycle := (needed - 1) / count * count
		for frame in range(needed):
			var pose_counter := frame
			var displayed_frame := frame % count
			if hold_until_clones:
				pose_counter = mini(frame, count - 1)
				displayed_frame = pose_counter
			timeline.append({"action": clip, "frame": displayed_frame,
				"counter": frame, "pose_counter": pose_counter,
				"looped": not hold_until_clones and frame < last_cycle,
				"hits": segment["hits"], "sounds": segment.get("sounds", [])})
	return timeline


func act(action: String, target: int, frame_counts: Dictionary = {},
		segment_frames: Dictionary = {}, defer_resolution := false,
		content_hits: Variant = null, content_clones_all := false) -> Dictionary:
	if result != null:
		push_error("战斗已结束")
		return {}
	if not _deferred_action.is_empty():
		push_error("上一手行动尚未结束")
		return {}
	if not unavailable.is_empty():
		push_error(unavailable)
		return {}
	if not ["attack", "skill", "guard"].has(action):
		push_error("无效行动")
		return {}
	if content_hits != null:
		if not defer_resolution or action == "guard" or not content_hits is Array:
			push_error("内容动作必须延迟结算")
			return {}
		for hit: Variant in content_hits:
			if not hit is Dictionary or not hit.get("percent") is int or \
					not hit.get("all") is bool or not hit.get("behind") is bool:
				push_error("内容动作命中配置无效")
				return {}
	var actor_index := actor
	var ball: Dictionary = balls[actor_index]
	var candidates: Array[int] = []
	if action != "guard":
		candidates = action_targets(action)
	# 原生 `Battle_Delay_init` → `Battle_Delay_Proc`：出手前先 tick 主动状态槽。
	# 技能（行动类型 2）只 tick 14–17，普攻（1）只 tick 12／13，其余槽两种都 tick；
	# 27–29 与 33 不在这条函数里 tick；抢先行动绕过整次延迟，包括状态递减。
	if int(ball["priority"]) == 0:
		var action_type := 1
		if action == "skill":
			action_type = 2
		elif action == "guard":
			action_type = 3
		_tick_statuses(actor_index, action_type)
	var skill := action == "skill"
	if skill and not skill_available(ball):
		if ball.statuses.has(StatusEffect.Code.SEAL):
			return {"ok": false, "error": "技能被封印"}
		return {"ok": false, "error": "原技能冷却中或SP不足"}
	# 原生 `Battle_Attack_init`／`Battle_Attack_mRun`：`ext[539]` 非 0 时目标与镜头
	# 都取 `obj+264`，玩家在目标面板选的都不算。
	var designated := action == "attack" and int(ball["priority"]) > 0 and _designated_alive(ball)
	if designated:
		target = int(ball["designated_target"])
	if action != "guard" and not designated and not candidates.has(target):
		return {"ok": false, "error": "目标不在有效候选中"}

	var species := int(ball["species"])
	var animation_species := int(ball.species)
	var awakened := is_awakened(ball)
	var segments: Array = BattleActionProfile.segments(species, skill, awakened)
	if segments.is_empty():
		push_error("怪物%d没有记录攻击／技能分段" % species)
		return {}
	# 本体按原生顺序播的段：每段的 ANI 动作与帧数。`Battle_Monster_procNext` 正常的
	# 物种在攻击／技能播完就回待机，只有少数物种会被 `procNext` 接着播 20／21 段。
	var timeline: Array[Dictionary] = []
	var clones: Array = []
	if action != "guard" and content_hits == null:
		var prepared: Variant = _action_timeline(segments, frame_counts, segment_frames,
			species, animation_species, awakened)
		if prepared is String:
			push_error(prepared)
			return {}
		timeline.assign(prepared)
		var plan: Variant = _clone_plan(segments, frame_counts, animation_species, segment_frames, awakened)
		if plan is String:
			push_error(plan)
			return {}
		clones = plan

	var hit_segments := segments
	if content_hits != null:
		hit_segments = [{"hits": content_hits}]
	var hits_all := _hits_all(hit_segments) or (content_hits != null and content_clones_all)
	var target_flags := BattleActionProfile.DEFAULT_SKILL_TARGET_FLAGS
	if skill:
		target_flags = BattleActionProfile.skill_target_flags(species, awakened)
	var target_all := skill and (target_flags & 0x60) == 0x40
	var target_segments: Array = []
	if target_all:
		target_segments = segments
	for segment: Dictionary in target_segments:
		for clone: Dictionary in segment["clones"]:
			if bool(clone.get("skip_first", false)):
				target = candidates[0]
	var attack_targets: Array = [target]
	if hits_all or target_all:
		attack_targets = candidates
	# 初始化技能池使用物种的 procSkill 返回值；命中时的 switch 键由各帧的 skill_code 决定。
	var status_code := 0
	if skill:
		status_code = BattleActionProfile.status(species, awakened)
	var status_only := MODELED_STATUS.has(status_code)
	var pool: Dictionary = {}
	var healing_pool: Dictionary = {}
	if action != "guard":
		_fill_action_pools(ball, attack_targets, skill, target_flags, status_code, status_only,
			pool, healing_pool)
	_delay(ball)
	if skill:
		MemberState.set_value(ball, "sp", int(MemberState.value(ball, "sp")) - 1)
		# 原生 `Battle_Delay_init`：`Battle_Delay_Proc` 之后、本回合是技能时把 `ext[536]`
		# 写成这一手的目标组（`0x34e16` 单体 1／`0x34de8` 全体 2），随后被动 64 掷中就把刚写的
		# 清回 0（`0x34dfe` → `0x34e20`）。
		ball["ai_target_group"] = AiTargetGroup.SINGLE
		if target_all:
			ball["ai_target_group"] = AiTargetGroup.ALL
		if _roll(100) < int(ball.passives[SKILL_BACKOFF_PASSIVE]):
			ball["ai_target_group"] = AiTargetGroup.NONE
			_notice_passive(ball, SKILL_BACKOFF_PASSIVE)

	var steps: Array[Dictionary] = []
	var context := {"actor": actor_index, "target": target, "candidates": candidates,
		"face_target": target_flags in [33, 65],
		"skill": skill, "status_code": status_code, "pool": pool, "healing_pool": healing_pool}
	if action == "guard":
		# `Battle_Defence_init` → `Param_dmg2SKILL(自身, 自身, 0x21, 100)`：写槽 33
		# （`id 1`、持续 17、层数 +1），`Param_def1ACTIVE` 每层 +100% 防御，挨打时被清掉。
		_apply_slot(ball, StatusEffect.Code.DEFENCE, 1)
		# 槽是在状态入场（`init`）时写好的，所以防御图标从 DEFENCE 第一帧就开始画；
		# 第 0 步带上写好的整份状态表，展示层据此换图标，不必等 `_state_25` 刷显示。
		var revealed: Dictionary = ball["statuses"].duplicate(true)
		for frame in range(DEFENCE_FRAMES):
			var step := {"actor": actor_index, "action": AniAction.Clip.IDLE, "frame": 0,
				"counter": frame, "hits": [], "sounds": []}
			if frame == 0:
				step["statuses"] = revealed
			steps.append(step)
	else:
		for index in range(timeline.size()):
			steps.append(_timeline_step(timeline[index], context, clones, index, defer_resolution))

	if defer_resolution:
		context["action"] = action
		_deferred_action = context
	else:
		_finish_action(actor_index, action)
	return {"ok": true, "steps": steps, "target": target, "candidates": candidates}


func _fill_action_pools(ball: Dictionary, targets: Array, skill: bool, target_flags: int,
		status_code: int, status_only: bool, pool: Dictionary, healing_pool: Dictionary) -> void:
	for index in targets:
		if skill and (target_flags & 3) == 2:
			pool[index] = int(balls[index].get("pending", 0))
			var skill_healing := _skill_healing(ball, balls[index])
			if status_only:
				healing_pool[index] = int(balls[index].get("drain", 0))
			else:
				healing_pool[index] = maxi(int(balls[index].get("drain", 0)), skill_healing)
		else:
			pool[index] = _base_damage(ball, balls[index], skill, status_code)
			healing_pool[index] = int(balls[index].get("drain", 0))


func _timeline_step(frame: Dictionary, context: Dictionary, clones: Array, index: int,
		defer_resolution: bool) -> Dictionary:
	var pending_hits: Array = []
	var scheduled_targets: Array = []
	var sounds: Array[int] = []
	for sound: Dictionary in frame["sounds"]:
		if int(sound["frame"]) != int(frame["counter"]):
			continue
		var repeats := 1
		if bool(sound.get("all", false)):
			repeats = context.candidates.size()
		for _repeat in repeats:
			sounds.append(int(sound["id"]))
	for hit: Dictionary in frame["hits"]:
		if int(hit["frame"]) != int(frame["counter"]):
			continue
		pending_hits.append(hit)
		var hit_targets: Array = [context.target]
		if bool(hit["all"]):
			hit_targets = context.candidates
		for hit_target: int in hit_targets:
			if not scheduled_targets.has(hit_target):
				scheduled_targets.append(hit_target)
	# 命中用段内计数；本体停在末帧时展示侧仍需保持 pose_counter。
	var step := {"actor": context.actor, "action": int(frame["action"]),
		"face_target": context.target if context.face_target else -1,
		"frame": int(frame["frame"]), "looped": bool(frame["looped"]),
		"counter": int(frame["pose_counter"]), "hits": [],
		"pending_hits": pending_hits, "scheduled_targets": scheduled_targets,
		"sounds": sounds}
	if not defer_resolution:
		step["hits"] = _resolve_action_hits(context, pending_hits, sounds)
	var auxiliary := _clone_steps(clones, index, context)
	if not auxiliary.is_empty():
		step["auxiliary"] = auxiliary
		for clone: Dictionary in auxiliary:
			if bool(clone["hide_origin"]):
				step["body_hidden"] = true
				break
	return step


## 原生 Battle_dmg1SKILL／Battle_dmg2SKILL 在失败时播放资源 138。
const HIT_FAILURE_SOUND := 138


## 物种记录中的命中音效仅在对应目标成功时播放。
func _resolve_action_hits(context: Dictionary, pending_hits: Array, sounds: Array) -> Array[Dictionary]:
	var hits: Array[Dictionary] = []
	var skill: bool = context.skill
	var pool: Dictionary = context.pool
	var healing_pool: Dictionary = context.healing_pool
	# Param_dmg1SKILL:12–17，演出期间战斗对象可能已经移除。
	var source := int(context.actor)
	if source < 0 or source >= balls.size() or balls[source].is_empty():
		return hits
	for hit: Dictionary in pending_hits:
		var recorded_skill_code := BattleActionProfile.skill_code(hit)
		var skill_code := recorded_skill_code
		if recorded_skill_code == BattleActionProfile.SKILL_CODE_UNRECORDED:
			skill_code = int(context.status_code)
		var hit_targets: Array
		if bool(hit["all"]):
			hit_targets = context.candidates
		else:
			hit_targets = [int(context.target)]
		for hit_target: int in hit_targets:
			if hit_target < 0 or hit_target >= balls.size() or balls[hit_target].is_empty():
				continue
			var resolved: Array = []
			var succeeded := false
			# Param_dmg1SKILL:43–52、Param_dmg2SKILL:82–85、260–261。
			# 无效效果不能消费伤害池或触发命中音效。
			if (not skill and skill_code not in [0, FLIP_DIRECTION]) or \
					(skill and (skill_code == 34 or skill_code > FLIP_DIRECTION)):
				if bool(hit.get("miss_sound", false)):
					sounds.append(HIT_FAILURE_SOUND)
				continue
			if MODELED_STATUS.has(skill_code):
				var status_hit := _skill_status_hit(int(context.actor), hit_target, skill_code,
					recorded_skill_code, int(pool.get(hit_target, 0)))
				resolved.append(status_hit)
				succeeded = status_hit.has("status")
			elif skill:
				resolved = _percent_hp_hit(int(context.actor), hit_target, skill_code,
					int(hit["percent"]), pool, healing_pool)
				succeeded = not resolved.is_empty() and bool(resolved[0]["native_success"])
			else:
				var attack_hit := _attack_hit(int(context.actor), hit_target, int(hit["percent"]),
					pool, bool(hit["behind"]) or skill_code == FLIP_DIRECTION)
				resolved.append(attack_hit)
				succeeded = int(attack_hit.damage) > 0
			hits.append_array(resolved)
			if succeeded and hit.has("sound"):
				sounds.append(int(hit["sound"]))
			elif not succeeded and bool(hit.get("miss_sound", false)):
				sounds.append(HIT_FAILURE_SOUND)
	return hits


func resolve_action_step(step: Dictionary) -> Array[Dictionary]:
	return _resolve_action_hits(_deferred_action, step.get("pending_hits", []), step["sounds"])


func resolve_content_hit(hit: Dictionary, target: int, sounds: Array) -> Array[Dictionary]:
	var context := _deferred_action.duplicate()
	if target >= 0:
		context["target"] = target
	return _resolve_action_hits(context, [hit], sounds)


func finish_deferred_action() -> void:
	var context := _deferred_action
	_deferred_action = {}
	_finish_action(int(context.actor), String(context.action), false)


func _finish_action(actor_index: int, action: String, choose_next := true) -> void:
	var label := "防御"
	if action == "attack":
		label = "攻击"
	elif action == "skill":
		label = "技能"
	log.append("%d %s" % [int(balls[actor_index]["species"]), label])
	turns += 1
	if choose_next:
		select_actor()
