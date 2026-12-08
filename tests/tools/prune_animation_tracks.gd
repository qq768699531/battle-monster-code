extends SceneTree
## 裁剪 ANI 场景里的冗余动画轨（开发工具，不出货）。
##
## 这些场景由 ANI 转换器生成：每个图层存 texture／transform／visible／material／copy_mode
## 五条轨，其中大量轨只有 1 个 key 且值与节点当前属性相同（等价于"重述一遍场景默认值"）。
## 它们对播放没有贡献，却占掉导出包的大头（实测单个怪物场景 462.7 KB → 175.0 KB）。
##
## 判据（行为不变）：轨只有 1 个 key、类型是 value、路径能解析到节点、且
## `节点当前属性 == 该 key 的值`。不满足的一律保留。
## 顺手也会删掉路径解析不到的"死轨"。
##
## 用法（带窗口，别加 --headless）：
##     godot --path . --script res://tests/tools/prune_animation_tracks.gd -- --dry-run
##     godot --path . --script res://tests/tools/prune_animation_tracks.gd -- --apply
## 生成流程里重跑 ANI 转换器之后必须再跑一次本工具。

const ROOTS := [
	"res://content/monsters",
	"res://content/actors",
	"res://game/field/map/map_actor",
]
const APPLY_FLAG := "--apply"


func _initialize() -> void:
	var apply := APPLY_FLAG in OS.get_cmdline_user_args()
	var files := _scene_files()
	var total_before := 0
	var total_after := 0
	var touched := 0
	var pruned_tracks := 0
	var failed := false
	for path: String in files:
		var before := FileAccess.get_file_as_bytes(path).size()
		var packed: PackedScene = load(path)
		if packed == null:
			push_error("无法加载场景：%s" % path)
			failed = true
			continue
		var root: Node = packed.instantiate()
		var scene_pruned := _prune(root)
		pruned_tracks += scene_pruned
		var after := before
		if scene_pruned > 0:
			touched += 1
			after = _repack_scene(root, path, apply, before)
			if after < 0:
				failed = true
				after = before
		root.free()
		total_before += before
		total_after += after
	print("场景 %d 个，改动 %d 个，裁掉 %d 条轨" % [files.size(), touched, pruned_tracks])
	var mode := "dry-run，未写回"
	if apply:
		mode = "已写回"
	print("体积 %.1f MB → %.1f MB（%s）" % [
		total_before / 1048576.0, total_after / 1048576.0, mode])
	if failed:
		quit(1)
	else:
		quit(0)


func _repack_scene(root: Node, path: String, apply: bool, before: int) -> int:
	var scene := PackedScene.new()
	if scene.pack(root) != OK:
		push_error("打包失败：%s" % path)
		return -1
	if not apply:
		return before
	var error := ResourceSaver.save(scene, path)
	if error != OK:
		push_error("写回失败 %s：%s" % [path, error_string(error)])
		return -1
	return FileAccess.get_file_as_bytes(path).size()


## 返回裁掉的轨数。
func _prune(root: Node) -> int:
	var pruned := 0
	for player: AnimationPlayer in root.find_children("*", "AnimationPlayer", true, false):
		for library_name: String in player.get_animation_library_list():
			var library := player.get_animation_library(library_name)
			pruned += _prune_library(root, library)
	return pruned


func _prune_library(root: Node, library: AnimationLibrary) -> int:
	var pruned := 0
	for animation_name: String in library.get_animation_list():
		var animation := library.get_animation(animation_name)
		if animation == null:
			continue
		for track: int in range(animation.get_track_count() - 1, -1, -1):
			if _is_redundant(root, animation, track):
				animation.remove_track(track)
				pruned += 1
	return pruned


func _is_redundant(root: Node, animation: Animation, track: int) -> bool:
	if animation.track_get_type(track) != Animation.TYPE_VALUE:
		return false
	var path := animation.track_get_path(track)
	var node := root.get_node_or_null(path)
	if node == null:
		return true  # 死轨：路径已不存在
	var property := str(path).get_slice(":", 1)
	if property.is_empty():
		return false
	if not _has_property(node, property):
		return true  # 死轨：属性在这个节点类型上不存在（如 Sprite2D 的 copy_mode）
	if animation.track_get_key_count(track) != 1:
		return false
	return node.get(property) == animation.track_get_key_value(track, 0)


func _has_property(node: Node, property: String) -> bool:
	for entry: Dictionary in node.get_property_list():
		if str(entry.get("name", "")) == property:
			return true
	return false


func _scene_files() -> Array[String]:
	var result: Array[String] = []
	for root: String in ROOTS:
		_collect(root, result)
	return result


func _collect(dir: String, result: Array[String]) -> void:
	var access := DirAccess.open(dir)
	if access == null:
		return
	for file_name: String in access.get_files():
		if file_name.ends_with(".tscn"):
			result.append(dir.path_join(file_name))
	for sub: String in access.get_directories():
		_collect(dir.path_join(sub), result)
