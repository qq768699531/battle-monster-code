extends "res://tests/unit/gut_case.gd"

const ScrollScene = preload("res://engine/ui/scroll_text/scroll_text.tscn")


func test_delay_speed_repeat_and_short_text() -> void:
	var clip := Control.new()
	add_child_autofree(clip)
	var text := Control.new()
	var repeat := Control.new()
	clip.add_child(text)
	clip.add_child(repeat)
	var scroll: Node2D = ScrollScene.instantiate()
	clip.add_child(scroll)
	scroll.player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	scroll.configure(text, repeat, 90.0, 50.0, 10.0)
	scroll.player.advance(0.9)
	assert_eq(text.position.x, 0.0, "前一秒不滚动")
	scroll.player.advance(0.1)
	scroll.player.advance(0.5)
	assert_almost_eq(text.position.x, -20.0, 1.0, "正文以每秒 40 像素滚动")
	assert_almost_eq(repeat.position.x - text.position.x, 100.0, 0.01)
	assert_true(repeat.visible)
	clip.hide()
	assert_false(scroll.player.is_playing(), "隐藏时暂停滚动")
	clip.show()
	assert_true(scroll.player.is_playing(), "重新显示时从暂停位置继续")
	scroll.configure(text, repeat, 40.0, 50.0, 10.0)
	assert_eq(text.position.x, 0.0)
	assert_false(repeat.visible)
	assert_false(scroll.player.is_playing())
