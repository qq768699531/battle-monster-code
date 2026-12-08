extends RefCounted
## 用户目录迁移：Godot **默认布局**（`%APPDATA%\Godot\app_userdata\<项目名>`）→ **发布版布局**。
##
## 发布版按官方 `Data paths` 的做法打开 `application/config/use_custom_user_dir`，`user://` 变成
## `%APPDATA%\BattleMonster`，不再嵌在 Godot 的共享层下面。老玩家的存档与设置还在默认布局里，
## 所以首次启动时搬一次：
## - 按文件名逐个复制，**目标已存在的绝不覆盖**（新目录才是事实来源）；
## - 复制完写 `.migrated-from-default-user-dir` 标记（内容是来源目录），以后不再搬——玩家在新目录
##   里删掉的档不会被旧目录"复活"；
## - 旧目录原样保留，不删任何东西。
##
## 页面：见 `docs\wiki\workflow\pitfalls.md` 的「启动就停在空间不足」条目。

## 迁移标记：存在即表示这个用户目录已经搬过。
const MARKER_FILE := ".migrated-from-default-user-dir"
## 默认布局里 Godot 的目录名：Windows／macOS 是 `Godot`，Linux 是全小写 `godot`。
const DEFAULT_LAYOUT_DIRS := ["Godot", "godot"]


## 搬一次；返回搬过来的文件数，不需要搬时为 0，失败时为负的 Godot Error。
## `target`／`base` 只为用例服务：真实调用都留空，用当前的 `user://` 与它的上一级。
static func migrate(file_names: Array[String], target := "", base := "") -> int:
	# 移动端 / Web 的 `user://` 是应用私有或虚拟文件系统，不存在旧布局（也不适合 globalize）。
	if target.is_empty() and not OS.has_feature("pc"):
		return 0
	var into := target
	if target.is_empty():
		into = OS.get_user_data_dir()
	into = into.rstrip("/")
	if into.is_empty() or FileAccess.file_exists(into.path_join(MARKER_FILE)):
		return 0
	var legacy := legacy_directory(into, base)
	if legacy.is_empty() or not DirAccess.dir_exists_absolute(legacy):
		return 0
	var error := DirAccess.make_dir_recursive_absolute(into)
	if error != OK:
		push_error("Cannot create migration target %s: %s" % [into, error_string(error)])
		return -error
	var copied := 0
	for file_name: String in file_names:
		var source := legacy.path_join(file_name)
		if not FileAccess.file_exists(source):
			continue
		var destination := into.path_join(file_name)
		if FileAccess.file_exists(destination):
			continue
		var temporary := into.path_join(".migration-" + file_name + ".tmp")
		error = DirAccess.copy_absolute(source, temporary)
		if error != OK:
			push_error("Cannot copy legacy file %s: %s" % [source, error_string(error)])
			return -error
		error = DirAccess.rename_absolute(temporary, destination)
		if error != OK:
			push_error("Cannot move migrated file to %s: %s" % [destination, error_string(error)])
			return -error
		copied += 1
	error = _write_marker(into, legacy)
	if error != OK:
		push_error("Cannot write migration marker in %s: %s" % [into, error_string(error)])
		return -error
	return copied


## 默认布局里这个项目原来的用户目录：`<data_path>/Godot/app_userdata/<项目名>`
## （Windows `%APPDATA%`、macOS `~/Library/Application Support`、Linux `~/.local/share`；
## Linux 上 Godot 的目录名是全小写 `godot`，所以两种拼写都探一下）。
## 存在则返回真实目录，否则返回理论路径。
static func legacy_directory(target: String, base := "") -> String:
	var root := base
	if base.is_empty():
		root = target.get_base_dir()
	root = root.rstrip("/")
	if root.is_empty():
		return ""
	var project := _safe_directory_name(str(ProjectSettings.get_setting("application/config/name", "")))
	if project.is_empty():
		return ""
	for layout: String in DEFAULT_LAYOUT_DIRS:
		var candidate := root.path_join(layout).path_join("app_userdata").path_join(project)
		if DirAccess.dir_exists_absolute(candidate):
			return candidate
	return root.path_join(DEFAULT_LAYOUT_DIRS[0]).path_join("app_userdata").path_join(project)


## Godot 自己建默认目录时会滤掉路径分隔符一类字符（`OS::get_safe_dir_name`），这里照着来。
static func _safe_directory_name(value: String) -> String:
	var name := value.strip_edges()
	for character: String in [":", "*", "?", "\"", "|", "/", "\\"]:
		name = name.replace(character, "_")
	return name.strip_edges()


static func _write_marker(into: String, legacy: String) -> Error:
	var temporary := into.path_join(MARKER_FILE + ".tmp")
	var marker := FileAccess.open(temporary, FileAccess.WRITE)
	if marker == null:
		return FileAccess.get_open_error()
	if not marker.store_string(legacy + "\n"):
		var store_error := marker.get_error()
		marker.close()
		if store_error != OK:
			return store_error
		return ERR_FILE_CANT_WRITE
	marker.flush()
	var error := marker.get_error()
	marker.close()
	if error != OK:
		return error
	return DirAccess.rename_absolute(temporary, into.path_join(MARKER_FILE))
