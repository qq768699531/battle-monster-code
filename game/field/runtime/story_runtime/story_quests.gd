extends "res://game/field/runtime/story_runtime/story_rules.gd"

## 任务槽：推进计数、清点触发、奖励入账、槽视图。
## 槽数据是 `progress["quests"]`（原生 `ParamData.quests`），视图句柄见 `quest_log()`；
## 推进由背包／战斗／事件三条路径共同触发，最终都汇到 `_advance_quest_goals()`。

var _story

func _init(story: Object) -> void:
	_story = story


## 断开对宿主的反向引用：宿主与模块互相持有，RefCounted 的环不会被回收，
## 宿主 `dispose()` 时逐个调它。
func release() -> void:
	_story = null


## `Qst_stdCHECK@0x94004` 的推进：按槽里记录的 `goal_kind` 取数量，命中的槽各推一对进度提示。
## 提示文本由 `field_runtime` 按 `fromEvent` 选文本源（槽 = `qst/qstlist.fxt`，事件 = `evt/evtlist.fxt`）。
func _advance_quest_goals(goal_kind: int, target: int, amount: int, from_event := false) -> void:
	for report: Dictionary in quest_log().advance(goal_kind, target, amount):
		_story._emit("quest-progress", {"questId": int(report["quest"]),
			"count": int(report["count"]), "fromEvent": from_event})


## 原生 `Item_stdAddEx@0x85BE4:77` → `Qst_stdCHECK(2, 道具号)`：只有素材（第 3 组）会命中，
## 清点数就是素材袋里的持有量。
func _check_material_quest(item_id: int) -> void:
	if ItemKind.kind_of(item_id) != ItemKind.Kind.MATERIAL:
		return
	var index := ItemKind.index_of(item_id)
	_advance_quest_goals(QuestTable.GOAL_MATERIAL, index,
		QuestGoals.material_count(_story.progress, index))


## 原生 `Ball_stdAddEx@0x85310:35` → `Qst_stdCHECK(1, 定义号)`：精灵袋里同一物种的个体数
## （排除上阵成员，`Ball_bagFindCount(a2 = 0)`）。
func _check_monster_quest(species: int) -> void:
	_advance_quest_goals(QuestTable.GOAL_MONSTER, species % ItemKind.ID_SCALE,
		QuestGoals.bag_monster_count(_story.progress, species))


## 原生 `Evt_stdCHECK@0x7E3C4:8-28`：只在事件停在首步、触发条件就是「持有物品达到数量」
## 且物品号一致时推那一对提示；进度同样夹到条件数量。
func _check_event_item_quest(item_id: int) -> void:
	if int(_story.progress["cursor"]) != 0 or int(_story.progress["quest"]) < 0:
		return
	var records: Array = _story._events._records(int(_story.progress["eventId"]))
	if records.is_empty():
		return
	var trigger: Dictionary = records[0]
	var params: Array = trigger.get("params", [])
	if int(trigger["opcode"]) != Trigger.ITEM_COUNT or params.size() < 2 or \
			int(params[0]) != item_id:
		return
	var required := int(params[1])
	_story._emit("quest-progress", {"questId": int(_story.progress["quest"]),
		"count": mini(_story._events._item_count(item_id), required), "fromEvent": true})


## 原生 `Qst_chtKeyPress@0x943A0:72-80`：接取后按任务自己的 `goal_kind` 现场清点一次，
## 已有数量立刻以 `[N/M]` 提示出来（1 → 精灵袋，2 → 素材袋）。
func refresh_quest_goal(quest_id: int) -> void:
	var goal := quest_log().goal_of(quest_id)
	if goal.is_empty():
		return
	var target := int(goal["target"])
	match int(goal["kind"]):
		QuestTable.GOAL_MONSTER:
			_check_monster_quest(target)
		QuestTable.GOAL_MATERIAL:
			_advance_quest_goals(QuestTable.GOAL_MATERIAL, target,
				QuestGoals.material_count(_story.progress, target))


## 任务奖励入账（`Field_Quest_Complete_SetResult` 的副作用）。`model` 是
## `scripts/field/quest_reward.gd` 的 `QuestReward`：金钱、主角与队员的等级／经验、属性进度由模型的
## `apply()` 按战斗结算同一套阈值写回；道具走本文件唯一的背包规则（`_add_inventory_item`）。
## 返回 `{"items": 已入包道具号, "full": 背包满未入包的道具号}`。
func grant_quest_reward(model: RefCounted) -> Dictionary:
	if _story.progress.is_empty():
		return {"items": [], "full": []}
	var was_applied := bool(model.get("applied"))
	var report: Dictionary = model.apply(_story.progress, _story._gameplay())
	for item: Dictionary in model.items:
		var id := int(item.get("id", 0))
		var count := int(item.get("count", 0))
		if id > 0 and count > 0 and _story._inventory._add_inventory_item(id, count, false):
			report.items.append(id)
		else:
			report.full.append(id)
	if not was_applied and bool(model.get("applied")):
		_story._inventory._present_gain_messages(int(model.get("experience")), int(model.get("money")))
	return report


## 任务槽视图：返回的是包在 `progress["quests"]` 同一份字典上的句柄，
## 改槽（接取／推进／完成）即写进存档状态，`save_store` 落盘自然带走。
func quest_log() -> QuestLog:
	if not _story.progress.has("quests") or not QuestLogModel.validate(_story.progress["quests"]):
		_story.progress["quests"] = QuestLogModel.empty_dict()
	return QuestLogModel.new(_story.progress["quests"])
