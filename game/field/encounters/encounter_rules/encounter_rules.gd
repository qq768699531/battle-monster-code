extends RefCounted
class_name EncounterRules

## 动态地图遭遇规则：使用内容权重表按世界等级抽取每个稀有度的物种。

const EncounterWeights = preload("res://game/field/encounters/encounter_weights/encounter_weights.gd")
const DYNAMIC_MODE := "native-dynamic-unimplemented"
## Map_mifLOAD 初始化遭遇参数时写入的普通地图觉醒率。
const DEFAULT_AWAKENING_PERCENT := 5


static func is_dynamic(encounter: EncounterDefinition) -> bool:
	return encounter != null and encounter.mode == DYNAMIC_MODE


static func weight_error() -> String:
	var weights: EncounterWeights = AssetCatalog.encounter_weights as EncounterWeights
	if weights == null:
		return "动态遭遇权重表未配置或类型无效"
	return weights.validation_error()


## 原生 `Map_worldLEVEL`：97–121 号图直接用玩家当前等级，其余用 `world_level`。
static func resolved_world_level(encounter: EncounterDefinition, player_level: int) -> int:
	if is_dynamic(encounter):
		return player_level
	return encounter.world_level


## Map_mifLOAD：未知岛的稀有度和觉醒率共用进图时的标准等级档。
static func _island_row(standard_level: int) -> int:
	return clampi(standard_level / 10, 0, EncounterWeights.LEVEL_ROWS - 1)


static func island_awakening_percent(standard_level: int) -> int:
	return 2 * _island_row(standard_level) + 1


## 原生 `Map_mifLOAD` 的动态分支：每个稀有度按对应权重行抽一只物种。
## 权重对应原生 `.rodata` 0x9AF7C（10 行 × 6 列）；没有候选物种的档位丢弃。
static func dynamic_pool(catalog: GameplayData, encounter: EncounterDefinition,
		standard_level: int, roll: Callable) -> Array[EncounterEntry]:
	var entries: Array[EncounterEntry] = []
	if catalog == null:
		return entries
	var error := weight_error()
	if not error.is_empty():
		push_error(error)
		return entries
	var table: EncounterWeights = AssetCatalog.encounter_weights as EncounterWeights
	var row := _island_row(resolved_world_level(encounter, standard_level))
	var weights: Array = table.rows[row]
	# Map_monGET:9–61 按编号查到 199，首个缺号即停止，资源的排列顺序不影响抽取。
	var by_id := {}
	for record: MonsterDefinition in catalog.monsters:
		by_id[record.id] = record.attribute_entry
	var by_grade := {}
	for id in 200:
		if not by_id.has(id):
			break
		var rarity: int = by_id[id]
		if not by_grade.has(rarity):
			by_grade[rarity] = []
		by_grade[rarity].append(id)
	for grade in weights.size():
		var weight := int(weights[grade])
		if weight <= 0:
			continue
		var candidates: Array = by_grade.get(grade, [])
		if candidates.is_empty():
			continue
		var entry := EncounterEntry.new()
		entry.species = candidates[int(roll.call(candidates.size()))]
		entry.weight = weight
		entries.append(entry)
	return entries


## 原生 `Map_mifLOAD` 写的 `MapData+0x6E`：动态图野外怪物等级 = `clamp(10 × 行, 5, 85)`。
static func dynamic_monster_level(encounter: EncounterDefinition, player_level: int) -> int:
	var row := clampi(resolved_world_level(encounter, player_level) / 10,
		0, EncounterWeights.LEVEL_ROWS - 1)
	if row == 0:
		return 5
	return mini(10 * row, 85)
