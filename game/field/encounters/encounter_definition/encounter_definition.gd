extends Resource
class_name EncounterDefinition

## 原生地图怪物池（按地图 id 一条）。
##
## `mode` 为 `native-weighted` 时按 `pool` 权重抽取；
## `native-dynamic-unimplemented` 表示原生该图用动态生成（`Map_mifLOAD` 的
## `map_id - 97 <= 0x18` 分支）：物种按稀有度行现抽、等级取玩家等级。

const DYNAMIC_MODE := "native-dynamic-unimplemented"
const EncounterWeights = preload("res://game/field/encounters/encounter_weights/encounter_weights.gd")

@export var id: int
@export var mode: String
@export var world_level: int
@export var pool: Array[EncounterEntry] = []


func is_dynamic() -> bool:
	return mode == DYNAMIC_MODE


static func weight_error() -> String:
	var weights := AssetCatalog.encounter_weights as EncounterWeights
	if weights == null:
		return "动态遭遇权重表未配置或类型无效"
	return weights.validation_error()


## 原生 `Map_worldLEVEL`：97–121 号图直接用玩家当前等级，其余用 `world_level`。
func resolved_world_level(player_level: int) -> int:
	return player_level if is_dynamic() else world_level


## 原生 `Map_mifLOAD` 的动态分支：按世界等级行取权重，每个稀有度用 `Map_monGET`
## 的规则随机挑一只该稀有度的物种（`Map_monGET` 在原生是进图时调一次，之后固定）。
## 权重由内容表提供，对应原生 `.rodata` 0x9AF7C（10 行 × 6 列）。
## 该档没有候选物种的稀有度整列丢弃（原生会建出空对象，等价于不生成）。
func dynamic_pool(catalog: GameplayData, player_level: int, roll: Callable) -> Array[EncounterEntry]:
	var entries: Array[EncounterEntry] = []
	if catalog == null:
		return entries
	var error := weight_error()
	if not error.is_empty():
		push_error(error)
		return entries
	var table := AssetCatalog.encounter_weights as EncounterWeights
	var row := clampi(resolved_world_level(player_level) / 10, 0, EncounterWeights.LEVEL_ROWS - 1)
	var weights: Array = table.rows[row]
	for grade in weights.size():
		var weight := int(weights[grade])
		if weight <= 0:
			continue
		var candidates: Array[int] = []
		for record: MonsterDefinition in catalog.monsters:
			if int(record.attribute_entry) == grade:
				candidates.append(int(record.id))
		if candidates.is_empty():
			continue
		var entry := EncounterEntry.new()
		entry.species = candidates[int(roll.call(candidates.size()))]
		entry.weight = weight
		entries.append(entry)
	return entries


## 原生 `Map_mifLOAD` 写的 `MapData+0x6E`：动态图野外怪物等级 = `clamp(10 × 行, 5, 85)`。
func dynamic_monster_level(player_level: int) -> int:
	var row := clampi(resolved_world_level(player_level) / 10, 0, EncounterWeights.LEVEL_ROWS - 1)
	return 5 if row == 0 else mini(10 * row, 85)
