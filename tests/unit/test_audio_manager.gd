extends "res://tests/unit/gut_case.gd"

const Audio = preload("res://engine/audio/audio_manager/audio_manager.gd")

func test_active_owner_releases_audio_on_exit() -> void:
	await get_tree().process_frame
	var audio: Node = get_tree().root.get_node("AudioManager")
	var music: AudioStreamPlayer = audio.get_node("Music")
	var sfx: AudioStreamPlayer = audio.get_node("SFX")
	var first := Node.new()
	first.name = "FirstScene"
	get_tree().root.add_child(first)
	audio.activate(first)
	audio.apply_settings(first, {"volume": 2, "sound_mode": Audio.SoundMode.ALL})
	assert_true(audio.play_music(first, 102) and music.playing, "scene starts music")
	assert_true(audio.play_effect(first, 123) and audio.play_effect(first, 124) and
		audio.is_effect_playing(123) and audio.is_effect_playing(124),
		"different sound effects overlap without replacing one another")
	var second := Node.new()
	second.name = "SecondScene"
	get_tree().root.add_child(second)
	audio.activate(second)
	audio.play_effect(second, 123)
	second.free()
	assert_true(not music.playing and music.stream == null and not sfx.playing and
		audio._effects.is_empty() and audio._loaded_ids.is_empty(),
		"active scene destruction stops and releases all loaded audio")


func test_bgm_changes_replace_playback_but_repeated_requests_keep_it() -> void:
	var owner := _activate_audio_owner(AudioManager)
	var music: AudioStreamPlayer = AudioManager.find_child("Music", false, false)
	for track in [101, 102, 103, 104, 105, 106, 107, 108, 109, 110, 111, 112, 113, 114]:
		assert_true(AudioManager.play_music(owner, track))
		assert_true(music.playing)
		assert_same(music.stream, AssetCatalog.load_audio(track))
		var playback := music.get_stream_playback()
		assert_not_null(playback)
		assert_true(AudioManager.play_music(owner, track))
		assert_same(music.get_stream_playback(), playback, "同一曲号不从头重播")
	AudioManager.stop_all(owner)


func test_muted_switches_resume_only_latest_music_and_ignore_previous_owner() -> void:
	var owner := _activate_audio_owner(AudioManager)
	var music: AudioStreamPlayer = AudioManager.find_child("Music", false, false)
	assert_true(AudioManager.play_music(owner, 110))
	for settings in [{"volume": 0, "sound_mode": Audio.SoundMode.ALL},
			{"volume": 2, "sound_mode": Audio.SoundMode.EFFECTS_ONLY}]:
		assert_true(AudioManager.apply_settings(owner, settings))
		assert_true(AudioManager.play_music(owner, 111))
		assert_true(AudioManager.play_music(owner, 109))
		assert_false(music.playing)
		assert_true(AudioManager.apply_settings(owner, {"volume": 2, "sound_mode": Audio.SoundMode.ALL}))
		assert_true(music.playing)
		assert_same(music.stream, AssetCatalog.load_audio(109))
	var next := _activate_audio_owner(AudioManager)
	assert_true(AudioManager.play_music(next, 101))
	assert_false(AudioManager.play_music(owner, 110))
	assert_push_warning("Ignoring audio request from inactive scene")
	assert_same(music.stream, AssetCatalog.load_audio(101))
	AudioManager.stop_all(next)


func test_exclusive_effect_respects_sound_mode() -> void:
	var audio: Node = get_tree().root.get_node("AudioManager")
	var music: AudioStreamPlayer = audio.get_node("Music")
	var owner := _activate_audio_owner(audio)
	assert_true(audio.play_music(owner, 108))
	assert_true(audio.play_effect_exclusive(owner, 116))
	assert_true(music.stream_paused)
	assert_true(audio.is_effect_playing(116))
	audio.apply_settings(owner, {"volume": 2, "sound_mode": Audio.SoundMode.MUSIC_ONLY})
	assert_false(music.stream_paused)
	assert_true(music.playing, "关闭音效时恢复背景音乐")
	assert_true(audio.play_effect_exclusive(owner, 116))
	assert_true(music.playing, "仅背景音乐模式下不应中断背景音乐")
	assert_false(audio.is_effect_playing(116))
	audio.stop_all(owner)


func test_music_only_filters_new_effect_requests_without_cutting_playing_sounds() -> void:
	var owner := _activate_audio_owner(AudioManager)
	AudioManager.play_data(owner, 123)
	AudioManager.play_effect(owner, 124)
	AudioManager.apply_settings(owner, {"volume": 2, "sound_mode": Audio.SoundMode.MUSIC_ONLY})
	assert_eq([AudioManager.is_effect_playing(123), AudioManager.is_effect_playing(124)],
		[true, true], "改变声音模式不截断已经播放的两种短音效")
	AudioManager.apply_settings(owner, {"volume": 0, "sound_mode": Audio.SoundMode.MUSIC_ONLY})
	assert_eq([AudioManager.is_effect_playing(123), AudioManager.is_effect_playing(124)],
		[false, false], "音量归零时同时停止")
	AudioManager.stop_all(owner)


func test_exclusive_effect_resumes_music_and_honors_new_requests() -> void:
	var audio: Node = get_tree().root.get_node("AudioManager")
	var music: AudioStreamPlayer = audio.get_node("Music")
	var exclusive: AudioStreamPlayer = audio.get_node("ExclusiveSFX")
	var owner := _activate_audio_owner(audio)
	assert_true(audio.play_music(owner, 108))
	var original := music.stream
	assert_true(audio.play_effect_exclusive(owner, 119))
	assert_true(audio.play_effect_exclusive(owner, 119))
	assert_eq(audio.music_id, 108)
	assert_true(music.stream_paused, "连续独占音效仍保留暂停的原曲")
	exclusive.stop()
	exclusive.finished.emit()
	assert_same(music.stream, original)
	assert_true(music.playing and not music.stream_paused, "独占音效结束后恢复原曲")

	assert_true(audio.play_effect_exclusive(owner, 119))
	assert_true(audio.play_music(owner, 102))
	assert_false(music.playing, "独占音效期间换曲须等到音效结束")
	exclusive.stop()
	exclusive.finished.emit()
	assert_eq(audio.music_id, 102)
	assert_true(music.playing, "音效结束后播放最新请求的曲目")

	assert_true(audio.play_effect_exclusive(owner, 119))
	audio.stop_music(owner)
	exclusive.stop()
	exclusive.finished.emit()
	assert_false(music.playing, "显式停止的音乐不能被恢复")
	audio.stop_all(owner)


func test_exclusive_effect_respects_mute_and_owner_lifetime() -> void:
	var audio: Node = get_tree().root.get_node("AudioManager")
	var music: AudioStreamPlayer = audio.get_node("Music")
	var exclusive: AudioStreamPlayer = audio.get_node("ExclusiveSFX")
	var owner := _activate_audio_owner(audio)
	assert_true(audio.play_music(owner, 108))
	assert_true(audio.play_effect_exclusive(owner, 119))
	audio.apply_settings(owner, {"volume": 0, "sound_mode": Audio.SoundMode.ALL})
	assert_false(exclusive.playing)
	assert_false(music.playing)
	audio.apply_settings(owner, {"volume": 2, "sound_mode": Audio.SoundMode.ALL})
	assert_true(music.playing, "解除静音后恢复当前背景音乐")
	assert_true(audio.play_effect_exclusive(owner, 119))
	var next_owner := Node.new()
	add_child_autofree(next_owner)
	audio.activate(next_owner)
	assert_false(exclusive.playing, "切换场景时停止独占音效")
	assert_false(music.playing, "旧场景的背景音乐不能继续播放")
	assert_eq(audio.music_id, -1)
	audio.stop_all(next_owner)


func _activate_audio_owner(audio: Node) -> Node:
	var owner := Node.new()
	add_child_autofree(owner)
	audio.activate(owner)
	audio.apply_settings(owner, {"volume": 2, "sound_mode": Audio.SoundMode.ALL})
	return owner


## BGM（资源号 101–114）必须循环：原生 BGM 通道把同一首一直放着直到换曲，曲终不能静音。
## 循环是导入参数（`.import` 的 `loop`），不是播放器属性；音效与 Logo 提示音不循环。
func test_bgm_streams_loop() -> void:
	var catalog: Node = get_node("/root/AssetCatalog")
	var bgm: Array = []
	for id: int in range(101, 115):
		var stream: AudioStream = catalog.load_audio(id)
		bgm.append(stream != null and stream.get("loop") == true)
	var one_shot: Array = []
	for id: int in [123, 152]:
		var stream: AudioStream = catalog.load_audio(id)
		one_shot.append(stream != null and stream.get("loop") == true)
	assert_eq(bgm, _booleans(14, true), "曲目 101–114 全部循环（否则地图／战斗 BGM 放一遍就没了）")
	assert_eq(one_shot, _booleans(2, false), "音效 123 与 Logo 152 不循环")


func _booleans(count: int, value: bool) -> Array:
	var result: Array = []
	for _i in count:
		result.append(value)
	return result
