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
## 新内容的完整翻译键；旧定义继续使用 name_record 与原版技能记录。
@export var content_text_keys: Dictionary[String, String] = {}
@export var awakened_data: Dictionary = {}


func awakened_variant() -> MonsterDefinition:
	var variant: MonsterDefinition = duplicate(true)
	for key: String in awakened_data:
		if key == "ability_inputs" or key == "attribute_inputs":
			var values: Array[int] = []
			values.assign(awakened_data[key])
			variant.set(key, values)
		elif key == "portrait_offset":
			var offsets: Array[Vector2] = []
			offsets.assign(awakened_data[key])
			variant.portrait_offset = offsets
		else:
			variant.set(key, awakened_data[key])
	return variant


func name_text(assets: Object) -> String:
	if content_text_keys.has("name"):
		return _content_text(assets, content_text_keys["name"])
	return assets.text_message("common/item_mon.dat", name_record)


func skill_text(assets: Object) -> String:
	if not content_text_keys.is_empty():
		if content_text_keys.has("skill_name"):
			return _content_text(assets, content_text_keys["skill_name"])
		return ""
	return str(assets.text_messages("common/item_mon.dat").get(
		"item_mon.group.%d.entry.0.name" % id, ""))


static func _content_text(assets: Object, key: String) -> String:
	var separator := key.find(":")
	return assets.text_message(key.substr(0, separator), key.substr(separator + 1))
