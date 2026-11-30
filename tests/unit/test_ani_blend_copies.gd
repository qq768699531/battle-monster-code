extends "res://tests/unit/gut_case.gd"

## 读屏混合图层（`native_touch_blend`：采样 `hint_screen_texture`、`blend_disabled` 写整块矩形）
## 前面必须紧跟一个 `BackBufferCopy`，`copy_mode` 还要是「整屏」——默认的「矩形」模式没配 rect
## 等于不拷。原因见 `engine/ui/touch_button/native_touch_blend.gdshader` 文件头：
## Godot 4 的屏幕纹理每帧只在第一个采样项处惰性拷一次，拷贝点之后画的层会读到旧画面，
## 表现成影子/特效层把底下刚画的内容换成更早的屏幕快照（层次错乱）。
##
## 这里只查场景数据（`SceneState`），不实例化；采样覆盖各类生成场景与手写特效场景。

const SCENES := [
	"res://content/actors/hero/h_b_01/h_b_01.tscn",
	"res://content/actors/npc/n_f_05/n_f_05.tscn",
	"res://content/monsters/mon2/m_b_065_1/m_b_065_1.tscn",
	"res://content/monsters/b_effect/b_effect.tscn",
	"res://game/battle/presentation/backdrops/map11/top.tscn",
	"res://game/field/map/map_actor/obj_f_01/obj_f_01.tscn",
	"res://game/menu/book/book_monster/book_monster_effect.tscn",
	"res://game/prime/title/elogo/elogo.tscn",
]
const SCREEN_TEXTURE_HINT := "hint_screen_texture"

# 两个用例查同一批场景，只读一次。
var _states: Dictionary = {}


func test_every_screen_sampling_layer_is_preceded_by_a_copy() -> void:
	for path in SCENES:
		var state: SceneState = _state(path)
		for index in _screen_layers(state):
			var previous := index - 1
			var covered := previous >= 0 and state.get_node_type(previous) == "BackBufferCopy" \
				and _parent_path(state, previous) == _parent_path(state, index)
			assert_true(covered, "%s：%s 读屏却没有前置 BackBufferCopy" % [path, state.get_node_name(index)])


func test_copies_take_the_whole_viewport() -> void:
	for path in SCENES:
		var state: SceneState = _state(path)
		for index in _screen_layers(state):
			var copy := index - 1
			assert_eq(_copy_mode(state, copy), BackBufferCopy.COPY_MODE_VIEWPORT,
				"%s：%s 前的拷贝不是整屏模式" % [path, state.get_node_name(copy)])


# 读屏图层＝初始材质就是挂 `hint_screen_texture` 的 ShaderMaterial。
func _screen_layers(state: SceneState) -> Array[int]:
	var result: Array[int] = []
	for index in range(state.get_node_count()):
		if state.get_node_type(index) != "Sprite2D":
			continue
		var material: Variant = _property(state, index, &"material")
		if material is ShaderMaterial and (material as ShaderMaterial).shader != null \
			and (material as ShaderMaterial).shader.code.contains(SCREEN_TEXTURE_HINT):
			result.append(index)
	return result


# 兄弟顺序即绘制顺序：两个节点同父，路径前缀才相同。
func _parent_path(state: SceneState, index: int) -> String:
	return str(state.get_node_path(index, false)).get_base_dir()


func _copy_mode(state: SceneState, index: int) -> int:
	if index < 0 or state.get_node_type(index) != "BackBufferCopy":
		return -1
	return int(_property(state, index, &"copy_mode"))


func _property(state: SceneState, index: int, name: StringName) -> Variant:
	for property in range(state.get_node_property_count(index)):
		if state.get_node_property_name(index, property) == name:
			return state.get_node_property_value(index, property)
	return null


func _state(path: String) -> SceneState:
	if not _states.has(path):
		_states[path] = (load(path) as PackedScene).get_state()
	return _states[path]
