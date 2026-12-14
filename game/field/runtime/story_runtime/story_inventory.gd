extends "res://game/field/runtime/story_runtime/story_rules.gd"

## 背包与商店：入包／删包（含堆叠与上限）、买卖、旅店、宝箱、采集、捕获。
## 入口统一走 `_add_inventory_item()`：入库 → 获得提示 → 任务清点；事件与战斗共用同一条规则，
## 包满按业务失败处理；资源与数据错误直接报告。

signal full_changed(full: bool)

var _story
var _full: bool = false
var _full_initialized: bool = false

func _init(story: Object) -> void:
	_story = story


## 断开对宿主的反向引用：宿主与模块互相持有，RefCounted 的环不会被回收，
## 宿主 `dispose()` 时逐个调它。
func release() -> void:
	_story = null


## 仅在活背包提交后调用；缓存只用于去重，存档仍是唯一数据源。
func update_full() -> void:
	var full: bool = RewardGrant.any_item_bag_full(_story.progress)
	if _full_initialized and _full == full:
		return
	_full = full
	_full_initialized = true
	full_changed.emit(full)


func is_full() -> bool:
	return _full


func set_capacities(capacities: Array[int]) -> void:
	if capacities.size() != ItemInventoryRules.BAG_COUNT:
		push_error("物品袋容量数量无效")
		return
	for capacity: int in capacities:
		if capacity < 0:
			push_error("物品袋容量不能为负")
			return
	_story.progress["itemCapacity"] = capacities.duplicate()
	update_full()


func _add_inventory_item(item_id: int, quantity: int, continue_on_full: bool = false) -> bool:
	var status: int = _add_inventory_item_status(item_id, quantity)
	return status == RewardGrant.ItemStatus.SUCCESS or \
		(continue_on_full and status == RewardGrant.ItemStatus.FULL)


func _add_inventory_item_status(item_id: int, quantity: int) -> int:
	if item_id < 0 or quantity <= 0:
		push_error("原添加物品指令参数无效")
		return RewardGrant.ItemStatus.ERROR
	var type := ItemKind.kind_of(item_id)
	if ItemInventoryRules.is_pseudo(type):
		match type:
			# 原生 `Item_stdAdd` 组 26 → `Param_moneySET(数量)`：直接加 `parameter.moneyBalance`，
			# 不入任何背包、不登记图鉴。事件 2 初始包的 `Op.ADD_ITEM(26000, 2000)` 就是 2000 块钱。
			ItemInventoryRules.Pseudo.MONEY:
				RewardGrant.money(_story.progress, quantity, _story.notice_sink)
			# 原生 `Item_stdAdd:93` 的组 25 → `Param_expSET(6u, 数量)`：数量直接加进主角
			# `player_progress`（余数 `development.experience`、等级 `parameter.level`），
			# 每升一级 `ability_points += 3`（＝ `development.points`）。
			ItemInventoryRules.Pseudo.EXPERIENCE:
				RewardGrant.experience(_story.progress, quantity, _story.notice_sink)
			_:
				# 组 23／24：原生 `LABEL_58` 只把记录清零后返回成功，不入包也不报错。
				pass
		# 原生 `Item_stdAddEx@0x85BE4:47-59`：组 23–26 入账后一律由 `Item_datBasic` 填好的
		# detail_text（组 23／25「经验值」、组 24／26「金币」）与数量套 `JC_fxt2Return(415)`，
		# 最后 `Game_infoInit(0xFFFFFFFF, s)` 推一条**无图标**的入手提示。
		if type in [ItemInventoryRules.Pseudo.GROUP_23, ItemInventoryRules.Pseudo.GROUP_24]:
			RewardGrant.announce({"itemId": item_id, "count": quantity, "iconFrame": -1},
				_story.notice_sink)
		return RewardGrant.ItemStatus.SUCCESS
	var catalog: GameplayData = _story._gameplay()
	if catalog == null:
		return RewardGrant.ItemStatus.ERROR
	var result: Dictionary = RewardGrant.item_result(_story.progress, item_id, quantity,
		catalog.item(item_id), _story.notice_sink)
	if result.status != RewardGrant.ItemStatus.SUCCESS:
		if result.status == RewardGrant.ItemStatus.FULL:
			push_warning(result.message)
		else:
			push_error(result.message)
		return int(result.status)
	if type == ItemKind.Kind.GROUP_7 and ItemKind.index_of(item_id) == ItemEffect.AUTO_EXPERIENCE_INDEX:
		return RewardGrant.ItemStatus.SUCCESS
	update_full()
	# 原生 `Item_stdAddEx@0x85BE4:77-78`：入袋后先 `Qst_stdCHECK(2, 道具号)`（素材袋清点），
	# 再 `Evt_stdCHECK(3, 道具号)`（当前事件步的「持有数量」条件）。
	_story._quests._check_material_quest(item_id)
	_story._quests._check_event_item_quest(item_id)
	return RewardGrant.ItemStatus.SUCCESS


func _delete_inventory_item(item_id: int, quantity: int) -> bool:
	if item_id < 0 or quantity <= 0:
		push_error("原删除物品指令参数未确认")
		return false
	var type := ItemKind.kind_of(item_id)
	var index := ItemKind.index_of(item_id)
	var catalog: GameplayData = _story._gameplay()
	if catalog == null:
		return false
	var record: ItemDefinition = catalog.item(item_id)
	if record == null or record.type != type or record.index != index:
		push_error("原物品目录缺少 %d:%d" % [type, index])
		return false
	if ItemInventoryRules.bag_of(type, index) < 0:
		push_error("原物品类型 %d 没有可用背包" % type)
		return false

	var inventory: Dictionary = _story.progress["inventory"]
	var existing_key := ""
	for key: Variant in inventory:
		if ItemInventoryRules.canonical_numeric_key(str(key)) == str(item_id):
			if not existing_key.is_empty():
				push_error("原物品背包存在重复数值键")
				return false
			existing_key = str(key)
	var held := 0
	if not existing_key.is_empty():
		held = int(inventory[existing_key])
	# 请求量大于持有量时清零这一格，不阻断调用方。
	if held <= 0:
		return true
	var remaining := maxi(held - quantity, 0)
	if remaining == 0:
		inventory.erase(existing_key)
	else:
		inventory[existing_key] = remaining
	update_full()
	return true


## 原生 `Field_Item_Buy_mKeyPressed`：钱够就 `Item_stdAddEx` 入包再 `Param_moneySET(-总价)`。
## 返回空串表示成功，否则是给页面显示的拒绝原因。
func buy_item(item_id: int, quantity: int) -> String:
	if _story.progress.is_empty():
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
	if not _add_inventory_item(item_id, quantity):
		return "背包放不下这些道具"
	_story.progress["parameter"]["moneyBalance"] = money - total
	return ""


## 原生 `Field_Item_Sell_mKeyPressed`：有货就扣货再 `Param_moneySET(+总价)`。
func sell_item(item_id: int, quantity: int) -> String:
	if _story.progress.is_empty():
		return "存档尚未载入或流程被拦住"
	var catalog: GameplayData = _story._gameplay()
	if catalog == null:
		return "原道具目录未载入"
	var total := shop_sell_price(catalog.item(item_id), quantity)
	if total <= 0:
		return "原物品目录缺少 %d 的出手价" % item_id
	if not consume_item(item_id, quantity):
		return "背包里没有这么多"
	RewardGrant.money(_story.progress, total, _story.notice_sink)
	return ""


## 原生 `Field_Inn_mKeyPressed`：钱 **> 49** 时扣 50 并把三名出战队员的 HP／SP 回满
## （`Ball_stdHP／Ball_stdSP(ball, 0, 100)`），钱不够就什么都不做。
func inn_rest() -> String:
	if _story.progress.is_empty():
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
	var items: Dictionary[int, int] = {item_id: quantity}
	return consume_items(items)


## 多项扣除先在副本上完成，全部成功才提交并发出状态变化。
func consume_items(items: Dictionary[int, int]) -> bool:
	if _story.progress.is_empty():
		return false
	var current: Dictionary = _story.progress["inventory"]
	var candidate: Dictionary = current.duplicate(true)
	for item_id: int in items:
		if not _consume_from(candidate, item_id, items[item_id]):
			return false
	current.assign(candidate)
	update_full()
	return true


func _consume_from(inventory: Dictionary, item_id: int, quantity: int) -> bool:
	if item_id < 0 or quantity <= 0 or _story.progress.is_empty():
		return false
	var existing_key := ""
	for key: Variant in inventory:
		if ItemInventoryRules.canonical_numeric_key(str(key)) == str(item_id):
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
	var table: Array
	if interior:
		table = tables.interior
	else:
		table = tables.outdoor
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
		"added": _add_inventory_item(int(drop.id), int(drop.count))}


## 通用采集入口：把道具入包并推入手提示。
func gather_item(item_id: int, quantity: int) -> int:
	if _story._disposed or _story.progress.is_empty():
		push_error("采集失败：存档尚未载入")
		return RewardGrant.ItemStatus.ERROR
	if item_id <= 0 or quantity <= 0:
		push_error("采集失败：采集参数非法")
		return RewardGrant.ItemStatus.ERROR
	return _add_inventory_item_status(item_id, quantity)


## NET 商店的一单购买（原生 `Menu_Network_mKeyPressed` 组 1 的 −5 → `Game_Cash_*`）：
## 原生付款走 `JB_sysPurchase` 的应用内付费，本工程没有可接的渠道，确认后按成功处理。
## 入手走与其它来源同一条 `_add_inventory_item`，绿色补充剂直接激活永久权益，
## 野外会照标准入手栈消息处理。返回空串表示成功，否则是给页面显示的拒绝原因。
func network_buy_item(item_id: int, quantity: int) -> int:
	if _story._disposed or _story.progress.is_empty():
		push_error("NET 购买时存档尚未载入")
		return RewardGrant.ItemStatus.ERROR
	return _add_inventory_item_status(item_id, quantity)
