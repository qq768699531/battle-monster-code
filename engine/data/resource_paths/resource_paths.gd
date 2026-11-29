extends RefCounted
## `res://` 目录扫描在「编辑器」和「导出包」里给出的文件名不一样，这里统一还原成逻辑名。
##
## 导出时 Godot 会把文本资源换成二进制：
## - `.tres`／`.tscn`／`.gd` → 内容进 `.godot/exported/<hash>/…` 的 `.res`／`.scn`／`.gdc`，
##   原路径位置留下 `<原名>.remap`；
## - 导入资源（贴图、`.ogg`）→ 内容进 `.godot/imported/<hash>/….ctex`／`.oggvorbisstr`，
##   原路径位置留下 `<原名>.import`。
##
## 所以导出包里 `DirAccess.get_files()` 拿到的是 `<原名>.remap`／`<原名>.import`，
## 直接 `ends_with(".tres")` 一律为假（导出 exe 启动时报
## `Gameplay object tree is empty: res://content/monsters` 就是这个原因）。
## 扫描时先还原逻辑名再判扩展名；`load()` 仍用还原后的原路径——引擎自己按
## `.remap`／`.import` 重定向到真正的二进制文件，编辑器与导出包都能加载。

## 编辑器生成的侧车文件（`<脚本>.gd.uid`），不是资源本身。
const SIDECAR_SUFFIX := ".uid"
## 导出包里替换“原文件”的两个后缀。
const REMAP_SUFFIX := ".remap"
const IMPORT_SUFFIX := ".import"


## 目录项 → 逻辑文件名；不是资源（侧车文件）时返回空串。
static func logical_file_name(file_name: String) -> String:
	if file_name.ends_with(SIDECAR_SUFFIX):
		return ""
	if file_name.ends_with(REMAP_SUFFIX) or file_name.ends_with(IMPORT_SUFFIX):
		return file_name.get_basename()
	return file_name


## 目录里的逻辑文件名：去重、排序（`DirAccess` 的枚举顺序不保证稳定）。
## 目录不存在时返回空列表，不报错（与 `DirAccess.open()` 失败同义）。
static func list_files(dir_path: String) -> PackedStringArray:
	var result := PackedStringArray()
	var directory := DirAccess.open(dir_path)
	if directory == null:
		return result
	var seen := {}
	for file_name: String in directory.get_files():
		var logical := logical_file_name(file_name)
		if logical.is_empty() or seen.has(logical):
			continue
		seen[logical] = true
		result.append(logical)
	result.sort()
	return result
