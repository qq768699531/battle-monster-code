extends RefCounted
## Synchronous, validated world data backed exclusively by AssetCatalog's native resources.
## Call initialize(root.get_node("AssetCatalog")) after the autoload is ready.
## Loaders report invalid resources with Godot errors and return null.

const GameplayData = preload("res://engine/data/gameplay_data/gameplay_data.gd")

var map_ids: Array[int] = []
var event_ids: Array[int] = []

var _assets: Node
var _event_scripts: Variant
var _map_scenes: Dictionary = {}
var _events: Dictionary = {}


func initialize(asset_catalog: Node, event_scripts: Variant = null) -> bool:
	_assets = null
	_event_scripts = event_scripts
	_map_scenes.clear()
	_events.clear()
	map_ids.clear()
	event_ids.clear()
	if not is_instance_valid(asset_catalog):
		push_error("转换资源清单格式不受支持")
		return false
	# 地图注册与资源路径由目录提供，避免与加载器使用不同的内容目录。
	var scene_ids: Variant = asset_catalog.map_scene_ids()
	if not scene_ids is Array:
		push_error("地图场景目录缺失或配置无效")
		return false
	for id: int in scene_ids:
		_map_scenes[id] = true
		map_ids.append(id)
	# 场景传入的事件表优先，否则使用内容组装提供的默认表。
	if _event_scripts == null:
		_event_scripts = asset_catalog.default_event_scripts
	if _event_scripts == null:
		push_error("事件脚本表未配置")
		return false
	var event_scripts_data: Variant
	if _event_scripts is Dictionary:
		event_scripts_data = _event_scripts.get("scripts")
		if not event_scripts_data is Dictionary:
			push_error("事件脚本表格式不合法")
			return false
	elif _event_scripts is EventScripts:
		event_scripts_data = _event_scripts.collect_scripts()
		if event_scripts_data == null:
			return false
	else:
		push_error("事件脚本表格式不合法")
		return false
	for id: Variant in event_scripts_data:
		_events[int(id)] = event_scripts_data[id]
	for id: Variant in _events.keys():
		event_ids.append(int(id))
	event_ids.sort()
	_assets = asset_catalog
	return true


func gameplay() -> GameplayData:
	if not _begin_load():
		return null
	var data: GameplayData = _assets.load_gameplay_catalog()
	if data == null or data.items.is_empty() or data.monsters.is_empty() or \
			data.encounters.is_empty():
		push_error("游戏数值目录缺失或版本不兼容")
		return null
	return data


func load_gameplay() -> GameplayData:
	return gameplay()


func load_box_drops() -> Resource:
	if not _begin_load():
		return null
	return _assets.box_drop_tables


func load_music_rules() -> Resource:
	if not _begin_load():
		return null
	return _assets.music_rules


func load_map(id: int) -> Variant:
	return map(id)


func load_event(id: int) -> Variant:
	return event(id)


func load_dialogue(source_id: String) -> Variant:
	return dialogue(source_id)


func map(id: int) -> Variant:
	if not _begin_load():
		return null
	if not _map_scenes.has(id):
		push_error("地图场景未登记：m%d" % id)
		return null
	var data: Variant = _assets.load_map(id)
	if not data is Dictionary or not data.get("info") is Dictionary:
		push_error("MIF runtime 契约不兼容：m%d" % id)
		return null
	var info: Dictionary = data.info.duplicate(true)
	# 地图名只在翻译资源里（`map/m<id>.mif:name`）：地图结构在地图 Scene，没有单独载荷。
	var name_id := "map/m%d.mif" % id
	if _assets.has_text(name_id):
		var names: Variant = _assets.text_messages(name_id)
		if not names is Dictionary or not names.has("name"):
			push_error("MIF 地图名称契约不兼容：m%d" % id)
			return null
		var value: Variant = names["name"]
		if value == null:
			info["name_text"] = null
			info["name_text_status"] = "unmapped"
		else:
			info["name_text"] = String(value)
			info["name_text_status"] = "verified-mapping"
	if not _valid_map_name(info) or not info.get("npcs") is Array or \
			not info.get("warps") is Array or not info.get("palette_indices") is Array or \
			not _integer(info.get("map_group")) or not _integer(info.get("map_index")):
		push_error("MIF runtime 契约不兼容：m%d" % id)
		return null
	var bindings: Variant = npc_bindings()
	if bindings == null:
		return null
	info["npc_bindings"] = bindings
	var terrain: Variant = data.get("layout")
	var sheets: Variant = data.get("images")
	if not _valid_terrain(terrain) or not sheets is Array or sheets.is_empty():
		push_error("地图通行格或图像引用缺失：m%d" % id)
		return null
	for sheet: Variant in sheets:
		if not sheet is Dictionary or not _integer(sheet.get("slot")):
			push_error("地图 runtime 或图像引用缺失：m%d" % id)
			return null
		var slot := int(sheet.slot)
		var palette: Variant = 0
		if slot >= 0 and slot < info.palette_indices.size():
			palette = info.palette_indices[slot]
		if slot < 0 or sheet.get("status") != "resolved" or \
				not _integer(sheet.get("palette_index")) or palette != sheet.palette_index:
			push_error("地图图像/调色板尚未绑定：m%d 槽 %d（不会猜测 WEBP）" % [id, slot])
			return null
		if not sheet.get("sprite_id") is String or not _assets.sprite_exists(sheet.sprite_id):
			push_error("地图精灵未登记：m%d 槽 %d" % [id, slot])
			return null
	return {"id": id, "info": info, "terrain": terrain.duplicate(true), "sheets": sheets.duplicate(true)}


## NPC 绑定来自内容目录；名字单独按 `npc:<id>` 存在翻译资源里。
## 每次调用都重新构造记录，调用方改动返回值不会污染缓存。
func npc_bindings() -> Variant:
	var definitions: Array[Resource] = _assets.load_npc_definitions()
	if definitions.is_empty():
		push_error("NPC 绑定记录缺失")
		return null
	var names: Dictionary = _assets.text_messages("npc")
	var records: Array = []
	for record: Resource in definitions:
		if record == null:
			push_error("NPC 绑定记录为空")
			return null
		var id: Variant = record.get("id")
		var sprite_id: Variant = record.get("field_sprite_id")
		var interaction: Variant = record.get("interaction_code")
		var movement_gate: Variant = record.get("idle_movement_gate")
		var animation_next: Variant = record.get("animation_next")
		# 记录号必须从 0 连续：贴图与说话人名字都按这个序号索引。
		if not id is int or not sprite_id is int or not interaction is int or not movement_gate is int \
				or not animation_next is Dictionary:
			push_error("NPC 绑定记录字段不合法：%s" % record.resource_path)
			return null
		if id != records.size() or sprite_id < 0 or sprite_id > 255 or interaction < 0 or \
				interaction > 255 or movement_gate < 0 or movement_gate > 255:
			push_error("NPC 绑定记录不合法：id %d" % id)
			return null
		for action: Variant in animation_next:
			var next: Variant = animation_next[action]
			if not action is int or action < 0 or not next is int or next == 0 or next < -3:
				push_error("NPC 动画结束行为不合法：id %d" % id)
				return null
		var name: Variant = names.get(id)
		var name_source := "verified-mapping"
		if name == null:
			name_source = "unmapped"
		records.append({
			"record_index": id,
			"name_source": name_source,
			"name_text": name,
			"field_sprite_id": sprite_id,
			"interaction_code": interaction,
			"idle_movement_gate": movement_gate,
			"animation_next": animation_next.duplicate(),
		})
	return records


func text(source_id: String) -> Variant:
	if not _begin_load():
		return null
	if not _assets.has_text(source_id):
		push_error("文本资源未登记：%s（不是 Unicode 待转换）" % source_id)
		return null
	var data: Variant = _assets.load_text(source_id)
	if not data is Dictionary:
		push_error("文本资源无法加载：%s" % source_id)
		return null
	return data.duplicate(true)


func dialogue(source_id: String) -> Variant:
	var doc: Variant = text(source_id)
	if doc == null:
		return null
	if doc.get("schema") != "battlemonster.cht.runtime.v1" or not doc.get("groups") is Array:
		push_error("CHT runtime 契约不兼容：%s" % source_id)
		return null
	for group: Variant in doc.groups:
		if not group is Dictionary or not group.get("records") is Array:
			push_error("CHT runtime 契约不兼容：%s" % source_id)
			return null
		for record: Variant in group.records:
			if not record is Dictionary or not record.has("text") or \
					not (record.text == null or record.text is String) or \
					not record.get("text_status") is String or \
					(record.text == null and record.text_status != "unmapped"):
				push_error("CHT runtime 契约不兼容：%s" % source_id)
				return null
	return doc


## 事件表里有没有这一号：原生 `Evt_stdSTYLE:20` 用 `JC_memGET(evt/evtNNNN.qst) == nullptr`
## 判「没有这个事件资源」，`Evt_stdINIT:33` 据此把 `EvtData.step_index` 置 −1 安静收尾。
## 只查 `initialize()` 已经收进来的那张总表，不做加载/转换。
func has_event(id: int) -> bool:
	return _events.has(id)


func event(id: int) -> Variant:
	if not _begin_load():
		return null
	if not _events.has(id):
		push_error("剧情资源未登记：%d" % id)
		return null
	var doc: Variant = _events[id]
	if doc is String:
		doc = text(doc)
	if doc == null:
		return null
	if not doc is Dictionary or not doc.get("actions") is Array or \
			not doc.get("preserved_data") is String or not doc.get("trigger") is Dictionary:
		push_error("剧情资源格式不合法：%d" % id)
		return null
	if not _valid_event_step(doc.trigger):
		push_error("剧情资源格式不合法：%d" % id)
		return null
	for index: int in doc.actions.size():
		if not doc.actions[index] is Dictionary or not _valid_event_step(doc.actions[index]):
			push_error("剧情资源步骤不合法：%d" % id)
			return null
	return doc


func _valid_event_step(step: Dictionary) -> bool:
	if not step.get("kind") is String or \
			not step.get("arguments") is Array or step["arguments"].size() != 5:
		return false
	for index: int in step.arguments.size():
		if not _integer(step.arguments[index]) or step.arguments[index] < -32768 or step.arguments[index] > 32767:
			return false
	return true


func quest_label(id: Variant) -> Variant:
	if id == null:
		return "未设置事件提示（不是任务完成状态）"
	if not _integer(id):
		push_error("事件提示编号必须是整数")
		return null
	if id == -1:
		return ""
	var doc: Variant = text("evt/evtlist.fxt")
	if doc == null:
		return null
	if not doc.get("records") is Array:
		push_error("事件提示契约不兼容：evt/evtlist.fxt")
		return null
	for record: Variant in doc.records:
		if record is Dictionary and record.get("index") == id:
			if not record.has("text") or not (record.text == null or record.text is String):
				push_error("事件提示契约不兼容：evt/evtlist.fxt")
				return null
			if record.text != null:
				return record.text
			return "【原文待 Unicode 转换：evt/evtlist.fxt #%d】" % int(id)
	push_error("事件提示记录不存在：evt/evtlist.fxt #%d" % int(id))
	return null


func _valid_map_name(info: Dictionary) -> bool:
	return info.get("schema") == "battlemonster.mif.runtime" and info.get("schema_version") == 1 and \
		info.has("name_text") and (info.name_text == null or info.name_text is String) and \
		info.get("name_text_status") is String


## 通行格由地图 Scene 的根节点元数据提供（`resource_catalog.load_map_terrain`），
## 每格保留原生原始字节，低 3 位是通行掩码。
func _valid_terrain(terrain: Variant) -> bool:
	if not terrain is Dictionary or not _integer(terrain.get("width_tiles")) or \
			not _integer(terrain.get("height_tiles")) or terrain.width_tiles <= 0 or \
			terrain.height_tiles <= 0:
		return false
	return _valid_grid(terrain.get("cell_flags"), int(terrain.width_tiles),
		int(terrain.height_tiles))


func _valid_grid(grid: Variant, width: int, height: int) -> bool:
	if not grid is Array or grid.size() != height:
		return false
	for row: Variant in grid:
		if not row is Array or row.size() != width:
			return false
		for value: Variant in row:
			if not _integer(value):
				return false
	return true


func _integer(value: Variant) -> bool:
	# Converted numeric payloads may be integral floats in the native .tres.
	return value is int or (value is float and is_finite(value) and value == floor(value))


func _begin_load() -> bool:
	if not is_instance_valid(_assets):
		push_error("世界资源尚未初始化")
		return false
	return true
