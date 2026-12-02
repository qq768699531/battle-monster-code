extends Node2D
## ANI 场景的展示封装：按 identity/动作/朝向播放分层 Sprite2D。
## 动画库按 identity 只读共享，禁止逐实例改写。

signal animation_finished

const SCENE_ROOT := "res://content/monsters/"
const GRAYSCALE_SHADER := preload("res://engine/anim/monster_animation/ani_brightness.gdshader")

# 每个场景只报一次「未实现的混合模式」，避免刷屏。
static var _reported_blends: Dictionary = {}
# 已清掉 resource_local_to_scene 的 PackedScene。
static var _normalized_scenes: Dictionary = {}
# identity → 场景自带的动画库。清理 local_to_scene 后它就是共享只读的，
# 多个实例共用同一份，不再逐实例深拷贝。
static var _scene_libraries: Dictionary = {}
# identity → 全部动作改为 LOOP_NONE 的副本，只有非循环播放的调用方用得到。
static var _non_looping_libraries: Dictionary = {}
# identity → {动作号: 片段名}。片段名形如 `action_003_attack`，语义后缀由
# `script\ani_actions.py` 按原生映射生成；解析只看前三位数字，未命名的动作照样能取到。
static var _clip_names: Dictionary = {}
# identity → {动作号: 帧数}。原生 `Battle_Monster_resLOAD` 一次读出该物种的动作表并常驻，
# 这里同样只读 PackedScene 自己的 `libraries` 状态（`_normalize_scene` 用的就是这一份），
# 不实例化、不 free，所以每场战斗不再按「物种 × 动作」反复扫帧数。
static var _frame_counts: Dictionary = {}
# identity → {动作号: 原生该段总帧数}。只有「本体连播多遍」的片段带 `metadata/native_frames`
# （见 `segment_frames`），其余动作不在表里，取不到就按播一遍算。
static var _native_frames: Dictionary = {}
## identity → {动作号: [每帧位移]}（原生精灵写在场景动画里的走位，见 `motion_frames`）。
static var _motion: Dictionary = {}
## identity → {动作号: Vector2i(dash, addend)}：冲刺系数（见 `battle_dash`）。
static var _dash: Dictionary = {}

var last_error := ""
var _identity := ""
var _direction := 0
var _action := -1
var _looped := true
var _running := true
var _player: AnimationPlayer
var _source_materials: Dictionary = {}
var _gray_materials: Dictionary = {}
var _grayscale := false
var _manual := false


## 场景状态里的全部动画库。同一份动画库在两种资源里有两种存法，两种都要认：
## - 文本 `.tscn`：`AnimationPlayer.libraries` 存成一整份字典（属性名 `libraries`，值是
##   `{库名: AnimationLibrary}`）；
## - 二进制 `.scn`（导出的包）：按 `AnimationPlayer._get_property_list` 的
##   `libraries/<库名>` 逐条存，属性值就是库本身。
## 只认字典那一种时，导出包里一个库也取不到：帧数表为空 → `battle.act()` 报
## 「缺少有效动画帧数」→ 战斗卡在行动相位（编辑器里正常，只在导出包内复现）。
static func scene_libraries(packed: PackedScene) -> Array[AnimationLibrary]:
	var libraries: Array[AnimationLibrary] = []
	var seen := {}
	var state := packed.get_state()
	for node in range(state.get_node_count()):
		for property in range(state.get_node_property_count(node)):
			var property_name := String(state.get_node_property_name(node, property))
			var value: Variant = state.get_node_property_value(node, property)
			if property_name == "libraries" and value is Dictionary:
				for key: Variant in value:
					_append_library(libraries, seen, value[key])
			elif property_name.begins_with("libraries/"):
				_append_library(libraries, seen, value)
	return libraries


static func _append_library(libraries: Array[AnimationLibrary], seen: Dictionary,
		library: Variant) -> void:
	if not library is AnimationLibrary:
		return
	var id := (library as AnimationLibrary).get_instance_id()
	if seen.has(id):
		return
	seen[id] = true
	libraries.append(library)


# 旧导出（编辑器保存过）的 ANI 场景给每个 Animation 标了 resource_local_to_scene，
# 使每次 instantiate 都深拷贝整份动画库（obj_f_99 有 80 个动作，单次约 128ms）；
# 当前生成器不再产出该标志。动画库按 identity 只读共享、不再逐实例改动，因此可以
# 安全清掉它；每个 PackedScene 只处理一次。
static func _normalize_scene(packed: PackedScene) -> void:
	if _normalized_scenes.has(packed):
		return
	_normalized_scenes[packed] = true
	for library: AnimationLibrary in scene_libraries(packed):
		for clip in library.get_animation_list():
			library.get_animation(clip).resource_local_to_scene = false


## identity 形如 `命名空间/名字`（`face/fc00`、`mon1/m_f_000`、`obj/title`）。重组后命名空间与目录
## 不再一一对应：同名对象按用途落在 `monsters/`、`actors/{hero,npc,portrait}/`、`field/map_actor/`
## 或 `prime/`。查过的结果缓存，避免每次实例化都拼串。
static var _scene_paths: Dictionary = {}

## 少数对象的场景文件名与 identity 不同：`obj/f_emoticon` 是野外 NPC 头顶的任务图标
## 与表情层，目录名去了 `obj/` 前缀，图集引用改指向 `emotion.webp`。
const SCENE_ALIASES := {
	"obj/f_emoticon": "res://game/field/actors/f_emoticon/f_emoticon.tscn",
}


## `m_b_131_1` → `m_b_131`：mon2 目录按物种聚合，形态由文件名后缀区分。
static func species_dir(name: String) -> String:
	var underscore := name.rfind("_")
	if underscore > 0 and name.substr(underscore + 1).is_valid_int():
		return name.substr(0, underscore)
	return name


static func scene_path(identity: String) -> String:
	if _scene_paths.has(identity):
		return _scene_paths[identity]
	if SCENE_ALIASES.has(identity):
		_scene_paths[identity] = SCENE_ALIASES[identity]
		return _scene_paths[identity]
	var scope := identity.get_slice("/", 0)
	var name := identity.get_file()
	var dir := ""
	match scope:
		"mon1":
			dir = "res://content/monsters/" + identity + "/"
		"mon2":
			# 同一物种的 `_1`／`_2` 形态合放一个目录（`m_b_131_1`、`m_b_131_2` 都在 `m_b_131/`）。
			dir = "res://content/monsters/" + identity + "/"
		"hero":
			dir = "res://content/actors/hero/" + name + "/"
		"npc":
			dir = "res://content/actors/npc/" + name + "/"
		"face":
			dir = "res://content/actors/portrait/" + name + "/"
		"obj":
			# 地图交互物件 `obj/obj_f_*` 移入 `field/map_actor/`；共用特效 `obj/b_*` 仍在 `monsters/`；
			# 其余 `obj/*` 是标题页 ANI，在 `prime/`。
			if name.begins_with("obj_f_"):
				dir = "res://game/field/map/map_actor/" + name + "/"
			elif name.begins_with("b_"):
				dir = "res://content/monsters/" + name + "/"
			else:
				dir = "res://game/prime/title/" + name + "/"
		_:
			# 标题页的 ANI（`obj/title`、`ktf/elogo`、`touch/ui_touch` 等）都在 `prime/title/` 分组里。
			dir = "res://game/prime/title/" + name + "/"
	var path := dir + name + ".tscn"
	_scene_paths[identity] = path
	return path


## 预读 identity 的 ANI 场景并清掉 `resource_local_to_scene`（见 `_normalize_scene`）。
## 未预读时该场景的**首次** `instantiate()` 会深拷贝整份动画库，而战斗侧
## `battle_view._load_action` 按「物种 × 动作」各实例化一次，所以一场战斗里每只没读过的
## 物种都要付多份深拷贝（实测 6 只的首次开战 ≈0.8 s，预读后 ≈20 ms）。
static func warm(identity: String) -> void:
	var path := scene_path(identity)
	if not ResourceLoader.exists(path):
		return
	var packed := load(path) as PackedScene
	if packed != null:
		_normalize_scene(packed)
		frame_counts(identity)
		segment_frames(identity)


## identity 的动作号 → 帧数（只收帧数 >0 的动作）。首次调用从场景状态读，之后命中
## 静态缓存；场景不存在时返回空字典，由调用方决定是否当作错误。
static func frame_counts(identity: String) -> Dictionary:
	if not _frame_counts.has(identity):
		_frame_counts[identity] = _read_frame_counts(identity)
	return _frame_counts[identity]


static func _read_frame_counts(identity: String) -> Dictionary:
	var path := scene_path(identity)
	if not ResourceLoader.exists(path):
		return {}
	var packed := load(path) as PackedScene
	if packed == null:
		return {}
	return frame_counts_of(packed)


## 一份场景的「动作号 → 帧数」：先取 `metadata/frame_count`（老 ANI 场景都带），
## 没有就按 **20 fps**（`NATIVE_FRAME_SECONDS`）从动画长度推。原生手写精灵只需把片段的
## `length` 写成 `帧数 × 0.05`（最后一帧之后留满一格），不必加任何元数据。
static func frame_counts_of(packed: PackedScene) -> Dictionary:
	var counts := meta_frames(packed, &"frame_count")
	for library: AnimationLibrary in scene_libraries(packed):
		for clip: StringName in library.get_animation_list():
			var action := AniAction.action_of_clip(clip)
			if action < 0 or counts.has(action):
				continue
			var count := clip_frames(library.get_animation(clip))
			if count > 0:
				counts[action] = count
	return counts


## 元数据缺失时的帧数（20 fps）：`length / 0.05`。老场景有元数据，走不到这一支。
static func clip_frames(animation: Animation) -> int:
	return maxi(1, int(roundf(animation.length / FramePacing.NATIVE_FRAME_SECONDS)))


## 场景里约定的位移节点名：作者在精灵场景中放一个 `BattleMotion` 节点，
## 并在每个动作片段里给它 `position` 轨道。
const MOTION_NODE := "BattleMotion"


## identity → {动作号: [每帧位移]}。原生精灵把「一帧站在哪」写成场景动画里的
## `BattleMotion:position` 轨道，这里按 20 fps 逐帧采样；没有这条轨道（还没重导的老 ANI
## 场景）就返回空，由 `battle_action` 用动作表合成同样的值（第 3 步删那段合成）。
##
## 轨道值的契约（三种写法都收）：
## - `Vector4(x, y, mode, dash)`：`mode 0` = 相对自己编队槽的屏幕偏移；`mode 1` = `x` 是
##   原生 `Battle_Monster_procPosition` 的 `a4`（「受击者槽 ± x」，受击者在哪只有运行时知道），
##   `y` 是额外纵向偏移；`dash` 是叠加在 x 上的冲刺量。
## - `Vector3(x, y, mode)`：`dash = 0`。
## - `Vector2(x, y)`：`mode = 0、dash = 0`（只写相对槽位的偏移）。
## 采样的离散保持：轨道键写在哪一帧就生效到下一帧。
static func motion_frames(identity: String) -> Dictionary:
	if not _motion.has(identity):
		var packed: PackedScene = null
		var path := scene_path(identity)
		if ResourceLoader.exists(path):
			packed = load(path) as PackedScene
		_motion[identity] = motion_of(packed) if packed != null else {}
	return _motion[identity]


static func motion_of(packed: PackedScene) -> Dictionary:
	var by_action := {}
	for library: AnimationLibrary in scene_libraries(packed):
		for clip: StringName in library.get_animation_list():
			var action := AniAction.action_of_clip(clip)
			if action < 0 or by_action.has(action):
				continue
			var animation := library.get_animation(clip)
			var track := _motion_track(animation)
			if track < 0:
				continue
			var offsets: Array[Vector4] = []
			for frame in clip_frames(animation):
				offsets.append(_sample_position(animation, track, frame))
			by_action[action] = offsets
	return by_action


static func _motion_track(animation: Animation) -> int:
	for index in animation.get_track_count():
		var path := String(animation.track_get_path(index))
		if path.contains(MOTION_NODE + ":position"):
			return index
	return -1


## 第 `frame` 帧的位移。轨道值可以是 `Vector4(x, y, mode, dash)`（完整写法）、
## `Vector3(x, y, mode)` 或 `Vector2(x, y)`（见 `motion_frames`）。值按帧号离散保持。
static func _sample_position(animation: Animation, track: int, frame: int) -> Vector4:
	var time := frame * FramePacing.NATIVE_FRAME_SECONDS
	var value := Vector4.ZERO
	for key in animation.track_get_key_count(track):
		if animation.track_get_key_time(track, key) > time + 0.0001:
			break
		value = _as_motion(animation.track_get_key_value(track, key))
	return value


static func _as_motion(raw: Variant) -> Vector4:
	if raw is Vector4:
		return raw
	if raw is Vector3:
		return Vector4(raw.x, raw.y, raw.z, 0.0)
	if raw is Vector2:
		return Vector4(raw.x, raw.y, 0.0, 0.0)
	return Vector4.ZERO


## 按元数据键读「动作号 → 值」：场景状态里每个动画片段的 `metadata/<meta>`。
static func _read_meta_frames(identity: String, meta: StringName) -> Dictionary:
	var path := scene_path(identity)
	if not ResourceLoader.exists(path):
		return {}
	var packed := load(path) as PackedScene
	if packed == null:
		return {}
	return meta_frames(packed, meta)


## 一份场景的「动作号 → `metadata/<meta>` 值」（只收 >0）。动画库的两种存法见 `scene_libraries`；
## 导出包里的二进制场景走的是 `libraries/<库名>` 那一种。
static func meta_frames(packed: PackedScene, meta: StringName) -> Dictionary:
	var counts := {}
	for library: AnimationLibrary in scene_libraries(packed):
		for clip: StringName in library.get_animation_list():
			var action := AniAction.action_of_clip(clip)
			if action < 0 or counts.has(action):
				continue
			var count := int(library.get_animation(clip).get_meta(meta, 0))
			if count > 0:
				counts[action] = count
	return counts


## identity 的动作号 → **原生该段总帧数**（场景里动画的 `metadata/native_frames`）。
##
## 原生 `Battle_Monster_procNext` 在一遍播完时按守卫再 `Object_objANI` 同一动作
## （`same_animation_request_count <= K`，或 `frame_count * same_animation_request_count +
## frame_index <= N`），所以本体在该段占的帧数是片段帧数的整数倍——战斗时间轴按总帧数跑，
## 动作本身仍按片段帧数回卷（`frame_index` 每遍从 0 重新数）。只有这类片段带这个元数据；
## 分身仍按 `metadata/frame_count` 播（`frame_counts`），两张表互不影响。
## 数值出处：`Battle_Monster_00NN_procNext`；重生成 ANI 场景时须由转换器重新写出。
static func segment_frames(identity: String) -> Dictionary:
	if not _native_frames.has(identity):
		_native_frames[identity] = _read_meta_frames(identity, &"native_frames")
	return _native_frames[identity]


## identity → {动作号: Vector2i(dash, addend)}：原生 `Battle_Monster_00NN_procCurr` 的
## `case 20／21` 冲刺系数（`x += dash * (n + k)`）。
## 冲刺按**动作内绝对帧号 n** 累计，而片段可能被 `procNext` 重播（绿海龟技能第二段 4 帧 × 4 遍，
## n 跨遍增长、`frame_index` 却每遍回卷），所以它**不能**烤进逐帧的 `BattleMotion` 轨道——
## 那样每遍都会把位移弹回起点（表现为来回滚动）。它是片段元数据 `metadata/battle_dash`。
static func battle_dash(identity: String) -> Dictionary:
	if not _dash.has(identity):
		var packed: PackedScene = null
		var path := scene_path(identity)
		if ResourceLoader.exists(path):
			packed = load(path) as PackedScene
		_dash[identity] = dash_of(packed) if packed != null else {}
	return _dash[identity]


static func dash_of(packed: PackedScene) -> Dictionary:
	var by_action := {}
	for library: AnimationLibrary in scene_libraries(packed):
		for clip: StringName in library.get_animation_list():
			var action := AniAction.action_of_clip(clip)
			if action < 0 or by_action.has(action):
				continue
			var raw: Variant = library.get_animation(clip).get_meta(&"battle_dash", Vector2i.ZERO)
			if raw is Vector2i and (raw as Vector2i) != Vector2i.ZERO:
				by_action[action] = raw
	return by_action


static func battle_identity(species: int) -> String:
	var normal := "mon2/m_b_%03d_1" % (species % 1000)
	var awakened := "mon2/m_b_%03d_2" % (species % 1000)
	# Battle_Monster_resLOAD retries the base resource when the awakened ANI is absent.
	return awakened if species > 999 and ResourceLoader.exists(
		SCENE_ROOT + awakened + "/" + awakened.get_file() + ".tscn") else normal


## 动作号 → 当前 identity 的片段名；这个 identity 没有该动作时返回空名。
func _clip(action: int) -> StringName:
	return _clip_names.get(_identity, {}).get(action, &"")


func _ready() -> void:
	add_to_group("monster_animation")
	visibility_changed.connect(_sync_active)
	_sync_active()


## 把 identity 的指定动作摆到当前帧并播放。
## 只有身份变化才重建 ANI 场景树；朝向、动作、循环标志的变化都复用已有节点。
## fallback 对应原生 Object_drawBASIC 在请求动作无帧时回退到默认动作的行为。
func present(identity: String, action: int = 0, direction: int = 0, looped: bool = true,
		preserve_phase: bool = false, fallback: int = -1) -> bool:
	last_error = ""
	if identity != _identity or _player == null:
		if not _enter_scene(identity, looped):
			return false
	elif looped != _looped:
		_attach_library(identity, looped)
	_direction = direction
	# Object_drawSPRITE 的镜像位：只翻转内容容器，不重建实例也不重播动作。
	$Content.scale.x = -1.0 if direction == BattleSide.Code.PLAYER else 1.0
	if frame_count(action) == 0 and fallback >= 0:
		action = fallback if frame_count(fallback) > 0 else 0
	var name := _clip(action)
	if name == &"" or frame_count(action) == 0:
		return _fail("Monster scene has no nonempty action %d: %s" % [action, identity])
	if action == _action and looped == _looped:
		return true
	var phase := 0.0
	if preserve_phase and _action >= 0:
		phase = _player.current_animation_position / _player.current_animation_length
	_action = action
	_looped = looped
	_player.play(name)
	_player.advance(0.0)
	if preserve_phase:
		_player.seek(phase * _player.current_animation_length, true)
	if _grayscale:
		# 换动作时轨上的 material 会重写，灰度要再贴一次。
		_apply_gray_materials()
	return true


# 按 identity 重建 ANI 场景树，并挂上只读共享的动画库。
func _enter_scene(identity: String, looped: bool) -> bool:
	clear()
	var path := scene_path(identity)
	var packed := load(path) as PackedScene
	if packed == null:
		return _fail("Monster scene is unavailable: " + path)
	_normalize_scene(packed)
	var scene := packed.instantiate() as Node2D
	$Content.add_child(scene)
	_player = scene.get_node("AnimationPlayer")
	_player.animation_finished.connect(func(_name: StringName): animation_finished.emit())
	_player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL \
		if _manual else AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_IDLE
	_attach_library(identity, looped)
	_identity = identity
	for mode: int in scene.get_meta("unapplied_blend_modes", []):
		var warning_key := "%s:%d" % [identity, mode]
		if not _reported_blends.has(warning_key):
			_reported_blends[warning_key] = true
			push_warning("ANI special blend mode %d remains unapplied: %s." % [mode, identity])
	# 记录各层原始材质，供 set_grayscale 切回原样。
	for node in scene.get_children():
		if node is Sprite2D:
			_source_materials[node] = node.material
	_sync_active()
	return true


func clear() -> void:
	for node in $Content.get_children():
		$Content.remove_child(node)
		node.free()
	_player = null
	_action = -1
	_source_materials.clear()
	_gray_materials.clear()
	# 新场景的材质是原件，灰度状态必须重新从关开始。
	_grayscale = false


## 从第一帧重播当前动作。同一 action/looped 的 `present()` 会命中上面的去重分支，
## 所以需要「再播一遍」的地方（采集两遍动作）走这里。
func replay() -> bool:
	if _player == null or _action < 0:
		return false
	var name := _clip(_action)
	if name == &"":
		return false
	_player.stop()
	_player.play(name)
	_player.advance(0.0)
	if _grayscale:
		_apply_gray_materials()
	return true


# 循环播放直接用场景自带库（共享只读）；不循环时才取按 identity 缓存的 LOOP_NONE 变体。
# 注意：共享库不可被任何实例改写，否则会污染同 identity 的其他实例。
func _attach_library(identity: String, looped: bool) -> void:
	if not _scene_libraries.has(identity):
		_scene_libraries[identity] = _player.get_animation_library(&"")
	var target: AnimationLibrary = _scene_libraries[identity]
	if not _clip_names.has(identity):
		var names := {}
		for clip: StringName in target.get_animation_list():
			var index := AniAction.action_of_clip(clip)
			if index >= 0:
				names[index] = clip
		_clip_names[identity] = names
	if not looped:
		if not _non_looping_libraries.has(identity):
			var copy := target.duplicate_deep(Resource.DEEP_DUPLICATE_INTERNAL) as AnimationLibrary
			for clip in copy.get_animation_list():
				copy.get_animation(clip).loop_mode = Animation.LOOP_NONE
			_non_looping_libraries[identity] = copy
		target = _non_looping_libraries[identity]
	if _player.get_animation_library(&"") != target:
		_player.remove_animation_library(&"")
		_player.add_animation_library(&"", target)


func frame_count(action: int) -> int:
	var name := _clip(action)
	return int(_player.get_animation(name).get_meta("frame_count")) if _player.has_animation(name) else 0


func bounds() -> Rect2:
	var rectangle: Rect2 = _player.get_animation(_clip(_action)).get_meta("bounds")
	return $Content.transform * rectangle


func set_running(value: bool, reset_pose: bool = false) -> void:
	_running = value
	if reset_pose and _player != null and _player.current_animation_position != 0.0:
		_player.seek(0.0, true)
		# ANI 轨里带 material（混合层），seek 会把轨上的材质写回来，盖掉刚设的灰度。
		_apply_gray_materials()
	_sync_active()


func set_manual(value: bool) -> void:
	_manual = value
	if _player != null:
		_player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL \
			if value else AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_IDLE


func advance(delta: float) -> void:
	if _player != null and _running and is_visible_in_tree():
		_player.advance(delta)


## 按实际位移推进步态。只有走跑片段声明了 cycle_distance；待机与剧情动作没有步态，
## 位移照常由调用方处理，这里不推进动画（原生 Field_Hero_procMOVE 同款前提）。
func advance_motion(distance: float) -> void:
	if _player == null or _action < 0:
		return
	var clip := _player.get_animation(_clip(_action))
	if clip == null or not clip.has_meta("cycle_distance"):
		return
	var cycle := float(clip.get_meta("cycle_distance"))
	if cycle <= 0.0:
		return
	_player.advance(distance / cycle * clip.length)


# 原生按当前帧可见图层绘制：眨眼等叠加层只在特定帧出现，隐藏层不参与渲染。
func visible_sprites() -> Array[Sprite2D]:
	var result: Array[Sprite2D] = []
	if _player == null:
		return result
	for node in _player.get_parent().get_children():
		if node is Sprite2D and node.visible:
			result.append(node)
	return result


func frame_index() -> int:
	if _player == null:
		return 0
	if _player.get_parent().has_meta("frame_index"):
		return int(_player.get_parent().get_meta("frame_index"))
	return mini(floori(_player.current_animation_position / _player.current_animation_length *
		frame_count(_action)), frame_count(_action) - 1)


func seek_frame(frame: int) -> void:
	_player.seek(float(frame) / frame_count(_action) * _player.current_animation_length, true)


func restart() -> void:
	_player.stop()
	_player.play(_clip(_action))
	_player.advance(0.0)


func _sync_active() -> void:
	if _player != null:
		_player.active = _running and is_visible_in_tree()


func set_grayscale(value: bool) -> void:
	if value == _grayscale:
		return
	_grayscale = value
	_apply_gray_materials()


func _apply_gray_materials() -> void:
	for sprite: Sprite2D in _source_materials:
		if _grayscale and not _gray_materials.has(sprite):
			_gray_materials[sprite] = _gray_material_of(_source_materials[sprite])
		sprite.material = _gray_materials[sprite] if _grayscale else _source_materials[sprite]


## 原始材质能直接开灰度就复制一份；否则换纯灰度 shader。
## `ani_brightness` 之外的混合层（`native_blend_*`）没有 `grayscale` uniform，
## 只改参数不会变灰——原生 `GRP_MODE_GRAY` 是像素操作，会把该层自己的混合效果盖掉，
## 所以这里换成纯灰度 shader（保留 alpha）。
func _gray_material_of(source: Material) -> ShaderMaterial:
	var gray := ShaderMaterial.new()
	gray.shader = GRAYSCALE_SHADER
	if source is ShaderMaterial and (source as ShaderMaterial).shader != null and \
			_shader_has_gray(source as ShaderMaterial):
		gray = (source as ShaderMaterial).duplicate() as ShaderMaterial
	gray.set_shader_parameter("grayscale", true)
	return gray


static func _shader_has_gray(source: ShaderMaterial) -> bool:
	for uniform: Dictionary in source.shader.get_shader_uniform_list():
		if StringName(uniform.get("name", &"")) == &"grayscale":
			return true
	return false


func playback_state() -> Dictionary:
	return {"identity": _identity, "direction": _direction, "action": _action,
		"looped": _looped, "time": _player.current_animation_position} if _player != null else {}


func restore_playback(state: Dictionary) -> bool:
	if state.is_empty():
		return true
	if not present(state.identity, state.action, state.direction, state.looped):
		return false
	_player.seek(float(state.time), true)
	var gray := _grayscale
	_grayscale = false
	set_grayscale(gray)
	return true


func _fail(message: String) -> bool:
	clear()
	last_error = message
	push_error(message)
	return false
