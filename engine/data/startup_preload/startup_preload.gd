extends RefCounted
## 启动预载：把「第一次进入才解码」的场景与音频提前加载，消掉战斗入场、图鉴翻页、换图、
## 技能首次播放、菜单首次打开时的首次触发卡顿（条目 bm-P2-323）。
##
## 装载方式只有一种：**主线程同步** `load()`。每次 `advance()` 固定装
## `MAIN_THREAD_LOADS_PER_FRAME` 个，没有工作线程（Web 导出是单线程，本来也用不了线程）。
##
## 清单按三档排，顺序即优先级：
## - 欢迎档（`DIRECT_WELCOME_GROUPS`）：共用组件、开场 ANI、音乐、战斗 UI、菜单、野外。
## - 地图档（内容配置的地图目录）：地形场景与 TileSet。它要建 `TileMapLayer` + `TileSet`，
##   单项就要 4–8 ms，单独一档装，不和菜单／战斗 UI 挤在同一帧。
## - 后台档（`BACKGROUND_GROUPS`）：角色与怪物 ANI。欢迎页之后才走，不占进度条。
##
## 各组根目录展开后互不重叠：扫描某个组时，遇到另一个组的根目录就不再往下走，交给那个组。
## 所以同一份资源只会在清单里出现一次（`game/field` 扫到 `map_set` 就把它留给地图档），
## 组的边界也不会因为目录嵌套而被改变。

## 清单按目录扫描，扩展名不带点（与 `String.get_extension()` 的返回形态一致）。
const SCENE_EXTENSION := "tscn"
const RESOURCE_EXTENSION := "tres"
const AUDIO_STREAM_EXTENSION := "ogg"
## 导出包里文本资源是 `<原名>.remap`、导入资源是 `<原名>.import`：扫描前先还原逻辑名，
## 否则导出 exe 的预载清单会是空的（编辑器里照旧）。
const ResourcePaths = preload("res://engine/data/resource_paths/resource_paths.gd")

## 每次 `advance()` 同步装的条目数：地形场景 4–8 ms、怪物 ANI 平均 8 ms（本机冷加载实测），
## 取 3 时最坏帧 20–40 ms；这是欢迎页（静态画面＋进度条）可以接受的代价。
const MAIN_THREAD_LOADS_PER_FRAME := 3

## 共用界面组件：`7fac0bd` 取消 `ui/` 分类后组件按使用方归档，其中 `battle/`、`menu/`、`field/`
## 已由各自的分组覆盖，这一组只负责 `core/`。
const GROUP_COMPONENTS := "res://engine"
## 启动与标题 ANI：`d7d61df` 之后入口是根目录 `main.tscn`，展示与标题模块都在 `prime/`。
const GROUP_ANI := "res://game/prime"
const GROUP_AUDIO := "res://content/audio/ogg"
const GROUP_BATTLE_UI := "res://game/battle"
const GROUP_MENU := "res://game/menu"
const GROUP_FIELD := "res://game/field"
const GROUP_ACTORS := "res://content/actors"
const GROUP_MONSTERS := "res://content/monsters"

## 第一档：欢迎页期间走完，进度条只反映它。
const DIRECT_WELCOME_GROUPS := [
	GROUP_COMPONENTS,
	GROUP_ANI,
	GROUP_AUDIO,
	GROUP_BATTLE_UI,
	GROUP_MENU,
	GROUP_FIELD,
]

## 第二档（欢迎页之后继续后台走，不占用户时间）：角色与怪物 ANI。
## 怪物 ANI 不能从清单里删——图鉴翻页与技能首次播放靠它。
const BACKGROUND_GROUPS := [
	GROUP_ACTORS,
	GROUP_MONSTERS,
]

var _roots := PackedStringArray()
var _paths := PackedStringArray()
## 已装载的资源必须**留着强引用**：Godot 的资源缓存只是弱引用，取回后立刻丢掉引用的话资源会被释放、
## 缓存条目一起消失，等于没预载。实测（`ResourceLoader.has_cached`）不保留时地图／ANI／音频全部 false。
var _retained: Array[Resource] = []
## 直接档（`DIRECT_WELCOME_GROUPS`）的条目数：`_paths` 里这一段之后是地图档。
var _direct_welcome_total := 0
## 欢迎档（直接档 + 地图档）的条目数：进度条的分母，之后是后台档。
var _welcome_total := 0
var _index := 0
var _finished := 0
var _welcome_finished := 0
var _planned := false
## 三个档里声明过的全部组根：扫描时用来认出「这里是别的组的地盘」。
var _group_roots := {}
## 已经扫过的组根：同一个目录被写进两个档时也只扫一次。
var _scanned_roots := {}
var _map_directory: String


func _init(map_directory: String) -> void:
	_map_directory = map_directory


## 清单顺序是测试的回归点：首组是共用 UI 组件，末组是怪物 ANI。
func roots() -> PackedStringArray:
	_build()
	return _roots


func total() -> int:
	_build()
	return _paths.size()


func finished_count() -> int:
	_build()
	return _finished


func is_finished() -> bool:
	_build()
	return _finished >= _paths.size()


## 欢迎页进度条的进度（0–1）：只算第一档，第一档走完后恒为 1.0。
## 第二档在欢迎页之后才走，不反馈给进度条（否则进度条会停在三成左右，看起来像卡住）。
func ratio() -> float:
	_build()
	if _welcome_total == 0:
		return 1.0
	return clampf(float(_welcome_finished) / float(_welcome_total), 0.0, 1.0)


## 每帧调一次：先把直接档补到本帧的额度，再按同一额度推进地图档／后台档。
func advance() -> void:
	_build()
	_load_until(mini(_index + MAIN_THREAD_LOADS_PER_FRAME, _direct_welcome_total))
	_load_paced()


## 装载 `_index` 到 `limit` 之前的条目。每项只 load 一次并留住强引用；
## 位置在欢迎档之内的计入进度条分子。
func _load_until(limit: int) -> void:
	while _index < limit:
		_retain(load(_paths[_index]))
		_index += 1
		if _index <= _welcome_total:
			_welcome_finished += 1
		_finished += 1


## 直接档装完才开始地图档：地形场景会连带把 `TileSet` 读进来，和菜单／战斗 UI 挤在一帧
## 会把欢迎页的峰值翻倍。地图档装完后同一帧继续推进后台档。
func _load_paced() -> void:
	if _index < _direct_welcome_total:
		return
	_load_until(mini(_index + MAIN_THREAD_LOADS_PER_FRAME, _welcome_total))
	if _index >= _welcome_total:
		_load_until(mini(_index + MAIN_THREAD_LOADS_PER_FRAME, _paths.size()))


## 留住强引用（`_retained` 的说明见字段定义）；空资源（加载失败）不入表。
func _retain(resource: Resource) -> void:
	if resource != null:
		_retained.append(resource)


## 退出时放掉强引用：强制终止（`--quit-after`）不会走资源缓存回收，留着会报 ObjectDB 泄漏。
func release() -> void:
	_retained.clear()


## 扫描扩展到目录里。音频只扫流文件，地图目录同时扫地形场景与资源；其余目录只扫场景。
func _extensions_of(root: String) -> PackedStringArray:
	if root == _map_directory:
		return PackedStringArray([SCENE_EXTENSION, RESOURCE_EXTENSION])
	match root:
		GROUP_AUDIO:
			return PackedStringArray([AUDIO_STREAM_EXTENSION])
		_:
			return PackedStringArray([SCENE_EXTENSION])


func _build() -> void:
	if _planned:
		return
	_planned = true
	if _map_directory.is_empty():
		push_error("Startup preload map directory is not configured")
		return
	var paced_welcome_groups := [_map_directory]
	# 先把所有组根登记下来：扫外层组时要能认出哪个子目录属于别的组。
	for groups: Array in [DIRECT_WELCOME_GROUPS, paced_welcome_groups, BACKGROUND_GROUPS]:
		for root: String in groups:
			_group_roots[root] = true
	for root in DIRECT_WELCOME_GROUPS:
		_append_group(root)
	_direct_welcome_total = _paths.size()
	for root in paced_welcome_groups:
		_append_group(root)
	_welcome_total = _paths.size()
	for root in BACKGROUND_GROUPS:
		_append_group(root)


## 同一个根只扫一次：组表里重复写同一个目录也不会让资源进清单两次。
func _append_group(root: String) -> void:
	if _scanned_roots.has(root):
		return
	_scanned_roots[root] = true
	_roots.append(root)
	var found := PackedStringArray()
	_collect(root, _extensions_of(root), found)
	# 排序保证清单确定：`DirAccess` 的枚举顺序不保证稳定。
	found.sort()
	_paths.append_array(found)


func _collect(root: String, extensions: PackedStringArray, found: PackedStringArray) -> void:
	if DirAccess.open(root) == null:
		push_error("Startup preload directory is missing: %s" % root)
		return
	for file_name in ResourcePaths.list_files(root):
		if extensions.has(file_name.get_extension()):
			found.append(root.path_join(file_name))
	for directory_name in DirAccess.get_directories_at(root):
		var child := root.path_join(directory_name)
		# 另一个组的根目录归那个组，本组不再往里扫。
		if _group_roots.has(child):
			continue
		_collect(child, extensions, found)
