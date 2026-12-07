extends Resource
class_name MonsterDefinition

## 原生怪物物种记录（`common/item_mon.dat` 与 `item_stts.dat` 的组合）。
##
## `kind` 是战斗类别，`attribute_group`／`attribute_entry` 是属性分组与条目；
## `portrait_offset` 是菜单立绘按物种登记的对位偏移（普通、变异两档，缺省为零）。

@export var id: int
@export var kind: int
@export var attribute_group: int
@export var attribute_entry: int
@export var ability_inputs: Array[int] = []
@export var attribute_inputs: Array[int] = []
@export var name_record: String
@export var prime_portrait_position: int
@export var portrait_offset: Array[Vector2] = []
## 野外站立动画（动作 0）的帧数，原生每帧 0.05 秒。
@export var idle_frames: int
## 可在物种记录中声明战斗分段；留空时使用原版生成表。
@export var battle_profile: Dictionary = {}
