extends "res://game/field/runtime/story_runtime/story_defs.gd"

const IslandRulesConfig = preload("res://game/field/runtime/story_runtime/island_rules/island_rules.gd")
const ItemInventoryRules = preload("res://game/inventory/item_inventory_rules/item_inventory_rules.gd")
const MarketTransaction = preload("res://game/save/market_transaction/market_transaction.gd")
const IslandBoxTransaction = preload("res://game/save/island_box_transaction/island_box_transaction.gd")
const IslandProgressTransaction = preload("res://game/save/island_progress_transaction/island_progress_transaction.gd")
const BattleTransaction = preload("res://game/save/battle_transaction/battle_transaction.gd")
const BattleChallenge = preload("res://game/save/battle_challenge/battle_challenge.gd")
const MailTransaction = preload("res://game/save/mail_transaction/mail_transaction.gd")
const IslandId = preload("res://game/prime/network/island_id/island_id.gd")
const MAX_INVENTORY_ID := "9223372036854775807"

## 存档结构与纯规则：静态函数不写宿主状态；未知岛参数只从资源目录注入的规则资源读取。
## 上游是 `story_defs.gd`（常量、枚举、模型 preload）；宿主 `StoryRuntime` 继承本类，
## 因此外部既有的 `StoryRuntime.initial_progress()／validate_progress()／shop_buy_price()` 调用点不变。
## 进度表字段口径见各函数注释；改字段必须同时改 `validate_progress`。

## 流派候选物种由内容资源目录提供，返回副本供事件和页面安全消费。
static func mastery_species_choices() -> Array[int]:
	return AssetCatalog.mastery_species_choices()


## 公会码的唯一读点：新档／新存档读 `guildCode`，老存档回落 `parameter.rank`，都缺时取
## 原生初值 99（`Param_stdInit` 的 `0x63`）。越界值原样返回，是否损坏由
## `validate_progress()` 判定；公会档位的分档规则见 `MenuModel.guild_grade()`。
static func guild_code(progress: Dictionary) -> int:
	var value: Variant = progress.get(GUILD_CODE_KEY)
	if value is int:
		return value
	var parameter: Variant = progress.get("parameter")
	if parameter is Dictionary and parameter.get("rank") is int:
		return parameter.rank
	return GUILD_CODE_INITIAL


## 主角流派的唯一读点：新存档读 `preferredMastery`；还没走过 `initialize()` 的旧存档回落
## `parameter.trait`（启动页的存档预览直接读盘上原样的字典，旧键此时尚未迁移）。两个键都缺时
## 返回 -1——原生没有这一态，显示方按「没有图标」处理。
static func preferred_mastery(progress: Dictionary) -> int:
	var parameter: Variant = progress.get("parameter")
	if not parameter is Dictionary:
		return -1
	for key: String in [PREFERRED_MASTERY_KEY, LEGACY_TRAIT_KEY]:
		var value: Variant = parameter.get(key)
		if value is int and value >= 0 and value < MonsterAttribute.COUNT:
			return value
	return -1


static func initial_development() -> Dictionary:
	return {"experience": 0, "growth": [1, 1, 1, 1, 1, 1],
		"points": 0, "allocated": [0, 0, 0],
		"masteryExperience": MonsterAttribute.zero_points()}


static func generate_network_id() -> String:
	return IslandId.generate()


## 原生 `Param_stdSET@0x76B5C`：把「标准进度点数」按每级 `20 × level` 累计折算成等级进度
## （等级／本级剩余点数／下一级阈值）。满 99000 点后原生写死成 99 级、1980／1980。
## 未知岛信息卡的 LEVEL 与 EXP 都取这一处（原生同一函数），不要再在页面里累加一遍。
static func standard_progress(points: int) -> Dictionary:
	var remaining := points
	var level := 1
	while remaining >= level * STANDARD_PROGRESS_LEVEL_COST:
		remaining -= level * STANDARD_PROGRESS_LEVEL_COST
		level += 1
	if level > MonsterAttribute.LEVEL_MAX:
		return {"level": MonsterAttribute.LEVEL_MAX,
			"point_remainder": STANDARD_PROGRESS_MAX_REMAINDER,
			"next_level_threshold": STANDARD_PROGRESS_MAX_REMAINDER}
	return {"level": level, "point_remainder": remaining,
		"next_level_threshold": level * STANDARD_PROGRESS_LEVEL_COST}


static func initial_progress(slot: int, preferred_mastery: int = -1) -> Dictionary:
	if slot not in [0, 1] or preferred_mastery < -1 or \
			preferred_mastery >= MonsterAttribute.COUNT:
		return {}
	var actor := _new_actor(0, 8, 8)
	var mastery := preferred_mastery
	if mastery == -1:
		mastery = randi_range(0, MonsterAttribute.COUNT - 1)
	return {
		"schema": "battlemonster.native-chain", "version": 1, "slot": slot,
		"mapId": 0, "player": {"x": 8, "y": 8},
		"actors": [actor], "eventId": 0, "cursor": 0,
		"quest": 0, "questProgress": 0, MUSIC_TRACK_KEY: 0, "warpEnabled": {}, "warpPassed": {},
		"parameter": {"identity": 0, "level": 1, "moneyBalance": 0,
			"standardProgressPoints": 0,
			EXP_BONUS_KEY: 0,
			PREFERRED_MASTERY_KEY: mastery,
			"development": initial_development(),
			"warp_saved_map_id": WARP_SAVED_MAP_INITIAL,
			"warp_saved_tile_x": WARP_SAVED_TILE_INITIAL,
			"warp_saved_tile_y": WARP_SAVED_TILE_INITIAL},
		"itemCapacity": SaveData.initial_item_capacities(),
		"monsterCapacity": SaveData.INITIAL_MONSTER_CAPACITY,
		"inventory": {}, "monsters": [], "extraNpcs": [], "eventObjects": [], "moveRects": [],
		"camera": null,
		"book": {Book.BOOK_MONSTERS: [], Book.BOOK_SKILLS: []},
		"quests": QuestLogModel.empty_dict(),
		"openedBoxes": [],
		"islandDay": 0,
		"islandStock": {},
		"guildCode": GUILD_CODE_INITIAL,
		"playedTimeMs": 0,
	}


static func save_summary(slot: int, progress: Dictionary) -> Dictionary:
	return {
		"slot": slot,
		"mapId": progress["mapId"],
		"quest": progress["quest"],
		"eventId": progress["eventId"],
		"level": progress["parameter"]["level"],
	}


## 经验加成窗口的剩余毫秒（`standard_progress + 7`）：`<= 0`（未生效或老存档缺键）按 0。
static func exp_bonus_remaining(parameter: Variant) -> int:
	if not parameter is Dictionary:
		return 0
	var remaining: Variant = parameter.get(EXP_BONUS_KEY, 0)
	if remaining is int and remaining > 0:
		return int(remaining)
	return 0


## `Field_Quest_Complete_SetResult:40-41` 的加成：窗口内 `v2 += v2 / 5`（整数除法）。
## 战斗那一路走 `Battle_Win_SetResult:181` 的 `n20 = 20` 百分比，两处都是 +20%。
static func experience_with_bonus(parameter: Variant, base: int) -> int:
	if exp_bonus_remaining(parameter) <= 0:
		return base
	return base + base / EXP_BONUS_DIVISOR


static func normalize_integer_types(value: Variant) -> Variant:
	if value is Dictionary:
		var normalized: Dictionary = {}
		for key: Variant in value:
			normalized[key] = normalize_integer_types(value[key])
		return normalized
	if value is Array:
		var normalized: Array = []
		for entry: Variant in value:
			normalized.append(normalize_integer_types(entry))
		return normalized
	if value is float and is_finite(value) and floor(value) == value and \
			absf(value) <= 9007199254740991.0:
		return int(value)
	return value


## 多条记录并存时，按入口原有的提示优先级取第一条。挑战进度本身不是未决交易。
static func pending_transaction_key(progress: Dictionary) -> String:
	for key: String in [MarketTransaction.KEY, IslandBoxTransaction.KEY,
			BattleTransaction.KEY, MailTransaction.KEY]:
		if progress.has(key):
			return key
	return ""


## 旧账户迁移和新编号分配还要检查挑战进度，不能只按未决交易判断。
static func has_network_records(progress: Dictionary) -> bool:
	return progress.has(BattleChallenge.KEY) or not pending_transaction_key(progress).is_empty()


## 下载只接受完整进度，不导入其他存档的未决事务。用已核对的本地 ID 校验副本，
## 不修改回包；无效时返回 null，由入口报告并停止写盘。
static func downloaded_progress(save: Variant, slot: int, network_id: String) -> Variant:
	if not save is Dictionary or not save.get("data") is Dictionary:
		return null
	var progress: Dictionary = normalize_integer_types(save.data)
	progress["networkId"] = network_id
	if not pending_transaction_key(progress).is_empty() or not validate_progress(progress, slot):
		return null
	progress.erase("networkIdentities")
	return progress


static func _uint(value: Variant, maximum: int = 65535) -> bool:
	return value is int and value >= 0 and value <= maximum


static func _point_valid(value: Variant) -> bool:
	return value is Dictionary and _uint(value.get("x"), 255) and _uint(value.get("y"), 255)


static func _numeric_key(value: Variant) -> bool:
	if not value is String or value.is_empty():
		return false
	for character in value:
		if character < "0" or character > "9":
			return false
	return true


static func _integer_array(value: Variant, size: int) -> bool:
	return value is Array and value.size() == size and value.all(
		func(n: Variant) -> bool: return n is int)


static func valid_monster(value: Variant) -> bool:
	if not value is Dictionary or not value.get("species") is int or value["species"] < 0 or \
			not _uint(value.get("level"), 99) or not _integer_array(value.get("nativeArguments"), 5):
		return false
	for pair in [["nickname", 6], ["hp", 65535], ["sp", 127],
			["brainCurrent", 255], ["brainLimit", 255]]:
		if value.has(pair[0]) and not _uint(value[pair[0]], pair[1]):
			return false
	return not value.has("experience") or _uint(value["experience"], 2147483647)


## 旧文件可缺少这两项；与进入野外时的迁移使用同一份原生建球初值。
static func migrate_legacy_monster(record: Dictionary) -> void:
	if not record.has("brainCurrent"):
		record["brainCurrent"] = MonsterTraits.BRAIN_CURRENT_INITIAL
	if not record.has("brainLimit"):
		record["brainLimit"] = MonsterTraits.BRAIN_LIMIT


static func validate_progress(value: Variant, slot: int) -> bool:
	if not value is Dictionary or slot not in [0, 1]:
		return false
	var p: Dictionary = value
	if p.has("networkId") and (not p["networkId"] is String or \
			not IslandId.is_valid(p["networkId"])):
		return false
	if p.has("islandVisit"):
		var visit: Variant = p.islandVisit
		if not visit is Dictionary or not visit.get("island_id") is String or \
				not IslandId.is_valid(visit.island_id) or \
				not IslandProgressTransaction._hex(visit.get("service_id")):
			return false
	if p.has(MailTransaction.KEY):
		var mail: Variant = p[MailTransaction.KEY]
		if p.has(MarketTransaction.KEY) or p.has(IslandBoxTransaction.KEY) or \
				p.has(BattleTransaction.KEY) or not MailTransaction.valid(mail):
			return false
		var completed: Dictionary = mail.success_progress
		if completed.has(MarketTransaction.KEY) or completed.has(IslandBoxTransaction.KEY) or \
				completed.has(BattleTransaction.KEY) or not validate_progress(completed, slot) or \
				completed.get("networkId") != p.get("networkId") or \
				completed.get("mapId") != p.get("mapId") or \
				completed.get("player") != p.get("player") or completed.get("actors") != p.get("actors"):
			return false
	if p.has(BattleChallenge.KEY) and not BattleChallenge.valid(p[BattleChallenge.KEY]):
		return false
	if p.has(BattleTransaction.KEY):
		var battle: Variant = p[BattleTransaction.KEY]
		if p.has(MarketTransaction.KEY) or p.has(IslandBoxTransaction.KEY) or \
				not BattleTransaction.valid(battle):
			return false
		if battle.phase != "create" and not _valid_battle_teams(battle):
			return false
	if p.has(MarketTransaction.KEY) and not MarketTransaction.valid(p[MarketTransaction.KEY]):
		return false
	if p.has(IslandBoxTransaction.KEY):
		var pending: Variant = p[IslandBoxTransaction.KEY]
		if p.has(MarketTransaction.KEY) or not IslandBoxTransaction.valid(pending):
			return false
		var rewarded: Dictionary = pending.reward_progress
		if rewarded.has(MarketTransaction.KEY) or rewarded.has(BattleTransaction.KEY) or \
				not validate_progress(rewarded, slot) or \
				rewarded.get("networkId") != p.get("networkId") or \
				rewarded.get("mapId") != p.get("mapId") or \
				rewarded.get("player") != p.get("player") or rewarded.get("actors") != p.get("actors"):
			return false
	if p.has("playedTimeMs") and not _uint(p.playedTimeMs, 4294967295):
		return false
	if p.get("schema") != "battlemonster.native-chain" or p.get("version") != 1 or p.get("slot") != slot:
		return false
	for key: String in ["mapId", "eventId", "cursor"]:
		if not _uint(p.get(key)):
			return false
	if not p.get("quest") is int:
		return false
	var quest: int = p.quest
	if quest != -1 and not _uint(quest):
		return false
	if p.has("questProgress") and not _uint(p["questProgress"], 2147483647):
		return false
	if not (p.get(MUSIC_TRACK_KEY) == MUSIC_TRACK_CLEARED or
			_uint(p.get(MUSIC_TRACK_KEY), MUSIC_TRACK_MAX)) or not _point_valid(p.get("player")):
		return false
	var parameter: Variant = p.get("parameter")
	if not parameter is Dictionary or not _uint(parameter.get("identity"), 255) or \
			not _uint(parameter.get("level"), MonsterAttribute.LEVEL_MAX) or \
			parameter["level"] < MonsterAttribute.LEVEL_MIN:
		return false
	# 主角流派：新存档记在 `preferredMastery`，旧存档只有 `trait`（`initialize()` 迁完删除），
	# 两个键都缺的档在原生存档结构里不存在，判损坏。
	if not parameter.has(PREFERRED_MASTERY_KEY) and not parameter.has(LEGACY_TRAIT_KEY):
		return false
	for mastery_key: String in [PREFERRED_MASTERY_KEY, LEGACY_TRAIT_KEY]:
		if parameter.has(mastery_key) and \
				not _uint(parameter[mastery_key], MonsterAttribute.COUNT - 1):
			return false
	if parameter.has("moneyBalance") and not _uint(parameter["moneyBalance"], MONEY_MAX):
		return false
	if parameter.has("standardProgressPoints") and \
			not _uint(parameter["standardProgressPoints"], STANDARD_PROGRESS_POINTS_MAX):
		return false
	if not _uint(parameter.get("islandLocalWins", 0), IslandProgressTransaction.MAX_LOCAL_WINS):
		return false
	# 经验加成窗口：原生是 dword，只有道具会写成 3600000（1 小时），旧存档没有这个键按 0。
	if parameter.has(EXP_BONUS_KEY) and not _uint(parameter[EXP_BONUS_KEY], EXP_BONUS_MILLISECONDS):
		return false
	if parameter.has(AUTO_EXPERIENCE_BONUS_KEY) and \
			not parameter[AUTO_EXPERIENCE_BONUS_KEY] is bool:
		return false
	# 飞艇传送前的原地记录：原生类型是地图号 u16、tile x／y 各 u8。
	if parameter.has("warp_saved_map_id") and not _uint(parameter["warp_saved_map_id"]):
		return false
	if parameter.has("warp_saved_tile_x") and not _uint(parameter["warp_saved_tile_x"], 255):
		return false
	if parameter.has("warp_saved_tile_y") and not _uint(parameter["warp_saved_tile_y"], 255):
		return false
	if parameter.has("development"):
		var development: Variant = parameter["development"]
		if not development is Dictionary or not _uint(development.get("experience"), 2147483647) or \
				not _uint(development.get("points")) or not _integer_array(development.get("growth"), 6) or \
				not development["growth"].all(func(n: int) -> bool: return _uint(n, 99) and n > 0) or \
				not _integer_array(development.get("allocated"), 3) or \
				not development["allocated"].all(func(n: int) -> bool: return _uint(n, 240)):
			return false
		# 六格属性经验（＝ `ParamData.mastery_progress[i].point_remainder`）。老存档没有这个键，
		# 由 `initialize()` 补零，所以这里只在键存在时校验。
		if development.has("masteryExperience") and \
				(not _integer_array(development["masteryExperience"], MonsterAttribute.COUNT) or \
				not development["masteryExperience"].all(
					func(n: int) -> bool: return _uint(n, 2147483647))):
			return false
	# 公会码只认原生可达的 1..99（新档 99、每胜一场 −1、1 为最高名次）；0 是原生不存在的
	# 未初始化值，越界一律判损坏（由 `_init` 报出），
	# 不在这里夹断成合法值。缺这个键的老存档靠 `initialize()` 的补齐路径。
	if p.has("guildCode") and (not p["guildCode"] is int or
			p["guildCode"] < GUILD_CODE_MIN or p["guildCode"] > GUILD_CODE_MAX):
		return false
	if not p.get("actors") is Array or p["actors"].size() > 200:
		return false
	for a: Variant in p["actors"]:
		if not a is Dictionary or not _uint(a.get("id")) or \
				not (a.get("x") is int or a.get("x") is float) or \
				not (a.get("y") is int or a.get("y") is float) or \
				not is_finite(float(a["x"])) or not is_finite(float(a["y"])) or \
				not _uint(a.get("action")) or not _uint(a.get("direction"), 255) or \
				not a.has("emotion") or not (a["emotion"] == null or _uint(a["emotion"])):
			return false
		if a.has("animationEndMode") and a["animationEndMode"] not in [
				AnimationEndMode.CALLBACK_OR_RESTART, AnimationEndMode.RESTART,
				AnimationEndMode.HOLD_LAST_FRAME]:
			return false
		for pair in [["emotionFrame", 127], ["emotionRepeats", 127],
				["emotionRevision", MAX_SAFE_INTEGER], ["lastDirection", 255]]:
			if a.has(pair[0]) and not _uint(a[pair[0]], pair[1]):
				return false
	# 怪物栏上限是存档里的 `monsterCapacity`（原生全局 `ItemData.monster_slot_capacity`：
	# 初值 20，精灵包每次 +20，`Ball_bagSet`／`Ball_bagPlus` 都夹到 100），**不是常量 20**。
	# 条目数不得超过这个上限，上限本身也不能超过原生可达的 100。
	var monster_cap: Variant = p.get("monsterCapacity")
	if not monster_cap is int or monster_cap <= 0 or monster_cap > SaveData.MONSTER_CAPACITY_MAX:
		return false
	var monsters: Variant = p.get("monsters")
	if not monsters is Array or monsters.size() > monster_cap:
		return false
	for m: Variant in monsters:
		if not valid_monster(m):
			return false
	if p.has("partyOrder"):
		var order: Variant = p["partyOrder"]
		if not order is Array or order.size() > mini(3, p["monsters"].size()):
			return false
		var seen := {}
		for index: Variant in order:
			if not _uint(index, p["monsters"].size() - 1) or seen.has(index):
				return false
			seen[index] = true
	if not p.get("extraNpcs") is Array:
		return false
	for row: Variant in p["extraNpcs"]:
		if not _integer_array(row, 5) or not row.all(func(n: int) -> bool: return _uint(n, 255)):
			return false
	for table: String in ["eventObjects", "moveRects"]:
		if not p.has(table):
			continue
		if not p[table] is Array:
			return false
		var columns: int = 4
		if table == "moveRects":
			columns = 5
		for row_index: int in p[table].size():
			if not p[table][row_index] is Array:
				return false
			if not _integer_array(p[table][row_index], columns) or \
					not p[table][row_index].all(func(n: int) -> bool: return _uint(n, 255)):
				return false
	var item_caps: Variant = p.get("itemCapacity")
	if not item_caps is Array or item_caps.size() != SaveData.BAG_COUNT:
		return false
	for cap: Variant in item_caps:
		if not cap is int or cap < 0:
			return false
	if p.has("book"):
		var book: Variant = p["book"]
		if not book is Dictionary:
			return false
		if not _valid_book_entries(book):
			return false
	# 任务槽（`ParamData.quests[11]`）与完成位图，布局见 `quest_log.gd`。
	if p.has("quests") and not QuestLogModel.validate(p["quests"]):
		return false
	for key in ["inventory", "warpEnabled", "warpPassed"]:
		if not p.get(key) is Dictionary:
			return false
		if not _valid_numeric_map(p[key], key == "inventory"):
			return false
	# 已开的宝箱按地图号升序记录（原生 `MapData.box_missing_bits` 的逐位存档）。
	if p.has("openedBoxes"):
		var boxes: Variant = p["openedBoxes"]
		if not boxes is Array or boxes.size() > 256:
			return false
		var previous_box := -1
		for entry: Variant in boxes:
			if not _uint(entry) or entry <= previous_box:
				return false
			previous_box = entry
	# 未知岛的「今天的岛」：日号 + 两组货架（道具 id，各 ≤ 5 件；空字典 = 还没刷新过）。
	if p.has("islandDay"):
		var day: Variant = p["islandDay"]
		if not day is int or day < 0:
			return false
	if p.has("islandStock"):
		var stock: Variant = p["islandStock"]
		if not stock is Dictionary:
			return false
		if not _valid_island_stock(stock):
			return false
	return p.has("camera") and (p["camera"] == null or _point_valid(p["camera"]))


static func _valid_battle_teams(battle: Variant) -> bool:
	for team in [battle.own_team, battle.team]:
		for member: Variant in team:
			if not valid_monster(member) or member.level == 0:
				return false
	return true


## 物种号不限定在原版图鉴范围；技能书仍使用固定的条目上限。
static func _valid_book_entries(book: Dictionary) -> bool:
	for pair in [[Book.BOOK_MONSTERS, Book.NO_SPECIES_LIMIT],
			[Book.BOOK_SKILLS, Book.SKILL_SLOTS - 1]]:
		var entries: Variant = book.get(pair[0])
		if not entries is Array or (pair[1] >= 0 and entries.size() > pair[1] + 1):
			return false
		var previous := -1
		for entry: Variant in entries:
			if not entry is int or entry < 0 or (pair[1] >= 0 and entry > pair[1]) or \
					entry <= previous:
				return false
			previous = entry
	return true


static func _valid_numeric_map(values: Dictionary, inventory: bool) -> bool:
	var inventory_ids := {}
	for entry: Variant in values:
		if not _numeric_key(entry):
			return false
		if inventory:
			var item_id := ItemInventoryRules.canonical_numeric_key(entry)
			if item_id.length() > MAX_INVENTORY_ID.length() or \
					(item_id.length() == MAX_INVENTORY_ID.length() and item_id > MAX_INVENTORY_ID) or \
					inventory_ids.has(item_id):
				return false
			inventory_ids[item_id] = true
			if not _uint(values[entry]):
				return false
		elif not values[entry] is bool:
			return false
	return true


static func _valid_island_stock(stock: Dictionary) -> bool:
	for group: String in ["equipment", "books"]:
		var ids: Variant = stock.get(group, [])
		if not ids is Array or ids.size() > _island_config().stock_size:
			return false
		for item_id: Variant in ids:
			if not _uint(item_id):
				return false
	return true


static func _new_actor(id: int, x: int, y: int) -> Dictionary:
	return {"id": id, "x": x, "y": y, "direction": 32, "action": FieldActorState.Action.IDLE, "emotion": null}


## 未知岛的日界：原生 `Game_saveIsRefresh` 把时间 +12 小时后取日期再比，跨天即刷新。
static func island_day(unix_seconds: float) -> int:
	var rules: IslandRulesConfig = _island_config()
	return floori((unix_seconds + rules.day_shift_seconds) / float(rules.day_seconds))


## Map_boxSetExist:9–20。存档保存缺失集合，重复设置不能产生重复项。
static func set_box_exists(progress: Dictionary, map_id: int, value: int) -> void:
	var boxes: Array = progress.get("openedBoxes", [])
	if value == 1:
		boxes.erase(map_id)
	elif not boxes.has(map_id):
		boxes.append(map_id)
		boxes.sort()
	progress["openedBoxes"] = boxes


## Map_warpSetPASS:8–21。通过记录与开放记录相互独立。
static func set_warp_passed(progress: Dictionary, map_id: int, value: int) -> void:
	progress["warpPassed"][str(map_id)] = value == 1


## 地图号是否落在未知岛岛群（m97..m121）里；每日宝箱位图只覆盖这个范围。
static func is_island_map(map_id: int) -> bool:
	var rules: IslandRulesConfig = _island_config()
	return map_id >= rules.map_first and map_id <= rules.map_last


## 存档位置保护也覆盖岛内民居；宝箱位图仍只用 `is_island_map()` 的岛群范围。
static func is_island_location(map_id: int) -> bool:
	return is_island_map(map_id) or map_id == _island_config().interior_map_id


## 岛上只更新角色进度；地图、演员、镜头和曲目必须一起沿用原槽，避免读档混入岛上现场。
## 手动／自动存档与宝箱事务共用；不修改现场快照或原槽。
static func with_saved_location(state: Dictionary, saved: Dictionary, visiting := false) -> Dictionary:
	var result := state.duplicate(true)
	var keys := ["mapId", "player", "actors", "camera", "music"]
	# Game_saveGET:14–29 仅网络入口 25/26 使用本土快照，终章不能回滚事件进度。
	if visiting:
		keys.append_array(["warpEnabled", "warpPassed", "openedBoxes", "islandStock",
			"eventId", "cursor", "quest", "questProgress", "extraNpcs", "eventObjects", "moveRects"])
		# Game_saveGET:30–46 保存进岛前的公会槽及十个支线槽。完成记录属于玩家。
		if result.has("quests"):
			var home: Dictionary = saved.get("quests", QuestLogModel.empty_dict())
			result.quests.slots = home.slots.duplicate(true)
	for key: String in keys:
		if saved.has(key):
			var value: Variant = saved[key]
			if value is Dictionary or value is Array:
				result[key] = value.duplicate(true)
			else:
				result[key] = value
		else:
			result.erase(key)
	return result


## 未知岛每日货架：装备 5 件（道具第 2 组）+ 技能书 5 件（第 4 组）。
## 原生存的是组内索引（`Item_stdSet(group, index)`，空位 0xFF），本工程库存放道具 id
## （= `type * 1000 + index`），与背包／商店同一套键。`roll` 收一个上限、返回 0..limit-1，
## 测试可以注入固定序列。
static func island_stock(items: Array, roll: Callable) -> Dictionary:
	var rules: IslandRulesConfig = _island_config()
	var pools := _island_pools(items, rules)
	return {"equipment": _island_pick(pools["equipment"], rules.stock_size, roll),
		"books": _island_pick(pools["books"], rules.stock_size, roll)}


## 货架的两份候选池：`Game_saveRefresh` 第一段从第 2 组抽装备（`rand()%60` 选索引），
## 第二段遍历技能书组、只把配置品级的书收进候选表。
static func _island_pools(items: Array, rules: IslandRulesConfig) -> Dictionary:
	var equipment: Array[int] = []
	var books: Array[int] = []
	for record: Variant in items:
		if record == null:
			continue
		var type := int(record.get("type"))
		# 记录可能只是带 id／type 的表（测试与存档侧数据），缺 grade_index 时按 0 级书处理。
		var grade: Variant = record.get("grade_index")
		var grade_index := 0
		if grade != null:
			grade_index = int(grade)
		if type == rules.item_group_equipment:
			equipment.append(int(record.get("id")))
		elif type == rules.item_group_book and grade_index == rules.shelf_book_grade:
			books.append(int(record.get("id")))
	return {"equipment": equipment, "books": books}


static func _island_pick(pool: Array[int], stock_size: int, roll: Callable) -> Array:
	var result: Array = []
	var shuffled: Array[int] = pool.duplicate()
	while result.size() < stock_size and not shuffled.is_empty():
		var index := clampi(int(roll.call(shuffled.size())), 0, shuffled.size() - 1)
		result.append(shuffled[index])
		shuffled.remove_at(index)
	result.sort()
	return result


## 金币支出不产生入手提示；收入统一走 RewardGrant.money。
static func money_of(progress: Dictionary) -> int:
	var parameter: Variant = progress.get("parameter")
	if parameter is Dictionary:
		return int(parameter.get("moneyBalance", 0))
	return 0


static func add_money_to(progress: Dictionary, amount: int) -> void:
	if amount > 0:
		push_error("金币收入必须使用 RewardGrant.money")
		return
	if amount == 0:
		return
	var parameter: Variant = progress.get("parameter")
	if not parameter is Dictionary:
		return
	parameter["moneyBalance"] = clampi(money_of(progress) + amount, 0, MONEY_MAX)


## Ball_stdDels:21–52、201–203 按基础物种移除首个允许删除的成员。
## 觉醒档与物种号分开存储，直接匹配物种，避免把独立扩展物种 1049 误作 49。
static func remove_monster_by_species(progress: Dictionary, species: int, allow_party := false) -> bool:
	var monsters: Variant = progress.get("monsters")
	var order: Variant = progress.get("partyOrder", [])
	if species < 0 or not monsters is Array or not order is Array:
		return false
	for index in monsters.size():
		var member: Variant = monsters[index]
		if not member is Dictionary or member.get("species") != species:
			continue
		if allow_party or not order.has(index):
			return not remove_monster_at(progress, index).is_empty()
	return false


## 原生 `Ball_stdDel`：把球袋里的第 index 只取出并返回它的记录。出战队伍不参与上架
## （原生 `Game_Monster_SetList(0)` 排除 `party_monsters`），所以取出后只把 `partyOrder`
## 里大于 index 的下标左移一位；返回空字典表示下标无效。
static func remove_monster_at(progress: Dictionary, index: int) -> Dictionary:
	var monsters: Variant = progress.get("monsters")
	if not monsters is Array or index < 0 or index >= monsters.size():
		return {}
	var record: Variant = monsters[index]
	monsters.remove_at(index)
	var stored: Variant = progress.get("partyOrder")
	if stored is Array:
		var order: Array = []
		for member: Variant in stored:
			var position := int(member)
			if position == index:
				continue
			if position > index:
				position -= 1
			order.append(position)
		progress["partyOrder"] = order
	if record is Dictionary:
		return record
	return {}


## 进岛时的每日刷新（原生 `Game_saveIsRefresh` → `Game_saveRefresh`）：同一天不动
## （例外见下方「货架抽不出来」那条）。
## 刷新做两件事：25 张岛图的宝箱恢复成「存在」（从 `openedBoxes` 里清掉）、两组货架重掷。
## 返回是否真的刷新了（调用方据此写盘，与原版刷完就存档一致）。
static func refresh_island(progress: Dictionary, day: int, items: Array, roll: Callable) -> bool:
	var rules: IslandRulesConfig = _island_config()
	var same_day := int(progress.get("islandDay", 0)) == day
	# 同一天还要再看一眼货架本身：旧版把没有购买价的技能书也收进了候选表，存档里因此可能留着
	# 「按今天的规则抽不出来」的书（进店只能拒绝成交）。这类数据违反抽表规则，按今天的规则重掷；
	# 只重掷货架，**不碰宝箱**——否则会把当天已经开掉的箱子还回去。
	if same_day and _island_stock_matches(progress.get("islandStock", {}), items, rules):
		return false
	if not same_day:
		var kept: Array = []
		for entry: Variant in progress.get("openedBoxes", []):
			var map_id := int(entry)
			if map_id < rules.map_first or map_id > rules.map_last:
				kept.append(map_id)
		progress["openedBoxes"] = kept
		progress["islandDay"] = day
	progress["islandStock"] = island_stock(items, roll)
	return true


## 存档里的两组货架是不是当前规则能掷出来的：都在件数上限内，且每件都在候选池里。
## 目录没载入（候选池为空）时判不出真伪，按有效处理，别把有效货架清空。
static func _island_stock_matches(stock: Variant, items: Array, rules: IslandRulesConfig) -> bool:
	var pools := _island_pools(items, rules)
	var equipment_pool: Array = pools["equipment"]
	var book_pool: Array = pools["books"]
	if equipment_pool.is_empty() or book_pool.is_empty():
		return true
	if not stock is Dictionary:
		return false
	for group: String in ["equipment", "books"]:
		var ids: Variant = stock.get(group, [])
		if not ids is Array or ids.size() > rules.stock_size:
			return false
		var pool: Array = pools[group]
		for item_id: Variant in ids:
			if not pool.has(int(item_id)):
				return false
	return true


## 原生 `Map_warpIsEnable` 按目标图的开放位判定。进岛时同时开放岛群与入口的民居25
## （m97 的 MIF 指向 m146，民居出口返回 m97），民居不计入每日宝箱的 25 位范围。
static func enable_island_cluster(progress: Dictionary) -> void:
	var rules: IslandRulesConfig = _island_config()
	var enabled: Variant = progress.get("warpEnabled", {})
	if not enabled is Dictionary:
		enabled = {}
		progress["warpEnabled"] = enabled
	for map_id in range(rules.map_first, rules.map_last + 1):
		enabled[str(map_id)] = true
	enabled[str(rules.interior_map_id)] = true

## 原生 `Map_boxSetData`：进岛时用下发的 25 位覆盖 97..121 的宝箱状态（bit=1 = 已取走），
## 岛群以外的地图保持本地记录。只在导入时强制 100、101、102 缺失。
static func apply_island_boxes(progress: Dictionary, bits: int) -> void:
	var rules: IslandRulesConfig = _island_config()
	var kept: Array = []
	for entry: Variant in progress.get("openedBoxes", []):
		var map_id := int(entry)
		if map_id < rules.map_first or map_id > rules.map_last:
			kept.append(map_id)
	for index in range(rules.map_last - rules.map_first + 1):
		var map_id := rules.map_first + index
		if ((bits >> index) & 1) != 0 or map_id in rules.forced_missing_box_ids:
			kept.append(map_id)
	kept.sort()
	progress["openedBoxes"] = kept


## 访问回包的货架来自其他玩家，必须先验证物品类别和购买资格。
static func apply_island_visit(progress: Dictionary, request: Dictionary, items: Array) -> void:
	enable_island_cluster(progress)
	var bits := int(request.get("boxes", -1))
	if bits >= 0:
		apply_island_boxes(progress, bits)
	var stock: Variant = normalize_integer_types(request.get("stock"))
	if stock is Dictionary and _valid_island_stock(stock) and not items.is_empty() and \
			_island_stock_matches(stock, items, _island_config()):
		progress["islandStock"] = {"equipment": stock.get("equipment", []), "books": stock.get("books", [])}


## 未知岛货架取货：原生 `Field_Item_Buy_SetList` 在 97 号地图上把装备（`+1..+5`）与技能书（`+11..+15`）
## 逐条 `Item_stdSet`。这里的 `group` 是**货架组号**（`shops.tres` / `buy_groups()`：1 = 装备、3 = 技能书），
## 不是道具的 `type`（2／4）；其它组返回空数组。
static func island_shelf(stock: Dictionary, group: int) -> Array:
	var rules: IslandRulesConfig = _island_config()
	var key := ""
	if group == rules.shelf_group_equipment:
		key = "equipment"
	elif group == rules.shelf_group_books:
		key = "books"
	if key.is_empty():
		return []
	var ids: Variant = stock.get(key, [])
	if ids is Array:
		return ids.duplicate()
	return []


## 原生 `Map_boxGetData`：25 位（id 97..121 → bit 0..24，低位先），bit=1 表示该图宝箱
## 「已取走／不存在」。导出只读取当前状态。
static func island_box_bitmap(progress: Dictionary) -> int:
	var rules: IslandRulesConfig = _island_config()
	var opened: Dictionary = {}
	for entry: Variant in progress.get("openedBoxes", []):
		opened[int(entry)] = true
	var bits := 0
	for index in range(rules.map_last - rules.map_first + 1):
		var map_id := rules.map_first + index
		if opened.has(map_id):
			bits |= 1 << index
	return bits


static func _island_config() -> IslandRulesConfig:
	return AssetCatalog.island_rules as IslandRulesConfig


## 把存档里的主角直接摆到某张图的某个格子（进未知岛这类「读档时就落在别的地图」的用法）。
## 与运行期的 `after_move` 同一套规则：`mapId`、`player`、**主角演员记录**三处一起改；
## 只改 `player` 会让模型说落在 (x, y)、而演员池里的主角还站在存档的原坐标上（画面上就是位置不对，
## 换到形体不同的图上还可能直接站在墙里）。非本人的演员记录不动，`_populate` 会按新图重建 NPC。
static func place_hero(progress: Dictionary, map_id: int, tile: Vector2i) -> void:
	progress["mapId"] = map_id
	progress["player"] = {"x": tile.x, "y": tile.y}
	if progress.has("camera"):
		progress["camera"] = null
	var actors: Variant = progress.get("actors")
	if not actors is Array:
		return
	for actor: Variant in actors:
		if actor is Dictionary and int(actor.get("id", -1)) == 0:
			actor["x"] = tile.x
			actor["y"] = tile.y


static func _native_numbers(value: Variant) -> Variant:	# Converted .tres payloads carry integral floats; model state uses integers.
	# Fractional/non-finite inputs remain unchanged so instruction validation fails.
	if value is float and is_finite(value) and value == floor(value):
		return int(value)
	if value is Array:
		var result: Array = []
		for entry: Variant in value:
			result.append(_native_numbers(entry))
		return result
	if value is Dictionary:
		var result := {}
		for key: Variant in value:
			result[key] = _native_numbers(value[key])
		return result
	return value


## 原生 `Field_Item_Buy_Price`：总价 = 记录首 dword（购买价）× 数量。
static func shop_buy_price(record: ItemDefinition, quantity: int) -> int:
	if record == null or quantity <= 0 or record.purchase_price < 0:
		return 0
	return int(record.purchase_price) * quantity


## 原生 `Field_Item_Sell_Price`：第 2／4 组每件固定 100，其余「购买价 / 2」× 数量。
static func shop_sell_price(record: ItemDefinition, quantity: int) -> int:
	if record == null or quantity <= 0:
		return 0
	if record.type in [ItemKind.Kind.EQUIPMENT, ItemKind.Kind.SKILL_BOOK]:
		return SELL_FIXED_PRICE * quantity
	if record.purchase_price < 0:
		return 0
	return quantity * int(int(record.purchase_price) / 2)
