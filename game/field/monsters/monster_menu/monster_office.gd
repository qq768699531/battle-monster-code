extends RefCounted

## 精灵管理所：列表（21）进入合成（22）或强化（23）。子页退出时重建列表，
## 游标取原条目，期间不经过野外基本状态。只有列表 CLR 才交还地图。
signal changed
signal completed
signal effect_requested(resource_id: int)

const ContentMount = preload("res://engine/ui/content_mount/content_mount.gd")
const MonsterMenuScene = preload("res://game/field/monsters/monster_menu/monster_menu.tscn")
const MonsterEnchantScene = preload("res://game/field/monsters/monster_enchant/monster_enchant.tscn")
const MonsterMixScene = preload("res://game/field/monsters/monster_mix/monster_mix.tscn")

var view: Control
var action := ""
var _windows: Node
var _story: Object
var _assets: Node
var _row := 0


func open(windows: Node, story: Object, assets: Node) -> void:
	_windows = windows
	_story = story
	_assets = assets
	_show_list()


func _mount(scene: PackedScene) -> void:
	view = scene.instantiate()
	view.z_index = 250
	_windows.add_child(view)
	view.closed.connect(close)


func _show_list() -> void:
	action = ""
	_mount(MonsterMenuScene)
	view.selected.connect(_select)
	view.present(_assets, _row)
	changed.emit()


func _select(next: String) -> void:
	if next not in ["mix", "enchant"]:
		push_error("精灵管理所的未知条目 %s。" % next)
		return
	_row = view.ACTIONS.find(next)
	_remove_view()
	action = next
	_mount(MonsterMixScene if action == "mix" else MonsterEnchantScene)
	view.completed.connect(completed.emit)
	if action == "enchant":
		view.effect_requested.connect(effect_requested.emit)
	view.present(_story, _assets)
	changed.emit()


func _remove_view() -> void:
	ContentMount.retire_option(view)
	view = null


func close() -> void:
	if view == null:
		return
	_remove_view()
	if not action.is_empty():
		_show_list()
		return
	_row = 0
	_story = null
	_assets = null
	_windows = null
	changed.emit()
