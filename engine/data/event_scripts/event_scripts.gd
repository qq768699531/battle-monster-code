extends Resource
class_name EventScripts
const ResourcePaths = preload("res://engine/data/resource_paths/resource_paths.gd")

## 事件脚本集合：事件号 → 触发条件、有序动作与保留数据。
##
## 剧情按数值 id 全局寻址；目录中的 *.event.tres 可以按内容拆分，加载时合并并拒绝重复 id。
## 场景传入独立 EventScripts 时仍完全替换默认内容，不自动混入默认目录。

@export var scripts: Dictionary = {}
@export_dir var fragments_directory: String = ""


func script_for(id: int) -> Variant:
	var merged: Variant = collect_scripts()
	if merged == null:
		return null
	return merged.get(id)


func collect_scripts() -> Variant:
	var merged := scripts.duplicate()
	if not fragments_directory.is_empty() and not _collect_directory(fragments_directory, merged):
		return null
	return merged


func _collect_directory(path: String, merged: Dictionary) -> bool:
	var directory := DirAccess.open(path)
	if directory == null:
		push_error("事件内容目录无法打开：%s" % path)
		return false
	for file: String in ResourcePaths.list_files(path):
		if not file.ends_with(".event.tres"):
			continue
		var fragment := load(path.path_join(file)) as EventScripts
		if fragment == null or not fragment.fragments_directory.is_empty():
			push_error("事件内容资源不合法：%s" % path.path_join(file))
			return false
		for id: Variant in fragment.scripts:
			if not id is int or id < 0:
				push_error("事件编号不合法：%s" % path.path_join(file))
				return false
			if merged.has(id):
				push_error("事件编号重复：%d" % id)
				return false
			merged[id] = fragment.scripts[id]
	for subdirectory: String in directory.get_directories():
		if not _collect_directory(path.path_join(subdirectory), merged):
			return false
	return true
