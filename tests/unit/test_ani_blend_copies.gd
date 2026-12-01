extends "res://tests/unit/gut_case.gd"

## 读屏混合图层（`native_touch_blend`：采样 `hint_screen_texture`、`blend_disabled` 写整块矩形）
## 前面必须紧跟一个 `BackBufferCopy`，`copy_mode` 还要是「整屏」——默认的「矩形」模式没配 rect
## 等于不拷。原因见 `engine/ui/touch_button/native_touch_blend.gdshader` 文件头：
## Godot 4 的屏幕纹理每帧只在第一个采样项处惰性拷一次，拷贝点之后画的层会读到旧画面，
## 表现成影子/特效层把底下刚画的内容换成更早的屏幕快照（层次错乱）。
##
## 判据是**该图层会不会读屏**，不是「首帧是不是读屏」：任一动作的任一帧把某层换成读屏材质，
## 这层就必须有自己的拷贝点。只看首帧时，中途才换材质的层会沿用更早的拷贝点，把拷贝点之后
## 画的内容（地形、更早的物件）整块盖回去 —— 野外地图物件「被地板吃掉」就是这个原因
## （`obj_f_03` 的 action_020 等）。
##
## 这里只查场景数据（`SceneState`）与动画资源（`AnimationPlayer.libraries`），不实例化。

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
## 动画中途才把图层换成读屏材质的场景：地图物件全部走这条路径，逐个都查。
const ANIMATED_BLEND_SCENES := [
	"res://game/field/map/map_actor/obj_f_01/obj_f_01.tscn",
	"res://game/field/map/map_actor/obj_f_02/obj_f_02.tscn",
	"res://game/field/map/map_actor/obj_f_03/obj_f_03.tscn",
	"res://game/field/map/map_actor/obj_f_99/obj_f_99.tscn",
]
const SCREEN_TEXTURE_HINT := "hint_screen_texture"

# 三个用例查同一批场景，只读一次。
var _states: Dictionary = {}


func test_every_screen_sampling_layer_is_preceded_by_a_copy() -> void:
	for path in SCENES:
		var state: SceneState = _state(path)
		for index in _screen_layers(state):
			assert_true(_covered(state, index), "%s：%s 读屏却没有前置 BackBufferCopy"
				% [path, state.get_node_name(index)])


func test_copies_take_the_whole_viewport() -> void:
	for path in SCENES:
		var state: SceneState = _state(path)
		for index in _screen_layers(state):
			assert_eq(_copy_mode(state, index - 1), BackBufferCopy.COPY_MODE_VIEWPORT,
				"%s：%s 前的拷贝不是整屏模式" % [path, state.get_node_name(index - 1)])


## 只在某个动作里才换成读屏材质的图层，同样必须有紧跟的整屏拷贝；拷贝点等于该层此刻画前的画面。
func test_layers_that_switch_to_blending_mid_animation_are_preceded_by_a_copy() -> void:
	for path in ANIMATED_BLEND_SCENES:
		var state: SceneState = _state(path)
		var animated := _animated_screen_layers(path)
		assert_false(animated.is_empty(), "%s：没找到动画里的读屏材质，用例已失效" % path)
		for layer_name: String in animated:
			var index := _node_index(state, layer_name)
			assert_true(index >= 0, "%s：动画引用的节点 %s 不在场景里" % [path, layer_name])
			if index < 0:
				continue
			if not _covered(state, index):
				assert_true(false, "%s：%s 在动作里换成读屏材质，前面却没有 BackBufferCopy"
					% [path, layer_name])
				continue
			assert_eq(_copy_mode(state, index - 1), BackBufferCopy.COPY_MODE_VIEWPORT,
				"%s：%s 前的拷贝不是整屏模式" % [path, layer_name])


# 读屏图层＝初始材质就是挂 `hint_screen_texture` 的 ShaderMaterial。
func _screen_layers(state: SceneState) -> Array[int]:
	var result: Array[int] = []
	for index in range(state.get_node_count()):
		if state.get_node_type(index) != "Sprite2D":
			continue
		if _is_screen_material(_property(state, index, &"material")):
			result.append(index)
	return result


## 动画里被换成读屏材质的节点名（`Layer001:material` 这类 value 轨）。
func _animated_screen_layers(path: String) -> Array[String]:
	var names: Array[String] = []
	var scene: PackedScene = load(path)
	var state: SceneState = scene.get_state()
	for index in range(state.get_node_count()):
		if state.get_node_type(index) != "AnimationPlayer":
			continue
		var libraries: Variant = _property(state, index, &"libraries")
		if not libraries is Dictionary:
			continue
		for library: Variant in (libraries as Dictionary).values():
			if not library is AnimationLibrary:
				continue
			for animation_name: StringName in (library as AnimationLibrary).get_animation_list():
				var animation := (library as AnimationLibrary).get_animation(animation_name)
				for track in animation.get_track_count():
					if animation.track_get_type(track) != Animation.TYPE_VALUE:
						continue
					var track_path := animation.track_get_path(track)
					if track_path.get_subname(0) != &"material":
						continue
					for key in animation.track_get_key_count(track):
						if _is_screen_material(animation.track_get_key_value(track, key)):
							var layer_name := String(
								track_path.get_concatenated_names()).get_file()
							if not names.has(layer_name):
								names.append(layer_name)
	return names


func _is_screen_material(material: Variant) -> bool:
	return material is ShaderMaterial and (material as ShaderMaterial).shader != null \
		and (material as ShaderMaterial).shader.code.contains(SCREEN_TEXTURE_HINT)


# 兄弟顺序即绘制顺序：两个节点同父，路径前缀才相同。
func _covered(state: SceneState, index: int) -> bool:
	var previous := index - 1
	return previous >= 0 and state.get_node_type(previous) == "BackBufferCopy" \
		and _parent_path(state, previous) == _parent_path(state, index)


func _node_index(state: SceneState, name: String) -> int:
	for index in range(state.get_node_count()):
		if state.get_node_name(index) == name:
			return index
	return -1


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
