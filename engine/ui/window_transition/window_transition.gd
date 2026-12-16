@tool
extends Control
## 窗口开合动画的播放与状态恢复。
##
## `Content`、`Bounds/Body`、`Bounds/Footer`、`Bounds/Interior` 的显隐挂在 `open`／`close` 动画轨道上，
## 相位 1／2 是条形，3 是展开过冲，4 是稳态。开合时保留窗框、标题、正文和页脚，
## 并裁切到当前窗口矩形；几何与透明度在相位间用对称正弦缓动，关闭时逆向播放。
## 开窗先应用首相位，等请求所在帧绘制结束再启用播放器；同步装载页面的耗时不计入开窗。
## AnimationPlayer 仍是唯一时钟，宿主无需为图鉴或调试页单独延迟、计时或重播。
##
## `Bounds/Interior` 给「要在整个 `Bounds` 上铺满、但只在窗口展开后才该出现」的页内底板用：
## 原生这段是 `Menu_win_Box4_Draw` 条形阶段不画的那块正文填充。窗框（`Bounds/Outline`）与
## 替换整窗底板的 Box2 页留在 `Bounds` 上不随相位收起，因为原生 `Menu_win_Box2_Draw`／
## `Menu_win_Box4_Draw` 每帧都画边框。

signal transition_finished(opened: bool)
signal phase_changed(value: int)
signal content_geometry_changed
signal content_opacity_changed
signal content_visibility_changed
signal footer_input(slot: int, event: InputEvent)
signal footer_pressed(slot: int)
signal footer_released

const WindowGeometry = preload("res://engine/ui/window_transition/window_geometry.gd")
const UiWindowManager = preload("res://engine/ui/window_manager/ui_window_manager.gd")
const WindowFooter = preload("res://engine/ui/window_footer/window_footer.gd")

## 窗框种类：原生 `Menu_win_Box4_DrawWindow@0x4F82C`（带头部白条／标题／页脚，正文窗）与
## `Menu_win_Box2_DrawWindow@0x4ADE8`（只有 `Menu_win_Box2_Draw@0x4AD78` 三层描边＋填充的
## 确认框，无头部、无标题、无页脚）。
enum BoxKind {
	BOX4,
	BOX2,
}

enum FooterSlot { LEFT, RIGHT, MIDDLE }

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
## Box2 的三层边框在内容之下绘制，内容裁剪必须停在内侧。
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
			_apply_geometry()

## 条形相位（1／2／-2／-3）的窗高。原生 `Menu_win_Box4_DrawWindow` 用的是
## `height_2 + 6`（`height_2` 即 `header_height`），头部 16 的页是 22；头部 12 的页（世界地图）
## 要在自己的场景里声明 18。
@export var collapsed_height := 22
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
## 窗口正文尺寸。原生 `Menu_win_Box4_DrawWindow(w, h)` 把窗口在 400×240 里居中，
## 所以继承页只声明宽高即可，不用再去改 `Bounds` 的 offset。`Vector2i.ZERO` 表示沿用
## 场景里已经摆好的 `Bounds` 矩形（给需要偏离居中规则的老页面用）。
@export var window_size := Vector2i.ZERO:
	set(value):
		window_size = value
		if is_node_ready():
			var previous_position := _normal_rect.position
			_normal_rect = _base_rect()
			if not content_follows_window:
				var offset := Vector2(previous_position - _normal_rect.position)
				for node: CanvasItem in $Content.get_children():
					if node != $Content/BodyClip and (node is Control or node is Node2D):
						node.position += offset
				for node: CanvasItem in $Content/BodyClip.get_children():
					if node is Control or node is Node2D:
						node.position += offset
			_apply_geometry()
@export var phase := BoxPhase.STABLE:
	set(value):
		phase = value
		if is_node_ready():
			_apply_geometry()
			phase_changed.emit(value)
			_sync_membership()
## 正文是否跟着 `box4_window_rect` 的开合矩形走。原生各页的正文都相对
## `Menu_win_Box4_DrawWindow` 写回的那个矩形画（相位 3 是 `y-6`、`height+12` 的条文），
## 所以开了这一项的页把 `Content` 的子节点按稳态窗框相对摆位，相位偏移由组件统一给。
## 默认关：老页面仍按 400×240 绝对坐标摆位。
@export var content_follows_window := false:
	set(value):
		content_follows_window = value
		if is_node_ready():
			_apply_geometry()
## 开本级时旧窗层的去向：false = 出栈（管理器收起它，调用方自己关窗／释放），
## true = 旧窗层留在栈里先收起，本级关掉后自动恢复（菜单收起 `Frame` 再开二级选择窗那种）。
## 窗口栈、背景层与冻结判据都归 `UiWindows`（`engine/ui/window_manager`）。
@export var keep_previous := false
## 某些原生演出重放上一张抓帧，而不是重新抓取当前画面。
@export var reuse_previous_background := false
## 开合动画播放倍率；默认保持原生逐相位时长，页面可按表现需求单独调整。
@export_range(0.1, 10.0, 0.1) var transition_speed := 1.0

var geometry_phase := float(BoxPhase.STABLE):
	set(value):
		geometry_phase = value
		if is_node_ready():
			var start := floori(absf(value))
			var last_phase := BoxPhase.STABLE
			var sign := 1
			if value < 0.0:
				last_phase = -BoxPhase.CLOSING_FADED
				sign = -1
			var end := mini(start + 1, last_phase)
			var first := Rect2(_rect_for_state(start * sign))
			var second := Rect2(_rect_for_state(end * sign))
			var fraction := _sine_ease(absf(value) - float(start))
			_apply_rect(Rect2(first.position.lerp(second.position, fraction),
				first.size.lerp(second.size, fraction)))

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

var _player_request := BoxPhase.HIDDEN
var _player_apply_alpha := true
var _alpha_owner: CanvasItem
var _dialog_started := false
var _dialog_waiting := false

var _normal_rect: Rect2i
var _current_rect: Rect2
## Box4 稳态下场景自己声明的构件显隐与页脚颜色（见 `BOX4_CHROME_NODES`）。
var _box4_chrome_visible: Dictionary = {}
var _box4_title_visible: bool
var _box4_footer_color: Color


func _ready() -> void:
	$AnimationPlayer.speed_scale = transition_speed
	_normal_rect = _base_rect()
	_box4_title_visible = $Bounds/Title.visible
	_box4_footer_color = $Bounds/Footer.color
	$Content/BodyClip.offset_bottom = $Bounds/Body.offset_bottom
	for path: String in BOX4_CHROME_NODES:
		_box4_chrome_visible[path] = (get_node(path) as Control).visible
	$AnimationPlayer.animation_finished.connect(_finished)
	$Content.visibility_changed.connect(func() -> void: content_visibility_changed.emit())
	for slot: FooterSlot in [FooterSlot.LEFT, FooterSlot.RIGHT, FooterSlot.MIDDLE]:
		_footer(slot).gui_input.connect(_on_footer_gui_input.bind(slot))
	_apply_geometry()
	_sync_membership()


## 可见性就是窗口的开合：整页被宿主收起、关窗动画走到隐藏，都从这里出栈。
func _notification(what: int) -> void:
	if what == NOTIFICATION_VISIBILITY_CHANGED:
		if not is_visible_in_tree() and _player_request > BoxPhase.HIDDEN:
			_player_request = BoxPhase.HIDDEN
		if not is_visible_in_tree() and not _dialog_waiting:
			_dialog_started = false
		_sync_membership()


## 窗口契约：管理器只认这三个方法，不认具体窗类。
## 相位 0／-4 是「一点窗框都不画」，即使节点还可见也不算开着。
func window_open() -> bool:
	return is_inside_tree() and is_visible_in_tree() and phase != BoxPhase.HIDDEN and \
		phase != BoxPhase.CLOSED and (kind != BoxKind.BOX2 or _dialog_started)


func window_reuses_background() -> bool:
	return reuse_previous_background


## 原生 `Menu_win_Box4_DrawWindow` 是页窗口、`Menu_win_Box2_DrawWindow` 是确认框：
## 两者各占一个槽，所以确认框可以叠在窗口上而不把窗口顶掉。
func window_kind() -> int:
	if kind == BoxKind.BOX2:
		return UiWindowManager.Kind.DIALOG
	return UiWindowManager.Kind.WINDOW


## 开本级时旧窗层的去向，由本窗场景里的 `keep_previous` 声明。
func window_previous() -> int:
	if keep_previous:
		return UiWindowManager.Previous.KEEP_HIDDEN
	return UiWindowManager.Previous.DISMISS


## 自己状态变了就向管理器同步一次；窗口不把栈的规则写在页面里。
func _sync_membership() -> void:
	var manager := _window_manager()
	if manager != null:
		manager.call("sync", self)


## 只要还有窗口／确认框在显示，这个查询就为真；野外据此冻结地图。
static func any_open() -> bool:
	var manager := _window_manager()
	if manager != null:
		return bool(manager.call("any_open"))
	return false


## 开窗：只播开合动画。入栈／出栈由窗口自己根据相位与可见性同步，背景层由管理器挂，
## 页面（宿主）不再拿 `keep_previous` 或 `kind` 去调登记接口。
## 参数化接口：页面只通过这里配置窗口内容，不直接改 `Bounds`/`Content` 的内部节点。
func set_title(value: String) -> void:
	$Bounds/Title.text = value


func configure_footer(catalog: Object, slot: FooterSlot, glyph: WindowFooter.Glyph) -> bool:
	return _footer(slot).configure_option(catalog, glyph)


func set_footer_visible(slot: FooterSlot, value: bool) -> void:
	_footer(slot).visible = value


func set_footer_selected(slot: FooterSlot, value: bool) -> void:
	_footer(slot).set_selected(value)


func set_footer_interactive(slot: FooterSlot, value: bool) -> void:
	var filter := Control.MOUSE_FILTER_IGNORE
	if value:
		filter = Control.MOUSE_FILTER_STOP
	_footer(slot).mouse_filter = filter


func _on_footer_gui_input(event: InputEvent, slot: int) -> void:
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
	return phase == BoxPhase.STABLE and _footer(slot).is_visible_in_tree()


func footer_rect(slot: FooterSlot) -> Rect2i:
	var footer: Control = _footer(slot)
	if is_inside_tree():
		return Rect2i(footer.get_global_rect())
	var panel := Rect2(_base_rect())
	var start := panel.position + panel.size * Vector2(footer.anchor_left, footer.anchor_top) + \
		Vector2(footer.offset_left, footer.offset_top)
	var end := panel.position + panel.size * Vector2(footer.anchor_right, footer.anchor_bottom) + \
		Vector2(footer.offset_right, footer.offset_bottom)
	return Rect2i(start, end - start)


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
	$Content.modulate.a = alpha
	$Content.refresh_mask_alpha()
	content_opacity_changed.emit()


static func _sine_ease(value: float) -> float:
	return Tween.interpolate_value(0.0, 1.0, clampf(value, 0.0, 1.0), 1.0,
		Tween.TRANS_SINE, Tween.EASE_IN_OUT)


static func _sine_alpha(value: float) -> float:
	return lerpf(WindowGeometry.FADED_ALPHA, 1.0,
		_sine_ease((value - WindowGeometry.FADED_ALPHA) / (1.0 - WindowGeometry.FADED_ALPHA)))


func advance_transition(delta: float) -> void:
	$AnimationPlayer.advance(delta)


func presentation_phase() -> Vector2i:
	if _dialog_waiting:
		return Vector2i(BoxPhase.BAR_FADED, _player_request)
	return Vector2i(phase, _player_request)


## 状态只请求播放；中间相位、几何、透明度与结束均来自本窗口自己的播放器。
func present_player_phase(state: int, apply_alpha := true, alpha_owner: CanvasItem = null) -> float:
	_player_apply_alpha = apply_alpha
	_alpha_owner = alpha_owner
	if kind == BoxKind.BOX2:
		if state in [BoxPhase.HIDDEN, BoxPhase.CLOSED]:
			var manager := _window_manager()
			if manager != null:
				manager.call("cancel_dialog_open", self)
			_dialog_started = false
		elif state > 0 and not _dialog_started:
			var manager := _window_manager()
			if manager != null and not bool(manager.call("request_dialog_open", self)):
				_player_request = state
				return 1.0
			_dialog_started = true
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
				$AnimationPlayer.current_animation == &"open":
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
	return _current_rect


func content_alpha() -> float:
	return $Content.modulate.a


func content_visible() -> bool:
	return $Content.is_visible_in_tree()


## 标题区图标（世界地图/传送页）：组件参数，页面不再覆盖 Bounds 内部节点。
func set_title_icon(texture: Texture2D) -> void:
	$Bounds/TitleIcon.texture = texture
	$Bounds/TitleIcon.visible = texture != null


func set_content(node: CanvasItem) -> void:
	if node.get_parent() != $Content:
		var original_position := (get_global_transform().affine_inverse() * node.get_global_transform()).origin
		var original_size := Vector2.ZERO
		if node is Control:
			original_size = node.size
		node.reparent($Content, false)
		if not content_follows_window:
			if node is Control:
				node.anchor_left = 0.0
				node.anchor_top = 0.0
				node.anchor_right = 0.0
				node.anchor_bottom = 0.0
				node.position = original_position - Vector2(_normal_rect.position)
				node.size = original_size
			elif node is Node2D:
				node.position = original_position - Vector2(_normal_rect.position)


## 正文单独裁切到内框下沿，标题与页脚仍由完整窗口区域裁切。
func set_body_content(node: CanvasItem) -> void:
	node.reparent($Content/BodyClip, true)


## 正文与页脚命中区共用容器时，只将正文子节点交给内框裁剪。
func set_body_children(container: Control, footer: Array[Node]) -> void:
	for child: CanvasItem in container.get_children():
		if child not in footer:
			set_body_content(child)


func set_body_content_visible(value: bool) -> void:
	$Content/BodyClip.visible = value


func set_chrome_visible(value: bool) -> void:
	$Bounds.visible = value


## 开窗：先 `show()` 再播开窗。确认框收窗后会 `hide()`（`confirm_box` 的收尾），
## 同一颗窗换页重开（逃跑选页 → 结果页）时只播动画不 show 的话，页面会停在隐藏状态。
func open_window() -> void:
	if kind == BoxKind.BOX2 and not _dialog_started:
		var manager := _window_manager()
		if manager != null and not bool(manager.call("request_dialog_open", self)):
			return
		_dialog_started = true
	show()
	$AnimationPlayer.process_mode = Node.PROCESS_MODE_DISABLED
	$AnimationPlayer.play("open")
	$AnimationPlayer.advance(0)
	if not RenderingServer.frame_post_draw.is_connected(_resume_transition):
		RenderingServer.frame_post_draw.connect(_resume_transition, CONNECT_ONE_SHOT)


func _resume_transition() -> void:
	if RenderingServer.frame_post_draw.is_connected(_resume_transition):
		RenderingServer.frame_post_draw.disconnect(_resume_transition)
	$AnimationPlayer.process_mode = Node.PROCESS_MODE_INHERIT


## 管理器是 autoload；本脚本是 `@tool`，编辑器里没有 autoload 时返回 null。
static func _window_manager() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null or tree.root == null:
		return null
	return tree.root.get_node_or_null("UiWindows")


func close_window() -> void:
	if _dialog_waiting:
		var manager := _window_manager()
		if manager != null:
			manager.call("cancel_dialog_open", self)
		transition_finished.emit(false)
		return
	_resume_transition()
	$AnimationPlayer.play("close")
	$AnimationPlayer.advance(0)


func is_transitioning() -> bool:
	return _dialog_waiting or $AnimationPlayer.is_playing()


func set_dialog_waiting(value: bool) -> void:
	_dialog_waiting = value



## 中止开合：把轨道改过的一切落回稳态（相位 4），组件立刻可当作稳态窗用。
func stop_transition() -> void:
	if _dialog_waiting:
		var manager := _window_manager()
		if manager != null:
			manager.call("cancel_dialog_open", self)
		_dialog_started = false
	_resume_transition()
	$AnimationPlayer.stop()
	phase = BoxPhase.STABLE
	for node: Control in [$Bounds, $Content, $Bounds/Body, $Bounds/Footer, $Bounds/Interior]:
		node.visible = true
	set_chrome_alpha(1.0)


## 恢复窗口已到达的离散状态时，保持轨道负责的显隐一致。
func _sync_phase_visibility() -> void:
	var body := phase != BoxPhase.HIDDEN and phase != BoxPhase.CLOSED
	$Bounds.visible = body
	$Content.visible = body
	$Bounds/Body.visible = body
	$Bounds/Footer.visible = body
	$Bounds/Interior.visible = body
	var chrome_alpha := 1.0
	if phase in WindowGeometry.FADED_PHASES:
		chrome_alpha = WindowGeometry.FADED_ALPHA
	set_chrome_alpha(chrome_alpha)


func _apply_geometry() -> void:
	_apply_rect(Rect2(_rect_for_state(phase)))


func _apply_rect(rect: Rect2) -> void:
	_current_rect = rect
	$Bounds.position = rect.position
	$Bounds.size = rect.size
	$Content.position = rect.position
	$Content.size = rect.size
	var clip_inset := 0.0
	if kind == BoxKind.BOX2:
		clip_inset = BOX2_BORDER_WIDTH
	$Content.clip_inset = clip_inset
	$Content.queue_redraw()
	if kind == BoxKind.BOX2:
		_apply_box2_chrome()
	else:
		_apply_box4_chrome()
	content_geometry_changed.emit()


func _rect_for_state(state: int) -> Rect2i:
	if kind == BoxKind.BOX2:
		return WindowGeometry.box2_window_rect(_normal_rect, state)
	return WindowGeometry.box4_window_rect(_normal_rect, state, collapsed_height)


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


## 原生 `Menu_win_Box2_Draw@0x4AD78` 画的是一整块三层描边（黑·黑·#CFCCCC）＋填充的圆角框，
## 没有头部白条、标题与页脚；所以只留 `Bounds/Box2`，其余 Box4 的构件全部收起。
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
		return Rect2i($Bounds.get_rect())
	return WindowGeometry.box4_window_frame(window_size)


func _finished(animation: StringName) -> void:
	if animation == &"close":
		_dialog_started = false
	transition_finished.emit(animation == &"open")
