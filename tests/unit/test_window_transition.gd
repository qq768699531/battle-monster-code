extends "res://tests/unit/gut_case.gd"

const WindowScene = preload("res://engine/ui/window_transition/window_transition.tscn")
const WindowScript = preload("res://engine/ui/window_transition/window_transition.gd")
const PixelBorderScript = preload("res://engine/ui/pixel_border/pixel_border.gd")
const Footer = preload("res://engine/ui/window_footer/window_footer.gd")
const ShadeScene = preload("res://engine/ui/screen_shade/screen_shade.tscn")
## 原生 `Menu_win_Box4_DrawWindow` 每帧推进 1／2／3／4 四个相位，每相位一帧；
## 动画把每相位摆成 0.05 s，所以 0.05 是相位 1／2 的条形，0.1 是相位 3 的条文。
const BAR_PHASE_TIME := 0.05
const STRIP_PHASE_TIME := 0.1
## Box2 用例用的窗口尺寸。
const BOX2_WINDOW_SIZE := Vector2i(200, 100)

var _window: Control


func before_each() -> void:
	super()
	# 背景层与窗口同级，使用独立宿主让两者随本用例一起释放。
	var host := Control.new()
	add_child_autofree(host)
	_window = WindowScene.instantiate()
	host.add_child(_window)
	# 可见即开窗（窗口自己同步入栈），用例里默认收起，需要开窗的用例自己 show()。
	_window.hide()


func test_common_window_outline_uses_default_pixel_border() -> void:
	var outline: Control = _window.find_child("Outline", true, false)
	assert_not_null(outline)
	assert_eq(outline.get_script(), PixelBorderScript, "通用窗框直接实例化共享边框")
	assert_eq(outline.get("border_width"), 1)
	assert_eq(outline.get("border_color"), Color.BLACK)
	assert_eq(outline.get("border_colors"), PackedColorArray([
		Color.BLACK, Color.BLACK, Color(0.72549, 0.72549, 0.72549, 1),
	]))
	assert_true(outline.get("inset_corners"))
	assert_eq(outline.get("bg_color").a, 0.0)
	assert_eq(outline.size, (_window.get_node("Bounds") as Control).size)
	var title: Control = outline.get_parent().find_child("Title", false, false)
	assert_lt(outline.get_index(), title.get_index(), "标题层留在窗框之上")
	var edge: Control = _window.find_child("Edge", true, false)
	assert_eq(edge.get_script(), PixelBorderScript)
	assert_eq(edge.get("border_color"), Color(0.72549, 0.72549, 0.72549, 1))
	assert_false(edge.get("inset_corners"), "内容边框四角不内缩")
	var body: Control = edge.get_parent() as Control
	assert_eq(edge.size, body.size - Vector2(2 * _window.side_width, 0), "内框扣除两侧装饰后铺满正文")
	var box2: Control = _window.get_node("Bounds/Box2")
	assert_eq(box2.get_script(), PixelBorderScript)
	assert_eq(box2.get("border_width"), 1)
	assert_eq(box2.get("border_color"), Color.BLACK)
	assert_eq(box2.get("border_colors"), PackedColorArray([
		Color.BLACK, Color.BLACK, Color(0.8117647, 0.8, 0.8, 1),
	]))
	assert_true(box2.get("inset_corners"))


func test_content_stays_visible_and_clipped_while_opening() -> void:
	_window.open_window()
	await get_tree().process_frame
	assert_true(_content().visible, "content participates in the opening animation")
	assert_true(_content().clip_contents, "content is clipped to the current frame")
	assert_almost_eq(_content().get_global_rect().end.y,
		(_window.get_node("Bounds/Footer") as Control).get_global_rect().position.y, 0.01)
	_player().advance(STRIP_PHASE_TIME)
	assert_true(_content().visible)
	assert_almost_eq(_content().get_global_rect().end.y,
		(_window.get_node("Bounds/Footer") as Control).get_global_rect().position.y, 0.01)
	_player().advance(BAR_PHASE_TIME)
	assert_true(_content().visible)


func test_window_centers_in_parent_without_reapplying_preview_position() -> void:
	var host := Control.new()
	host.position = Vector2(30, 40)
	add_child_autofree(host)
	var window: Control = WindowScene.instantiate()
	window.position = Vector2(100, 70)
	window.window_size = Vector2i(200, 100)
	host.add_child(window)
	assert_eq(window.get_global_rect(), Rect2(130, 110, 200, 100))
	window.window_size = Vector2i(160, 80)
	assert_eq(window.get_global_rect(), Rect2(150, 120, 160, 80))
	window.open_window()
	assert_eq(window.window_rect(), Rect2(120, 109, 160, 22))


func test_open_and_close_resize_the_clipped_window() -> void:
	_window.open_window()
	_player().process_mode = Node.PROCESS_MODE_DISABLED
	await RenderingServer.frame_post_draw
	var bar: Rect2 = _window.window_rect()
	assert_almost_eq(bar.size.y, 22.0, 0.1)
	assert_almost_eq(_content().get_global_rect().end.y, bar.end.y - 15.0, 0.01)
	_player().process_mode = Node.PROCESS_MODE_DISABLED
	_player().advance(0.075)
	await RenderingServer.frame_post_draw
	var middle: Rect2 = _window.window_rect()
	assert_gt(middle.size.y, bar.size.y)
	assert_lt(middle.size.y, 252.0)
	assert_almost_eq(_content().get_global_rect().end.y, middle.end.y - 15.0, 0.01)
	_player().advance(0.075)
	await RenderingServer.frame_post_draw
	_window.close_window()
	_player().process_mode = Node.PROCESS_MODE_DISABLED
	_player().advance(0.075)
	await RenderingServer.frame_post_draw
	assert_almost_eq(_window.window_rect().size.y, middle.size.y, 0.5)
	assert_almost_eq(_content().get_global_rect().end.y, _window.window_rect().end.y - 15.0, 0.01)


## Menu_win_Box4_DrawWindow:31–36、57–77 仅相位 4 调用 DrawKeyInfo。
func test_footer_keys_only_appear_in_stable_box4() -> void:
	var left := WindowScript.FooterSlot.LEFT
	var right := WindowScript.FooterSlot.RIGHT
	var middle := WindowScript.FooterSlot.MIDDLE
	var hit := Button.new()
	_window.add_child(hit)
	_window.set_footer_content(hit)
	assert_true(_window.configure_footer_options(AssetCatalog,
		[Footer.Glyph.OK, Footer.Glyph.DELETE, Footer.Glyph.BACK]))
	_window.open_window()
	for state in [1, 2, 3, 4, -1, -2, -3, -4]:
		if state == -1:
			_window.close_window()
		elif state != 1:
			_window.advance_transition(0.05)
		assert_eq(_window.phase, state)
		assert_eq(hit.is_visible_in_tree(), state == 4, "相位 %d 自定义页脚热区" % state)
		for slot in [left, right, middle]:
			var button := _window.get_node(["Bounds/FooterLeft", "Bounds/FooterRight", "Bounds/FooterMiddle"][slot])
			assert_eq(button.is_visible_in_tree(), state == 4, "相位 %d 页脚 %d" % [state, slot])
			assert_eq(_window.footer_available(slot), state == 4)
	_window.open_window()
	assert_true(_window.set_footer_options([Footer.Glyph.BACK]))
	assert_false(_window.get_node("Bounds/FooterRight").is_visible_in_tree())
	_window.advance_transition(0.2)
	assert_false(_window.footer_available(left))
	assert_true(_window.footer_available(right))
	assert_false(_window.footer_available(middle))
	_window.kind = WindowScript.BoxKind.BOX2
	assert_false(_window.get_node("Bounds/FooterRight").is_visible_in_tree())
	assert_false(_window.footer_available(right))
	_window.kind = WindowScript.BoxKind.BOX4
	assert_true(_window.footer_available(right))
	_window.set_waiting(true)
	assert_false(_window.footer_available(right))
	assert_false(hit.is_visible_in_tree())
	_window.set_waiting(false)
	assert_true(_window.footer_available(right))
	assert_true(hit.is_visible_in_tree())


func test_footer_options_assign_native_keys_and_replace_old_actions() -> void:
	var keys: Array[String] = []
	var dispatch := func(key: String) -> void: keys.append(key)
	assert_true(_window.configure_footer_options(AssetCatalog, [], dispatch))
	_window.open_window()
	_window.advance_transition(1.0)
	for glyph in [Footer.Glyph.DELETE, Footer.Glyph.EQUIP, Footer.Glyph.PASSIVE,
			Footer.Glyph.MIX, Footer.Glyph.ENCHANT, Footer.Glyph.PRESENT, Footer.Glyph.FRIEND,
			Footer.Glyph.FAVOURITE, Footer.Glyph.DETAIL]:
		assert_true(_window.set_footer_options([glyph, Footer.Glyph.BACK, Footer.Glyph.SEND]))
		keys.clear()
		for slot in [WindowScript.FooterSlot.LEFT, WindowScript.FooterSlot.MIDDLE, WindowScript.FooterSlot.RIGHT]:
			assert_true(_window.footer_available(slot))
			_tap_footer(_window, slot)
		assert_eq(keys, ["Enter", "0", "Escape"] as Array[String])
	assert_false(_window.set_footer_options([Footer.Glyph.OK, Footer.Glyph.SEND]))
	assert_false(_window.set_footer_options([Footer.Glyph.MIX, Footer.Glyph.DELETE]))
	assert_true(_window.set_footer_options([Footer.Glyph.OK]))
	keys.clear()
	for slot in [WindowScript.FooterSlot.LEFT, WindowScript.FooterSlot.MIDDLE, WindowScript.FooterSlot.RIGHT]:
		_tap_footer(_window, slot)
	assert_eq(keys, ["Enter"] as Array[String])
	# 真实遮挡控件吃掉点击，移开后同一坐标恢复响应。
	var cover := Control.new()
	_window.get_parent().add_child(cover)
	var rect: Rect2i = _window.footer_rect(WindowScript.FooterSlot.LEFT)
	cover.global_position = rect.position
	cover.size = rect.size
	_tap_footer(_window, WindowScript.FooterSlot.LEFT)
	assert_eq(keys.size(), 1)
	cover.hide()
	_tap_footer(_window, WindowScript.FooterSlot.LEFT)
	assert_eq(keys.size(), 2)
	assert_true(_window.set_footer_options([]))
	_tap_footer(_window, WindowScript.FooterSlot.LEFT)
	assert_eq(keys.size(), 2)


func test_common_footer_slots_track_window_bounds() -> void:
	_window.window_size = Vector2i(228, 208)
	assert_true(_window.configure_footer_options(AssetCatalog,
		[Footer.Glyph.OK, Footer.Glyph.DETAIL, Footer.Glyph.BACK]))
	_window.open_window()
	_player().advance(0.075)
	var frame: Rect2 = _window.window_rect()
	assert_eq(_window.footer_rect(WindowScript.FooterSlot.LEFT).position.x, int(frame.position.x) + 4)
	assert_almost_eq(float(_window.footer_rect(WindowScript.FooterSlot.MIDDLE).get_center().x),
		frame.get_center().x, 1.0)
	assert_eq(_window.footer_rect(WindowScript.FooterSlot.RIGHT).end.x, int(frame.end.x) - 4)
	_window.window_size = Vector2i(200, 100)
	frame = _window.window_rect()
	assert_eq(_window.footer_rect(WindowScript.FooterSlot.LEFT).position.y, int(frame.end.y) - 15)
	assert_eq(_window.footer_rect(WindowScript.FooterSlot.LEFT).end.y, int(frame.end.y) - 3,
		"页脚按钮下缘紧贴灰色内框")
	assert_eq(_window.footer_rect(WindowScript.FooterSlot.RIGHT).end.x, int(frame.end.x) - 4)


func test_mounted_body_clips_to_inner_frame_without_resizing() -> void:
	_window.window_size = Vector2i(228, 208)
	var body := Control.new()
	body.size = Vector2(400, 240)
	_window.add_child(body)
	_window.set_content(body)
	_window.set_body_content(body)
	var clip: Control = _window.get_node("Bounds/Content")
	var original_size := body.size
	_window.open_window()
	await get_tree().process_frame
	for _sample in range(4):
		assert_true(clip.clip_contents)
		assert_almost_eq(clip.get_global_rect().end.y,
			_window.window_rect().end.y + _window.get_node("Bounds/Body").offset_bottom, 0.01)
		assert_eq(body.size, original_size)
		_player().advance(0.05)
	_window.close_window()
	for _sample in range(3):
		assert_almost_eq(clip.get_global_rect().end.y,
			_window.window_rect().end.y + _window.get_node("Bounds/Body").offset_bottom, 0.01)
		assert_eq(body.size, original_size)
		_player().advance(0.05)


func test_window_fades_between_phase_boundaries() -> void:
	_window.open_window()
	_player().advance(0.025)
	assert_almost_eq(_window.get_node("Bounds").modulate.a, 0.75, 0.001)
	assert_almost_eq(_content().modulate.a * _window.get_node("Bounds").modulate.a, 0.75, 0.001,
		"正文只随父窗框应用一次透明度")
	assert_eq(_window.phase, WindowScript.BoxPhase.BAR_FADED, "淡入不改变离散窗口相位")


func test_close_keeps_content_and_chrome_until_the_frame_closes() -> void:
	_window.open_window()
	_player().advance(0.15)
	assert_true(_content().visible)
	_window.close_window()
	assert_true(_content().visible, "关窗期间正文跟随窗框")
	assert_true((_window.get_node("Bounds/Body") as Control).visible)
	assert_true((_window.get_node("Bounds/Footer") as Control).visible)
	assert_true((_window.get_node("Bounds") as Control).visible, "收框结束前窗框仍可见")
	_player().advance(0.15)
	assert_false((_window.get_node("Bounds") as Control).visible)
	assert_false(_content().visible)


func test_close_reverses_open_geometry_and_alpha() -> void:
	_window.open_window()
	var bounds := _window.get_node("Bounds") as Control
	var frames: Array[Dictionary] = []
	for sample in range(7):
		if sample > 0:
			_player().advance(0.025)
		frames.append({"height": bounds.size.y, "alpha": bounds.modulate.a})
	_window.close_window()
	for sample in range(7):
		if sample > 0:
			_player().advance(0.025)
		var expected: Dictionary = frames[6 - sample]
		assert_almost_eq(bounds.size.y, float(expected.height), 0.01)
		assert_almost_eq(_content().size.y, float(expected.height) - 15.0, 0.01)
		assert_almost_eq(bounds.modulate.a, float(expected.alpha), 0.001)


func test_party_detail_edges_stay_on_pixels_during_open_and_close() -> void:
	_window.window_size = Vector2i(228, 199)
	_window.open_window()
	var bar := Rect2(86, 109, 228, 22)
	assert_eq(_window.window_rect(), bar)
	for opening in [true, false]:
		if not opening:
			_window.close_window()
		for sample in range(30):
			_window.advance_transition(BAR_PHASE_TIME / 10.0)
			var frame: Rect2 = _window.window_rect()
			var edges := Vector2(frame.position.y, frame.end.y)
			assert_eq(edges, edges.round(), "开合时上下边缘均对齐像素")
	assert_eq(_window.window_rect(), bar)


func test_close_keeps_content_and_footer_edges_synchronized() -> void:
	_window.window_size = Vector2i(228, 214)
	_window.open_window()
	_player().advance(0.15)
	_window.close_window()
	var footer: Control = _window.get_node("Bounds/Footer")
	for sample: int in range(31):
		var content_bottom: float = _content().get_global_rect().end.y
		var footer_top: float = footer.get_global_rect().position.y
		assert_almost_eq(content_bottom, footer_top, 0.001)
		assert_eq(floori(content_bottom), floori(footer_top))
		_player().advance(0.005)


func test_close_clips_pixels_at_the_footer() -> void:
	var viewport := SubViewport.new()
	viewport.size = Vector2i(400, 240)
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child_autofree(viewport)
	var window: Control = WindowScene.instantiate()
	window.window_size = Vector2i(228, 214)
	viewport.add_child(window)
	var body := ColorRect.new()
	body.color = Color.RED
	body.size = Vector2(400, 240)
	viewport.add_child(body)
	window.set_content(body)
	window.open_window()
	var player: AnimationPlayer = window.get_node("AnimationPlayer")
	player.process_mode = Node.PROCESS_MODE_DISABLED
	await RenderingServer.frame_post_draw
	player.process_mode = Node.PROCESS_MODE_DISABLED
	player.advance(0.15)
	window.close_window()
	player.process_mode = Node.PROCESS_MODE_DISABLED
	var footer: ColorRect = window.get_node("Bounds/Footer")
	for sample: int in range(61):
		footer.color = Color.GREEN
		await RenderingServer.frame_post_draw
		var image: Image = viewport.get_texture().get_image()
		body.visible = false
		await RenderingServer.frame_post_draw
		var reference: Image = viewport.get_texture().get_image()
		var row: int = floori(footer.get_global_rect().position.y)
		var found_footer_pixel: bool = false
		for offset: int in range(2):
			var expected: Color = reference.get_pixel(150, row + offset)
			if expected.g - expected.r > 0.05:
				found_footer_pixel = true
				var pixel: Color = image.get_pixel(150, row + offset)
				assert_almost_eq(pixel.g - pixel.r, expected.g - expected.r, 0.01,
					"正文不得覆盖页脚，采样 %d" % sample)
		if footer.is_visible_in_tree():
			assert_true(found_footer_pixel, "必须采集到页脚像素，采样 %d" % sample)
			if window.transition_alpha >= 1.0:
				_assert_outline_not_covered(window, reference, sample)
		body.visible = true
		player.advance(0.0025)


func test_box2_content_stays_inside_border_during_close() -> void:
	var viewport := SubViewport.new()
	viewport.size = Vector2i(400, 240)
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child_autofree(viewport)
	var window: Control = WindowScene.instantiate()
	window.window_size = Vector2i(160, 80)
	window.kind = WindowScript.BoxKind.BOX2
	viewport.add_child(window)
	var body := ColorRect.new()
	body.color = Color.RED
	body.size = Vector2(400, 240)
	viewport.add_child(body)
	window.set_content(body)
	window.open_window()
	var player: AnimationPlayer = window.get_node("AnimationPlayer")
	player.process_mode = Node.PROCESS_MODE_DISABLED
	await RenderingServer.frame_post_draw
	player.process_mode = Node.PROCESS_MODE_DISABLED
	player.advance(0.15)
	window.close_window()
	player.process_mode = Node.PROCESS_MODE_DISABLED
	var frame: Control = window.get_node("Bounds")
	var content: Control = window.get_node("Bounds/Content")
	for sample: int in range(30):
		assert_true(content.clip_contents)
		assert_eq(content.get_global_rect(), frame.get_global_rect().grow(-3.0))
		await RenderingServer.frame_post_draw
		var image: Image = viewport.get_texture().get_image()
		body.visible = false
		await RenderingServer.frame_post_draw
		var reference: Image = viewport.get_texture().get_image()
		var rect: Rect2 = frame.get_global_rect()
		var x: int = floori(rect.position.x + rect.size.x / 2.0)
		for y: int in [floori(rect.position.y) + 1, floori(rect.end.y) - 2]:
			assert_eq(image.get_pixel(x, y), reference.get_pixel(x, y),
				"正文不得覆盖确认框边框，采样 %d" % sample)
		body.visible = true
		player.advance(0.005)


func test_changing_window_kind_preserves_the_content_origin() -> void:
	_window.window_size = BOX2_WINDOW_SIZE
	var frame: Control = _window.get_node("Bounds")
	var content: Control = _window.get_node("Bounds/Content")
	var layout: Control = _window.get_node("Bounds/Content/Layout")
	_window.kind = WindowScript.BoxKind.BOX2
	assert_eq(content.get_global_rect(), frame.get_global_rect().grow(-3.0))
	assert_eq(layout.global_position, frame.global_position)
	assert_eq(layout.size, Vector2(BOX2_WINDOW_SIZE))
	_window.kind = WindowScript.BoxKind.BOX4
	assert_eq(layout.global_position, frame.global_position)
	assert_eq(content.get_global_rect().end.y,
		(_window.get_node("Bounds/Footer") as Control).get_global_rect().position.y)


func _assert_outline_not_covered(window: Control, image: Image, sample: int) -> void:
	# 按像素框的环序检查底边，不把页脚下露出的背景灰色当作边框。
	var outline: PixelBorderScript = window.get_node("Bounds/Outline")
	var bottom: int = roundi(outline.global_position.y) + int(outline.size.y)
	for inset: int in range(outline.border_colors.size()):
		var pixel: Color = image.get_pixel(150, bottom - 1 - inset)
		assert_eq(pixel.to_rgba32(), outline.border_colors[inset].to_rgba32(),
			"页脚不得覆盖底边，采样 %d，环 %d" % [sample, inset])


func test_sine_easing_uses_window_player_on_open_and_close() -> void:
	_window.open_window()
	_player().advance(0.0125)
	var quarter_alpha := 0.5 + 0.5 * (1.0 - cos(PI / 4.0)) / 2.0
	assert_almost_eq(_window.get_node("Bounds").modulate.a, quarter_alpha, 0.001)
	_player().stop()
	_window.open_window()
	_player().advance(0.05)
	var bar: float = (_window.get_node("Bounds") as Control).size.y
	_player().advance(0.0125)
	var quarter: float = (_window.get_node("Bounds") as Control).size.y
	_player().advance(0.0375)
	var expanded: float = (_window.get_node("Bounds") as Control).size.y
	var eased := (1.0 - cos(PI / 4.0)) / 2.0
	assert_almost_eq(quarter, lerpf(bar, expanded, eased), 0.05)
	_window.close_window()
	_player().advance(0.0875)
	assert_almost_eq((_window.get_node("Bounds") as Control).size.y, quarter, 0.01)
	_player().advance(0.05)
	assert_almost_eq(_window.get_node("Bounds").modulate.a, quarter_alpha, 0.001)


func test_repeated_phase_requests_do_not_restart_window_player() -> void:
	_window.present_player_phase(WindowScript.BoxPhase.BAR_FADED)
	_player().advance(0.075)
	var progress := _player().current_animation_position
	_window.present_player_phase(WindowScript.BoxPhase.BAR_FADED)
	assert_almost_eq(_player().current_animation_position, progress, 0.001)
	_window.present_player_phase(WindowScript.BoxPhase.STABLE)
	assert_almost_eq(_player().current_animation_position, progress, 0.001)
	assert_true(_window.is_transitioning(), "稳态请求不应跳过正在播放的开窗动画")
	_player().advance(0.075)
	assert_eq(_window.phase, WindowScript.BoxPhase.STABLE)
	_window.present_player_phase(WindowScript.BoxPhase.CLOSING_BODY)
	_player().advance(0.15)
	assert_eq(_window.phase, WindowScript.BoxPhase.CLOSED)


func test_interior_fill_remains_visible_during_opening() -> void:
	var interior := _window.get_node("Bounds/Interior") as Control
	_window.open_window()
	_player().advance(BAR_PHASE_TIME)
	assert_true(interior.visible, "the interior is clipped rather than hidden")
	_player().advance(BAR_PHASE_TIME)
	assert_true(interior.visible)
	_player().advance(BAR_PHASE_TIME)
	assert_true(interior.visible, "the interior appears after opening")


func test_discard_window_keeps_its_buttons_in_the_clipped_content() -> void:
	var page := _page("res://game/menu/item/item_discard/item_discard.tscn")
	var window := page.get_node("Window") as Control
	window.present_select("要丢弃吗?", 1)
	window.show()
	var frame := page.get_node("Window/WindowFrame/Bounds/Box2") as Control
	var yes := page.get_node("Window/WindowFrame/Bounds/Content/Layout/ConfirmBody/Yes") as Button
	window.open_window()
	window.get_node("WindowFrame/AnimationPlayer").advance(BAR_PHASE_TIME)
	assert_true(frame.is_visible_in_tree(), "the Box2 frame is drawn with the collapsed bar")
	assert_true(yes.is_visible_in_tree(), "the discard buttons remain in the clipped content")
	window.get_node("WindowFrame/AnimationPlayer").advance(BAR_PHASE_TIME)
	assert_true(yes.is_visible_in_tree())
	window.get_node("WindowFrame/AnimationPlayer").advance(BAR_PHASE_TIME)
	assert_true(yes.is_visible_in_tree(), "the discard buttons appear after opening")


func test_save_view_keeps_its_confirm_button_under_the_tracked_content() -> void:
	var page := _page("res://game/field/runtime/save_view/save_view.tscn")
	var window: Control = page.get_node("Window").window
	var content := window.get_node("Bounds/Content") as Control
	var confirm := content.get_node("Layout/ConfirmBody/Confirm") as Button
	assert_true(content.is_ancestor_of(confirm), "the confirm button must ride `Window/Content`")
	page.get_node("Window").open_window()
	window.advance_transition(BAR_PHASE_TIME / 2.0)
	assert_true(content.is_visible_in_tree(), "save content is clipped to the frame")
	var frame: Control = window.get_node("Bounds")
	assert_true(content.clip_contents)
	assert_eq(content.get_global_rect(), frame.get_global_rect().grow(-3.0),
		"提示框的裁剪边界是三层边框的内侧")
	window.advance_transition(BAR_PHASE_TIME / 2.0)
	assert_true(content.is_visible_in_tree())
	window.advance_transition(BAR_PHASE_TIME / 2.0)
	assert_true(content.is_visible_in_tree(), "save view content appears after opening")


func test_box4_title_follows_the_frame() -> void:
	var title := _window.get_node("Bounds/Title") as Control
	_window.open_window()
	assert_true(title.visible, "title remains visible while the frame opens")
	_player().advance(STRIP_PHASE_TIME)
	assert_true(title.visible)
	_player().advance(BAR_PHASE_TIME)
	assert_true(title.visible, "the title appears after opening")


## 原生 `Menu_win_Box2_DrawWindow@0x4ADE8`：条形相位是 16px 高、竖直居中的条，
## 稳态相位画整个窗口；Box2 没有头部、标题与页脚（`Menu_win_Box2_Draw@0x4AD78`）。
func test_box2_draws_a_centered_bar_then_the_full_window() -> void:
	_window.stop_transition()
	_window.kind = WindowScript.BoxKind.BOX2
	_window.window_size = BOX2_WINDOW_SIZE
	_window.open_window()
	await RenderingServer.frame_post_draw
	_player().process_mode = Node.PROCESS_MODE_DISABLED
	var bounds := _window.get_node("Bounds") as Control
	assert_almost_eq(_window.window_rect().size.y, 16.0, 0.1)
	assert_true(_window.get_node("Bounds/Box2").visible, "Box2 draws its own frame")
	assert_false(_window.get_node("Bounds/Header").visible, "Box2 has no header strip")
	assert_false(_window.get_node("Bounds/Title").visible, "Box2 has no title")
	_player().advance(0.15)
	await RenderingServer.frame_post_draw
	assert_eq(_window.window_rect().size, Vector2(BOX2_WINDOW_SIZE))
	assert_eq(bounds.size, Vector2(BOX2_WINDOW_SIZE), "the native container lays out the steady window")


func test_stop_transition_restores_the_steady_frame() -> void:
	_window.open_window()
	_player().advance(BAR_PHASE_TIME)
	_window.stop_transition()
	assert_false(_window.is_transitioning(), "stopping leaves no animation running")
	assert_eq(_window.phase, WindowScript.BoxPhase.STABLE, "stopping snaps back to the steady phase")
	assert_true(_content().visible, "the content is visible again at the steady phase")


func _page(path: String) -> Control:
	var holder := Control.new()
	add_child_autofree(holder)
	var page := (load(path) as PackedScene).instantiate() as Control
	holder.add_child(page)
	page.show()
	return page


func _content() -> Control:
	return _window.get_node("Bounds/Content")


func _player() -> AnimationPlayer:
	return _window.get_node("AnimationPlayer")


## 开窗方在 `show()` 之前抓好的完整一帧可以直接作为背景快照，避免即时抓帧抓到空帧。
func test_screen_shade_accepts_supplied_snapshot() -> void:
	var shade: Control = ShadeScene.instantiate()
	add_child_autofree(shade)
	var image := Image.create(4, 4, false, Image.FORMAT_RGBA8)
	image.fill(Color.RED)
	shade.set_snapshot(image)
	assert_true(shade.snapshot() != null and shade.snapshot().get_size() == Vector2(4, 4),
		"调用方抓的帧被原样用作快照")
func test_window_registration_tracks_visible_windows() -> void:
	_window.show()
	_window.open_window()
	assert_true(WindowScript.any_open(), "窗口打开时登记")
	_window.hide()
	assert_false(WindowScript.any_open(), "窗口隐藏后注销")


func test_hiding_the_parent_unregisters_the_window() -> void:
	var holder := Control.new()
	add_child_autofree(holder)
	var window: Control = WindowScene.instantiate()
	holder.add_child(window)
	window.show()
	window.open_window()
	assert_true(WindowScript.any_open(), "窗口打开时登记")
	holder.hide()
	assert_false(WindowScript.any_open(), "父节点隐藏后窗口退出窗口栈")
