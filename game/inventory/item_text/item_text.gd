extends RefCounted
## 原生道具名称按记录键选择文本源；书类和普通道具使用不同的来源表。


static func display_name(assets: Variant, record: ItemDefinition) -> String:
	if assets == null or record == null or record.name_record.is_empty():
		return ""
	return str(assets.text_message(name_source(record.name_record), record.name_record))


static func name_source(record_key: String) -> String:
	return "common/item_skill.dat" if record_key.begins_with("item_skill.") \
		else "common/item_basic.dat"
