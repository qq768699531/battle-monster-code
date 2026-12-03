extends RefCounted

## Two independent native ConfigFile slots. The directory must already exist.
## load_slot returns an envelope: status (empty/ready/error), occupied, error,
## progress, and summary. Game-specific defaults, validation and summary are injected by the caller.
## Errors remain occupied and save refuses to overwrite them.
## 两份原生 ConfigFile 存档槽。存档只写 `user://`（%APPDATA%\Godot\app_userdata\<project>），
## 与编辑器共用同一批档，不往可执行文件旁边写。
const FORMAT := "battlemonster.native-save"
const VERSION := 1
## 「能不能存档」的整轮探测次数与间隔：启动时多花几十毫秒，换掉一次误判进不了游戏。
const STORAGE_ATTEMPTS := 3
const STORAGE_RETRY_DELAY_MSEC := 40

var directory: String

var _initial_progress: Callable
var _validate_progress: Callable
var _summarize_progress: Callable


func _init(save_directory: String, initial_progress: Callable,
		validate_progress: Callable, summarize_progress: Callable) -> void:
	directory = save_directory
	_initial_progress = initial_progress
	_validate_progress = validate_progress
	_summarize_progress = summarize_progress


func slot_path(slot: int) -> String:
	return directory.path_join("native-slot-%d.cfg" % slot)


func _result(slot: int, status: String, error: int, progress: Dictionary = {}) -> Dictionary:
	var summary := {}
	if status == "ready":
		summary = _summarize_progress.call(slot, progress)
	return {
		"slot": slot, "status": status, "occupied": status != "empty",
		"error": error, "progress": progress, "summary": summary,
	}


func _read(path: String, slot: int) -> Dictionary:
	var config := ConfigFile.new()
	var error := config.load(path)
	if error != OK:
		return _result(slot, "error", error)
	if config.get_value("save", "format", null) != FORMAT or \
			config.get_value("save", "version", null) != VERSION or \
			config.get_value("save", "slot", null) != slot:
		return _result(slot, "error", ERR_INVALID_DATA)
	var progress: Variant = config.get_value("save", "progress", null)
	if not _validate_progress.call(progress, slot):
		return _result(slot, "error", ERR_INVALID_DATA)
	return _result(slot, "ready", OK, progress.duplicate(true))


func load_slot(slot: int) -> Dictionary:
	if slot not in [0, 1]:
		return _result(slot, "error", ERR_INVALID_PARAMETER)
	var folder := DirAccess.open(directory)
	if folder == null:
		return _result(slot, "error", DirAccess.get_open_error())
	var filename := slot_path(slot).get_file()
	if folder.dir_exists(filename):
		return _result(slot, "error", ERR_FILE_CANT_READ)
	if not folder.file_exists(filename):
		var backup := slot_path(slot) + ".backup"
		if folder.dir_exists(backup.get_file()):
			return _result(slot, "error", ERR_FILE_CANT_READ)
		if folder.file_exists(backup.get_file()):
			var recovered := _read(backup, slot)
			if recovered.status == "ready":
				recovered["recovered_from_backup"] = true
			return recovered
		var progress: Variant = _initial_progress.call(slot)
		if not progress is Dictionary:
			push_error("SaveStore initial progress provider must return a Dictionary")
			return _result(slot, "error", ERR_INVALID_DATA)
		return _result(slot, "empty", OK, progress)
	return _read(slot_path(slot), slot)


func slot_summary(slot: int) -> Dictionary:
	var result := load_slot(slot)
	result.erase("progress")
	return result


func delete_slot(slot: int) -> int:
	if slot not in [0, 1]:
		return ERR_INVALID_PARAMETER
	var existing := load_slot(slot)
	if existing.status == "error":
		return existing.error
	if existing.status == "empty":
		return OK
	var path := slot_path(slot)
	var backup := path + ".backup"
	if DirAccess.dir_exists_absolute(ProjectSettings.globalize_path(backup)):
		return ERR_FILE_CANT_WRITE
	if FileAccess.file_exists(backup):
		var error := DirAccess.remove_absolute(ProjectSettings.globalize_path(backup))
		if error != OK:
			return error
	if not FileAccess.file_exists(path):
		return OK
	return DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


func slots() -> Array:
	return [slot_summary(0), slot_summary(1)]


## 原生 `Prime_NotSpace`（361/362）的判据：能不能在存档目录里写下一份存档大小的块。
##
## 探测前先把目录建出来（全新安装、或启动时 `user://` 还没建会让 `DirAccess.open()` 直接
## 失败，那并不是「空间不足」）；写完删不掉也不算失败——删除只是收尾，能写已经证明可写，
## Windows 上杀软／索引器会短暂占用刚写完的临时文件；写失败在 `_probe_write` 里还会重试一次。
## 整轮再重试 `STORAGE_ATTEMPTS` 次：前几次失败大多是瞬时占用，真写不进去才把错误交给启动页。
func check_storage() -> int:
	var error := OK
	for attempt in range(STORAGE_ATTEMPTS):
		error = _check_directory(directory)
		if error == OK:
			return OK
		if attempt + 1 < STORAGE_ATTEMPTS:
			OS.delay_msec(STORAGE_RETRY_DELAY_MSEC)
	return error


## 在一个目录里真写一次探测块；返回 `OK` 表示能存档。
func _check_directory(target: String) -> int:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(target))
	var folder := DirAccess.open(target)
	if folder == null:
		return DirAccess.get_open_error()
	for slot in range(2):
		if folder.dir_exists(slot_path(slot).get_file()):
			return ERR_FILE_CANT_WRITE
	var path := target.path_join(_probe_name())
	if FileAccess.file_exists(path) or folder.dir_exists(path.get_file()):
		return ERR_ALREADY_EXISTS
	var error := _probe_write(path)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	return error


func _probe_name() -> String:
	return ".prime-storage-%d-%d.tmp" % [OS.get_process_id(), Time.get_ticks_usec()]


## 写一个两倍存档大小的块并核对长度；失败重试一次（新目录首次打开可能被外部短暂占用）。
func _probe_write(path: String) -> int:
	var bytes := PackedByteArray()
	bytes.resize(2 * 9576)
	var last_error := ERR_FILE_CANT_WRITE
	for attempt in range(2):
		var probe := FileAccess.open(path, FileAccess.WRITE)
		if probe == null:
			last_error = FileAccess.get_open_error()
			continue
		probe.store_buffer(bytes)
		probe.flush()
		var error := probe.get_error()
		if error == OK and probe.get_length() != bytes.size():
			error = ERR_FILE_CANT_WRITE
		probe.close()
		if error == OK:
			return OK
		last_error = error
	return last_error


## Write and validate a same-directory staging file before replacing the slot.
## Windows 的 rename 会先删除目标；先验证备份，主文件缺失时由 load_slot 恢复。
## Interrupted staging files are never treated as committed progress.
func save(slot: int, progress: Dictionary) -> int:
	if slot not in [0, 1]:
		return ERR_INVALID_PARAMETER
	if not _validate_progress.call(progress, slot):
		return ERR_INVALID_DATA
	var existing := load_slot(slot)
	if existing["status"] == "error":
		return existing["error"]
	var path := slot_path(slot)
	var pending := path + ".pending"
	var config := ConfigFile.new()
	config.set_value("save", "format", FORMAT)
	config.set_value("save", "version", VERSION)
	config.set_value("save", "slot", slot)
	config.set_value("save", "progress", progress.duplicate(true))
	var error := config.save(pending)
	if error != OK:
		return error
	var verified := _read(pending, slot)
	if verified["status"] != "ready" or not _same_progress(verified["progress"], progress):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(pending))
		return ERR_INVALID_DATA
	# Recheck before committing: a corrupt externally replaced slot must survive.
	existing = load_slot(slot)
	if existing["status"] == "error":
		DirAccess.remove_absolute(ProjectSettings.globalize_path(pending))
		return existing["error"]
	if FileAccess.file_exists(path):
		error = _backup_slot(path, slot, existing["progress"])
		if error != OK:
			DirAccess.remove_absolute(ProjectSettings.globalize_path(pending))
			return error
		var current := _read(path, slot)
		if current.status != "ready" or not _same_progress(current.progress, existing.progress):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(pending))
			return ERR_BUSY
	error = _commit_save(pending, path)
	if error != OK:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(pending))
	return error


func _backup_slot(path: String, slot: int, expected: Dictionary) -> int:
	var backup := path + ".backup"
	var temporary := backup + ".pending"
	if DirAccess.dir_exists_absolute(ProjectSettings.globalize_path(temporary)):
		return ERR_FILE_CANT_WRITE
	var error := DirAccess.copy_absolute(ProjectSettings.globalize_path(path),
		ProjectSettings.globalize_path(temporary))
	if error != OK:
		return error
	var verified := _read(temporary, slot)
	if verified.status != "ready" or not _same_progress(verified.progress, expected):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(temporary))
		return ERR_INVALID_DATA
	error = DirAccess.rename_absolute(ProjectSettings.globalize_path(temporary),
		ProjectSettings.globalize_path(backup))
	if error != OK:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(temporary))
	return error


func _commit_save(pending: String, path: String) -> int:
	return DirAccess.rename_absolute(
		ProjectSettings.globalize_path(pending), ProjectSettings.globalize_path(path))


## ConfigFile 文本往返会把浮点降精度（角色坐标带小数时 6.67706727981567 读回 6.6770673），
## 校验必须按浮点容差比较，否则合法存档会被判成 ERR_INVALID_DATA。
static func _same_progress(before: Variant, after: Variant) -> bool:
	if before is float or after is float:
		if not (before is float or before is int) or not (after is float or after is int):
			return false
		return is_equal_approx(float(before), float(after))
	if before is Dictionary and after is Dictionary:
		if before.size() != after.size():
			return false
		for key: Variant in before:
			if not after.has(key) or not _same_progress(before[key], after[key]):
				return false
		return true
	if before is Array and after is Array:
		if before.size() != after.size():
			return false
		for index in range(before.size()):
			if not _same_progress(before[index], after[index]):
				return false
		return true
	return before == after
