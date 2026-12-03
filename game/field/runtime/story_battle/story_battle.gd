extends "res://game/field/runtime/story_runtime/story_rules.gd"

const Battle = preload("res://game/battle/combat/battle.gd")
const BattleSettlementModel = preload("res://game/battle/combat/battle_settlement/battle_settlement.gd")

## 注入剧情运行时的游戏战斗适配器：建球、开战、结算、掉落入包、战后触发器。
## 链路：opcode 33 → `_start_battle()` 发 `battle` 效果 → 表现层跑完 →
## `complete_battle()` 读 `BattleSettlement` → 经验／金币／掉落入账 → 事件继续。

var _story

func _init(story: Object) -> void:
	_story = story


## 断开对宿主的反向引用：宿主与模块互相持有，RefCounted 的环不会被回收，
## 宿主 `dispose()` 时逐个调它。
func release() -> void:
	_story = null


func make_ball(catalog: GameplayData, args: Array, nickname: int) -> Dictionary:
	return Battle.make_ball(catalog, args, nickname)


## 结算窗口的 `items` 阶段（`Battle_Win_mRun@0x322F0:173-191` 进入子状态 2）：这时经验与金币
## 已经发完、窗口还开着，原生逐件 `Item_stdAddEx`——入包并推 fxt416 入手提示。
## 经验与金币仍留给 `apply_battle_settlement`，所以这里不碰能力值、金币与队员记录。
func apply_battle_drops(settlement: RefCounted) -> Dictionary:
	if settlement is BattleSettlementModel and not settlement.configuration_error.is_empty():
		push_error(settlement.configuration_error)
		return {"error": settlement.configuration_error}
	var report := {"items": [], "full": []}
	if settlement == null:
		return report
	var key := settlement.get_instance_id()
	if _story._battle_drops.has(key):
		return _story._battle_drops[key]
	var drops: Variant = settlement.get("items")
	if drops is Array:
		for item: Dictionary in drops:
			var item_id := int(item.get("id", -1))
			var count := int(item.get("count", 0))
			if item_id < 0 or count <= 0:
				continue
			if _add_battle_drop(item_id, count):
				report.items.append(item_id)
			else:
				report.full.append(item_id)
	# 原生 `Battle_Win_mRun@0x322F0:192-197` 在同一子状态紧接着对每只在场敌人
	# `Qst_stdCHECK(0, 定义号)`，所以「击倒 N 只」的进度提示与入手提示同一刻进栈。
	_check_defeated_monster_quests()
	_story._battle_drops[key] = report
	return report


## 战斗胜利结算的唯一入口（原生 `Battle_Win_SetResult`）：奖励与掉落由 `BattleSettlement` 算，
## 掉落入包走本文件唯一的背包规则（`Item_stdAddEx@0x85BE4`），因此会推 fxt416 入手提示与素材任务进度；
## 随后按 `Battle_Win_mRun@0x322F0:192-197` 对每只在场的敌人推进「击倒 N 只」类任务。
## 掉落已在窗口的 `items` 阶段入包（`apply_battle_drops`）时，这里只写回经验与金币，报告沿用那次结果。
func apply_battle_settlement(settlement: RefCounted) -> Dictionary:
	if settlement is BattleSettlementModel and not settlement.configuration_error.is_empty():
		push_error(settlement.configuration_error)
		return {"error": settlement.configuration_error}
	var was_applied := bool(settlement.get("applied"))
	var granted: Variant = _story._battle_drops.get(settlement.get_instance_id())
	var report: Dictionary = settlement.apply(_story.progress,
		_keep_granted_drop if granted is Dictionary else _add_battle_drop)
	if granted is Dictionary:
		report.items = granted.get("items", [])
		report.full = granted.get("full", [])
		_story._battle_drops.erase(settlement.get_instance_id())
	else:
		# 没有经历结算窗口的路径（直接驱动模型）在这里补一次击倒类任务的清点。
		_check_defeated_monster_quests()
	if not was_applied and bool(settlement.get("applied")):
		var rows: Variant = settlement.get("rows")
		var hero_gain := int(rows[0].get("experience_gain", 0)) \
			if rows is Array and not rows.is_empty() else 0
		_story._inventory._present_gain_messages(hero_gain, int(settlement.get("money")))
	return report


## 原生 `Battle_Win_mRun@0x322F0:192-197`：对每只在场敌人推进「击倒 N 只」类任务。
func _check_defeated_monster_quests() -> void:
	if _story.combat == null:
		return
	for index in range(3):
		var ball: Dictionary = _story.combat.balls[index]
		if not ball.is_empty():
			_story._quests._check_monster_quest(Battle.combat_species(int(ball.species)))


## 结算掉落的背包入口：与剧情同一条规则；背包满只告警，不把事件推进边界（原生 `Param_ballFULL`）。
func _add_battle_drop(item_id: int, count: int) -> bool:
	return _story._inventory._add_inventory_item(item_id, count, false)


## `BattleSettlement.apply()` 再列一遍掉落时的回执：掉落已由 `apply_battle_drops` 入包，
## 这里只回答「已在包里」，既不重复写背包，也不重复推 fxt416 入手提示。
func _keep_granted_drop(_item_id: int, _count: int) -> bool:
	return true


## 出场的 10 个构造参数：物种、等级、成长、`brain_current`、觉醒值、觉醒档、被动号、被动等级、装备索引、占位。
## 原生建球只走 `Ball_stdSet` → `Item_stdSet` → `Item_datBasic`，
## 那里按 `物种号 % 1000` 查 `item_mon` 组（`0x843D8` 的 `v6 = … % 1000`，所以 `物种 + 1000` 的觉醒形态
## 落回同一组），唯一的失败是查不到记录；`Ball_stdAdd` 入包也只按 `% 1000` 记图鉴、不看物种种类
## （`MonsterDefinition.kind` 只参与被动 0／1、31／32、37／38 的选取，见 `battle.gd` 顶部）。
## 所以这里**不按 `kind` 挡人**：出货的 24 场脚本战斗里 13 场拿 `kind = 1` 的物种当敌人。
func _constructor_valid(catalog: GameplayData, args: Array) -> bool:
	if not _integer_array(args, 10):
		return false
	var species: MonsterDefinition = catalog.monster(int(args[0]))
	if species == null or not _integer_array(species.ability_inputs, 6) or \
			not _integer_array(species.attribute_inputs, 6):
		return false
	if args[7] > 0:
		var passive: PassiveDefinition = catalog.passive(int(args[6]))
		if passive == null or passive.effect < 0 or passive.effect >= 66:
			return false
	if args[8] >= 0:
		var item: ItemDefinition = catalog.item(2000 + int(args[8]))
		if item == null or item.detail_slots.size() < 14:
			return false
	return true


func _start_battle(id: int) -> bool:
	var table_error := Battle.drop_table_error()
	if not table_error.is_empty():
		push_error(table_error)
		return false
	var catalog: GameplayData = _story._gameplay()
	if catalog == null:
		return false
	var config: ScriptBattleDefinition = catalog.script_battle(id)
	if config == null or config.constructors.size() != 3:
		push_error("缺少原脚本战斗配置 %d" % id)
		return false
	var records: Array = _story._events._records(_story.progress["eventId"])
	if records.is_empty():
		return false
	if _story.progress["cursor"] + 1 >= records.size():
		var successor: int = _story.progress["eventId"] + 1
		if _story._has_event(successor) and _story._events._records(successor).is_empty():
			return false
	_story._battle_order = SaveData.party_order(_story.progress).duplicate()
	if _story._battle_order.size() != 3:
		push_error("原脚本战斗 %d 需要三名出战队员；当前队伍不足" % id)
		return false
	var args_list: Array = []
	for row: PackedInt32Array in config.constructors:
		args_list.append(Array(row))
	for index: int in _story._battle_order:
		var member: Dictionary = _story.progress["monsters"][index]
		var args: Array = member["nativeArguments"]
		args_list.append([args[0], args[1], -1, 0, 0, args[2], 0, 0, args[3], -1])
	for args: Variant in args_list:
		if not args is Array or not _constructor_valid(catalog, args):
			push_error("原脚本战斗 %d 构造输入损坏" % id)
			return false
	var balls: Array = []
	for index in range(6):
		# 对手侧没有记录，按 `Ball_stdSet` 掷一个；我方侧照抄记录里的性格，缺记录时同样掷一次。
		var nickname := MonsterTraits.NICKNAME_UNSPECIFIED if index < 3 else int(
			_story.progress["monsters"][_story._battle_order[index - 3]].get("nickname", MonsterTraits.NICKNAME_UNSPECIFIED))
		nickname = MonsterTraits.nickname_or_roll(nickname, _story._roll)
		var member_slots: Array = []
		if index >= 3:
			member_slots = _story.progress["monsters"][_story._battle_order[index - 3]].get("passiveSlots", [])
		var ball := Battle.make_ball(catalog, args_list[index], nickname, member_slots)
		if not BattleSpeciesTable.has(Battle.combat_species(int(ball["species"]))) or not \
				ball["passives"].all(func(_n: Variant) -> bool: return _n is int):
			push_error("原脚本战斗 %d 的物种 %d 缺少动作分段" % [id, int(ball["species"])])
			return false
		if index >= 3:
			var member: Dictionary = _story.progress["monsters"][_story._battle_order[index - 3]]
			for stat: String in ["hp", "sp"]:
				if member.has(stat):
					ball[stat] = mini(int(member[stat]), int(ball["max_" + stat]))
			ball["feel"] = int(member.get("feel", 0))
			ball["food"] = int(member.get("food", ItemEffect.FOOD_MAX))
		for effect in range(ball["passives"].size()):
			if ball["passives"][effect] != 0 and not Battle.SUPPORTED_PASSIVE_EFFECTS.has(effect):
				push_error("原脚本战斗 %d 的被动效果 %d 尚未还原" % [id, effect])
				return false
		balls.append(ball)
	for index in range(3):
		_story.progress["monsters"][_story._battle_order[index]]["nickname"] = balls[index + 3]["nickname"]
	_story.combat = Battle.new(balls.slice(0, 3), balls.slice(3, 6), _story._random)
	_story.combat.catalog = catalog
	_story._events._gate("battle")
	var battle_gate: Dictionary = _story._pending.duplicate()
	_story.progress["cursor"] += 1
	if _story.progress["cursor"] >= records.size() and not _story._events._next_event():
		return false
	# 链结束会清除事件等待，但原生已切换到战斗，必须保留战斗完成门。
	_story._pending = battle_gate
	_story.trace.append("Game6:Game_Guild_Battle_init(%d)→Game3(type4)" % id)
	_story._battle_returned = false
	_story._battle_effect = _story._emit("battle", {"scriptId": id})
	_story._pending["id"] = _story._battle_effect
	return true


## 战后触发器的数值：原生 `Battle_Win_mKeyPressed`／`Battle_Position_mRun` 读的
## `EvtData.step_kind` 在战斗确认时已经指向「战斗之后那个事件」的首记录——处理完战斗记录
## 就 `Evt_stdNEXT` 越过本事件末尾、INIT 后继事件；所以这里取 `eventId + 1` 的触发器，
## 不是当前这条含战斗记录的事件的触发器（事件 7／12／14… 的触发器是 5／1）。
## 战斗记录本来就是本事件最后一条时（事件 1 的序章战），`_start_battle` 已经 INIT 到后继，
## 此时当前事件的首记录就是战后触发器。
func _post_battle_trigger() -> int:
	if _story._step_index_idle:
		return Trigger.ALWAYS
	var event_id: int = int(_story.progress["eventId"])
	# 战斗记录本来就是本事件最后一条时，`_start_battle` 已经 `_next_event()` 把当前事件
	# 换成后继（cursor 回到 0）；这时战后触发器就是当前事件的首记录。
	if int(_story.progress["cursor"]) == 0:
		var current: Array = _story._events._records(event_id)
		if not current.is_empty() and current[0].get("opcode") is int:
			return int(current[0]["opcode"])
	var successor := event_id + 1
	if not _story._has_event(successor):
		return -1
	var next: Array = _story._events._records(successor)
	if next.is_empty() or not next[0].get("opcode") is int:
		return -1
	return int(next[0]["opcode"])


## The scene runs the emitted combat model; outcomes are never supplied/invented
## by the caller. Only BattleModel's terminal result can release this gate.
## `settlement` 是胜利时战斗视图算好的 `BattleSettlement`（原生状态 26 `Battle_Win_SetResult`）：
## 由它发经验、金币与掉落，故事层只负责写回进度并继续事件。
## 败北按战后触发器的 opcode（原生 `EvtData.step_kind`，见 `pump` 的说明）分两支：
## 8 → 队伍回满并继续剧情，其余 → `game-over`（`Game_out()` 回标题）。
func complete_battle(id: int, settlement: RefCounted = null) -> bool:
	if _story._disposed or false or _story._pending.get("kind") != "battle" or \
			id != _story._battle_effect or _story.combat == null or _story.combat.result == null:
		return false
	if _story.combat.result == "won":
		if settlement is BattleSettlementModel and not settlement.configuration_error.is_empty():
			push_error(settlement.configuration_error)
			return false
		if settlement == null:
			var table_error := Battle.drop_table_error()
			if not table_error.is_empty():
				push_error(table_error)
				return false
	var party: Array = _story.combat.balls.slice(3, 6)
	for index in range(3):
		var member: Dictionary = _story.progress["monsters"][_story._battle_order[index]]
		member["hp"] = party[index]["hp"]
		member["sp"] = party[index]["sp"]
		# 战斗里吃食物改的是球记录上的 `feel_value`／`food_value`（原生 `Ball_stdFeel`／`Ball_stdFood`）。
		member["feel"] = party[index].get("feel", 0)
		member["food"] = party[index].get("food", ItemEffect.FOOD_MAX)
		# 心情到顶时 `Ball_stdFeel` 直接改记录本身：物种号 +1000（记录的 `species`
		# 仍存基础号）与标准被动槽 2–5。本工程用 `nativeArguments[2]` 的觉醒档表达，
		# 战斗球把它放在 `native_arguments[5]`。
		var party_args: Variant = party[index].get("native_arguments")
		if party_args is Array and party_args.size() > 5 and member.get("nativeArguments") is Array:
			member["nativeArguments"][2] = int(party_args[5])
	var trigger := _post_battle_trigger()
	if false:
		return false
	if _story.combat.result == "won":
		var grant: RefCounted = settlement
		if grant == null:
			# 没有战斗视图（例如直接驱动模型）时按同一套原生规则结算，不另造奖励。
			grant = BattleSettlementModel.new(_story.combat, _story.progress, _story._gameplay(), _story._random)
		apply_battle_settlement(grant)
		# 原生 `Battle_Win_mKeyPressed` 的子状态 2：只有 `EvtData.step_kind ∈ {7, 8}`（战斗之后那个
		# 事件的触发器是 7／8）才把「已打回来」标志置 1，其余触发器直接
		# `EFC_mainSetNEXT(GAME_STATE_FIELD, 1)` 回地图、不置标志。
		_story._battle_returned = trigger in [Trigger.BATTLE_RETURNED, Trigger.BATTLE_RETURNED_ALT]
		# 回到野外画布就是原生 `FieldCanvas_load`：阵亡的队员以 1 HP 复活。
		_story._party.restore_downed_monsters()
		_story.trace.append("Battle_Win:结算经验/金币/掉落→Evt_stdNEXT")
		_story._events._finish_pending()
		return true
	if _story.combat.result == "lost" and trigger == Trigger.BATTLE_RETURNED_ALT:
		# 原生 `Battle_Position_mRun` 末尾：只有 `EvtData.step_kind == 8` 才
		# `Param_ballFULL(0)` ＋ 置标志，也就是这一场允许打输（队伍回满后剧情继续）。
		for index in range(3):
			_story.progress["monsters"][_story._battle_order[index]]["hp"] = party[index]["max_hp"]
			_story.progress["monsters"][_story._battle_order[index]]["sp"] = party[index]["max_sp"]
		_story._party.restore_downed_monsters()
		_story.trace.append("Battle_Position:全队HP=0→Param_ballFULL(0)→evt trigger8 flag")
		_story._battle_returned = true
		_story._events._finish_pending()
		return true
	# 其余触发器（含 7「必须打赢」与 0–6、9）走状态 28 DIE，确认后 `Game_out()` 回标题：
	# 不返回地图、不结算、不置标志。存档文件没有被写过，读档即可回到战前。
	_story._pending = {}
	_story._battle_returned = false
	_story.trace.append("Battle_Die:Game_out→标题")
	_story._emit("game-over", {"detail": "原事件战败北（战后触发器 %d）" % trigger})
	return true
