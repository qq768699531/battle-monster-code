extends Resource
class_name ItemDefinition

## 原生道具记录（`common/item_basic.dat`，书类来自 `item_skill.dat`）。
##
## `id` 是 `type * 1000 + index`；`icon` 是原生记录第 133 字节，直接作为
## `common/ui_item/frame-%03d` 的帧号，不再单独维护图标表。

@export var id: int
@export var type: int
@export var index: int
@export var grade_index: int
@export var icon: int
## 原生购买价；59 条书记录该字段为空，用 -1 表示未记录。
@export var purchase_price: int = -1
@export var name_record: String
@export var detail_slots: Array[int] = []

## 原生公会对手组首条记录的建球参数（`Game_Guild_Battle_init`）。
@export var guild_mastery: int
@export var guild_brain: int
@export var guild_feel: int

## 书类特有的结果条目；普通道具为空字符串。
@export var result_name_record: String = ""
@export var result_description_record: String = ""
