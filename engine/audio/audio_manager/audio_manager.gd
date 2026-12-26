extends Node
## 常驻音频管理：单个 Music 通道 + 八声部 Polyphonic SFX 和独占音效通道。
## 页面只发请求，音量与声音模式由这里统一作用到总线。没有暂停位：切窗不停音乐（游戏本来就没有 pause）。
## BGM 循环在导入参数里（`.ogg` 是整曲循环：原文件没有任何 vorbis 注释，拿不到「前奏 + 循环体」的分段点）：
## 曲目 101–114 全开、音效与 Logo 不开。独占音效暂停背景音乐，结束后恢复原进度；
## 期间的换曲、停止和设置变更仍以最新请求为准。

enum SoundMode {
	UNSET = -1,
	ALL = 0,
	EFFECTS_ONLY = 1,
	MUSIC_ONLY = 2,
}

@onready var _music: AudioStreamPlayer = $Music
@onready var _sfx: AudioStreamPlayer = $SFX
@onready var _exclusive_sfx: AudioStreamPlayer = $ExclusiveSFX
@onready var _assets: Node = get_node("/root/AssetCatalog")
@onready var _music_bus := AudioServer.get_bus_index(&"Music")
@onready var _sfx_bus := AudioServer.get_bus_index(&"SFX")

var music_id := -1
var last_error := ""
var _owner_id := 0
var _volume := -1
var _sound_mode := SoundMode.UNSET
var _exclusive_id := -1
var _effects: Dictionary = {}
var _loaded_ids: Dictionary = {}


func _ready() -> void:
	_music.finished.connect(_music_finished)
	_exclusive_sfx.finished.connect(_exclusive_finished)


func activate(owner: Node) -> void:
	var id := owner.get_instance_id()
	if _owner_id == id:
		return
	_stop_all(true)
	_owner_id = id
	owner.tree_exiting.connect(_owner_exited.bind(id), CONNECT_ONE_SHOT)


func apply_settings(owner: Node, settings: Dictionary) -> bool:
	if not _owns(owner):
		return false
	var volume := int(settings.volume)
	var mode := int(settings.sound_mode)
	if volume == _volume and mode == _sound_mode:
		return true
	_volume = volume
	_sound_mode = mode
	AudioServer.set_bus_volume_linear(_music_bus, volume / 5.0)
	AudioServer.set_bus_volume_linear(_sfx_bus, volume / 5.0)
	if volume == 0:
		_music.stop()
		_sfx.stop()
		_effects.clear()
		_stop_exclusive()
	else:
		_discard_finished_effects()
		if mode == SoundMode.MUSIC_ONLY:
			_stop_exclusive()
			_stop_non_preview_effects()
	return _sync_music()


func _stop_non_preview_effects() -> void:
	if not _sfx.playing:
		return
	var playback: AudioStreamPlaybackPolyphonic = _sfx.get_stream_playback()
	for voice: int in _effects.keys():
		if _effects[voice].preview:
			continue
		playback.stop_stream(voice)
		_effects.erase(voice)


func play_music(owner: Node, resource_id: int) -> bool:
	if not _owns(owner):
		return false
	if music_id != resource_id:
		_music.stop()
		_music.stream = null
	music_id = resource_id
	return _sync_music()


func play_effect(owner: Node, resource_id: int, preview: bool = false) -> bool:
	if not _owns(owner):
		return false
	if _volume == 0 or (_sound_mode == SoundMode.MUSIC_ONLY and not preview):
		return true
	last_error = ""
	var stream := _load_stream(resource_id)
	if stream == null:
		return false
	if not _sfx.playing:
		_sfx.play()
	_discard_finished_effects()
	var playback: AudioStreamPlaybackPolyphonic = _sfx.get_stream_playback()
	var voice := playback.play_stream(stream, 0.0, 0.0, 1.0,
		AudioServer.PLAYBACK_TYPE_DEFAULT, &"SFX")
	if voice == AudioStreamPlaybackPolyphonic.INVALID_ID:
		last_error = "Audio SFX polyphony limit reached: %d" % resource_id
		push_warning(last_error)
		return false
	_effects[voice] = {"resource_id": resource_id, "preview": preview}
	return true


## 独占音效替换已有音效并暂停 BGM；结束后由 finished 恢复，而非销毁当前曲目。
func play_effect_exclusive(owner: Node, resource_id: int) -> bool:
	if not _owns(owner):
		return false
	if _volume == 0 or _sound_mode == SoundMode.MUSIC_ONLY:
		return true
	last_error = ""
	var stream := _load_stream(resource_id)
	if stream == null:
		return false
	_sfx.stop()
	_effects.clear()
	_stop_exclusive()
	if _music.playing and not _music.stream_paused:
		_music.stream_paused = true
	_exclusive_id = resource_id
	_exclusive_sfx.stream = stream
	_exclusive_sfx.play()
	return true


## music_id 会在静音时保留，只有播放器正在运行才算实际播放。
func is_music_playing() -> bool:
	return _music.playing and not _music.stream_paused


func is_effect_playing(resource_id: int) -> bool:
	if _exclusive_id == resource_id and _exclusive_sfx.playing:
		return true
	_discard_finished_effects()
	for effect: Dictionary in _effects.values():
		if effect.resource_id == resource_id:
			return true
	return false


func stop_music(owner: Node) -> void:
	if _owns(owner):
		_stop_music()


func stop_all(owner: Node, release: bool = true) -> void:
	if _owns(owner):
		_stop_all(release)


func _sync_music() -> bool:
	if music_id < 0:
		return true
	# PrimeCanvas_mdaPlay 的标题曲 101 也走 EFC_mdaPlayBACK，受「音效」模式限制。
	if _volume == 0 or _sound_mode == SoundMode.EFFECTS_ONLY:
		_music.stop()
		return true
	if _exclusive_id >= 0:
		return true
	# Web 的样本播放器每次取消暂停都会重建音源，仅在确实暂停时恢复。
	if _music.stream_paused:
		_music.stream_paused = false
	if _music.playing:
		return true
	last_error = ""
	var stream := _load_stream(music_id)
	if stream == null:
		_stop_music()
		return false
	_music.stream = stream
	_music.play()
	return true


func _load_stream(resource_id: int) -> AudioStream:
	var stream: AudioStream = _assets.load_audio(resource_id)
	if stream == null:
		last_error = "Audio resource could not be loaded: %d" % resource_id
		push_error(last_error)
	else:
		_loaded_ids[resource_id] = true
	return stream


func _stop_music() -> void:
	_music.stop()
	_music.stream = null
	music_id = -1


func _stop_all(release: bool) -> void:
	_stop_music()
	_stop_exclusive()
	_sfx.stop()
	_effects.clear()
	if release:
		for id: int in _loaded_ids:
			_assets.release_audio(id)
		_loaded_ids.clear()


func _stop_exclusive() -> void:
	_exclusive_sfx.stop()
	_exclusive_sfx.stream = null
	_exclusive_id = -1


func _exclusive_finished() -> void:
	_stop_exclusive()
	_sync_music()


func _discard_finished_effects() -> void:
	if not _sfx.playing:
		_effects.clear()
		return
	var playback: AudioStreamPlaybackPolyphonic = _sfx.get_stream_playback()
	for voice: int in _effects.keys():
		if not playback.is_stream_playing(voice):
			_effects.erase(voice)


func _music_finished() -> void:
	music_id = -1


func _owner_exited(id: int) -> void:
	if _owner_id == id:
		_stop_all(true)
		_owner_id = 0


func _owns(owner: Node) -> bool:
	if owner.get_instance_id() == _owner_id:
		return true
	push_warning("Ignoring audio request from inactive scene: %s" % owner.name)
	return false
