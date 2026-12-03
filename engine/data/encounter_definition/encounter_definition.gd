extends Resource
class_name EncounterDefinition

## 原生地图怪物池记录；动态抽取与等级规则由 EncounterRules 解释。

@export var id: int
@export var mode: String
@export var world_level: int
@export var pool: Array[EncounterEntry] = []
