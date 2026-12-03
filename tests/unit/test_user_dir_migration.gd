extends "res://tests/unit/gut_case.gd"

## 发布版 `user://` 改用产品自己的目录（`application/config/use_custom_user_dir`）后，默认布局
## （`Godot/app_userdata/<项目名>`）里的旧档与设置要搬一次：目标已有不覆盖、搬过不再搬。

const Migration = preload("res://engine/data/user_dir_migration/user_dir_migration.gd")
const FILES: Array[String] = ["native-slot-0.cfg", "native-slot-1.cfg", "setup.cfg"]


func _cleanup(path: String) -> void:
	var folder := DirAccess.open(path)
	if folder == null:
		return
	for child in folder.get_directories():
		_cleanup(path.path_join(child))
	for child in folder.get_files():
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path.path_join(child)))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


func _write(path: String, text: String) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(text)
	file.close()


func test_migrates_legacy_files_once_without_overwriting() -> void:
	var root := "user://user-dir-migration-%d-%d" % [OS.get_process_id(), Time.get_ticks_usec()]
	var project := str(ProjectSettings.get_setting("application/config/name"))
	var legacy := root.path_join("Godot").path_join("app_userdata").path_join(project)
	var target := root.path_join("BattleMonster")
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(legacy))
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(target))
	_write(legacy.path_join("native-slot-0.cfg"), "legacy-slot")
	_write(legacy.path_join("setup.cfg"), "legacy-settings")
	_write(target.path_join("setup.cfg"), "current-settings")
	assert_eq(Migration.migrate(FILES, target, root), 1, "只搬目标里缺的那一份")
	assert_eq(FileAccess.get_file_as_string(target.path_join("native-slot-0.cfg")), "legacy-slot",
		"旧存档搬到新目录")
	assert_eq(FileAccess.get_file_as_string(target.path_join("setup.cfg")), "current-settings",
		"目标已有的设置不被覆盖")
	DirAccess.remove_absolute(target.path_join("native-slot-0.cfg"))
	assert_eq(Migration.migrate(FILES, target, root), 0, "搬过一次（有标记）就不再搬")
	assert_false(FileAccess.file_exists(target.path_join("native-slot-0.cfg")), "删除的存档不会复活")
	_cleanup(root)


func test_failed_copy_retries_without_marking_migration_complete() -> void:
	var root := "user://user-dir-migration-%d-%d" % [OS.get_process_id(), Time.get_ticks_usec()]
	var project := str(ProjectSettings.get_setting("application/config/name"))
	var legacy := root.path_join("Godot").path_join("app_userdata").path_join(project)
	var target := root.path_join("BattleMonster")
	DirAccess.make_dir_recursive_absolute(legacy)
	DirAccess.make_dir_recursive_absolute(target.path_join(".migration-setup.cfg.tmp"))
	_write(legacy.path_join("native-slot-0.cfg"), "legacy-slot")
	_write(legacy.path_join("setup.cfg"), "legacy-settings")
	assert_lt(Migration.migrate(FILES, target, root), 0, "复制失败时阻止启动")
	assert_push_error("Cannot copy legacy file")
	assert_engine_error('Condition "err != OK" is true')
	assert_false(FileAccess.file_exists(target.path_join(Migration.MARKER_FILE)), "失败不写完成标记")
	assert_eq(FileAccess.get_file_as_string(target.path_join("native-slot-0.cfg")), "legacy-slot")
	DirAccess.remove_absolute(target.path_join(".migration-setup.cfg.tmp"))
	assert_eq(Migration.migrate(FILES, target, root), 1, "下次只复制尚未完成的文件")
	assert_eq(FileAccess.get_file_as_string(target.path_join("setup.cfg")), "legacy-settings")
	assert_eq(Migration.migrate(FILES, target, root), 0, "成功后不再重试")
	_cleanup(root)


func test_failed_marker_can_be_retried() -> void:
	var root := "user://user-dir-migration-%d-%d" % [OS.get_process_id(), Time.get_ticks_usec()]
	var project := str(ProjectSettings.get_setting("application/config/name"))
	var legacy := root.path_join("Godot").path_join("app_userdata").path_join(project)
	var target := root.path_join("BattleMonster")
	DirAccess.make_dir_recursive_absolute(legacy)
	DirAccess.make_dir_recursive_absolute(target.path_join(Migration.MARKER_FILE + ".tmp"))
	_write(legacy.path_join("setup.cfg"), "legacy-settings")
	assert_lt(Migration.migrate(FILES, target, root), 0, "标记写入失败时阻止启动")
	assert_push_error("Cannot write migration marker")
	assert_false(FileAccess.file_exists(target.path_join(Migration.MARKER_FILE)))
	DirAccess.remove_absolute(target.path_join(Migration.MARKER_FILE + ".tmp"))
	assert_eq(Migration.migrate(FILES, target, root), 0, "已复制文件不会被覆盖")
	assert_true(FileAccess.file_exists(target.path_join(Migration.MARKER_FILE)))
	_cleanup(root)
