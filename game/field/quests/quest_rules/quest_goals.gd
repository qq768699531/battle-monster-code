class_name QuestGoals
extends RefCounted
const SaveData = preload("res://game/save/save_data/save_data.gd")
## `Qst_stdCHECK`／`Menu_Quest_DrawDetail` 的清点：菜单、接取前预览与在册详情共用规则，
## `goal_kind` 只决定数值来源，不决定是否显示目标；目标是否存在由原文第 2 段决定。
##   • 精灵：`Ball_bagFindCount(goal_target, 0)` —— 精灵袋里同一物种的个体数，`a2 == 0` 时排除上阵成员。
##   • 素材：`Item_fndCount(IK_METERIAL, goal_target)` —— 素材袋里该道具的持有量。

static func count(progress: Dictionary, goal: Dictionary, accumulated: int) -> int:
	match int(goal["goal_kind"]):
		QuestTable.GOAL_PROGRESS:
			return accumulated
		QuestTable.GOAL_MONSTER:
			return bag_monster_count(progress, int(goal["goal_target"]))
		QuestTable.GOAL_MATERIAL:
			return material_count(progress, int(goal["goal_target"]))
	push_error("QuestGoals: 未知的目标类型 %s" % goal["goal_kind"])
	return 0


## 存档中的 `nativeArguments[0]` 是完整物种号；觉醒状态单独记录。
static func bag_monster_count(progress: Dictionary, species: int) -> int:
	var monsters: Array = SaveData.monsters(progress)
	var party: Array = SaveData.party_order(progress)
	var count := 0
	for index in monsters.size():
		if party.has(index):
			continue
		var args: Array = monsters[index]["nativeArguments"]
		if int(args[0]) == species:
			count += 1
	return count


static func material_count(progress: Dictionary, target: int) -> int:
	var inventory: Dictionary = progress["inventory"]
	var count := 0
	for key: Variant in inventory:
		var key_text := str(key)
		var item_id := int(key_text)
		if ItemKind.kind_of(item_id) != ItemKind.Kind.MATERIAL or \
				ItemKind.index_of(item_id) != target:
			continue
		count += int(inventory[key])
	return count
