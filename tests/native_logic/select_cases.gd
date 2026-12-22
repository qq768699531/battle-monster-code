extends "res://addons/gut/hook_script.gd"


## 同一套件还可能包含素材与布局测试。按清单精确选择，避免运行无关用例。
func run() -> void:
	var cases := FileAccess.open("res://tests/native_logic/execution.tsv", FileAccess.READ)
	var selected := {}
	while cases.get_position() < cases.get_length():
		var row := cases.get_csv_line("\t")
		if row.size() == 5 and row[1].ends_with(".gd"):
			if not selected.has(row[1]):
				selected[row[1]] = {}
			selected[row[1]][row[2]] = true
	for suite in gut.get_test_collector().scripts:
		var file: String = suite.path.get_file()
		var names: Dictionary = selected.get(file, {})
		suite.tests = suite.tests.filter(func(item): return names.has(item.name))
		if names.is_empty() or suite.tests.size() != names.size():
			gut.logger.error("逻辑用例清单与 GUT 收集结果不符 " + file)
			set_exit_code(1)
			abort()
			return
