extends RefCounted
## 将本作文本结构中的正文占位替换为组装层提供的翻译；QST 结构不包含正文。


static func localize(source_id: String, source: Dictionary, text_message: Callable) -> Variant:
	if source.get("format") == "qst":
		return source
	var localized := source.duplicate(true)
	match localized.get("format", localized.get("schema", "")):
		"battlemonster.fxt", "battlemonster.dat.item-text":
			for record: Dictionary in localized.records:
				if record.text is String:
					record.text = text_message.call(source_id,
						int(record.index) if localized.get("format") == "battlemonster.fxt" else record.id)
		"cht":
			for group_index in range(localized.groups.size()):
				var records: Array = localized.groups[group_index].records
				for index in range(records.size()):
					if records[index].text is String:
						records[index].text = text_message.call(source_id, "%d/%d" % [group_index, index])
		"battlemonster.mif.runtime":
			localized.name_text = text_message.call(source_id, "name")
		_:
			return null
	return localized
