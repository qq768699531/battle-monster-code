extends "res://tests/unit/gut_case.gd"

## 规则：信号连接要么在构造期（`_ready()`／`_init()`）接一次，要么写在「只建一次」的守卫里
## （`if x == null:`／`if not dict.has(id):`）。在 `present()`／`refresh()`／`sync()` 这类
## 会被反复调用的函数里裸连，第二次调用就会重复触发同一个回调——商店页就这样炸过一次，
## 用 `is_connected` 兜底只是掩盖。
##
## 需要在重复调用的路径上、又只建一次的对象：把创建与连接放进判空守卫，或收进
## `_actor_view()` 这类「取不到就建」的辅助函数。

## 会被反复调用的函数名。
const REPEATED := ["present", "_present", "show", "open", "_open", "refresh", "_refresh",
	"bind", "_bind", "sync", "_sync", "update", "_update", "draw", "_draw"]


func test_no_unguarded_signal_connections_in_repeated_functions() -> void:
	var offenders: Array[String] = []
	for root: String in ["res://game", "res://engine"]:
		_scan(root, offenders)
	assert_eq(offenders, [], "这些位置在重复调用的函数里裸连信号：\n" + "\n".join(offenders))


func _scan(dir_path: String, offenders: Array[String]) -> void:
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return
	for name: String in dir.get_files():
		if name.ends_with(".gd"):
			_check(dir_path.path_join(name), offenders)
	for sub: String in dir.get_directories():
		_scan(dir_path.path_join(sub), offenders)


func _check(path: String, offenders: Array[String]) -> void:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return
	var lines: Array[String] = []
	while not file.eof_reached():
		lines.append(file.get_line())
	file.close()
	var current := ""
	for index in range(lines.size()):
		var line: String = lines[index]
		var start := line.strip_edges(true, false)
		if start.begins_with("func "):
			var rest := start.substr(5)
			var cut := rest.find("(")
			current = rest
			if cut > 0:
				current = rest.substr(0, cut)
		if not line.contains(".connect(") or not (current in REPEATED):
			continue
		if _creation_guarded(lines, index):
			continue
		offenders.append("%s:%d [%s]" % [path, index + 1, current])


## 向上找缩进更小、离它最近的那条 `if`：命中判空/判存在就说明这段只跑一次。
func _creation_guarded(lines: Array[String], index: int) -> bool:
	var indent := _indent(lines[index])
	for probe in range(index - 1, -1, -1):
		var text: String = lines[probe]
		if text.strip_edges().is_empty():
			continue
		if _indent(text) >= indent:
			continue
		var start := text.strip_edges(true, false)
		if not start.begins_with("if "):
			continue
		var condition := start.substr(3)
		return condition.contains("== null") or condition.contains("is null") or \
			condition.contains(".has(")
	return false


## 只比相对深度：制表符与空格都算一级（本仓用制表符，这里容忍混排）。
func _indent(text: String) -> int:
	var count := 0
	for index in range(text.length()):
		var character := text[index]
		if character != "\t" and character != " ":
			break
		count += 1
	return count
