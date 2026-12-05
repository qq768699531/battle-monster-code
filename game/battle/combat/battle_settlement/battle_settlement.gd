extends "res://game/rewards/reward_progress/reward_progress.gd"
class_name BattleSettlement

signal evolution_requested(species: int, nickname: int)

## 战斗结果模型：算奖励并发放；数字展示进度独立于实际发放时机。
##
## 依据（`libjconvertor.so`）：
## * `Battle_Win_init` → `Battle_Win_SetResult`：进状态 26 时一次算好
##   经验（`+16` 主角、`+17..19` 三名队员）、金币（`+49`）与掉落（`+24` 槽位、`+48` 数量）。
## * `Battle_Win_mRun`：子状态 1 每次推进分别给主角／队员发经验、给金币入账，
##   升级时把 `+20..+23` 置 5（Draw 里逐帧减一，即升级高亮）；子状态 2 入包 `Item_stdAddEx`。
## * `Battle_Win_mKeyPressed`：子状态 1 确认 = 快进（一次性发完剩余量），
##   子状态 2 确认 = 回地图／联网状态。
## * 经验阈值 `Param_expINIT`／`Ball_stdEXPS` 都是 `65 × 等级²`；
##   升级上限两者都是 99，满级后经验归零。
## 掉落表由内容提供，数值来自 .rodata 固定表（0x97940–0x97BB8）。

const Battle = preload("res://game/battle/combat/battle.gd")
const DropTables = preload("res://game/battle/combat/battle_drop_tables/battle_drop_tables.gd")
const Book = preload("res://game/collection/book_records/book_records.gd")
const MenuModel = preload("res://game/menu/screen/menu_model/menu_model.gd")
const ItemInventoryRules = preload("res://game/inventory/item_inventory_rules/item_inventory_rules.gd")
const SaveData = preload("res://game/save/save_data/save_data.gd")
const MemberState = preload("res://game/monsters/battle_member_state/battle_member_state.gd")

## 每只敌人 30% 掉一笔 `50 + 等级` 的金币（`rand() % 100 <= 29`）。
const MONEY_CHANCE := 30
## 原生自动战斗 `Battle_Menu_Auto` 把 `run_counter+25` 置 1，`Battle_Win_SetResult` 因此
## `n20 -= 40`（msg.fxt:0「自动战斗时,获得60%的经验」）。
const AUTO_EXPERIENCE_PENALTY := -40
## `Battle_Win_SetResult:180-181`：`standard_progress + 7 > 0` 时 `n20 = 20`——经验加成的
## 百分比与自动战斗的 −40、被动 24 直接代数相加，再走同一条 `v4 * n20 / 100 + v4`。
const EXP_BONUS_PERCENT := 20
## `Battle_Win_SetResult` 的战後心情／饱食度：`n4 = 敌方平均等级 − 我方存活队员平均等级`，
## 队员按 n4 加心情、减饱食度（`Ball_stdFeel`／`Ball_stdFood`）。
const FEEL_GAIN_SLIGHT := 3
const FEEL_GAIN_NORMAL := 2
const FEEL_GAIN_HARD := 1
const FOOD_LOSS_SLIGHT := 5
const FOOD_LOSS_HARD := 2
## `Field_Quest_Complete_SetResult`：`v5 = v2 / 10`，`v2` 是结果页的总经验，
## `v5` 写进六格属性经验（`BattleData + 10 + 属性`）。整数截断。
const ATTRIBUTE_EXPERIENCE_DIVISOR := 10

## 四行：0 是主角（`Battle_Win_Draw` 的 `n4_1 == 0` 分支），1..3 是出战队员。
var rows: Array[Dictionary] = []
## 本次入账金币（`+49`）与尚未发完的余额。
var money := 0
var money_left := 0
## 经验／金币动画已经推进的帧数（见 `GAIN_FRAMES`）。
var gain_frames := 0
## 掉落清单（每项一条，原生每个掉落各占一个槽位、数量固定 1）。
var items: Array[Dictionary] = []
var applied := false
## 结果页六格属性经验（原生 `BattleData + 10..15`，一格一个属性，下标见 `MonsterAttribute`）。
## 原生只有任务完成那一路（`Field_Quest_Complete_SetResult`）写值，
## `Battle_Win_SetResult` 只把六格清零，所以纯战斗这里全是 0。
var mastery_experience: Array[int] = MonsterAttribute.zero_points()

var _random: Callable
var _catalog: GameplayData
var _drop_tables: DropTables
var configuration_error := ""
var _money_before := 0
## `Evt_stdSET(3, 物种)` 的事件掉落（见 `story.event_drop_for`）：返回物品 id 或 -1。
var _event_drop: Callable


func _init(combat: RefCounted, progress: Dictionary, catalog: GameplayData,
		random: Callable = Callable(), auto_battle := false,
		event_drop: Callable = Callable(), result_experience := 0) -> void:
	configuration_error = Battle.drop_table_error()
	if not configuration_error.is_empty():
		push_error(configuration_error)
		return
	_drop_tables = AssetCatalog.battle_drop_tables.duplicate(true) as DropTables
	_catalog = catalog
	_random = random if random.is_valid() else func(limit: int) -> int: return randi_range(0, limit - 1)
	_event_drop = event_drop
	_money_before = int(progress.get("parameter", {}).get("moneyBalance", 0))
	_build_rows(progress)
	var gain := _base_experience(combat, auto_battle, progress.get("parameter", {}))
	# 原生普通战斗没有任务那条 `BattleData+16`（`Battle_Win_SetResult` 把六格清零），
	# 这里按「本场每行经验量」当总经验，六格仍走 `总经验 / 10` 的同一条分配规则
	# （在场且存活队员的属性格，同属性共享、不叠加）。
	_build_mastery_experience(combat, result_experience if result_experience > 0 else gain)
	for row_index in range(rows.size()):
		var row: Dictionary = rows[row_index]
		var amount := gain
		if row.kind == "member":
			# 结果页的成员行按出战位次排（rows[1..] 依次是队伍第 0／1／2 只），与 `combat.balls`
			# 同序；`row.member_index` 是怪物背包下标（可以远大于 3），不能拿来索引球——
			# 之前直接 `combat.balls[row.member_index]`，背包里第 7 只以后就下标越界崩溃。
			var ball_index := row_index - 1
			var bonus := 0
			if ball_index >= 0 and ball_index < combat.balls.size():
				bonus = int(_passive(combat.balls[ball_index], 23))
			if bonus > 0:
				# 原生 `(v15 * v20 + 99) / 100 + v15`：队员经验加成被动。
				amount = (gain * bonus + 99) / 100 + gain
		row.experience_left = amount
		# 原生 `Battle_Win_SetResult:586` 用 `BattleData+16`（本次主角经验总量）推 fxt415；
		# `experience_left` 会被结果页动画消耗，所以单独留一份总量给战后提示。
		row["experience_gain"] = amount
	_build_feel_food(combat, progress)
	_build_items(combat)
	_build_money(combat)


## 原生 `Battle_Win_SetResult` 的战後心情／饱食度（`Ball_stdFeel`／`Ball_stdFood`）：
## `n4 = 敌方平均等级 − 我方存活队员平均等级`；`n4 > 4` → 心情 +1、饱食 −2；
## `−3 ≤ n4 ≤ 4` → 心情 +2、饱食 −5（`n4 == 4` 时 −2）；`n4 < −3` → 心情 +3、饱食 −5。
## 玩家的流派（`preferredMastery`）与该队员属性一致时心情再多 +1；`feel_state_code == 3`
## （觉醒，本工程用物种号 +1000 表示）不再加心情。对战类型 ≥ 10 时才跳过饱食度扣减，
## 本工程没有这些类型，一律按上表扣。
func _build_feel_food(combat: RefCounted, progress: Dictionary) -> void:
	var enemy_total := 0
	var enemy_count := 0
	var party_total := 0
	var party_count := 0
	for index in range(3):
		var ball: Dictionary = combat.settlement_enemy(index)
		if ball.is_empty():
			continue
		enemy_total += int(ball.level)
		enemy_count += 1
	for slot in range(3, combat.balls.size()):
		var ball: Dictionary = combat.balls[slot]
		if ball.is_empty() or int(MemberState.value(ball, "hp")) == 0:
			continue
		party_total += int(ball.level)
		party_count += 1
	if enemy_count == 0 or party_count == 0:
		return
	var gap := int(enemy_total / enemy_count) - int(party_total / party_count)
	var feel_gain := FEEL_GAIN_NORMAL
	var food_loss := FOOD_LOSS_SLIGHT
	if gap > 4:
		feel_gain = FEEL_GAIN_HARD
		food_loss = FOOD_LOSS_HARD
	elif gap < -3:
		feel_gain = FEEL_GAIN_SLIGHT
	elif gap == 4:
		food_loss = FOOD_LOSS_HARD
	var preferred := preferred_mastery(progress)
	for slot in rows.size():
		var row: Dictionary = rows[slot]
		if row.kind != "member":
			continue
		var ball: Dictionary = combat.balls[slot + 2]
		if ball.is_empty():
			continue
		var gain := feel_gain
		if preferred >= 0 and preferred == int(ball.attribute):
			gain += 1
		row["feel_gain"] = 0 if int(ball.species) > 999 else gain
		row["food_loss"] = food_loss
		# `Battle_Win_SetResult` 的同一条循环里还有两支被动：56（`ext + 524`）按值% 回 HP、
		# 62（`ext + 530`）掷中则 SP 回满，两者都 `Param_atkPASSIVE` 弹「被动发动」。
		row["hp_heal"] = int(_passive(ball, 56))
		row["sp_full"] = _roll(100) < int(_passive(ball, 62))


## 原生 `Battle_Win_SetResult` 只给主角与在场队员各发一份经验；不在队伍／已阵亡的成员不显示。
func _build_rows(progress: Dictionary) -> void:
	rows.clear()
	var parameter: Dictionary = progress.get("parameter", {})
	var development: Dictionary = parameter.get("development", {})
	var hero_level := int(parameter.get("level", 1))
	rows.append(make_row("hero", -1, -1, 0, hero_level,
		int(development.get("experience", 0))))
	var order: Array = MenuModel.native_party_order(progress)
	var monsters: Array = SaveData.monsters(progress)
	for slot in range(3):
		if slot >= order.size():
			break
		var index := int(order[slot])
		if index < 0 or index >= monsters.size():
			break
		var member: Dictionary = monsters[index]
		var args: Variant = member.get("nativeArguments")
		if not args is Array or args.size() < 2:
			break
		rows.append(make_row("member", index, int(member.get("species", args[0])),
			int(member.get("nickname", 0)), int(args[1]),
			int(member.get("experience", 0))))


## `Field_Quest_Complete_SetResult` 的六格写法：`v5 = 总经验 / 10`；逐只「在场
## （`presence_value > 0`）且 `hp_current != 0`」的出战怪先 `Ball_datBasic` 取记录第 134 字节
## （属性组 − 1），再 `BattleData + 10 + 属性 = v5`。原生是**赋值**而不是累加，而 `v5` 对每只
## 怪都相同，所以同属性两只怪共享一格、不会翻倍。
## `result_experience` 是结果页的总经验（`BattleData+16`）：任务完成那一路取 `record+23`；
## 普通战斗由 `_init` 传入本场每行经验量，六格按 `总经验 / 10` 分给存活队员的属性。
func _build_mastery_experience(combat: RefCounted, result_experience: int) -> void:
	mastery_experience = MonsterAttribute.zero_points()
	if result_experience <= 0:
		return
	var gain := mastery_gain(result_experience)
	for index in range(3, combat.balls.size()):
		var ball: Dictionary = combat.balls[index]
		if ball.is_empty() or int(MemberState.value(ball, "hp")) == 0:
			continue
		var attribute := int(ball.attribute)
		if attribute < 0 or attribute >= MonsterAttribute.COUNT:
			continue
		mastery_experience[attribute] = gain


## 原生 `v58 = Σ 80 × 等级`（强化=`feel_state_code == 3` 时翻倍），`v4 = v58 / 3`；
## 再乘 `(100 + n20) / 100`，`n20` 来自自动战斗 -40、在场队员的被动 24（经验增加）
## 与经验加成窗口的 +20（`Battle_Win_SetResult:180-181`）。
static func _base_experience(combat: RefCounted, auto_battle: bool,
		parameter: Variant = {}) -> int:
	var total := 0
	for index in range(3):
		var ball: Dictionary = combat.settlement_enemy(index)
		if ball.is_empty():
			continue
		var level := int(ball.level)
		# 原生 `feel_state_code == 3`（强化怪）经验翻倍；本工程用「觉醒/强化」物种号 +1000 表示。
		total += (160 if int(ball.species) > 999 else 80) * level
	# 原生先对总额取整，再除以三个队伍槽，不能在最后直接除以 6／12。
	if combat.kind in [Battle.Kind.QUICK, Battle.Kind.RANKED,
			Battle.Kind.CHALLENGE, Battle.Kind.REMATCH]:
		total = int(total / 2)
	elif combat.kind == Battle.Kind.FRIENDLY:
		total = int(total / 4)
	var base := int(total / 3)
	var bonus := AUTO_EXPERIENCE_PENALTY if auto_battle else 0
	if StoryRuntime.exp_bonus_remaining(parameter) > 0:
		bonus += EXP_BONUS_PERCENT
	for slot in range(3, combat.balls.size()):
		var ball: Dictionary = combat.balls[slot]
		if ball.is_empty() or int(MemberState.value(ball, "hp")) == 0:
			continue
		bonus += int(_passive(ball, 24))
	return int(base * bonus / 100) + base


static func _passive(ball: Dictionary, effect: int) -> int:
	var passives: Variant = ball.get("passives")
	if not passives is Array or effect < 0 or effect >= passives.size():
		return 0
	return int(passives[effect])


## 六格每格进多少：`Field_Quest_Complete_SetResult` 的 `v5 = v2 / 10`。
static func mastery_gain(result_experience: int) -> int:
	return result_experience / ATTRIBUTE_EXPERIENCE_DIVISOR


## `Battle_Win_SetResult`：逐只敌人的事件掉落及 ITEM1 → ITEM2 → ITEM3，最后抽排名掉落。
func _build_items(combat: RefCounted) -> void:
	items.clear()
	for index in range(3):
		var ball: Dictionary = combat.settlement_enemy(index)
		if ball.is_empty():
			continue
		var species: MonsterDefinition = _catalog.monster(Battle.combat_species(int(ball.species)))
		if species == null:
			continue
		var attribute := int(species.attribute_group) - 1
		var grade := int(species.attribute_entry)
		# 原生每个敌人先判 `Evt_stdSET(3, 定义号)` 的事件掉落，再判三条掉落表。
		if _event_drop.is_valid():
			_add_drop(int(_event_drop.call(int(ball.species))))
		_add_drop(_drop_item1(attribute, grade))
		_add_drop(_drop_item2(attribute))
		_add_drop(_drop_item3(grade))
	if combat.kind in [Battle.Kind.QUICK, Battle.Kind.RANKED,
			Battle.Kind.CHALLENGE, Battle.Kind.REMATCH]:
		_add_drop(_drop_ranking())


## `Battle_Drop_RANKING`：2% 概率，从七条道具中均匀选一条。
func _drop_ranking() -> int:
	if _roll(100) > 1:
		return -1
	return ItemKind.id_of(ItemKind.Kind.GROUP_7,
		_drop_tables.ranking[_roll(_drop_tables.ranking.size())])


func _add_drop(id: int) -> void:
	if id < 0:
		return
	var record: ItemDefinition = _catalog.item(id)
	if record == null or record.type != ItemKind.kind_of(id) or \
			record.index != ItemKind.index_of(id):
		return
	items.append({"id": id, "type": record.type, "index": record.index, "count": 1})


## `Battle_Drop_ITEM1(属性, 品级)`：15% 起步；80% 走 6×6 表，20% 再抽一次 `rand()%100` 分类。
func _drop_item1(attribute: int, grade: int) -> int:
	if _roll(100) > 84:
		return -1
	if _roll(100) > 19:
		if attribute < 0 or attribute > 5 or grade < 0 or grade > 5:
			return -1
		var value: int = _drop_tables.item1_grade[attribute * 6 + grade]
		return ItemKind.id_of(ItemKind.Kind.MATERIAL, value)
	# 原生在 20% 分支里再抽一次（`Battle_Drop_ITEM1`）才决定分类。
	var roll := _roll(100)
	if attribute > 5:
		return -1
	var consumable := ItemKind.Kind.CONSUMABLE
	if attribute in [4, 5]:
		var index: int = _drop_tables.item1_rare[_roll(_drop_tables.item1_rare.size())] \
			if roll > 79 else _drop_tables.item1_high[_roll(_drop_tables.item1_high.size())]
		return ItemKind.id_of(consumable, index)
	if attribute in [2, 3]:
		# 原生 `1007 - ((n79 <= 89) ? 1 : 0)`：70–89 掉 1006，90–99 掉 1007。
		return ItemKind.id_of(consumable, 5 if roll <= 69 else 6 if roll <= 89 else 7)
	if roll <= 69:
		return ItemKind.id_of(consumable, 0)
	if roll <= 89:
		return ItemKind.id_of(consumable, 1)
	return ItemKind.id_of(consumable, 4)


## `Battle_Drop_ITEM2(属性)`：50% 起步，四档 `rand()%100` 选表。
func _drop_item2(attribute: int) -> int:
	if _roll(100) > 49:
		return -1
	if attribute < 0 or attribute >= _drop_tables.item2_low.size():
		return -1
	var roll := _roll(100)
	if roll <= 9:
		return ItemKind.id_of(ItemKind.Kind.CONSUMABLE, _drop_tables.item2_low[attribute])
	if roll <= 59:
		return ItemKind.id_of(ItemKind.Kind.CONSUMABLE, _drop_tables.item2_middle[attribute])
	if roll <= 89:
		return ItemKind.id_of(ItemKind.Kind.CONSUMABLE, _drop_tables.item2_high[attribute])
	return ItemKind.id_of(ItemKind.Kind.ATTRIBUTE_BALL, _drop_tables.item2_special[attribute])


## `Battle_Drop_ITEM3(品级)`：10% 起步，10% 走装备、其余按品级掉书。
func _drop_item3(grade: int) -> int:
	if _roll(100) > 9:
		return -1
	if _roll(100) <= 9:
		return _drop_equip(grade)
	if grade < 0 or grade >= _drop_tables.books.size():
		return -1
	var tables: Array = _drop_tables.books[grade]
	var roll := _roll(100)
	var table: Array = tables[0] if roll <= 79 else tables[1] if roll <= 94 else tables[2]
	return ItemKind.id_of(ItemKind.Kind.SKILL_BOOK, int(table[_roll(table.size())]))


## `Battle_Drop_EQUIP(品级)`：先抽 `rand()%100`（分档）再抽 `rand()%6` 取表内一项。
func _drop_equip(grade: int) -> int:
	var roll := _roll(100)
	var index := _roll(6)
	var tables: Array = _drop_tables.equipment[grade] if grade in range(6) else []
	if tables.is_empty():
		return -1
	var slot := -1
	match grade:
		0:
			slot = 0
		1:
			slot = 1 if roll > 79 else 0
		2:
			slot = 0 if roll <= 59 else 2 if roll > 89 else 1
		3:
			slot = 0 if roll <= 49 else 1 if roll <= 74 else 2 if roll <= 89 else 3
		4:
			slot = 0 if roll <= 39 else 1 if roll <= 64 else 2 if roll <= 74 else \
				3 if roll <= 83 else 4 if roll <= 90 else 5 if roll <= 95 else \
				6 if roll <= 98 else 7
		_:
			slot = 0 if roll <= 39 else 1 if roll <= 64 else 2 if roll <= 74 else \
				3 if roll <= 83 else 4 if roll <= 90 else 5 if roll <= 95 else \
				6 if roll <= 98 else 7
	return ItemKind.id_of(ItemKind.Kind.EQUIPMENT, int(tables[slot][index]))


## 金币：每只在场敌人 30% 掉 `50 + 等级`，最后叠加在场队员的被动 61（金币增加）。
func _build_money(combat: RefCounted) -> void:
	var total := 0
	for index in range(3):
		var ball: Dictionary = combat.settlement_enemy(index)
		if ball.is_empty():
			continue
		if _roll(100) <= MONEY_CHANCE - 1:
			total += 50 + int(ball.level)
	var bonus := 0
	for slot in range(3, combat.balls.size()):
		var ball: Dictionary = combat.balls[slot]
		if ball.is_empty() or int(MemberState.value(ball, "hp")) == 0:
			continue
		bonus += _passive(ball, 61)
	money = total + (total * bonus + 99) / 100
	money_left = money


func _roll(limit: int) -> int:
	var value := int(_random.call(limit))
	return value


## 当前展示的金币：独立推进，不作为实际余额。
func shown_money() -> int:
	return _money_before + money - money_left


func is_finished() -> bool:
	if not configuration_error.is_empty():
		return false
	return rows_finished(rows, money_left)


## 一次 `Battle_Win_mRun` 子状态 1 的推进：把剩余量均摊到剩下的 `GAIN_FRAMES` 帧
## （取整向上，最后一帧一定发完），快进（子状态 1 按确认键）时一次发完；
## 升级的行记 `FLASH_FRAMES` 帧高亮。
func step(fast: bool) -> Dictionary:
	if not configuration_error.is_empty():
		return {"done": false, "error": configuration_error}
	gain_frames += 1
	var outcome := advance_frame(rows, gain_frames, money_left, fast)
	money_left = int(outcome["money_left"])
	return {"level_ups": outcome["level_ups"], "done": is_finished()}


## 把结算结果写回进度：主角等级／经验／能力点、金币、队员等级／经验（升级后重算数值并回满）、
## 掉落入包、六格属性经验与流派升级（`development.masteryExperience`／`development.growth`）。
## `add_item` 是入包入口：传故事层的背包规则时，掉落在结算内就走同一条 `Item_stdAddEx` 等价路径
## （因此会推 fxt416 入手提示）；直接驱动模型（没有故事／视图）时留空，用本文件同规则的 `_add_item`。
## 返回 `{"items": 已入包道具号, "full": 背包满未入包的道具号}`。
func apply(progress: Dictionary, add_item := Callable()) -> Dictionary:
	if not configuration_error.is_empty():
		return {"error": configuration_error}
	var report := {"items": [], "full": []}
	if applied or rows.is_empty():
		return report
	applied = true
	# 展示行继续独立推进，发放时用副本算出完整结果，不跳过或依赖数字动画。
	var final_rows: Array[Dictionary] = rows.duplicate(true)
	if not is_finished():
		advance_frame(final_rows, gain_frames + 1, money_left, true)
	var parameter: Dictionary = progress.get("parameter", {})
	var hero: Dictionary = final_rows[0]
	parameter.level = int(hero.level)
	parameter.moneyBalance = mini(999999999, int(parameter.get("moneyBalance", 0)) + money)
	var development: Variant = parameter.get("development")
	if development is Dictionary:
		development.experience = int(hero.experience)
		development.points = int(development.get("points", 0)) + int(hero.points)
		add_mastery_experience(development, mastery_experience,
			preferred_mastery(progress))
	var monsters: Array = SaveData.monsters(progress)
	for index in range(1, final_rows.size()):
		var row: Dictionary = final_rows[index]
		var member_index := int(row.member_index)
		if member_index < 0 or member_index >= monsters.size():
			continue
		var member: Dictionary = monsters[member_index]
		member.level = int(row.level)
		member.experience = int(row.experience)
		# `Ball_stdFood`：饱食度夹到 0–100。`Ball_stdFeel`：心情到 999 且尚未觉醒时走觉醒
		# （`Ball_stdFeel` 的 LABEL_5），已觉醒的只把 `feel_value` 夹在 0–999。
		member.food = clampi(int(member.get("food", ItemEffect.FOOD_MAX)) - int(row.get("food_loss", 0)),
			0, ItemEffect.FOOD_MAX)
		var feel := int(member.get("feel", 0)) + int(row.get("feel_gain", 0))
		var evolved := feel >= ItemEffect.FEEL_MAX and not Battle.record_awakened(member)
		if evolved:
			Battle.awaken_record(member)
			evolution_requested.emit(int(member.nativeArguments[0]), int(member.get("nickname", 0)))
		else:
			member.feel = mini(ItemEffect.FEEL_MAX, feel)
		var arguments: Array = member.nativeArguments
		arguments[1] = int(row.level)
		# 原生 `Ball_stdEXP` 升级时 `Ball_stdBasic` 重算数值并把 HP／SP 回满；
		# 战後被动 56／62 也要用到重算后的上限，所以这里一次算好。
		var details := MenuModel.native_member_details(progress, _catalog, member_index)
		var ball: Variant = details.get("ball")
		var known: bool = details.get("ok", false) and ball != null
		# 觉醒同 `Ball_stdBasic` 之后的两句 `Ball_stdHP(ball, 0, 100)`／`Ball_stdSP(ball, 0, 100)`：
		# HP／SP 按新物种的上限回满（`member.get("hp") != null` 才表示记录里存过当前值）。
		if evolved and known and member.get("hp") != null:
			member.hp = int(ball.max_hp)
			member.sp = int(ball.max_sp)
		elif int(row.level) != int(row.start_level) and known:
			member.hp = int(ball.max_hp)
			member.sp = int(ball.max_sp)
		if known:
			var heal := int(row.get("hp_heal", 0))
			if heal > 0:
				member.hp = mini(int(ball.max_hp),
					int(member.get("hp", ball.max_hp)) + int(int(ball.max_hp) * heal / 100))
			if bool(row.get("sp_full", false)):
				member.sp = int(ball.max_sp)
	for item: Dictionary in items:
		var item_id := int(item.id)
		var count := int(item.count)
		var added: bool = bool(add_item.call(item_id, count)) if add_item.is_valid() \
			else _add_item(progress, item_id, count)
		if added:
			report.items.append(item_id)
		else:
			report.full.append(item_id)
	return report


## 背包规则与 `story.gd::_add_inventory_item` 相同（分类包、堆叠上限），区别是背包满
## 时不中断原流程：原生在这一步只弹一条「背包已满」（`Param_ballFULL`）。返回是否入包。
func _add_item(progress: Dictionary, item_id: int, count: int) -> bool:
	var inventory: Variant = progress.get("inventory")
	if not inventory is Dictionary:
		return false
	var type := ItemKind.kind_of(item_id)
	var index := ItemKind.index_of(item_id)
	var bag := ItemInventoryRules.bag_of(type, index)
	if bag < 0:
		return false
	var key := str(item_id)
	var previous := int(inventory.get(key, 0))
	var capacity := SaveData.item_capacity(progress, bag)
	var occupied := 0
	for entry: Variant in inventory:
		if str(entry) == key:
			continue
		var other := int(str(entry))
		if ItemInventoryRules.bag_of(ItemKind.kind_of(other), ItemKind.index_of(other)) != bag:
			continue
		occupied += _stack_slots(int(inventory[entry]),
			ItemInventoryRules.max_stack(ItemKind.kind_of(other), ItemKind.index_of(other)))
	var slots := occupied + _stack_slots(previous + count, ItemInventoryRules.max_stack(type, index))
	if slots > capacity:
		return false
	inventory[key] = previous + count
	Book.discover_item(progress, item_id)
	return true


static func _stack_slots(quantity: int, maximum: int) -> int:
	return int((quantity + maximum - 1) / maximum)
