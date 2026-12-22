extends "res://tests/unit/gut_case.gd"

## 窗口／确认框管理器：一次只有一个窗口、一个确认框，背景层永远只有一层且压在栈底那一扇下面。
## 原生依据：`Menu_win_Box4_DrawWindow`（窗口）与 `Menu_win_Box2_DrawWindow`（确认框）各一扇，
## `Field_Basic_Capture` 的模糊背景在整个窗层会话里只有一张（`Map_Copy` 复用）。
## 登记由窗口自己完成（`WindowTransition` 按可见性／相位同步），宿主与用例都不调登记接口。

const WindowScene = preload("res://engine/ui/window_transition/window_transition.tscn")
const WindowScript = preload("res://engine/ui/window_transition/window_transition.gd")
const Manager = preload("res://engine/ui/window_manager/ui_window_manager.gd")
const PrimeViewScene = preload("res://game/prime/startup/prime_view/prime_view.tscn")
const RuntimeConstants = preload("res://game/prime/data/runtime_constants/runtime_constants.gd")
const PrimeSettingsStore = preload("res://game/prime/settings/prime_settings_store/prime_settings_store.gd")
const TouchScene = preload("res://game/field/runtime/touch_controls/touch_controls.tscn")
const BattleView = preload("res://game/battle/presentation/battle_view/battle_view.gd")

var _host: Control
var _first: Control
var _second: Control


func before_each() -> void:
	super()
	_host = Control.new()
	_host.size = Vector2(400, 240)
	add_child_autofree(_host)
	# 铺一块亮底图，方便区分捕获内容与窗层。
	var backdrop := ColorRect.new()
	backdrop.color = Color.WHITE
	backdrop.size = Vector2(400, 240)
	backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_host.add_child(backdrop)
	backdrop.global_position = Vector2.ZERO
	_first = _window()
	_second = _window()


## 裸实例化的窗默认可见，进树前先收起，避免准备节点时就开启抓帧会话。
func _window() -> Control:
	var window: Control = WindowScene.instantiate()
	window.hide()
	_host.add_child(window)
	return window


func _open(window: Control) -> void:
	window.show()
	window.open_window()


## 背景层是窗口的兄弟、排在窗口紧前面：同父节点、同 z_index ⇒ 压住场景但不盖窗口。
func test_shade_sits_directly_beneath_the_open_window() -> void:
	_open(_first)
	await get_tree().process_frame
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	await get_tree().process_frame
	var shade: Control = UiWindows.shade()
	assert_not_null(shade, "开窗后建出唯一一层背景")
	assert_eq(shade.get_parent(), _host, "背景层挂到窗层所在的宿主")
	assert_eq(shade.get_index() + 1, _first.get_index(), "背景层排在窗层紧前面")
	assert_true(shade.is_visible_in_tree(), "有窗层时背景层可见")


func test_switching_window_hosts_creates_shade_in_new_host() -> void:
	_open(_first)
	await get_tree().process_frame
	await get_tree().process_frame
	var old_shade: Control = UiWindows.shade()
	var other := Control.new()
	_host.add_child(other)
	var window: Control = WindowScene.instantiate()
	window.hide()
	other.add_child(window)
	_open(window)
	_first.hide()
	await get_tree().process_frame
	await get_tree().process_frame
	var shade: Control = UiWindows.shade()
	assert_ne(shade, old_shade, "更换宿主时新建背景，不移动旧节点")
	assert_eq(shade.get_parent(), other)
	assert_eq(shade.get_index() + 1, window.get_index())


## 抓帧和重开都不应改变窗层本身的绘制状态。
func test_the_open_window_remains_visible_during_capture() -> void:
	_open(_first)
	assert_eq(_first.modulate.a, 1.0, "抓帧开始时窗层仍可见")
	await get_tree().process_frame
	await get_tree().process_frame
	assert_eq(_first.modulate.a, 1.0, "抓帧后窗层仍不透明")
	_first.hide()
	await get_tree().process_frame
	_open(_first)
	await get_tree().process_frame
	await get_tree().process_frame
	assert_eq(_first.modulate.a, 1.0, "同一扇窗关了再开仍要能看见")


func test_capture_excludes_windows_and_overlay_canvases() -> void:
	# 需要捕获本例的场景，先让上一个用例的背景复用期结束。
	for _frame in Manager.SESSION_GRACE_FRAMES + 1:
		await get_tree().process_frame
	assert_null(UiWindows.background())
	var effect := ColorRect.new()
	effect.color = Color.BLUE
	effect.position = Vector2(8, 8)
	effect.size = Vector2(16, 16)
	_host.add_child(effect)
	var window_ink := ColorRect.new()
	window_ink.color = Color.RED
	window_ink.position = Vector2(40, 8)
	window_ink.size = Vector2(16, 16)
	_first.add_child(window_ink)
	var overlay := CanvasLayer.new()
	overlay.layer = 1
	_host.add_child(overlay)
	var overlay_ink := ColorRect.new()
	overlay_ink.color = Color.GREEN
	overlay_ink.position = Vector2(72, 8)
	overlay_ink.size = Vector2(16, 16)
	overlay.add_child(overlay_ink)
	_open(_first)
	assert_eq(_first.modulate.a, 1.0)
	await get_tree().process_frame
	await get_tree().process_frame
	var frozen: Image = UiWindows.background()
	assert_not_null(frozen)
	assert_gt(frozen.get_pixel(16, 16).b, 0.9, "场景特效进入快照")
	assert_gt(frozen.get_pixel(48, 16).g, 0.9, "窗层不进入快照")
	assert_gt(frozen.get_pixel(80, 16).r, 0.9, "独立交互画布不进入快照")


func test_capture_excludes_real_touch_controls() -> void:
	(_host.get_child(0) as ColorRect).color = Color(0.1, 0.2, 0.3)
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var base: Image = get_viewport().get_texture().get_image()
	var controls: Node2D = TouchScene.instantiate()
	_host.add_child(controls)
	controls.present(BattleView.TouchStyle.SELECT, 0)
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var overlay: Image = get_viewport().get_texture().get_image()
	var area := Rect2i(320, 100, 80, 110)
	assert_gt(_image_difference(base, overlay, area), 20, "真实操作按钮必须绘制")
	_open(_first)
	await get_tree().process_frame
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	await get_tree().process_frame
	var frozen: Image = UiWindows.background()
	assert_not_null(frozen)
	assert_gt(_excluded_overlay_pixels(base, overlay, frozen, area), 20,
		"操作按钮绘制区域中的快照像素保留背景")
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var opened: Image = get_viewport().get_texture().get_image()
	var above_shade := 0
	for y in range(area.position.y, area.end.y):
		for x in range(area.position.x, area.end.x):
			var b := base.get_pixel(x, y)
			var o := overlay.get_pixel(x, y)
			var top := opened.get_pixel(x, y)
			if o.r > b.r + 0.1 and top.r > o.r * 0.5 + 0.05:
				above_shade += 1
	assert_gt(above_shade, 20,
		"开窗后操作按钮仍显示在遮罩上方")


## 同宿主 Box4 切换须等旧窗完整收拢，新窗才开始展开。
func test_a_second_window_replaces_the_first() -> void:
	_open(_first)
	_first.advance_transition(1.0)
	var events: Array[String] = []
	_first.transition_finished.connect(func(opened: bool) -> void:
		if not opened:
			events.append("closed"))
	_second.phase_changed.connect(func(value: int) -> void:
		if value > 0 and not events.has("opening"):
			events.append("opening"))
	_open(_second)
	assert_true(_first.visible, "旧窗口保持可见并开始收拢")
	assert_false(_second.visible, "收拢期间新窗口不可见")
	_first.advance_transition(0.075)
	assert_true(_first.phase < 0, "旧窗口处于收拢中间相位")
	assert_false(_second.visible, "中间帧不能提前开新窗口")
	_first.advance_transition(1.0)
	assert_eq(events, ["closed"], "旧窗口完成关闭前不能开始新窗口")
	await get_tree().process_frame
	assert_eq(events, ["closed", "opening"])
	assert_true(_second.visible, "旧窗口关闭后新窗口接管")
	assert_eq(UiWindows.top(Manager.Kind.WINDOW), _second, "窗口槽只剩新的这一扇")


func test_window_waits_for_opening_and_cancelled_request_stays_closed() -> void:
	_open(_first)
	_open(_second)
	assert_false(_second.visible)
	_second.close_window()
	_first.advance_transition(1.0)
	await get_tree().process_frame
	assert_false(_second.visible, "已取消的等待窗不能重开")
	assert_eq(_first.phase, WindowScript.BoxPhase.STABLE, "取消等待不打断正在展开的旧窗")


func test_freed_waiting_window_does_not_block_the_next() -> void:
	var third := _window()
	_open(_first)
	_first.advance_transition(1.0)
	_open(_second)
	_open(third)
	_second.queue_free()
	await get_tree().process_frame
	_first.advance_transition(1.0)
	await get_tree().process_frame
	assert_true(third.visible)
	assert_true(third.is_transitioning())


func test_cancel_during_close_reopens_the_original_window() -> void:
	_open(_first)
	_first.advance_transition(1.0)
	_open(_second)
	_first.advance_transition(0.075)
	_second.close_window()
	_first.advance_transition(1.0)
	await get_tree().process_frame
	assert_false(_second.visible)
	assert_true(_first.visible)
	assert_true(_first.is_transitioning(), "取消切换后旧窗口从头展开")


func test_repeated_open_does_not_interrupt_the_closing_window() -> void:
	_open(_first)
	_first.advance_transition(1.0)
	_open(_second)
	_first.advance_transition(0.075)
	var phase: int = _first.phase
	_first.open_window()
	assert_eq(_first.phase, phase)
	assert_false(_second.visible)
	_first.advance_transition(1.0)
	await get_tree().process_frame
	assert_true(_second.visible)


func test_hidden_window_releases_the_waiting_request() -> void:
	_open(_first)
	_first.advance_transition(1.0)
	_open(_second)
	_first.hide()
	await get_tree().process_frame
	assert_true(_second.visible)
	assert_true(_second.is_transitioning())


## Box2 确认框占的是另一个槽：它叠在窗口上，窗口不出栈，背景层仍在窗口下面。
func test_a_dialog_stacks_on_the_window() -> void:
	_open(_first)
	_second.kind = WindowScript.BoxKind.BOX2
	_open(_second)
	await get_tree().process_frame
	assert_true(_first.visible, "确认框不顶掉窗口")
	assert_eq(UiWindows.top(Manager.Kind.DIALOG), _second, "确认框占确认框的槽")
	await get_tree().process_frame
	var shade: Control = UiWindows.shade()
	assert_eq(shade.get_index() + 1, _first.get_index(), "背景层仍压在最底层窗层下面")


func test_dialogs_wait_for_the_previous_close_signal() -> void:
	_first.kind = WindowScript.BoxKind.BOX2
	_second.kind = WindowScript.BoxKind.BOX2
	var closed: Array[bool] = []
	_first.transition_finished.connect(func(opened: bool) -> void:
		if not opened:
			closed.append(true))
	_open(_first)
	_first.advance_transition(1.0)
	_open(_second)
	assert_true(_first.is_transitioning(), "旧提示先收窗")
	assert_false(_second.visible, "旧提示收窗期间新提示不可见")
	assert_true(_second.is_transitioning(), "等待中的提示不接收输入")
	_first.advance_transition(0.075)
	assert_lt(_first.phase, 0, "旧确认框正在收拢")
	assert_false(_second.visible, "确认框收拢中途不能提前开新窗")
	_first.advance_transition(1.0)
	assert_eq(closed, [true], "先发出旧提示的收窗完成信号")
	await get_tree().process_frame
	assert_true(_second.visible)
	assert_true(_second.is_transitioning(), "新提示完整播放开窗动画")


func test_dialogs_with_different_hosts_share_the_same_sequence() -> void:
	var other := Control.new()
	add_child_autofree(other)
	_second.reparent(other)
	_first.kind = WindowScript.BoxKind.BOX2
	_second.kind = WindowScript.BoxKind.BOX2
	_open(_first)
	_first.advance_transition(1.0)
	_open(_second)
	_first.advance_transition(0.075)
	assert_false(_second.visible)
	_first.advance_transition(1.0)
	await get_tree().process_frame
	assert_true(_second.visible)
	assert_true(_second.is_transitioning())


func test_dialog_wait_and_cancel_during_open() -> void:
	_first.kind = WindowScript.BoxKind.BOX2
	_second.kind = WindowScript.BoxKind.BOX2
	var third := _window()
	third.kind = WindowScript.BoxKind.BOX2
	_open(_first)
	_open(_second)
	_open(third)
	third.close_window()
	_first.advance_transition(1.0)
	assert_true(_first.is_transitioning(), "第一扇展开完成后才开始收拢")
	assert_false(_second.visible)
	_first.advance_transition(1.0)
	await get_tree().process_frame
	assert_true(_second.visible)
	_second.advance_transition(1.0)
	assert_false(third.visible, "取消的等待窗不能在之后重开")


func test_freed_waiting_dialog_does_not_block_the_next() -> void:
	_first.kind = WindowScript.BoxKind.BOX2
	_second.kind = WindowScript.BoxKind.BOX2
	var third := _window()
	third.kind = WindowScript.BoxKind.BOX2
	_open(_first)
	_first.advance_transition(1.0)
	_open(_second)
	_open(third)
	_second.queue_free()
	await get_tree().process_frame
	_first.advance_transition(1.0)
	await get_tree().process_frame
	assert_true(third.visible)
	assert_true(third.is_transitioning())


func test_stopping_a_waiting_dialog_cancels_its_slot_request() -> void:
	_first.kind = WindowScript.BoxKind.BOX2
	_second.kind = WindowScript.BoxKind.BOX2
	_open(_first)
	_first.advance_transition(1.0)
	_open(_second)
	_second.stop_transition()
	_second.hide()
	_first.advance_transition(1.0)
	await get_tree().process_frame
	assert_false(_second.visible)
	assert_false(_second.is_transitioning())


## 窗层会话开始时定格一整帧（原生 `Field_Basic_Capture` → `MapRes.map_scratch_image`）：
## 同一会话里的子窗复用这一张，背景层画定格帧而不是实时采样屏幕。
func test_the_session_freezes_one_frame_for_nested_windows() -> void:
	_open(_first)
	await get_tree().process_frame
	await get_tree().process_frame
	var frozen: Image = UiWindows.background()
	assert_not_null(frozen, "开窗后抓一张定格帧")
	assert_not_null(UiWindows.shade().snapshot(), "背景层改用定格帧")
	_second.kind = WindowScript.BoxKind.BOX2
	_open(_second)
	await get_tree().process_frame
	assert_eq(UiWindows.background(), frozen, "确认框复用同一张定格帧")


func test_window_can_reuse_previous_capture_without_recapturing() -> void:
	for _frame in Manager.SESSION_GRACE_FRAMES + 1:
		await get_tree().process_frame
	var previous := Image.create(400, 240, false, Image.FORMAT_RGBA8)
	previous.fill(Color.RED)
	UiWindows.set_background(previous)
	_first.reuse_previous_background = true
	_first.show()
	await get_tree().process_frame
	await get_tree().process_frame
	assert_same(UiWindows.background(), previous, "演出窗口复用原快照")
	assert_same(UiWindows.last_background(), previous, "演出不能覆盖下一个演出的快照")


## 定格帧必须是窗层下面的原画面：抓帧那一帧背景层自己不能画进去，否则快照已经压暗过一次，
## 背景层再画这张快照时又压一次，场景只剩四分之一亮度——看起来就是「不透明黑」。
func test_the_frozen_frame_is_captured_without_the_shade() -> void:
	_open(_first)
	await get_tree().process_frame
	await get_tree().process_frame
	var frozen: Image = UiWindows.background()
	assert_not_null(frozen, "开窗后抓一张定格帧")
	var center: Vector2i = Vector2i(UiWindows.shade().get_global_rect().get_center())
	center = center.clamp(Vector2i.ZERO, frozen.get_size() - Vector2i.ONE)
	assert_gt(frozen.get_pixelv(center).r, 0.9, "快照是原画面，没有先被背景层压暗")


func test_capture_waits_for_the_frame_with_the_hud_hidden() -> void:
	for _frame in Manager.SESSION_GRACE_FRAMES + 1:
		await get_tree().process_frame
	var hud := ColorRect.new()
	hud.color = Color.RED
	hud.size = _host.size
	hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_host.add_child(hud)
	hud.global_position = Vector2.ZERO
	await RenderingServer.frame_post_draw
	var previous_frame := get_viewport().get_texture().get_image()
	assert_lt(previous_frame.get_pixelv(previous_frame.get_size() / 2).g, 0.1, "开窗前 HUD 已画入视口")
	_open(_first)
	# 宿主在下一帧逻辑更新时才收起 HUD；process_frame 发出时视口里仍是上一帧的红色。
	get_tree().process_frame.connect(hud.hide, CONNECT_ONE_SHOT)
	await get_tree().process_frame
	await get_tree().process_frame
	var frozen: Image = UiWindows.background()
	assert_not_null(frozen, "HUD 收起后抓到背景")
	if frozen != null:
		assert_gt(frozen.get_pixelv(frozen.get_size() / 2).g, 0.9, "背景不能包含上一帧的红色 HUD")
	assert_eq(_first.modulate.a, 1.0, "背景绘制完成后恢复窗口")


## 换页（前一扇收起、后一扇入栈）不能重新抓帧、也不能在中间收掉背景层：栈空只是一瞬间，
## 沿用同一张定格帧，窗层也不会被「抓帧时藏一帧」。
func test_switching_windows_keeps_the_same_frozen_frame() -> void:
	_open(_first)
	await get_tree().process_frame
	await get_tree().process_frame
	var frozen: Image = UiWindows.background()
	assert_not_null(frozen, "第一扇窗抓到定格帧")
	_first.hide()
	_open(_second)
	await get_tree().process_frame
	await get_tree().process_frame
	assert_eq(UiWindows.background(), frozen, "换页沿用同一张定格帧，不重新抓帧")
	assert_eq(_second.modulate.a, 1.0, "换页这一帧窗层不能被抓帧藏起来")
	assert_true(UiWindows.shade().is_visible_in_tree(), "背景层没有中断")


## 全黑也可能是场景特效的有效结果，不能按亮度丢弃。
func test_a_black_frame_is_preserved() -> void:
	_open(_first)
	await get_tree().process_frame
	await get_tree().process_frame
	var black := Image.create_empty(400, 240, false, Image.FORMAT_RGBA8)
	black.fill(Color(0, 0, 0, 1))
	UiWindows.set_background(black)
	assert_eq(UiWindows.background(), black)
	assert_not_null(UiWindows.shade().snapshot())


## `keep_previous` 的旧窗只收起不出栈：本窗关掉后再露出来（菜单收 Frame 开二级窗那一类）。
func test_kept_window_returns_when_the_new_one_closes() -> void:
	_open(_first)
	_first.advance_transition(1.0)
	_second.keep_previous = true
	_open(_second)
	_first.advance_transition(1.0)
	await get_tree().process_frame
	assert_false(_first.visible, "被保留的旧窗完成收拢")
	_second.advance_transition(1.0)
	_second.close_window()
	_second.advance_transition(0.075)
	assert_false(_first.visible, "新窗未关完时旧窗不能恢复")
	_second.advance_transition(1.0)
	assert_true(_first.visible, "新窗关闭完成后旧窗重新展开")
	assert_true(_first.is_transitioning())
	assert_eq(UiWindows.top(Manager.Kind.WINDOW), _first, "栈顶回到旧窗")


## 最后一扇窗层收起时背景层跟着收起，冻结判据同时变假。
func test_shade_leaves_with_the_last_window() -> void:
	_open(_first)
	await get_tree().process_frame
	await get_tree().process_frame
	var shade: Control = UiWindows.shade()
	assert_true(UiWindows.any_open(), "有窗层时野外要停住推进")
	assert_true(shade.is_visible_in_tree(), "有窗层时背景层可见")
	_first.hide()
	await get_tree().process_frame
	assert_false(UiWindows.any_open(), "窗层收起后恢复推进")
	for _frame in Manager.SESSION_GRACE_FRAMES + 2:
		await get_tree().process_frame
	assert_false(shade.is_visible_in_tree(), "宽限期过完背景层跟着收起")


## 主菜单的环境设定等子页里的窗框（`settings_view` 自己、其它页的 `Frame`）是 `WindowTransition`，
## 它们按自己的可见性与相位入栈；宿主 `PrimeView` 不再替它们登记。
func test_prime_pages_take_the_window_slot() -> void:
	var view: Node2D = PrimeViewScene.instantiate()
	var host := Control.new()
	host.size = Vector2(400, 240)
	add_child_autofree(host)
	host.add_child(view)
	var settings: Control = view.get_node("Settings")
	settings.configure(AssetCatalog)
	var window: Control = settings.get_node("Window")
	var settings_values: Dictionary = PrimeSettingsStore.DEFAULTS.duplicate(true)
	view.present({"scene": RuntimeConstants.SETTINGS, "window_state": 2,
		"settings": settings_values})
	await get_tree().process_frame
	assert_eq(UiWindows.top(Manager.Kind.WINDOW), window, "环境设定窗占窗口槽")
	await get_tree().process_frame
	var shade: Control = UiWindows.shade()
	assert_eq(shade.get_parent(), settings, "背景层挂在窗层所在的宿主（环境设定页）")
	assert_eq(shade.get_index() + 1, window.get_index(), "背景层排在环境设定窗前面")
	view.present({"scene": RuntimeConstants.TITLE, "window_state": 0,
		"menu_open": true, "frame": 0})
	await get_tree().process_frame
	assert_false(UiWindows.any_open(), "回标题页就出栈")
	assert_eq(UiWindows.top(Manager.Kind.WINDOW), null)
