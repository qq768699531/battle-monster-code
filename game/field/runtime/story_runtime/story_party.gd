extends "res://game/field/runtime/story_runtime/story_rules.gd"
const MonsterAcquisition = preload("res://game/monsters/monster_acquisition/monster_acquisition.gd")

const MixRules = preload("res://game/growth/monster_mix/monster_mix.gd")
const PartyMenu = preload("res://game/menu/screen/menu_model/menu_model.gd")
const Battle = preload("res://game/battle/combat/battle.gd")

## 队伍与初始精灵：入包／入队、教程存档修复、流派 → 初始精灵的两级选择、补血与复活。
## 链路：opcode 31（`Ball_stdAddEx`）→ `_add_monster()`；opcode 32 的两级选择 →
## `complete_mastery()／return_mastery()` → `_recruit_starter()`。

var _story

func _init(story: Object) -> void:
	_story = story


## 断开对宿主的反向引用：宿主与模块互相持有，RefCounted 的环不会被回收，
## 宿主 `dispose()` 时逐个调它。
func release() -> void:
	_story = null


## 初始精灵选择（opcode 32）确认。两级共用同一道 `mastery` 门：
## * 第一级（`Game_Character_Select_mKeyPressed:23-61`）写
##   `ParamData.preferred_mastery_index`，再把候选换成
##   `GameCanvas_SetNext(GAME_STATE_BOOK_MONSTER_16, …)` 那一页的五只；
## * 第二级（`Game_Book_Monster_mKeyPressed:148-159` 校验、
##   `:38-94` 入队）把选中的那只写进 `progress.monsters` 并进队伍，然后放行事件。
func complete_mastery(id: int, index: int) -> bool:
	if _story._disposed or _story._pending.get("kind") != "mastery" or \
			_story._pending.get("id") != id:
		return false
	if _story._mastery_stage == MasteryStage.STARTER:
		return _recruit_starter(index)
	var choices: Array[int] = mastery_species_choices()
	if index < 0 or index >= choices.size():
		return false
	_story.progress["parameter"]["preferredMastery"] = index
	_story._mastery_stage = MasteryStage.STARTER
	_story._events._gate("mastery", _story._emit("mastery-select", {"species": starter_candidates(index),
		"stage": _story._mastery_stage, "mastery": index}))
	return true


## 二级页 BACK：原生 `Game_Book_Monster_mKeyPressed:128-130` 的 CLR 是
## `GameCanvas_SetNext(GAME_STATE_CHARACTER_SELECT_15, preferred_mastery_index)`——回第一级，
## 光标停回已选流派。这里只把门退回第一级，不发新效果（视图自己翻页）。
func return_mastery() -> bool:
	if _story._disposed or _story._pending.get("kind") != "mastery" or \
			_story._mastery_stage != MasteryStage.STARTER:
		return false
	_story._mastery_stage = MasteryStage.MASTERY
	return true


## 二级页的候选物种（`22 * 流派 + 4 .. + 8`）：`Game_Book_Monster_init:18-26`
## 把这几格标成 `Param_bookIsMonster` = 1。
func starter_candidates(mastery: int) -> Array[int]:
	var result: Array[int] = []
	var choices: Array[int] = mastery_species_choices()
	if mastery < 0 or mastery >= choices.size():
		return result
	for slot in STARTER_COUNT:
		result.append(Book.monster_id(mastery, STARTER_FIRST_SLOT + slot))
	return result


## 第二级确认：原生 `Game_Book_Monster_mKeyPressed:38-94` 先把队伍 `party_monsters[0..2]` 与
## 132 位怪物图鉴／168 位技能图鉴全部清零，再 `Ball_stdSet` 建记录、`Ball_stdAddEx` 入包、
## `Ball_stdPartyOn` 进队伍；主精灵之后还照同一套实参补两只同伴（`:84-94`），它们同样
## `Ball_stdPartyOn`，三只正好填满队伍。记录字段与 `Op.ADD_MONSTER`（原生 0x1F）同一套。
## 图鉴清零是剧情临时精灵的回收点：`Op.ADD_MONSTER` 会在图鉴里留下它们，而
## `Op.INIT_PARAMETERS`（`Param_stdInit` → `Ball_bagInit`）只清背包、不动图鉴位图。
func _recruit_starter(index: int) -> bool:
	var mastery: int = int(_story.progress["parameter"].get("preferredMastery", -1))
	var candidates := starter_candidates(mastery)
	if index < 0 or index >= candidates.size():
		return false
	var recruits := _starter_recruits(candidates[index], mastery)
	var catalog: GameplayData = _story._gameplay()
	if catalog == null:
		return false
	for species: int in recruits:
		if catalog.monster(species) == null:
			push_error("缺少原物种 %d" % species)
			return false
	if _story.progress["monsters"].size() + recruits.size() > SaveData.monster_capacity(_story.progress):
		push_error("原怪物背包已满")
		return false
	if _story.progress.has("quests") and not QuestLogModel.validate(_story.progress["quests"]):
		push_error("任务槽数据损坏，无法获得精灵")
		return false
	Book.reset_records(_story.progress)
	var first: int = _story.progress["monsters"].size()
	for species: int in recruits:
		if not _add_monster(catalog, {"species": species, "level": STARTER_LEVEL,
			"nativeArguments": [species, STARTER_LEVEL, STARTER_AWAKENED, STARTER_MASTERY_VALUE, 0],
			"nickname": MonsterTraits.roll_nickname(_story._roll), "experience": 0, "feel": 0, "food": MonsterState.FOOD_MAX,
			"brainCurrent": MonsterTraits.BRAIN_CURRENT_INITIAL, "brainLimit": MonsterTraits.BRAIN_LIMIT}):
			return false
	var party: Array = []
	for offset in recruits.size():
		party.append(first + offset)
	# 原生先 `party_monsters[0..2] = nullptr` 再由 `Ball_stdPartyOn` 依次填入；这里整份替换出战顺序
	# （新游戏走到这一步时队伍已被 `Op.INIT_PARAMETERS` 清空）。
	_story.progress["partyOrder"] = party
	_story._mastery_stage = MasteryStage.MASTERY
	_story._events._finish_pending()
	return true


## 原生 `Ball_stdAddEx@0x85310:20-34`：入包 + 图鉴 + 「%s获得」提示走同一个接口。
## `Ball_stdAddEX` 入包、写图鉴位，再拼「品级色 + 性格名 + fxt478「%s获得」」推一条 `Game_infoInit`
## （图标是球记录的 `kind_specific_85_bits`，即属性帧）。入包的所有路径都到这里：事件
## `Op.ADD_MONSTER`（`Evt_stdPROC:1076`）与初始精灵三只（`Game_Book_Monster_mKeyPressed:38-94`），
## 提示跟着入包一起发，没有「排队等对话结束」这种特例。
func _add_monster(catalog: GameplayData, record: Dictionary) -> bool:
	var outcome: MonsterAcquisition.Outcome = MonsterAcquisition.obtain(_story.progress, record,
		catalog, _story.notice_sink)
	if outcome == MonsterAcquisition.Outcome.BAG_FULL:
		push_error("怪物背包已满，事件精灵没有入包")
	return outcome == MonsterAcquisition.Outcome.OBTAINED


## 教程期旧存档的空队伍修复：只对没做完新手教程、背包里有精灵但出战队伍为空的档动手；
## 已过教程的存档（`save_admitted()`）与背包也空的新档一律不动。
func _repair_tutorial_party() -> void:
	if _story.save_admitted():
		return
	var stored: Variant = _story.progress.get("partyOrder")
	if stored is Array and not stored.is_empty():
		return
	var monsters: Array = SaveData.monsters(_story.progress)
	if monsters.is_empty():
		return
	var party: Array = []
	for index in mini(monsters.size(), SaveData.PARTY_SIZE):
		party.append(index)
	_story.progress["partyOrder"] = party


## 原生 `Ball_stdPartyOn`：有空位就补进队尾，三名已满时先把最前面那只踢下去
## （`Evt_stdPROC:1079-1081` 的 `Op.ADD_MONSTER` 分支）。
func _join_party(s: Dictionary, index: int) -> void:
	var party: Array = []
	var stored: Variant = s.get("partyOrder")
	if stored is Array:
		party = stored
	if party.size() >= SaveData.PARTY_SIZE:
		party.pop_front()
	if index >= 0 and not party.has(index):
		party.append(index)
	s["partyOrder"] = party


## 主精灵与两只同伴的物种：`Game_Book_Monster_mKeyPressed:85-94` 的
## `EFC_mainGetRAND() % 4 + 22 * ((流派 + 4) % 6)`／`% 4 + 22 * ((流派 + 2) % 6)`。
func _starter_recruits(species: int, mastery: int) -> Array[int]:
	var result: Array[int] = [species]
	var category_count: int = mastery_species_choices().size()
	for shift: int in COMPANION_GROUP_SHIFTS:
		var group := (mastery + shift) % category_count
		result.append(Book.MONSTER_SLOTS * group + _story._roll(COMPANION_SLOT_COUNT))
	return result


## case 0x1D：`Ball_stdHP／Ball_stdSP(ball, 0, 百分比)`，只补当前值，不超上限。
func _heal_party(hp_percent: int, sp_percent: int) -> bool:
	var catalog: GameplayData = _story._gameplay()
	if catalog == null:
		return false
	for index: int in _party_indices():
		var member: Dictionary = _story.progress["monsters"][index]
		var nickname: Variant = member.get("nickname")
		if not nickname is int or nickname < 0:
			push_error("原队员 %d 缺少个体性格，无法计算上限" % index)
			return false
		var ball: Dictionary = _story._battle.make_ball(catalog,
			Battle.member_constructor_arguments(member), nickname,
			Battle.member_passive_slots(member))
		var max_hp := int(ball.max_hp)
		var max_sp := int(ball.max_sp)
		member["hp"] = maxi(0, mini(max_hp,
			int(member.get("hp", max_hp)) + int(max_hp * hp_percent / 100)))
		member["sp"] = maxi(0, mini(max_sp,
			int(member.get("sp", max_sp)) + int(max_sp * sp_percent / 100)))
	return true


## 原生 `FieldCanvas_load:39-40`（以及后面逐个袋位重复的 `:59-60`）：进入野外画布时，
## 精灵袋里 HP 归 0 的个体一律恢复成 **1 HP**。战斗里阵亡的队员因此在离开战斗后以 1 点血复活；
## 只改 HP，不动 SP／心情／饱食度。记录里没有 `hp` 键的个体是「未记录当前值」（捕获入包的新记录），
## 按 `native_member_details` 的规则算满血，不碰。返回被恢复的个体数（测试用）。
func restore_downed_monsters() -> int:
	if _story._disposed or _story.progress.is_empty():
		return 0
	var monsters: Variant = SaveData.monsters(_story.progress)
	if not monsters is Array:
		return 0
	var restored := 0
	for member: Variant in monsters:
		if not member is Dictionary:
			continue
		var hp: Variant = member.get("hp")
		if hp is int and int(hp) <= 0:
			member["hp"] = 1
			restored += 1
	return restored


## 出战队伍（原生 `ItemData.party_monsters[0..2]`）。
func _party_indices() -> Array:
	var recorded: Variant = SaveData.party_order(_story.progress)
	if recorded is Array:
		return recorded
	var order: Array = []
	for index in range(mini(3, _story.progress["monsters"].size())):
		order.append(index)
	return order


## 原生 `Ball_stdAdd`：捕获到的个体进怪物背包，`Param_bookSetMonster(定义号 % 1000, 1)`
## 登记图鉴。背包满时原生 `Ball_stdAdd` 返回空指针、什么也不加，返回 `BAG_FULL` 业务结果；
## `INVALID_DATA` 是已原生报告的技术错误（存档未载入或资料损坏），调用方必须停止调用链，
## 不得把它显示进画面。
func capture_monster(record: Dictionary) -> MonsterAcquisition.Outcome:
	if _story._disposed or _story.progress.is_empty():
		push_error("存档尚未载入，无法入包精灵")
		return MonsterAcquisition.Outcome.INVALID_DATA
	return MonsterAcquisition.obtain(_story.progress, record, _story._gameplay(),
		_story.notice_sink)


## 动画结束后只在候选进度上删除亲代、扣石、入包和扣费。成功后再通知背包与任务，
## 避免监听者在两次删除之间读到半份结果。先删较大下标，保持另一只的下标有效。
func commit_mix(first: int, second: int, stone_id: int, child: Dictionary) -> bool:
	if _story._disposed or first == second:
		return false
	var live: Dictionary = _story.progress
	if int(live.get("parameter", {}).get("moneyBalance", 0)) < MixRules.FEE:
		return false
	var candidate := live.duplicate(true)
	for index: int in [maxi(first, second), mini(first, second)]:
		if PartyMenu.discard_party_member(candidate, index) != PartyMenu.Discard.DISCARDED:
			push_error("合成亲代无法移出球袋：%d" % index)
			return false
	if stone_id >= 0 and not _story.item_inventory().consume_from(candidate.inventory, stone_id, 1):
		push_error("合成石扣除失败：%d" % stone_id)
		return false
	var effects: Array[Dictionary] = []
	var collect := func(_kind: String, effect: Dictionary) -> void: effects.append(effect)
	var catalog: GameplayData = _story._gameplay()
	if catalog == null:
		return false
	if not MixRules.can_pair(catalog.monster(live.monsters[first].species),
			catalog.monster(live.monsters[second].species)):
		return false
	var inherited := MixRules.inherited_passives(catalog, live.monsters[first], live.monsters[second])
	if inherited.is_empty():
		return false
	var offspring := child.duplicate(true)
	offspring.passiveSlots = inherited
	var outcome := MonsterAcquisition.obtain(candidate, offspring, catalog, collect)
	if outcome == MonsterAcquisition.Outcome.BAG_FULL:
		push_error("合成亲代移出后球袋仍满")
	if outcome != MonsterAcquisition.Outcome.OBTAINED:
		return false
	candidate.parameter.moneyBalance -= MixRules.FEE
	live.assign(candidate)
	_story.item_inventory().update_full()
	for effect in effects:
		RewardGrant.announce(effect, _story.notice_sink)
	return true
