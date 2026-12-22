@tool
extends "res://engine/ui/window_manager/window_layer.gd"
## 窗口开合动画的播放与状态恢复。
##
## 根控件保持稳态窗框尺寸；Box4 和 Box2 都用一条相位轨道在原生矩形间插值。
## `Content` 按内框下沿裁切，`Layout` 保持稳态尺寸，避免正文随动画重新排版。
## `Outline` 在页脚之后绘制，避免浮点高度取整时页脚覆盖内框底边。
## 条形高度 Box4 为 22、Box2 为 16，展开到稳态前各向外过冲 6 像素。
## 贝塞尔轨道近似此前的对称正弦缓动，230 像素高度变化的误差小于 0.05 像素。
## 开窗先应用首相位，等请求所在帧绘制结束再启用播放器；同步装载页面的耗时不计入开窗。
## AnimationPlayer 仍是唯一时钟，宿主无需为图鉴或调试页单独延迟、计时或重播。
##
## `Bounds/Interior` 给「要在整个 `Bounds` 上铺满、但只在窗口展开后才该出现」的页内底板用：
## 原生这段是 `Menu_win_Box4_Draw` 条形阶段不画的那块正文填充。窗框（`Bounds/Outline`）与
## 替换整窗底板的 Box2 页留在 `Bounds` 上不随相位收起，因为原生 `Menu_win_Box2_Draw`／
## `Menu_win_Box4_Draw` 每帧都画边框。

signal transition_finished(opened: bool)
signal phase_changed(value: int)
signal footer_input(slot: int, event: InputEvent)
signal footer_pressed(slot: int)
signal footer_released

const WindowGeometry = preload("res://engine/ui/window_transition/window_geometry.gd")
const WindowFooter = preload("res://engine/ui/window_footer/window_footer.gd")
const DEFAULT_WINDOW_SIZE := Vector2i(228, 240)

## 窗框种类：原生 `Menu_win_Box4_DrawWindow@0x4F82C`（带头部白条／标题／页脚，正文窗）与
## `Menu_win_Box2_DrawWindow@0x4ADE8`（带填充的确认框，无头部、无标题、无页脚）。
enum BoxKind {
	BOX4,
	BOX2,
}

enum FooterSlot { LEFT, RIGHT, MIDDLE }

## 页面选择要提供的按键，Box4 在相位 4 才绘制并注册热区。
var _footer_requested: Array[bool] = [false, false, false]
var _footer_handler: Callable
var _footer_catalog: Object
var _footer_glyphs: Array[int] = [-1, -1, -1]

## 开合相位。原生 `Menu_win_Box4_DrawWindow@0x4F82C` 与 `Menu_win_Box2_DrawWindow@0x4ADE8`
## 的 `n4`（`*a5`）取值与掩码完全一致：`n4 & 0x33`（相位 1／2／-2／-3）只画条形，
## `n4 & 0x44`（相位 3／-1）画 `y-6`、`height+12` 的条文，`n4 & 0x80`（相位 4）画稳态全窗；
## 相位 1 与 -3 先 `JC_grpSetMODE(GRP_MODE_ALPHA, 128)`。|相位| > 3 起不再绘制。
enum BoxPhase {
	HIDDEN = 0,
	BAR_FADED = 1,
	BAR = 2,
	BODY = 3,
	STABLE = 4,
	CLOSING_BODY = -1,
	CLOSING_BAR = -2,
	CLOSING_FADED = -3,
	CLOSED = -4,
}

## 页脚白条颜色：Box2 没有页脚（`Menu_win_Box2_Draw` 只画三层描边与填充），页脚设透明而
## 不是隐藏，因为 `Bounds/Footer:visible` 挂在开合轨道上。
const BOX2_FOOTER_COLOR := Color.TRANSPARENT
## 保持 Box2 正文既有的裁剪边界，不随外框样式变化。
const BOX2_BORDER_WIDTH := 3.0
## Box4 的头部／正文内框构件。有些页在场景里主动把它们关掉（`inn`／`warp_confirm`／
## `guild_challenge` 与 `mastery_view` 的确认窗自带内框，所以藏起 `Header`／`Title`／
## `Body` 的 `Edge`／`Background`／`Left`／`Right`），所以切到 Box2 再切回来时按场景声明恢复，
## 不一律点亮。
const BOX4_CHROME_NODES := [
	"Bounds/Outline", "Bounds/Header",
	"Bounds/Body/Edge", "Bounds/Body/Background", "Bounds/Body/Left", "Bounds/Body/Right",
]

@export var kind: BoxKind = BoxKind.BOX4:
	set(value):
		kind = value
		if is_node_ready():
			_sync_footer_keys()
			_apply_geometry()
## 头部白条高度（原生 `Menu_win_Box4_Draw(..., widtha, height)` 的 height；世界地图是 12）。
@export var header_height := 16:
	set(value):
		header_height = value
		if is_node_ready():
			_apply_geometry()
## 两侧白边宽度（`Menu_win_Box4_Draw` 的第一个参数；资料／说明／世界地图窗是 12）。
@export var side_width := 1:
	set(value):
		side_width = value
		if is_node_ready():
			_apply_geometry()
## 窗口正文尺寸；`Vector2i.ZERO` 使用通用窗口默认尺寸。
@export var window_size := Vector2i.ZERO:
	set(value):
		window_size = value
		if is_node_ready():
			_normal_rect = _base_rect()
			_apply_frame()
			_apply_geometry()
@export var phase := BoxPhase.STABLE:
	set(value):
		phase = value
		if is_node_ready():
			_sync_footer_keys()
			_apply_geometry()
			phase_changed.emit(value)
			_sync_membership()
## 正文挂载时是否按窗口局部坐标保留原始位置；关闭时保留页面设计坐标。
@export var content_follows_window := false:
	set(value):
		content_follows_window = value
## 允许仅靠显隐／相位展示的页面登记；显式开窗的组合场景可关闭。
@export var implicit_open := true
## 某些原生演出重放上一张抓帧，而不是重新抓取当前画面。
@export var reuse_previous_background := false
## 开合动画播放倍率；默认保持原生逐相位时长，页面可按表现需求单独调整。
@export_range(0.1, 10.0, 0.1) var transition_speed := 1.0

var transition_alpha := 1.0:
	set(value):
		transition_alpha = value
		if is_node_ready():
			var alpha := _sine_alpha(value)
			var chrome_alpha := 1.0
			if _player_apply_alpha:
				chrome_alpha = alpha
			set_chrome_alpha(chrome_alpha)
			if _alpha_owner != null:
				_alpha_owner.modulate.a = alpha

## 奇数窗高的局部中心偏离屏幕中心半像素。条形按屏幕居中，开合共用一条连续相位轨道，
## Box2 和奇数高度的 Box4 分别对齐上下边缘，避免描边与裁剪区错开。
## 偶数高度的 Box4 中心已对齐，保留连续缓动。
var geometry_phase := float(BoxPhase.STABLE):
	set(value):
		geometry_phase = value
		if not is_node_ready():
			return
		var body := _phase_rect(BoxPhase.BODY)
		var start := _phase_rect(BoxPhase.BAR)
		var target := body
		var weight := value - BoxPhase.BAR
		if value > BoxPhase.BODY:
			start = body
			target = _normal_rect
			weight = value - BoxPhase.BODY
		$Bounds.anchor_top = 0.0
		$Bounds.anchor_bottom = 0.0
		var top := lerpf(start.position.y, target.position.y, weight)
		var bottom := lerpf(start.end.y, target.end.y, weight)
		if kind == BoxKind.BOX2 or _normal_rect.size.y % 2 != 0:
			top = roundf(top)
			bottom = roundf(bottom)
		$Bounds.offset_top = top - _normal_rect.position.y
		$Bounds.offset_bottom = bottom - _normal_rect.position.y


var _player_request := BoxPhase.HIDDEN
var _player_apply_alpha := true
var _alpha_owner: CanvasItem
var _waiting := false
var _admitted := false

var _normal_rect: Rect2i
## Box4 稳态下场景自己声明的构件显隐与页脚颜色（见 `BOX4_CHROME_NODES`）。
var _box4_chrome_visible: Dictionary = {}
var _box4_title_visible: bool
var _box4_footer_color: Color


func _ready() -> void:
	_admitted = implicit_open
	$AnimationPlayer.speed_scale = transition_speed
	_normal_rect = _base_rect()
	_apply_frame()
	_box4_title_visible = $Bounds/Title.visible
	_box4_footer_color = $Bounds/Footer.color
	for path: String in BOX4_CHROME_NODES:
		_box4_chrome_visible[path] = (get_node(path) as Control).visible
	$AnimationPlayer.animation_finished.connect(_finished)
	for slot: FooterSlot in [FooterSlot.LEFT, FooterSlot.RIGHT, FooterSlot.MIDDLE]:
		_footer(slot).gui_input.connect(_on_footer_gui_input.bind(slot))
	_sync_footer_keys()
	_apply_geometry()
	_sync_membership()


## 可见性就是窗口的开合：整页被宿主收起、关窗动画走到隐藏，都从这里出栈。
func _notification(what: int) -> void:
	if what == NOTIFICATION_VISIBILITY_CHANGED:
		if not is_visible_in_tree() and _player_request > BoxPhase.HIDDEN:
			_player_request = BoxPhase.HIDDEN
		if not is_visible_in_tree() and not _waiting:
			_admitted = implicit_open
		_sync_membership()


## 窗口契约：管理器只认这三个方法，不认具体窗类。
## 相位 0／-4 是「一点窗框都不画」，即使节点还可见也不算开着。
func window_open() -> bool:
	return is_inside_tree() and is_visible_in_tree() and phase != BoxPhase.HIDDEN and \
		phase != BoxPhase.CLOSED and _admitted and not _waiting


func window_reuses_background() -> bool:
	return reuse_previous_background


## 原生 `Menu_win_Box4_DrawWindow` 是页窗口、`Menu_win_Box2_DrawWindow` 是确认框：
## 两者各占一个槽，所以确认框可以叠在窗口上而不把窗口顶掉。
func window_kind() -> int:
	if kind == BoxKind.BOX2:
		return UiWindowManager.Kind.DIALOG
	return UiWindowManager.Kind.WINDOW


## 只要还有窗口／确认框在显示，这个查询就为真；野外据此冻结地图。
static func any_open() -> bool:
	var manager := _window_manager()
	if manager != null:
		return manager.any_open()
	return false


## 开窗：只播开合动画。入栈／出栈由窗口自己根据相位与可见性同步，背景层由管理器挂，
## 页面（宿主）不再拿 `keep_previous` 或 `kind` 去调登记接口。
## 参数化接口：页面只通过这里配置窗口内容，不直接改 `Bounds`/`Content` 的内部节点。
func set_title(value: String) -> void:
	$Bounds/Title.text = value


## Menu_win_Box_DrawKeyInfo：页面只声明可见选项。已有独立触控路由的页面可省略按键回调。
func configure_footer_options(catalog: Object, options: Array,
		handle_key: Callable = Callable()) -> bool:
	if _footer_catalog != catalog:
		_footer_glyphs.fill(-1)
		_footer_catalog = catalog
	if not set_footer_options(options):
		return false
	if handle_key.is_valid() or _footer_handler.is_valid():
		set_footer_input_enabled(handle_key.is_valid())
	_footer_handler = handle_key
	if not footer_pressed.is_connected(_dispatch_footer_key):
		footer_pressed.connect(_dispatch_footer_key)
	return true


## 经 Control 动态调用时数组字面量没有元素类型，在这里校验每个 Glyph。
func set_footer_options(options: Array) -> bool:
	var next: Array[int] = [-1, -1, -1]
	for glyph in options:
		if not glyph is int or not WindowFooter.Glyph.values().has(glyph):
			return false
		var slot := FooterSlot.MIDDLE
		match glyph:
			WindowFooter.Glyph.OK, WindowFooter.Glyph.SEND:
				slot = FooterSlot.LEFT
			WindowFooter.Glyph.BACK:
				slot = FooterSlot.RIGHT
		if next[slot] != -1:
			return false
		next[slot] = glyph
	for slot: FooterSlot in [FooterSlot.LEFT, FooterSlot.RIGHT, FooterSlot.MIDDLE]:
		if next[slot] != -1 and next[slot] != _footer_glyphs[slot]:
			if not _footer(slot).configure_option(_footer_catalog, next[slot]):
				return false
			_footer_glyphs[slot] = next[slot]
	for slot in range(next.size()):
		_footer_requested[slot] = next[slot] != -1
	_sync_footer_keys()
	return true


func set_footer_input_enabled(enabled: bool) -> void:
	for slot: FooterSlot in [FooterSlot.LEFT, FooterSlot.RIGHT, FooterSlot.MIDDLE]:
		_footer(slot).mouse_filter = Control.MOUSE_FILTER_STOP if enabled else Control.MOUSE_FILTER_IGNORE


func _dispatch_footer_key(slot: FooterSlot) -> void:
	if not footer_available(slot) or not _footer_handler.is_valid():
		return
	match slot:
		FooterSlot.LEFT:
			_footer_handler.call("Enter")
		FooterSlot.RIGHT:
			_footer_handler.call("Escape")
		FooterSlot.MIDDLE:
			_footer_handler.call("0")


## Menu_win_Box4_DrawWindow:31–36、57–77；Box2 由确认框自己处理按键。
func _can_show_footer() -> bool:
	return kind == BoxKind.BOX4 and phase == BoxPhase.STABLE and not _waiting


func _sync_footer_keys() -> void:
	var can_show := _can_show_footer()
	$Bounds/FooterContent.visible = can_show
	for slot: FooterSlot in [FooterSlot.LEFT, FooterSlot.RIGHT, FooterSlot.MIDDLE]:
		_footer(slot).visible = can_show and _footer_requested[slot]


func set_footer_selected(slot: FooterSlot, value: bool) -> void:
	_footer(slot).set_selected(value)


func _on_footer_gui_input(event: InputEvent, slot: int) -> void:
	if event.is_pressed() and not footer_available(slot):
		return
	footer_input.emit(slot, event)
	if event is InputEventMouseButton:
		if event.button_index != MOUSE_BUTTON_LEFT or event.device == InputEvent.DEVICE_ID_EMULATION:
			return
	elif not event is InputEventScreenTouch:
		return
	if event is InputEventScreenTouch and event.canceled:
		footer_released.emit()
	elif event.pressed:
		footer_pressed.emit(slot)
	else:
		footer_released.emit()


## 快捷键只作用于稳态窗口的可见页脚，不在开合动画中触发页面动作。
func footer_available(slot: FooterSlot) -> bool:
	return _can_show_footer() and _footer(slot).is_visible_in_tree()


func footer_rect(slot: FooterSlot) -> Rect2i:
	var footer: Control = _footer(slot)
	if is_inside_tree():
		return Rect2i(footer.get_global_rect())
	var panel := Rect2(_base_rect())
	var start := panel.position + panel.size * Vector2(footer.anchor_left, footer.anchor_top) + \
		Vector2(footer.offset_left, footer.offset_top)
	var end := panel.position + panel.size * Vector2(footer.anchor_right, footer.anchor_bottom) + \
		Vector2(footer.offset_right, footer.offset_bottom)
	# 离树时 panel 已在父节点坐标系中，不能再应用窗口的预览位置。
	var parent := get_parent() as CanvasItem
	var transform := parent.get_global_transform() if parent else Transform2D.IDENTITY
	var global_start := transform * start
	var global_end := transform * end
	return Rect2i(global_start, global_end - global_start)


func _footer(slot: FooterSlot) -> Control:
	match slot:
		FooterSlot.LEFT: return $Bounds/FooterLeft
		FooterSlot.RIGHT: return $Bounds/FooterRight
		FooterSlot.MIDDLE: return $Bounds/FooterMiddle
	push_error("Unknown window footer slot: %s" % slot)
	return null


## 把页面内容组件挂进窗口内容区：内容在页面 tscn 里是页面根的直属子节点，
## 运行期才交给窗口，避免在 `.tscn` 里写入实例内部节点（导出会丢）。
## 窗框整体透明度（设置页按相位淡入淡出）：组件参数，页面不改 Bounds。
func set_chrome_alpha(alpha: float) -> void:
	$Bounds.modulate.a = alpha


static func _sine_ease(value: float) -> float:
	return Tween.interpolate_value(0.0, 1.0, clampf(value, 0.0, 1.0), 1.0,
		Tween.TRANS_SINE, Tween.EASE_IN_OUT)


static func _sine_alpha(value: float) -> float:
	return lerpf(WindowGeometry.FADED_ALPHA, 1.0,
		_sine_ease((value - WindowGeometry.FADED_ALPHA) / (1.0 - WindowGeometry.FADED_ALPHA)))


func advance_transition(delta: float) -> void:
	$AnimationPlayer.advance(delta)


func presentation_phase() -> Vector2i:
	if _waiting:
		return Vector2i(BoxPhase.BAR_FADED, _player_request)
	return Vector2i(phase, _player_request)


## 状态只请求播放；中间相位、几何、透明度与结束均来自本窗口自己的播放器。
func present_player_phase(state: int, apply_alpha := true, alpha_owner: CanvasItem = null) -> float:
	_player_apply_alpha = apply_alpha
	_alpha_owner = alpha_owner
	if state in [BoxPhase.HIDDEN, BoxPhase.CLOSED] and _waiting:
		var manager := _window_manager()
		if manager != null:
			manager.cancel_open(self)
	elif state > 0 and not _admitted:
		var manager := _window_manager()
		if manager != null and not manager.request_open(self):
			_player_request = state
			return 1.0
		_admitted = true
		_sync_membership()
	if state != _player_request:
		_player_request = state
		if state == BoxPhase.BAR_FADED or state == BoxPhase.CLOSING_BODY:
			$AnimationPlayer.stop(true)
			if state > 0:
				open_window()
			else:
				close_window()
		elif state == BoxPhase.STABLE and is_transitioning() and \
				$AnimationPlayer.current_animation in [&"open", &"open_box2"]:
			pass
		elif not is_transitioning() or state in [BoxPhase.HIDDEN, BoxPhase.CLOSED] \
				or (state == BoxPhase.STABLE and phase != state):
			$AnimationPlayer.stop(true)
			phase = state
			_sync_phase_visibility()
	var alpha := 1.0
	if is_transitioning():
		alpha = _sine_alpha(transition_alpha)
	elif phase in WindowGeometry.FADED_PHASES:
		alpha = WindowGeometry.FADED_ALPHA
	var chrome_alpha := 1.0
	if apply_alpha:
		chrome_alpha = alpha
	set_chrome_alpha(chrome_alpha)
	return alpha


func phase_fraction() -> float:
	if not $AnimationPlayer.is_playing():
		return 0.0
	var animation: Animation = $AnimationPlayer.get_animation($AnimationPlayer.current_animation)
	return clampf($AnimationPlayer.current_animation_position / animation.step - float(absi(phase) - 1), 0.0, 1.0)


func window_rect() -> Rect2:
	var frame: Rect2 = $Bounds.get_rect()
	var transform := get_transform()
	return Rect2(transform * frame.position, transform.basis_xform(frame.size))


func content_alpha() -> float:
	return $Bounds.modulate.a


func content_visible() -> bool:
	return $Bounds/Content.is_visible_in_tree()


## 标题区图标（世界地图/传送页）：组件参数，页面不再覆盖 Bounds 内部节点。
func set_title_icon(texture: Texture2D) -> void:
	$Bounds/TitleIcon.texture = texture
	$Bounds/TitleIcon.visible = texture != null


func set_content(node: CanvasItem) -> void:
	if node.get_parent() != $Bounds/Content/Layout:
		var original_position: Vector2 = ($Bounds/Content/Layout.get_global_transform().affine_inverse() * \
			node.get_global_transform()).origin
		node.reparent($Bounds/Content/Layout, not content_follows_window)
		if not content_follows_window:
			node.set("position", original_position)


## 正文单独裁切到内框下沿，标题与页脚仍由完整窗口区域裁切。
func set_body_content(node: CanvasItem) -> void:
	if node.get_parent() != $Bounds/Content/Layout:
		node.reparent($Bounds/Content/Layout, true)


func set_footer_content(node: CanvasItem) -> void:
	if node.get_parent() != $Bounds/FooterContent:
		node.reparent($Bounds/FooterContent, true)


## 正文与页脚命中区共用容器时，只将正文子节点交给内框裁剪。
func set_body_children(container: Control, footer: Array[Node] = []) -> void:
	for child: CanvasItem in container.get_children():
		if child in footer:
			set_footer_content(child)
		else:
			set_body_content(child)


func set_body_content_visible(value: bool) -> void:
	$Bounds/Content/Layout.visible = value


func set_chrome_visible(value: bool) -> void:
	$Bounds.visible = value


## 开窗：先 `show()` 再播开窗。确认框收窗后会 `hide()`（`confirm_box` 的收尾），
## 同一颗窗换页重开（逃跑选页 → 结果页）时只播动画不 show 的话，页面会停在隐藏状态。
func open_window() -> void:
	var manager := _window_manager()
	if manager != null and not manager.request_open(self):
		return
	_admitted = true
	show()
	$AnimationPlayer.process_mode = Node.PROCESS_MODE_DISABLED
	var animation: StringName = &"open"
	if kind == BoxKind.BOX2:
		animation = &"open_box2"
	$AnimationPlayer.play(animation)
	$AnimationPlayer.advance(0)
	if not RenderingServer.frame_post_draw.is_connected(_resume_transition):
		RenderingServer.frame_post_draw.connect(_resume_transition, CONNECT_ONE_SHOT)


func _resume_transition() -> void:
	if RenderingServer.frame_post_draw.is_connected(_resume_transition):
		RenderingServer.frame_post_draw.disconnect(_resume_transition)
	$AnimationPlayer.process_mode = Node.PROCESS_MODE_INHERIT


func close_window() -> void:
	if _waiting:
		var manager := _window_manager()
		if manager != null:
			manager.cancel_open(self)
		transition_finished.emit(false)
		return
	_resume_transition()
	var animation: StringName = &"close"
	if kind == BoxKind.BOX2:
		animation = &"close_box2"
	$AnimationPlayer.play(animation)
	$AnimationPlayer.advance(0)


func is_transitioning() -> bool:
	return _waiting or $AnimationPlayer.is_playing()


func set_waiting(value: bool) -> void:
	_waiting = value
	_sync_footer_keys()



## 中止开合：把轨道改过的一切落回稳态（相位 4），组件立刻可当作稳态窗用。
func stop_transition() -> void:
	if _waiting:
		var manager := _window_manager()
		if manager != null:
			manager.cancel_open(self)
	_resume_transition()
	$AnimationPlayer.stop()
	phase = BoxPhase.STABLE
	for node: Control in [$Bounds, $Bounds/Content, $Bounds/Body, $Bounds/Footer, $Bounds/Interior]:
		node.visible = true
	set_chrome_alpha(1.0)


## 恢复窗口已到达的离散状态时，保持轨道负责的显隐一致。
func _sync_phase_visibility() -> void:
	var body := phase != BoxPhase.HIDDEN and phase != BoxPhase.CLOSED
	$Bounds.visible = body
	$Bounds/Content.visible = body
	$Bounds/Body.visible = body
	$Bounds/Footer.visible = body
	$Bounds/Interior.visible = body
	var chrome_alpha := 1.0
	if phase in WindowGeometry.FADED_PHASES:
		chrome_alpha = WindowGeometry.FADED_ALPHA
	set_chrome_alpha(chrome_alpha)


func _phase_rect(state: int) -> Rect2i:
	if kind == BoxKind.BOX2:
		return WindowGeometry.box2_window_rect(_normal_rect, state)
	return WindowGeometry.box4_window_rect(_normal_rect, state)


func _apply_geometry() -> void:
	_apply_chrome()
	if $AnimationPlayer.is_playing():
		return
	var frame := _phase_rect(phase)
	$Bounds.anchor_top = 0.0
	$Bounds.anchor_bottom = 0.0
	$Bounds.offset_top = frame.position.y - _normal_rect.position.y
	$Bounds.offset_bottom = $Bounds.offset_top + frame.size.y


func _apply_frame() -> void:
	set_anchors_preset(Control.PRESET_TOP_LEFT, true)
	size = Vector2(_normal_rect.size)
	# @tool 预览会将居中结果存回场景，不能再把它当作原点。整体位移由父节点承载。
	position = Vector2(_normal_rect.position)


func _apply_chrome() -> void:
	var clip_inset := 0.0
	$Bounds/Content.offset_bottom = $Bounds/Body.offset_bottom
	if kind == BoxKind.BOX2:
		clip_inset = BOX2_BORDER_WIDTH
		$Bounds/Content.offset_bottom = -clip_inset
	$Bounds/Content.offset_left = clip_inset
	$Bounds/Content.offset_top = clip_inset
	$Bounds/Content.offset_right = -clip_inset
	$Bounds/Content/Layout.position = Vector2(-clip_inset, -clip_inset)
	var layout_height := float(_normal_rect.size.y)
	if kind == BoxKind.BOX4:
		layout_height += $Bounds/Body.offset_bottom
	$Bounds/Content/Layout.size = Vector2(_normal_rect.size.x, layout_height)
	if kind == BoxKind.BOX2:
		_apply_box2_chrome()
	else:
		_apply_box4_chrome()


## 原生 `Menu_win_Box4_Draw`：头部白条 3 + header_height，正文两侧各留 side_width 白边，
## 内侧再压 1 像素灰框与 1 像素黑底；标题跟随窗框并裁切在窗内。
func _apply_box4_chrome() -> void:
	var header_bottom := 3 + header_height
	$Bounds/Header.offset_bottom = header_bottom
	$Bounds/Title.offset_top = 3 + floori((header_height - 10) / 2.0)
	$Bounds/Title.offset_bottom = $Bounds/Title.offset_top + 10
	$Bounds/Body.offset_top = header_bottom
	$Bounds/Body/Edge.offset_left = side_width
	$Bounds/Body/Edge.offset_right = -side_width
	$Bounds/Body/Background.offset_left = side_width + 1
	$Bounds/Body/Background.offset_right = -(side_width + 1)
	$Bounds/Body/Left.offset_right = side_width
	$Bounds/Body/Right.offset_left = -side_width
	for path: String in BOX4_CHROME_NODES:
		(get_node(path) as Control).visible = _box4_chrome_visible[path]
	$Bounds/Title.visible = _box4_title_visible and phase != BoxPhase.HIDDEN and phase != BoxPhase.CLOSED
	$Bounds/Footer.color = _box4_footer_color
	$Bounds/Box2.visible = false


## Box2 没有头部白条、标题与页脚；只留复用像素边框的 `Bounds/Box2`。
func _apply_box2_chrome() -> void:
	$Bounds/Outline.visible = false
	$Bounds/Header.visible = false
	$Bounds/Title.visible = false
	$Bounds/Body/Edge.visible = false
	$Bounds/Body/Background.visible = false
	$Bounds/Body/Left.visible = false
	$Bounds/Body/Right.visible = false
	$Bounds/Footer.color = BOX2_FOOTER_COLOR
	$Bounds/Box2.visible = true


func _base_rect() -> Rect2i:
	if window_size == Vector2i.ZERO:
		return WindowGeometry.box4_window_frame(DEFAULT_WINDOW_SIZE)
	return WindowGeometry.box4_window_frame(window_size)


func _finished(animation: StringName) -> void:
	if animation in [&"close", &"close_box2"]:
		_admitted = implicit_open
	transition_finished.emit(animation in [&"open", &"open_box2"])
