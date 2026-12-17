extends Node2D
## 欢迎页绘制后异步加载主场景和显式清单。限制在途请求，逐帧校验并保留物种场景。

const MAIN := "res://main.tscn"
const MonsterContent = preload("res://engine/data/monster_content/monster_content.gd")
const MusicRules = preload("res://game/field/runtime/story_runtime/music_rules/music_rules.gd")
const MAX_PENDING := 5
const WEB_SHADERS: Array[Shader] = [
	preload("res://game/battle/presentation/battle_transition/encounter_zoom.gdshader"),
	preload("res://engine/anim/native_blend/native_blend_add.gdshader"),
	preload("res://engine/ui/number/native_number_palette.gdshader"),
]
var _pending: Array[String] = []
var _queue: Array[String] = []
var _loading: Dictionary[String, Array] = {}
var _total := 0
var _main: PackedScene
var _next_shader: int = 0
@onready var _warmup: ColorRect = $Warmup


func _ready() -> void:
	$Startup.configure(AssetCatalog)
	$Startup.loading = true
	$Startup.present()
	set_process(false)
	RenderingServer.frame_post_draw.connect(_start_loading, CONNECT_ONE_SHOT)


func _start_loading() -> void:
	if not _request(AssetCatalog.monster_manifest_path):
		return
	if OS.has_feature("web"):
		_warm_web_shader()
	set_process(true)


func _request(path: String) -> bool:
	var error := ResourceLoader.load_threaded_request(path)
	if error != OK:
		_fail(path, error_string(error))
		return false
	_pending.append(path)
	return true


func _process(_delta: float) -> void:
	for index in _pending.size():
		var path := _pending[index]
		match ResourceLoader.load_threaded_get_status(path):
			ResourceLoader.THREAD_LOAD_IN_PROGRESS:
				continue
			ResourceLoader.THREAD_LOAD_LOADED:
				if not _accept(path, ResourceLoader.load_threaded_get(path)):
					_fail(path, "invalid startup resource")
					return
				_pending.remove_at(index)
				break
			_:
				_fail(path, "load failed")
				return
	while _pending.size() < MAX_PENDING and not _queue.is_empty():
		if not _request(_queue.pop_back()):
			return
	# 主场景与物种脚本共享静态依赖，不能并发解析同一批 GDScript。
	if _pending.is_empty() and _main == null:
		if OS.has_feature("web"):
			_prepare_battle_sample()
		if not _request(MAIN):
			return
	$Startup.load_ratio = _progress()
	$Startup.present()
	if _main != null and $Startup.startup_ready:
		_enter_main()


## 两阶段各占一半：先统计通过校验的清单和场景，再取引擎报告的主场景进度。
func _progress() -> float:
	if _total == 0:
		return 0.0
	if not _loading.is_empty():
		return 0.5 * float(_total - _loading.size()) / _total
	if _main != null:
		return 1.0
	var fraction := []
	ResourceLoader.load_threaded_get_status(MAIN, fraction)
	return 0.5 + 0.5 * float(fraction[0])


## WebGL 在首次绘制时才编译程序。首屏之后每帧在不透明背景下提交一个像素，
## 不实例化战斗业务，也不把预热加入欢迎页的完成条件。
func _warm_web_shader() -> void:
	if _next_shader == WEB_SHADERS.size():
		_warmup.hide()
		return
	var material: ShaderMaterial = _warmup.material
	material.shader = WEB_SHADERS[_next_shader]
	_warmup.show()
	_next_shader += 1
	RenderingServer.frame_post_draw.connect(_warm_web_shader, CONNECT_ONE_SHOT)


## Web 样本播放器首次播放会同步解码整首曲子。只注册常规战斗曲，
## 复用目录持有的同一音频流，不触碰播放器、音量、当前曲目或播放进度。
func _prepare_battle_sample() -> void:
	var rules: MusicRules = AssetCatalog.music_rules
	var stream: AudioStream = AssetCatalog.load_audio(rules.battle_track)
	if stream != null and not AudioServer.is_stream_registered_as_sample(stream):
		AudioServer.register_stream_as_sample(stream)


func _enter_main() -> void:
	set_process(false)
	var entry := _main.instantiate()
	if entry == null or not entry.has_method("finish_launch"):
		if entry != null:
			entry.free()
		_fail(MAIN, "invalid entry scene")
		return
	get_tree().root.add_child(entry)
	get_tree().current_scene = entry
	entry.finish_launch()
	queue_free()


func _accept(path: String, resource: Resource) -> bool:
	if path == MAIN:
		_main = resource as PackedScene
		return _main != null
	if path == AssetCatalog.monster_manifest_path:
		AssetCatalog.monster_manifest = resource
		var catalog := AssetCatalog.load_monster_content_catalog()
		if catalog == null:
			return false
		for monster: Resource in catalog.monsters.values():
			if not monster is MonsterContent:
				continue
			if not _loading.has(monster.scene_path):
				_loading[monster.scene_path] = []
				_queue.append(monster.scene_path)
			_loading[monster.scene_path].append(monster)
		_total = _queue.size() + 1
		return true
	for content: MonsterContent in _loading[path]:
		if not content.accept_scene(resource as PackedScene):
			return false
	_loading.erase(path)
	return true


func _fail(path: String, reason: String) -> void:
	push_error("Startup resource %s: %s" % [path, reason])
	set_process(false)
	get_tree().quit(1)
