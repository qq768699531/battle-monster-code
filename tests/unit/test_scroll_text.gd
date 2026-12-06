extends "res://tests/unit/gut_case.gd"

const ScrollScene = preload("res://engine/ui/scroll_text/scroll_text.tscn")
const ScrollingLabel = preload("res://engine/ui/scrolling_label/scrolling_label.tscn")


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


func test_colored_single_line_scrolls_only_when_it_overflows() -> void:
	var label: Control = ScrollingLabel.instantiate()
	add_child_autofree(label)
	label.size = Vector2(30, 10)
	label.scroll.player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	label.present("#C7ABC#C6DEF")
	assert_eq(label.line.text, "ABCDEF", "滚动文字不显示颜色控制码")
	assert_eq([label.line.glyphs[0].color, label.line.glyphs[3].color],
		[Color8(0xC6, 0x76, 0xFB), Color.WHITE], "滚动和重复文字使用同一份彩色排版")
	assert_true(label.repeat_view.visible, "只有超宽时显示重复文字")
	label.scroll.player.advance(1.0)
	label.scroll.player.advance(0.5)
	var position: float = label.text_view.position.x
	assert_almost_eq(position, -20.0, 1.0, "延迟结束后自动滚动")
	label.present("#C7ABC#C6DEF")
	assert_eq(label.text_view.position.x, position, "重复刷新相同内容不重置滚动")
	label.present("A")
	assert_false(label.repeat_view.visible, "短文字不滚动")
	assert_eq(label.text_view.position.x, 0.0, "更换短文字后回到起点")
	label.size = Vector2(5, 10)
	assert_true(label.repeat_view.visible, "区域缩窄后重新判断是否超宽")
	label.default_color = Color.RED
	assert_eq(label.line.glyphs[0].color, Color.RED, "默认颜色改变时重新排版")
