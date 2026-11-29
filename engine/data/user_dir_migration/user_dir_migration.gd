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
## 要搬的用户文件：原生双槽存档（`SaveStore`）与设置项（`PrimeSettingsStore`）。
const MIGRATED_FILES := ["native-slot-0.cfg", "native-slot-1.cfg", "setup.cfg"]
## 默认布局里 Godot 的目录名：Windows／macOS 是 `Godot`，Linux 是全小写 `godot`。
const DEFAULT_LAYOUT_DIRS := ["Godot", "godot"]


## 搬一次；返回搬过来的文件数（不需要搬、没有旧目录、两者都不写时为 0，不是致命路径）。
## `target`／`base` 只为用例服务：真实调用都留空，用当前的 `user://` 与它的上一级。
static func migrate(target := "", base := "") -> int:
	# 移动端 / Web 的 `user://` 是应用私有或虚拟文件系统，不存在旧布局（也不适合 globalize）。
	if target.is_empty() and not OS.has_feature("pc"):
		return 0
	var into := (target if not target.is_empty() else OS.get_user_data_dir()).rstrip("/")
	if into.is_empty() or FileAccess.file_exists(into.path_join(MARKER_FILE)):
		return 0
	var legacy := legacy_directory(into, base)
	if legacy.is_empty() or not DirAccess.dir_exists_absolute(legacy):
		return 0
	DirAccess.make_dir_recursive_absolute(into)
	var copied := 0
	for file_name: String in MIGRATED_FILES:
		var source := legacy.path_join(file_name)
		if not FileAccess.file_exists(source):
			continue
		var destination := into.path_join(file_name)
		if FileAccess.file_exists(destination):
			continue
		if DirAccess.copy_absolute(source, destination) == OK:
			copied += 1
	_write_marker(into, legacy)
	return copied


## 默认布局里这个项目原来的用户目录：`<data_path>/Godot/app_userdata/<项目名>`
## （Windows `%APPDATA%`、macOS `~/Library/Application Support`、Linux `~/.local/share`；
## Linux 上 Godot 的目录名是全小写 `godot`，所以两种拼写都探一下）。
## 存在则返回真实目录，否则返回理论路径。
static func legacy_directory(target: String, base := "") -> String:
	var root := (base if not base.is_empty() else target.get_base_dir()).rstrip("/")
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


static func _write_marker(into: String, legacy: String) -> void:
	var marker := FileAccess.open(into.path_join(MARKER_FILE), FileAccess.WRITE)
	if marker == null:
		return
	marker.store_line(legacy)
	marker.close()
