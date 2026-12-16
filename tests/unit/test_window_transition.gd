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
## Box2 用例用的窗口尺寸：只为验证条形相位只改高、稳态相位恢复它。
const BOX2_WINDOW_SIZE := Vector2i(200, 100)

var _window: Control


func before_each() -> void:
	super()
	_window = WindowScene.instantiate()
	add_child_autofree(_window)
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
	var header: Control = outline.get_parent().find_child("Header", false, false)
	assert_lt(outline.get_index(), header.get_index(), "窗框先绘制，标题层留在其上")
	var edge: Control = _window.find_child("Edge", true, false)
	assert_eq(edge.get_script(), PixelBorderScript)
	assert_eq(edge.get("border_color"), Color(0.72549, 0.72549, 0.72549, 1))
	assert_false(edge.get("inset_corners"), "内容边框四角不内缩")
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
	assert_true(_content().visible, "content participates in the opening animation")
	assert_true(_content().clip_contents, "content is clipped to the current frame")
	assert_eq(_content().get_rect(), _window.window_rect())
	_player().advance(STRIP_PHASE_TIME)
	assert_true(_content().visible)
	assert_eq(_content().get_rect(), _window.window_rect())
	_player().advance(BAR_PHASE_TIME)
	assert_true(_content().visible)


func test_content_script_runs_in_editor() -> void:
	assert_true(_content().get_script().is_tool(),
		"窗口动画在编辑器中执行时，内容裁剪脚本也必须运行")


func test_common_footer_slots_track_window_bounds() -> void:
	_window.window_size = Vector2i(228, 208)
	for slot in [WindowScript.FooterSlot.LEFT, WindowScript.FooterSlot.MIDDLE, WindowScript.FooterSlot.RIGHT]:
		assert_true(_window.configure_footer(AssetCatalog, slot, Footer.Glyph.OK))
		_window.set_footer_visible(slot, true)
	_window.open_window()
	_player().advance(0.075)
	var frame: Rect2 = _window.window_rect()
	assert_eq(_window.footer_rect(WindowScript.FooterSlot.LEFT).position.x, int(frame.position.x) + 4)
	assert_almost_eq(_window.footer_rect(WindowScript.FooterSlot.MIDDLE).get_center().x,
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
	var clip: Control = _window.get_node("Content/BodyClip")
	var original_size := body.size
	_window.open_window()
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
	assert_eq(_window.phase, WindowScript.BoxPhase.BAR_FADED, "淡入不改变离散窗口相位")


func test_window_geometry_interpolates_without_changing_phase() -> void:
	_window.open_window()
	_player().advance(0.05)
	var bounds := _window.get_node("Bounds") as Control
	var bar_height := bounds.size.y
	_player().advance(0.025)
	var middle_height := bounds.size.y
	assert_eq(_window.phase, WindowScript.BoxPhase.BAR)
	assert_true(_content().visible)
	_player().advance(0.025)
	assert_almost_eq(middle_height, (bar_height + bounds.size.y) / 2.0, 0.01)
	assert_true(_content().visible)
	_window.close_window()
	var expanded_height := bounds.size.y
	_player().advance(0.025)
	var closing_height := bounds.size.y
	_player().advance(0.025)
	assert_almost_eq(closing_height, (expanded_height + bounds.size.y) / 2.0, 0.01)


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
		frames.append({"position": bounds.position, "size": bounds.size, "alpha": bounds.modulate.a})
	_window.close_window()
	for sample in range(7):
		if sample > 0:
			_player().advance(0.025)
		var expected: Dictionary = frames[6 - sample]
		assert_true(bounds.position.distance_to(expected.position) < 0.01)
		assert_true(bounds.size.distance_to(expected.size) < 0.01)
		assert_almost_eq(bounds.modulate.a, float(expected.alpha), 0.001)


func test_sine_easing_uses_window_player_on_open_and_close() -> void:
	_window.open_window()
	_player().advance(0.0125)
	var quarter_alpha := 0.5 + 0.5 * (1.0 - cos(PI / 4.0)) / 2.0
	assert_almost_eq(_window.get_node("Bounds").modulate.a, quarter_alpha, 0.001)
	_player().stop()
	_window.open_window()
	_player().advance(0.05)
	var bar: Rect2 = _window.window_rect()
	_player().advance(0.0125)
	var quarter: Rect2 = _window.window_rect()
	_player().advance(0.0375)
	var expanded: Rect2 = _window.window_rect()
	var eased := (1.0 - cos(PI / 4.0)) / 2.0
	assert_almost_eq(quarter.size.y, lerpf(bar.size.y, expanded.size.y, eased), 0.01)
	_window.close_window()
	_player().advance(0.0875)
	assert_almost_eq(_window.window_rect().size.y, quarter.size.y, 0.01)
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
	var yes := page.get_node("Window/ContentClip/ConfirmBody/Yes") as Button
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
	var content := page.get_node("Window/Window/Content") as Control
	var confirm := page.get_node("Window/Window/Content/Body/Confirm") as Button
	assert_true(content.is_ancestor_of(confirm), "the confirm button must ride `Window/Content`")
	page.get_node("Window").open_window()
	page.get_node("Window/Window/AnimationPlayer").advance(BAR_PHASE_TIME / 2.0)
	assert_true(content.is_visible_in_tree(), "save content is clipped to the frame")
	var frame: Control = page.get_node("Window/Window/Bounds")
	assert_eq(content.clip_children, CanvasItem.CLIP_CHILDREN_ONLY)
	assert_eq(content.clip_inset, 3.0, "提示框的裁剪边界是三层边框的内侧")
	assert_eq(content.get_rect(), frame.get_rect())
	page.get_node("Window/Window/AnimationPlayer").advance(BAR_PHASE_TIME / 2.0)
	assert_true(content.is_visible_in_tree())
	page.get_node("Window/Window/AnimationPlayer").advance(BAR_PHASE_TIME / 2.0)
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
	_window.phase = WindowScript.BoxPhase.BAR
	var bounds := _window.get_node("Bounds") as Control
	assert_eq(bounds.size.y, 16.0, "the Box2 bar is 16px high")
	assert_eq(bounds.position.y, 112.0, "the Box2 bar is centered in 240px")
	assert_true(_window.get_node("Bounds/Box2").visible, "Box2 draws its own frame")
	assert_false(_window.get_node("Bounds/Header").visible, "Box2 has no header strip")
	assert_false(_window.get_node("Bounds/Title").visible, "Box2 has no title")
	_window.phase = WindowScript.BoxPhase.STABLE
	assert_eq(bounds.size, Vector2(BOX2_WINDOW_SIZE), "the steady phase restores the window")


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
	return _window.get_node("Content")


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
