extends "res://game/field/runtime/story_runtime/story_rules.gd"

## 背包与商店：入包／删包（含堆叠与上限）、买卖、旅店、宝箱、采集、捕获。
## 入口统一走 `_add_inventory_item()`：入库 → 任务清点 → 获得提示；事件与战斗共用同一条规则，
## `blocking=false` 的调用（开宝箱）只告警、不推进事件。

var _story

func _init(story: Object) -> void:
	_story = story


## 断开对宿主的反向引用：宿主与模块互相持有，RefCounted 的环不会被回收，
## 宿主 `dispose()` 时逐个调它。
func release() -> void:
	_story = null


func _add_inventory_item(item_id: int, quantity: int, blocking := true, announce := true) -> bool:
	if item_id < 0 or quantity <= 0:
		_inventory_block("原添加物品指令参数未确认", blocking)
		return false
	var type := ItemKind.kind_of(item_id)
	if ItemInventoryRules.is_pseudo(type):
		match type:
			# 原生 `Item_stdAdd` 组 26 → `Param_moneySET(数量)`：直接加 `parameter.moneyBalance`，
			# 不入任何背包、不登记图鉴。事件 2 初始包的 `Op.ADD_ITEM(26000, 2000)` 就是 2000 块钱。
			ItemInventoryRules.Pseudo.MONEY:
				_story.progress["parameter"]["moneyBalance"] = mini(MONEY_MAX,
					int(_story.progress["parameter"].get("moneyBalance", 0)) + quantity)
			# 原生 `Item_stdAdd:93` 的组 25 → `Param_expSET(6u, 数量)`：数量直接加进主角
			# `player_progress`（余数 `development.experience`、等级 `parameter.level`），
			# 每升一级 `ability_points += 3`（＝ `development.points`）。
			ItemInventoryRules.Pseudo.EXPERIENCE:
				ExperienceProgress.add_hero_experience(_story.progress["parameter"], quantity)
			_:
				# 组 23／24：原生 `LABEL_58` 只把记录清零后返回成功，不入包也不报错。
				pass
		# 原生 `Item_stdAddEx@0x85BE4:47-59`：组 23–26 入账后一律由 `Item_datBasic` 填好的
		# detail_text（组 23／25「经验值」、组 24／26「金币」）与数量套 `JC_fxt2Return(415)`，
		# 最后 `Game_infoInit(0xFFFFFFFF, s)` 推一条**无图标**的入手提示。
		if announce:
			_story._emit("item-obtained", {"itemId": item_id, "count": quantity, "iconFrame": -1})
		return true
	var index := ItemKind.index_of(item_id)
	var catalog: GameplayData = _story._gameplay()
	if catalog == null or (blocking and false):
		return false
	var record: ItemDefinition = catalog.item(item_id)
	if record == null or record.type != type or record.index != index:
		_inventory_block("原物品目录缺少 %d:%d" % [type, index], blocking)
		return false
	var bag := _item_bag(type, index)
	if bag < 0:
		_inventory_block("原物品类型 %d 没有可用背包" % type, blocking)
		return false

	var inventory: Dictionary = _story.progress["inventory"]
	var existing_key := ""
	for key: Variant in inventory:
		if _canonical_numeric_key(str(key)) == str(item_id):
			if not existing_key.is_empty():
				_inventory_block("原物品背包存在重复数值键", blocking)
				return false
			existing_key = str(key)
	var previous: int = inventory[existing_key] if not existing_key.is_empty() else 0
	if previous + quantity > 65535:
		_inventory_block("原物品数量超出可保存范围", blocking)
		return false
	var occupied := 0
	for key: Variant in inventory:
		if str(key) == existing_key:
			continue
		var numeric_key := _canonical_numeric_key(str(key))
		if numeric_key.length() > 9:
			_inventory_block("原物品背包键无法判定容量分类", blocking)
			return false
		var existing_id := int(numeric_key)
		var existing_type := ItemKind.kind_of(existing_id)
		var existing_index := ItemKind.index_of(existing_id)
		if _item_bag(existing_type, existing_index) == bag:
			occupied += _stack_slots(int(inventory[key]),
				_item_max_stack(existing_type, existing_index))
	var final_slots := occupied + _stack_slots(previous + quantity,
		_item_max_stack(type, index))
	if final_slots > SaveData.item_capacity(_story.progress, bag):
		_inventory_block("原物品包已满（分类 %d）" % bag, blocking)
		return false
	if existing_key.is_empty():
		existing_key = str(item_id)
	inventory[existing_key] = previous + quantity
	Book.discover_item(_story.progress, item_id)
	# 原生 `Item_stdAddEx@0x85BE4:73-76`：普通道具真正进袋的分支推一条
	# `Game_infoInit(kind_specific_85_bits, fxt416)`，图标帧就是道具记录第 133 字节
	# （`ItemDefinition.icon`，`common/ui_item` 的帧号）。伪道具走 fxt415（无图标），不在此列。
	if announce:
		_story._emit("item-obtained", {"itemId": item_id, "count": quantity, "iconFrame": record.icon})
	# 原生 `Item_stdAddEx@0x85BE4:77-78`：入袋后先 `Qst_stdCHECK(2, 道具号)`（素材袋清点），
	# 再 `Evt_stdCHECK(3, 道具号)`（当前事件步的「持有数量」条件）。
	_story._quests._check_material_quest(item_id)
	_story._quests._check_event_item_quest(item_id)
	return true


## 原生 `Battle_Win_SetResult:586-590` 与 `Field_Quest_Complete_SetResult:72-75`：
## 经验与金币各用组 23／24 伪道具推一条 fxt415「获得经验值／金币 N」。
## 组 23／24 在 `Item_stdAdd` 里只清记录、不改进度，所以数值只取已经写回的那一份。
func _present_gain_messages(experience_gain: int, money_gain: int) -> void:
	if experience_gain > 0:
		_add_inventory_item(ItemKind.id_of(ItemInventoryRules.Pseudo.GROUP_23, 0), experience_gain, false)
	if money_gain > 0:
		_add_inventory_item(ItemKind.id_of(ItemInventoryRules.Pseudo.GROUP_24, 0), money_gain, false)


## `blocking` 为 false 的调用（如开宝箱）只报告失败，不把事件执行器推进边界。
func _inventory_block(message: String, _blocking: bool) -> void:
	push_warning(message)


func _delete_inventory_item(item_id: int, quantity: int) -> bool:
	if item_id < 0 or quantity <= 0:
		push_error("原删除物品指令参数未确认")
		return false
	var type := ItemKind.kind_of(item_id)
	var index := ItemKind.index_of(item_id)
	var catalog: GameplayData = _story._gameplay()
	if catalog == null or false:
		return false
	var record: ItemDefinition = catalog.item(item_id)
	if record == null or record.type != type or record.index != index:
		push_error("原物品目录缺少 %d:%d" % [type, index])
		return false
	if _item_bag(type, index) < 0:
		push_error("原物品类型 %d 没有可用背包" % type)
		return false

	var inventory: Dictionary = _story.progress["inventory"]
	var existing_key := ""
	for key: Variant in inventory:
		if _canonical_numeric_key(str(key)) == str(item_id):
			if not existing_key.is_empty():
				push_error("原物品背包存在重复数值键")
				return false
			existing_key = str(key)
	var held := 0 if existing_key.is_empty() else int(inventory[existing_key])
	# 扣除量以事件记录写的为准（原生 `Evt_stdPROC` 的 case 0x12 第二参数）。
	# 原生没有告警／日志：`Item_stdDel@0x83D94:15-28` 请求量大于持有量时清零这一格、把差额当返回值。
	var removed := mini(held, quantity)
	if removed <= 0:
		return true
	var remaining := held - removed
	if remaining == 0:
		inventory.erase(existing_key)
	else:
		inventory[existing_key] = remaining
	return true


## 原生 `Field_Item_Buy_mKeyPressed`：钱够就 `Item_stdAddEx` 入包再 `Param_moneySET(-总价)`。
## 返回空串表示成功，否则是给页面显示的拒绝原因。
func buy_item(item_id: int, quantity: int) -> String:
	if _story.progress.is_empty() or false:
		return "存档尚未载入或流程被拦住"
	var catalog: GameplayData = _story._gameplay()
	if catalog == null:
		return "原道具目录未载入"
	var total := shop_buy_price(catalog.item(item_id), quantity)
	if total <= 0:
		return "原物品目录缺少 %d 的购买价" % item_id
	var money: int = int(_story.progress["parameter"].get("moneyBalance", 0))
	if money < total:
		return "金币不足"
	if not _add_inventory_item(item_id, quantity, true, false):
		return "背包放不下这些道具"
	_story.progress["parameter"]["moneyBalance"] = money - total
	return ""


## 原生 `Field_Item_Sell_mKeyPressed`：有货就扣货再 `Param_moneySET(+总价)`。
func sell_item(item_id: int, quantity: int) -> String:
	if _story.progress.is_empty() or false:
		return "存档尚未载入或流程被拦住"
	var catalog: GameplayData = _story._gameplay()
	if catalog == null:
		return "原道具目录未载入"
	var total := shop_sell_price(catalog.item(item_id), quantity)
	if total <= 0:
		return "原物品目录缺少 %d 的出手价" % item_id
	if not consume_item(item_id, quantity):
		return "背包里没有这么多"
	_story.progress["parameter"]["moneyBalance"] = mini(MONEY_MAX,
		int(_story.progress["parameter"].get("moneyBalance", 0)) + total)
	return ""


## 原生 `Field_Inn_mKeyPressed`：钱 **> 49** 时扣 50 并把三名出战队员的 HP／SP 回满
## （`Ball_stdHP／Ball_stdSP(ball, 0, 100)`），钱不够就什么都不做。
func inn_rest() -> String:
	if _story.progress.is_empty() or false:
		return "存档尚未载入或流程被拦住"
	var money: int = int(_story.progress["parameter"].get("moneyBalance", 0))
	if money < INN_COST:
		return "金币不足，无法住宿"
	if not _story._party._heal_party(100, 100):
		return "无法恢复队伍"
	_story.progress["parameter"]["moneyBalance"] = money - INN_COST
	return ""


## 战斗内消耗道具（原生 `Battle_Capture_Action_IsCapture` 里的 `Item_stdDel(item, 1, 1)`）。
## 与 `_delete_inventory_item` 的区别：战斗中的扣除失败不进事件边界，只返回 false。
func consume_item(item_id: int, quantity: int) -> bool:
	if item_id < 0 or quantity <= 0 or _story.progress.is_empty():
		return false
	var inventory: Variant = _story.progress.get("inventory", {})
	if not inventory is Dictionary:
		return false
	var existing_key := ""
	for key: Variant in inventory:
		if _canonical_numeric_key(str(key)) == str(item_id):
			existing_key = str(key)
			break
	if existing_key.is_empty() or not inventory[existing_key] is int or \
			int(inventory[existing_key]) < quantity:
		return false
	if int(inventory[existing_key]) == quantity:
		inventory.erase(existing_key)
	else:
		inventory[existing_key] = int(inventory[existing_key]) - quantity
	return true


## 原生 `Map_boxIsExist(map_id)`：该地图的宝箱是否还没开过（存档位为 0 才存在）。
func box_opened(map_id: int) -> bool:
	return _story.progress.get("openedBoxes", []).has(map_id)


## 原生 `Field_Box_mRun`（相位 4→6）：先把该地图的宝箱记为已开
## （`Map_boxSetExist(map_id, 0)` 置位），再 `Battle_Drop_BOX` 抽一件道具入包。
## 包满或目录里没有该道具时原生只显示 msg.fxt:94，宝箱同样算开过。
## `Battle_Drop_BOX` 从室内／室外内容表等概率抽取一项，再写已开启标记。
func open_box(map_id: int, interior: bool) -> Dictionary:
	if _story._disposed or _story.progress.is_empty():
		return {"ok": false, "error": "存档尚未载入"}
	if box_opened(map_id):
		return {"ok": false, "error": "该地图的宝箱已经开过"}
	var drop := draw_box_drop(interior)
	if not drop.get("ok", false):
		return drop
	return apply_box_drop(map_id, drop.item)


func draw_box_drop(interior: bool) -> Dictionary:
	if _story._provider == null or not _story._provider.has_method("load_box_drops"):
		push_error("资源接口缺少 load_box_drops")
		return {"ok": false, "error": "资源接口缺少 load_box_drops"}
	var tables := _story._provider.load_box_drops() as BoxDropTables
	if tables == null:
		push_error("宝箱奖励表未配置或类型无效")
		return {"ok": false, "error": "宝箱奖励表未配置或类型无效"}
	var table_error := tables.validation_error()
	if not table_error.is_empty():
		push_error(table_error)
		return {"ok": false, "error": table_error}
	var table: Array = tables.interior if interior else tables.outdoor
	var row: Array = table[_story._roll(table.size())]
	return {"ok": true, "item": {"id": int(row[0]), "count": int(row[1])}}


func apply_box_drop(map_id: int, drop: Dictionary) -> Dictionary:
	if _story._disposed or _story.progress.is_empty():
		return {"ok": false, "error": "存档尚未载入"}
	if box_opened(map_id):
		return {"ok": false, "error": "该地图的宝箱已经开过"}
	if not drop.get("id") is int or int(drop.id) < 0 or not drop.get("count") is int or \
			int(drop.count) <= 0:
		return {"ok": false, "error": "宝箱奖励无效"}
	var boxes: Array = _story.progress.get("openedBoxes", [])
	boxes.append(map_id)
	boxes.sort()
	_story.progress["openedBoxes"] = boxes
	return {"ok": true, "item": drop,
		"added": _add_inventory_item(int(drop.id), int(drop.count), false)}


## 通用采集入口（本工程新增）：把材料入包并推入手提示。
## `blocking=false`：包满只告警，不把事件执行器推进边界（与开宝箱同一条口径）。
func gather_item(item_id: int, quantity: int) -> Dictionary:
	if _story._disposed or _story.progress.is_empty():
		return {"ok": false, "error": "存档尚未载入"}
	if item_id <= 0 or quantity <= 0:
		return {"ok": false, "error": "采集参数非法"}
	if not _add_inventory_item(item_id, quantity, false):
		return {"ok": false, "error": "道具入包失败（背包可能已满）"}
	return {"ok": true, "id": item_id, "count": quantity}


## NET 商店的一单购买（原生 `Menu_Network_mKeyPressed` 组 1 的 −5 → `Game_Cash_*`）：
## 原生付款走 `JB_sysPurchase` 的应用内付费，本工程没有可接的渠道，确认后按成功处理。
## 入包走与其它入手同一条 `_add_inventory_item`，所以效果流照常推 `item-obtained`（fxt 415），
## 野外会照标准入手栈消息处理。返回空串表示成功，否则是给页面显示的拒绝原因。
func network_buy_item(item_id: int, quantity: int) -> String:
	if _story._disposed or _story.progress.is_empty() or false:
		return "存档尚未载入或流程被拦住"
	if not _add_inventory_item(item_id, quantity):
		return "背包放不下这些道具"
	return ""
