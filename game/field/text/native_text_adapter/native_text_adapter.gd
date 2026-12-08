extends RefCounted
## 将本作文本结构中的正文占位替换为组装层提供的翻译；QST 结构不包含正文。


static func localize(source_id: String, source: Dictionary, text_message: Callable) -> Variant:
	if source.get("format") == "qst":
		return source
	var localized := source.duplicate(true)
	match localized.get("format", localized.get("schema", "")):
		"battlemonster.fxt", "battlemonster.dat.item-text":
			_localize_records(source_id, localized, text_message)
		"cht":
			for group_index in range(localized.groups.size()):
				var records: Array = localized.groups[group_index].records
				_localize_group(source_id, records, group_index, text_message)
		"battlemonster.mif.runtime":
			localized.name_text = text_message.call(source_id, "name")
		_:
			return null
	return localized


static func _localize_records(source_id: String, localized: Dictionary, text_message: Callable) -> void:
	for record: Dictionary in localized.records:
		if not record.text is String:
			continue
		var record_id: Variant
		if localized.get("format") == "battlemonster.fxt":
			record_id = int(record.index)
		else:
			record_id = record.id
		record.text = text_message.call(source_id, record_id)


static func _localize_group(source_id: String, records: Array, group_index: int,
		text_message: Callable) -> void:
	for index in range(records.size()):
		if records[index].text is String:
			records[index].text = text_message.call(source_id, "%d/%d" % [group_index, index])
