extends RefCounted
## 原生道具文本按记录键选择来源；UI 与消息栈共用，书类和普通道具使用不同的文本表。


static func display_name(assets: Variant, record: ItemDefinition) -> String:
	if assets == null or record == null or record.name_record.is_empty():
		return ""
	return str(assets.text_message(text_source(record.name_record), record.name_record))


static func text_source(record_key: String) -> String:
	if record_key.begins_with("item_skill."):
		return "common/item_skill.dat"
	return "common/item_basic.dat"
