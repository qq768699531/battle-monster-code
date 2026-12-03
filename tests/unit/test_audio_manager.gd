extends "res://tests/unit/gut_case.gd"

var _checks := 0
var _failures := 0


func _run() -> void:
	await get_tree().process_frame
	var audio: Node = get_tree().root.get_node("AudioManager")
	var music: AudioStreamPlayer = audio.get_node("Music")
	var sfx: AudioStreamPlayer = audio.get_node("SFX")
	var first := Node.new()
	first.name = "FirstScene"
	get_tree().root.add_child(first)
	audio.activate(first)
	audio.apply_settings(first, {"volume": 2, "sound_mode": 0})
	_check(audio.play_music(first, 102) and music.playing, "scene starts music")
	_check(audio.play_effect(first, 123) and audio.play_effect(first, 124) and
		audio.is_effect_playing(123) and audio.is_effect_playing(124),
		"different sound effects overlap without replacing one another")
	var second := Node.new()
	second.name = "SecondScene"
	get_tree().root.add_child(second)
	audio.activate(second)
	audio.play_effect(second, 123)
	second.free()
	_check(not music.playing and music.stream == null and not sfx.playing and
		audio._effects.is_empty() and audio._loaded_ids.is_empty(),
		"active scene destruction stops and releases all loaded audio")
	print("Audio manager: %d checks, %d failures" % [_checks, _failures])


func _check(condition: bool, message: String) -> void:
	assert_true(condition, message)
	_checks += 1
	if not condition:
		_failures += 1
		printerr(message)


func test_legacy_suite() -> void:
	await _run()


func test_exclusive_effect_respects_sound_mode() -> void:
	var audio: Node = get_tree().root.get_node("AudioManager")
	var music: AudioStreamPlayer = audio.get_node("Music")
	var owner := Node.new()
	add_child_autofree(owner)
	audio.activate(owner)
	audio.apply_settings(owner, {"volume": 2, "sound_mode": 0})
	assert_true(audio.play_music(owner, 108))
	assert_true(audio.play_effect_exclusive(owner, 116))
	assert_false(music.playing)
	assert_true(audio.is_effect_playing(116))
	audio.apply_settings(owner, {"volume": 2, "sound_mode": 2})
	assert_true(audio.play_music(owner, 108))
	assert_true(audio.play_effect_exclusive(owner, 116))
	assert_true(music.playing, "仅背景音乐模式下不应中断背景音乐")
	assert_false(audio.is_effect_playing(116))
	audio.stop_all(owner)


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
