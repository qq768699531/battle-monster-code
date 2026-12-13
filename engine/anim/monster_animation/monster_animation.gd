extends Node2D
## ANI 场景的展示封装：按 identity/动作/朝向播放分层 Sprite2D。
## 动画库按 identity 只读共享，禁止逐实例改写。
## 野外和战斗启用共同逻辑像素采样：每层先选同一个角色空间像素，再映射到各自纹素。
## 图层保守扩展覆盖后按原图集区域裁剪；每层材质独立保存其变换与裁剪边界。
## 变换保持浮点，帧与逻辑像素保持整数；旋转边界的纹素选择可能与逐层采样略有不同。
## frame_pre_draw 只同步已有 AnimationPlayer 的变换和材质，不引入第二个动画时钟。

signal animation_finished
signal hit_requested(hit_id: StringName)
signal clone_requested(clone_id: StringName)
signal sound_requested(sound_id: int)
signal sequence_finished

const SpriteDirection = preload("res://engine/anim/sprite_direction/sprite_direction.gd")
const MonsterContentView = preload("res://engine/anim/monster_content_view/monster_content_view.gd")
const MonsterContent = preload("res://engine/data/monster_content/monster_content.gd")
const ActorShadow = preload("res://engine/anim/actor_shadow/actor_shadow.gd")
const GRAYSCALE_SHADER := preload("res://engine/anim/monster_animation/ani_brightness.gdshader")
const NATIVE_BLEND_MIX := preload("res://engine/anim/native_blend/native_blend_mix.gdshader")
const NATIVE_BLEND_ADD := preload("res://engine/anim/native_blend/native_blend_add.gdshader")
const NATIVE_BLEND_MUL := preload("res://engine/anim/native_blend/native_blend_mul.gdshader")
const PIXEL_DEFAULT := preload("res://engine/anim/monster_animation/pixel_sampling_default.gdshader")
const PIXEL_BRIGHTNESS := preload("res://engine/anim/monster_animation/pixel_sampling_brightness.gdshader")
const PIXEL_MIX := preload("res://engine/anim/monster_animation/pixel_sampling_mix.gdshader")
const PIXEL_ADD := preload("res://engine/anim/monster_animation/pixel_sampling_add.gdshader")
const PIXEL_MUL := preload("res://engine/anim/monster_animation/pixel_sampling_mul.gdshader")
const SKILL_PORTRAIT_ANIMATION_ID := 107

@export var pixel_aligned_sampling := false:
	set(value):
		pixel_aligned_sampling = value
		if is_inside_tree():
			_update_sampling_connection()
			if not value:
				_clear_sampling_materials()

# 每个场景只报一次「未实现的混合模式」，避免刷屏。
static var _reported_blends: Dictionary = {}
# 已清掉 resource_local_to_scene 的 PackedScene。
static var _normalized_scenes: Dictionary = {}
# identity → 场景自带的动画库。清理 local_to_scene 后它就是共享只读的，
# 多个实例共用同一份，不再逐实例深拷贝。
static var _scene_libraries: Dictionary = {}
# identity → 全部动作改为 LOOP_NONE 的副本，只有非循环播放的调用方用得到。
static var _non_looping_libraries: Dictionary = {}
static var _alpha_locked_libraries: Dictionary = {}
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

var _identity := ""
var _direction := 0
var _action := -1
var _looped := true
var _running := true
var _player: AnimationPlayer
var _packed: PackedScene
var _source_materials: Dictionary = {}
var _gray_materials: Dictionary = {}
var _grayscale := false
var _manual := false
var _alpha_locked := false
var _sampling_materials: Dictionary = {}
var _sampling_sources: Dictionary = {}
var _sampling_transforms: Dictionary = {}
var _sampling_layer_transforms: Dictionary = {}
var _sampling_bounds: Dictionary = {}
var _sampling_clip_bounds: Dictionary = {}
var _sampling_directions: Dictionary = {}
var _unsupported_sampling_materials: Dictionary = {}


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
				_append_library_dictionary(libraries, seen, value)
			elif property_name.begins_with("libraries/"):
				_append_library(libraries, seen, value)
	return libraries


static func _append_library_dictionary(libraries: Array[AnimationLibrary], seen: Dictionary,
		values: Dictionary) -> void:
	for key: Variant in values:
		_append_library(libraries, seen, values[key])


static func _append_library(libraries: Array[AnimationLibrary], seen: Dictionary,
		library: Variant) -> void:
	if not library is AnimationLibrary:
		return
	var id := (library as AnimationLibrary).get_instance_id()
	if seen.has(id):
		return
	seen[id] = true
	libraries.append(library)


static func _named_library(packed: PackedScene, name: StringName) -> AnimationLibrary:
	var state := packed.get_state()
	for node: int in state.get_node_count():
		for property: int in state.get_node_property_count(node):
			var property_name := String(state.get_node_property_name(node, property))
			var value: Variant = state.get_node_property_value(node, property)
			if property_name == "libraries" and value is Dictionary and value.has(name):
				return value[name]
			if property_name == "libraries/" + String(name) and value is AnimationLibrary:
				return value
	return null


static func _content_library_name(identity: String, packed: PackedScene) -> StringName:
	var name: StringName = &""
	if identity.begins_with("mon1/"):
		name = &"field"
	elif identity.begins_with("mon2/"):
		name = &"battle"
		if identity.ends_with("_2"):
			name = &"awakened"
	if name == &"":
		return &""
	var library := _named_library(packed, name)
	if library != null:
		for clip: StringName in library.get_animation_list():
			if AniAction.action_of_clip(clip) >= 0:
				return name
	return &""


static func _libraries_for(packed: PackedScene, identity: String) -> Array[AnimationLibrary]:
	var name := _content_library_name(identity, packed)
	if name != &"":
		return [_named_library(packed, name)]
	var semantic := _semantic_library(packed, identity)
	if semantic != null:
		return [semantic]
	return scene_libraries(packed)


static func uses_content_actions(identity: String) -> bool:
	var packed := load(scene_path(identity)) as PackedScene
	return packed != null and _content_library_name(identity, packed) == &"" \
		and _semantic_library(packed, identity) != null


## 独立内容可直接使用语义片段；只为旧的待机／受击和野外朝向接口建立只读别名。
static func _semantic_library(packed: PackedScene, identity: String) -> AnimationLibrary:
	var scope := identity.get_slice("/", 0)
	if scope not in ["mon1", "mon2"]:
		return null
	var source := _named_library(packed, &"")
	if source == null:
		return null
	for clip: StringName in source.get_animation_list():
		if AniAction.action_of_clip(clip) >= 0:
			return null
	var number := identity.get_file().get_slice("_", 2)
	if not number.is_valid_int():
		return null
	var catalog: Variant = AssetCatalog.load_monster_content_catalog()
	if catalog == null:
		return null
	var monster: Resource = catalog.monsters.get(number.to_int())
	if not monster is MonsterContent:
		return null
	var clips := {}
	if scope == "mon1":
		clips = {0: monster.follow_clips["down"], 1: monster.follow_clips["up"],
			2: monster.follow_clips["side"]}
	else:
		var awakened: bool = identity.ends_with("_2") and not monster.awakened.is_empty()
		var idle := &"battle_idle"
		var damaged := &"battle_damaged"
		if awakened:
			idle = &"awakened_idle"
			damaged = &"awakened_damaged"
		clips = {AniAction.Clip.IDLE: idle, AniAction.Clip.DAMAGED: damaged,
			AniAction.action_of(SKILL_PORTRAIT_ANIMATION_ID): idle}
	var library := AnimationLibrary.new()
	for clip: StringName in source.get_animation_list():
		library.add_animation(clip, source.get_animation(clip))
	for action: int in clips:
		var animation_name := String(clips[action])
		var parts := animation_name.split("/", true, 1)
		var owner_name := &""
		if parts.size() == 2:
			owner_name = StringName(parts[0])
		var owner := _named_library(packed, owner_name)
		var animation := StringName(parts[0])
		if parts.size() == 2:
			animation = StringName(parts[1])
		if owner == null or not owner.has_animation(animation):
			return null
		library.add_animation(StringName("action_%03d" % action), owner.get_animation(animation))
	return library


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


## `m_b_131_1` → `m_b_131`：去除物种名末尾的数字形态后缀。
static func species_dir(name: String) -> String:
	var underscore := name.rfind("_")
	if underscore > 0 and name.substr(underscore + 1).is_valid_int():
		return name.substr(0, underscore)
	return name


static func scene_path(identity: String) -> String:
	return AssetCatalog.animation_scene_path(identity)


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
	return frame_counts_of(packed, identity)


## 一份场景的「动作号 → 帧数」：先取 `metadata/frame_count`（老 ANI 场景都带），
## 没有就按 **20 fps**（`NATIVE_FRAME_SECONDS`）从动画长度推。原生手写精灵只需把片段的
## `length` 写成 `帧数 × 0.05`（最后一帧之后留满一格），不必加任何元数据。
static func frame_counts_of(packed: PackedScene, identity: String = "") -> Dictionary:
	var counts := meta_frames(packed, &"frame_count", identity)
	for library: AnimationLibrary in _libraries_for(packed, identity):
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
		var motions := {}
		if packed != null:
			motions = motion_of(packed, identity)
		_motion[identity] = motions
	return _motion[identity]


static func motion_of(packed: PackedScene, identity: String = "") -> Dictionary:
	var by_action := {}
	for library: AnimationLibrary in _libraries_for(packed, identity):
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
	return meta_frames(packed, meta, identity)


## 一份场景的「动作号 → `metadata/<meta>` 值」（只收 >0）。动画库的两种存法见 `scene_libraries`；
## 导出包里的二进制场景走的是 `libraries/<库名>` 那一种。
static func meta_frames(packed: PackedScene, meta: StringName, identity: String = "") -> Dictionary:
	var counts := {}
	for library: AnimationLibrary in _libraries_for(packed, identity):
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
		var dash := {}
		if packed != null:
			dash = dash_of(packed, identity)
		_dash[identity] = dash
	return _dash[identity]


static func dash_of(packed: PackedScene, identity: String = "") -> Dictionary:
	var by_action := {}
	for library: AnimationLibrary in _libraries_for(packed, identity):
		for clip: StringName in library.get_animation_list():
			var action := AniAction.action_of_clip(clip)
			if action < 0 or by_action.has(action):
				continue
			var raw: Variant = library.get_animation(clip).get_meta(&"battle_dash", Vector2i.ZERO)
			if raw is Vector2i and (raw as Vector2i) != Vector2i.ZERO:
				by_action[action] = raw
	return by_action


static func battle_identity_for(species: int, is_awakened: bool) -> String:
	var normal := "mon2/m_b_%03d_1" % species
	var awakened := "mon2/m_b_%03d_2" % species
	# Battle_Monster_resLOAD retries the base resource when the awakened ANI is absent.
	if is_awakened and ResourceLoader.exists(scene_path(awakened)):
		return awakened
	return normal


## 动作号 → 当前 identity 的片段名；这个 identity 没有该动作时返回空名。
func _clip(action: int) -> StringName:
	return _clip_names.get(_identity, {}).get(action, &"")


func _enter_tree() -> void:
	_update_sampling_connection()


func _exit_tree() -> void:
	if RenderingServer.frame_pre_draw.is_connected(_sync_pixel_sampling):
		RenderingServer.frame_pre_draw.disconnect(_sync_pixel_sampling)


func _ready() -> void:
	add_to_group("monster_animation")
	visibility_changed.connect(_sync_active)
	_sync_active()


## 把 identity 的指定动作摆到当前帧并播放。
## 只有身份变化才重建 ANI 场景树；朝向、动作、循环标志的变化都复用已有节点。
## fallback 对应原生 Object_drawBASIC 在请求动作无帧时回退到默认动作的行为。
func present(identity: String, action: int = 0, direction: int = 0, looped: bool = true,
		preserve_phase: bool = false, fallback: int = -1) -> bool:
	return _present(identity, null, action, direction, looped, preserve_phase, fallback)


## 上层可直接注入动画场景，供不依赖资源目录的通用播放器复用。
func present_scene(packed: PackedScene, action: int = 0, direction: int = 0, looped: bool = true,
		preserve_phase: bool = false, fallback: int = -1) -> bool:
	if packed == null:
		push_error("Animation scene is missing.")
		return false
	var identity: String = "scene:" + packed.resource_path
	if packed.resource_path.is_empty():
		identity = "scene:%d" % packed.get_instance_id()
	return _present(identity, packed, action, direction, looped, preserve_phase, fallback)


func _present(identity: String, packed: PackedScene, action: int, direction: int, looped: bool,
		preserve_phase: bool, fallback: int) -> bool:
	if identity != _identity or _player == null:
		if not _enter_scene(identity, packed, looped):
			return false
	elif looped != _looped:
		_attach_library(identity, looped, _packed)
	_direction = direction
	# Object_drawSPRITE 的镜像位：只翻转内容容器，不重建实例也不重播动作。
	var horizontal_scale := 1.0
	if direction == SpriteDirection.MIRRORED:
		horizontal_scale = -1.0
	$Content.scale.x = horizontal_scale
	if frame_count(action) == 0 and fallback >= 0:
		action = 0
		if frame_count(fallback) > 0:
			action = fallback
	var name := _clip(action)
	if name == &"" or frame_count(action) == 0:
		push_error("Monster scene has no nonempty action %d: %s" % [action, identity])
		return false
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
func _enter_scene(identity: String, packed: PackedScene, looped: bool) -> bool:
	if packed == null:
		packed = load(scene_path(identity)) as PackedScene
	if packed == null:
		push_error("Monster scene is unavailable: " + identity)
		return false
	_normalize_scene(packed)
	clear()
	_packed = packed
	var scene := packed.instantiate() as Node2D
	$Content.add_child(scene)
	if scene is MonsterContentView:
		scene.set_field_mode(identity.begins_with("mon1/"))
		scene.hit_requested.connect(func(hit_id: StringName): hit_requested.emit(hit_id))
		scene.clone_requested.connect(func(clone_id: StringName): clone_requested.emit(clone_id))
		scene.sound_requested.connect(func(sound_id: int): sound_requested.emit(sound_id))
		scene.sequence_finished.connect(func(): sequence_finished.emit())
	_player = scene.get_node("AnimationPlayer")
	_player.animation_finished.connect(func(_name: StringName): animation_finished.emit())
	var callback_mode := AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_IDLE
	if _manual:
		callback_mode = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	_player.callback_mode_process = callback_mode
	_attach_library(identity, looped, packed)
	_identity = identity
	for mode: int in scene.get_meta("unapplied_blend_modes", []):
		var warning_key := "%s:%d" % [identity, mode]
		if not _reported_blends.has(warning_key):
			_reported_blends[warning_key] = true
			push_warning("ANI special blend mode %d remains unapplied: %s." % [mode, identity])
	# 记录各层原始材质，供 set_grayscale 切回原样。
	var layers: Array[Node]
	if scene is MonsterContentView:
		layers = scene.sprite_layers()
	else:
		layers = scene.get_children()
	for node: Node in layers:
		if node is Sprite2D:
			_source_materials[node] = node.material
	_sync_active()
	return true


func clear() -> void:
	for node in $Content.get_children():
		$Content.remove_child(node)
		node.free()
	_player = null
	_packed = null
	_action = -1
	_source_materials.clear()
	_gray_materials.clear()
	_clear_sampling_materials()
	# 新场景的材质是原件，灰度状态必须重新从关开始。
	_grayscale = false


func _update_sampling_connection() -> void:
	var connected := RenderingServer.frame_pre_draw.is_connected(_sync_pixel_sampling)
	if pixel_aligned_sampling and not connected:
		RenderingServer.frame_pre_draw.connect(_sync_pixel_sampling)
	elif not pixel_aligned_sampling and connected:
		RenderingServer.frame_pre_draw.disconnect(_sync_pixel_sampling)


func _clear_sampling_materials() -> void:
	for sprite: Sprite2D in _source_materials:
		if _sampling_sources.has(sprite.material):
			sprite.material = _sampling_sources[sprite.material]
	_sampling_materials.clear()
	_sampling_sources.clear()
	_sampling_transforms.clear()
	_sampling_layer_transforms.clear()
	_sampling_bounds.clear()
	_sampling_clip_bounds.clear()
	_sampling_directions.clear()
	_unsupported_sampling_materials.clear()


func _report_unsupported_sampling(source: Material) -> void:
	if not _unsupported_sampling_materials.has(source):
		_unsupported_sampling_materials[source] = true
		push_error("Unsupported monster pixel sampling material: %s" % source)


## 动画值轨可在任意帧替换材质；渲染前重新映射，每层材质保存自己的裁剪范围。
## 不使用 Compatibility 的实例 uniform，避免图层数量触及实例数据上限。
func _sync_pixel_sampling() -> void:
	if not is_visible_in_tree() or _player == null or global_transform.determinant() == 0.0:
		return
	var actor_transform: Transform2D = global_transform
	for layer: Sprite2D in visible_sprites():
		if layer is ActorShadow or layer.get_parent() is ActorShadow:
			continue
		var material: ShaderMaterial = _sampling_material_for(layer)
		if material == null:
			continue
		if layer.material != material:
			layer.material = material
		_sync_sampling_transforms(material, layer, actor_transform)
		_sync_sampling_region(material, layer)


func _sampling_material_for(layer: Sprite2D) -> ShaderMaterial:
	var source: Material = _sampling_sources.get(layer.material, layer.material)
	var materials: Dictionary = _sampling_materials.get(layer, {})
	if materials.has(source):
		return materials[source]
	var shader: Shader = _pixel_sampling_shader(source)
	if shader == null:
		_report_unsupported_sampling(source)
		return null
	var material: ShaderMaterial
	if source == null:
		material = ShaderMaterial.new()
	else:
		material = source.duplicate() as ShaderMaterial
	material.shader = shader
	materials[source] = material
	_sampling_materials[layer] = materials
	_sampling_sources[material] = source
	return material


func _sync_sampling_transforms(material: ShaderMaterial, layer: Sprite2D,
		actor_transform: Transform2D) -> void:
	if not _sampling_transforms.has(material) or _sampling_transforms[material] != actor_transform:
		material.set_shader_parameter("actor_basis", Vector4(
			actor_transform.x.x, actor_transform.x.y, actor_transform.y.x, actor_transform.y.y))
		material.set_shader_parameter("actor_origin", actor_transform.origin)
		_sampling_transforms[material] = actor_transform
	var layer_transform: Transform2D = _layer_transform(layer)
	if not _sampling_layer_transforms.has(material) or _sampling_layer_transforms[material] != layer_transform:
		material.set_shader_parameter("layer_basis", Vector4(layer_transform.x.x, layer_transform.x.y,
			layer_transform.y.x, layer_transform.y.y))
		material.set_shader_parameter("layer_origin", layer_transform.origin)
		_sampling_layer_transforms[material] = layer_transform


func _sync_sampling_region(material: ShaderMaterial, layer: Sprite2D) -> void:
	var rect: Rect2 = layer.get_rect()
	var direction: Vector2 = Vector2.ONE
	if layer.flip_h:
		direction.x = -1.0
	if layer.flip_v:
		direction.y = -1.0
	if not _sampling_bounds.has(material) or _sampling_bounds[material] != rect:
		material.set_shader_parameter("layer_bounds", Vector4(rect.position.x, rect.position.y,
			rect.size.x, rect.size.y))
		_sampling_bounds[material] = rect
	var clip: Rect2 = _layer_clip_bounds(layer, rect)
	if not _sampling_clip_bounds.has(material) or _sampling_clip_bounds[material] != clip:
		material.set_shader_parameter("clip_bounds", Vector4(clip.position.x, clip.position.y,
			clip.size.x, clip.size.y))
		_sampling_clip_bounds[material] = clip
	if not _sampling_directions.has(material) or _sampling_directions[material] != direction:
		material.set_shader_parameter("uv_direction", direction)
		_sampling_directions[material] = direction


func _layer_transform(layer: Sprite2D) -> Transform2D:
	var relative: Transform2D = Transform2D.IDENTITY
	var current: Node = layer
	while current != self:
		if current is CanvasItem:
			relative = (current as CanvasItem).get_transform() * relative
		current = current.get_parent()
	return relative


func _layer_clip_bounds(layer: Sprite2D, bounds: Rect2) -> Rect2:
	var texture: Texture2D = layer.texture
	if not texture is AtlasTexture:
		return bounds
	var source: Rect2 = Rect2(Vector2.ZERO, texture.get_size())
	if layer.region_enabled:
		source = layer.region_rect
	source.size /= Vector2(layer.hframes, layer.vframes)
	source.position += Vector2(layer.frame_coords) * source.size
	while texture is AtlasTexture:
		var atlas: AtlasTexture = texture as AtlasTexture
		if atlas.atlas == null:
			return Rect2()
		var region: Rect2 = atlas.region
		region.size = region.size.floor()
		if region.size.x == 0.0:
			region.size.x = atlas.atlas.get_width()
		if region.size.y == 0.0:
			region.size.y = atlas.atlas.get_height()
		source.position += region.position - atlas.margin.position
		var clipped: Rect2 = source.intersection(region)
		if not clipped.has_area():
			return Rect2()
		var shift: Vector2 = clipped.position - source.position
		if layer.flip_h:
			shift.x = source.size.x - shift.x - clipped.size.x
		if layer.flip_v:
			shift.y = source.size.y - shift.y - clipped.size.y
		var scale: Vector2 = bounds.size / source.size
		bounds.position += shift * scale
		bounds.size = clipped.size * scale
		source = clipped
		texture = atlas.atlas
	return bounds


func _pixel_sampling_shader(source: Material) -> Shader:
	if source == null:
		return PIXEL_DEFAULT
	if not source is ShaderMaterial:
		return null
	var shader := (source as ShaderMaterial).shader
	if shader == GRAYSCALE_SHADER:
		return PIXEL_BRIGHTNESS
	if shader == NATIVE_BLEND_MIX:
		return PIXEL_MIX
	if shader == NATIVE_BLEND_ADD:
		return PIXEL_ADD
	if shader == NATIVE_BLEND_MUL:
		return PIXEL_MUL
	return null


func set_shadow_visible(value: bool) -> void:
	if _player != null and _player.get_parent() is MonsterContentView:
		(_player.get_parent() as MonsterContentView).set_shadow_visible(value)


func play_content_sequence(clips: Array[StringName]) -> bool:
	if _player == null or not _player.get_parent() is MonsterContentView:
		push_error("Monster scene does not support content sequences: " + _identity)
		return false
	return (_player.get_parent() as MonsterContentView).play_sequence(clips)


func content_events(clips: Array[StringName], clone_clips: Dictionary) -> Dictionary:
	return (_player.get_parent() as MonsterContentView).sequence_events(clips, clone_clips)


func content_sequence_error(clips: Array[StringName]) -> String:
	if _player == null or not _player.get_parent() is MonsterContentView:
		return "Monster scene does not support content sequences: " + _identity
	return (_player.get_parent() as MonsterContentView).sequence_error(clips)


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
## 原生对象锁定 alpha 混合时，图层的普通／透明混合不再覆盖对象透明度。
## 必须在首次加载场景前设置；只修改独立的动画库副本。
func set_alpha_locked(value: bool) -> void:
	_alpha_locked = value


func _attach_library(identity: String, looped: bool, packed: PackedScene) -> void:
	if not _scene_libraries.has(identity):
		var name := _content_library_name(identity, packed)
		var semantic: AnimationLibrary = null
		if name == &"":
			semantic = _semantic_library(packed, identity)
		if semantic != null:
			_scene_libraries[identity] = semantic
		elif name != &"":
			_scene_libraries[identity] = _player.get_animation_library(name).duplicate()
		else:
			_scene_libraries[identity] = _player.get_animation_library(&"")
	var target: AnimationLibrary = _scene_libraries[identity]
	if not _clip_names.has(identity):
		var names := {}
		for clip: StringName in target.get_animation_list():
			var index := AniAction.action_of_clip(clip)
			if index >= 0:
				names[index] = clip
		_clip_names[identity] = names
	if _alpha_locked:
		if not _alpha_locked_libraries.has(identity):
			var locked := target.duplicate_deep(Resource.DEEP_DUPLICATE_INTERNAL) as AnimationLibrary
			for clip: StringName in locked.get_animation_list():
				var animation := locked.get_animation(clip)
				_lock_animation_alpha(animation)
			_alpha_locked_libraries[identity] = locked
		target = _alpha_locked_libraries[identity]
	if not looped:
		var library_key := identity
		if _alpha_locked:
			library_key = identity + "|alpha_locked"
		if not _non_looping_libraries.has(library_key):
			var copy := target.duplicate_deep(Resource.DEEP_DUPLICATE_INTERNAL) as AnimationLibrary
			for clip in copy.get_animation_list():
				copy.get_animation(clip).loop_mode = Animation.LOOP_NONE
			_non_looping_libraries[library_key] = copy
		target = _non_looping_libraries[library_key]
	if _player.get_animation_library(&"") != target:
		_player.remove_animation_library(&"")
		_player.add_animation_library(&"", target)


func _lock_animation_alpha(animation: Animation) -> void:
	for track in animation.get_track_count():
		if animation.track_get_type(track) != Animation.TYPE_VALUE or \
				animation.track_get_path(track).get_concatenated_subnames() != "material":
			continue
		for key in animation.track_get_key_count(track):
			var material: Variant = animation.track_get_key_value(track, key)
			if material is ShaderMaterial and material.shader == NATIVE_BLEND_MIX:
				animation.track_set_key_value(track, key, null)


func frame_count(action: int) -> int:
	var name := _clip(action)
	if not _player.has_animation(name):
		return 0
	var animation := _player.get_animation(name)
	if animation.has_meta("frame_count"):
		return int(animation.get_meta("frame_count"))
	return clip_frames(animation)


func bounds() -> Rect2:
	var animation := _player.get_animation(_clip(_action))
	if animation.has_meta("bounds"):
		return $Content.transform * (animation.get_meta("bounds") as Rect2)
	var sprites := visible_sprites()
	if sprites.is_empty():
		push_error("Monster animation has no visible sprite bounds: %s" % _identity)
		return Rect2()
	var local := get_global_transform().affine_inverse()
	var rectangle := local * sprites[0].global_transform * sprites[0].get_rect()
	for index in range(1, sprites.size()):
		rectangle = rectangle.merge(local * sprites[index].global_transform * sprites[index].get_rect())
	return rectangle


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
		var callback_mode := AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_IDLE
		if value:
			callback_mode = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
		_player.callback_mode_process = callback_mode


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
	var scene := _player.get_parent()
	var layers: Array[Node]
	if scene is MonsterContentView:
		layers = scene.sprite_layers()
	else:
		layers = scene.get_children()
	for node: Node in layers:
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
		if _grayscale:
			sprite.material = _gray_materials[sprite]
		else:
			sprite.material = _source_materials[sprite]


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
	if _player == null:
		return {}
	return {"identity": _identity, "direction": _direction, "action": _action,
		"looped": _looped, "time": _player.current_animation_position}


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
