@tool
extends Control
## 窗口开合动画的播放与状态恢复。
##
## `Content`、`Bounds/Body`、`Bounds/Footer`、`Bounds/Interior` 的显隐挂在 `open`／`close` 动画轨道上，
## 按原生
## `Menu_win_Box4_DrawWindow` 的分相：相位 1／2（条形，只画 `header_height + 6` 高的条）只留
## 窗框，相位 3（`y-6`、`height+12` 的条文）起才画标题、正文框、页脚与正文（原生各页 `Draw` 的
## `0xC4` 掩码 = 相位 -1／3／4，`0x33` = 相位 -3／-2／1／2 只画条），关窗时相位 -1 还在、-2 起收起。
## 相位 4 只是稳态帧，不是正文的起点。
##
## `Bounds/Interior` 给「要在整个 `Bounds` 上铺满、但只在窗口展开后才该出现」的页内底板用：
## 原生这段是 `Menu_win_Box4_Draw` 条形阶段不画的那块正文填充。窗框（`Bounds/Outline`）与
## 替换整窗底板的 Box2 页留在 `Bounds` 上不随相位收起，因为原生 `Menu_win_Box2_Draw`／
## `Menu_win_Box4_Draw` 每帧都画边框。

signal transition_finished(opened: bool)
signal phase_changed(value: int)

const WindowGeometry = preload("res://engine/ui/window_transition/window_geometry.gd")
const UiWindowManager = preload("res://engine/ui/window_manager/ui_window_manager.gd")

## 窗框种类：原生 `Menu_win_Box4_DrawWindow@0x4F82C`（带头部白条／标题／页脚，正文窗）与
## `Menu_win_Box2_DrawWindow@0x4ADE8`（只有 `Menu_win_Box2_Draw@0x4AD78` 三层描边＋填充的
## 确认框，无头部、无标题、无页脚）。
enum BoxKind {
	BOX4,
	BOX2,
}

## 开合相位。原生 `Menu_win_Box4_DrawWindow@0x4F82C` 与 `Menu_win_Box2_DrawWindow@0x4ADE8`
## 的 `n4`（`*a5`）取值与掩码完全一致：`n4 & 0x33`（相位 1／2／-2／-3）只画条形，
## `n4 & 0x44`（相位 3／-1）画 `y-6`、`height+12` 的条文，`n4 & 0x80`（相位 4）画稳态全窗；
## 相位 1 与 -3 先 `JC_grpSetMODE(GRP_MODE_ALPHA, 128)`。|相位| > 3 起不再绘制。
enum BoxPhase {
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
			_normal_rect = _base_rect()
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
## 开合动画播放倍率；默认保持原生逐相位时长，页面可按表现需求单独调整。
@export_range(0.1, 10.0, 0.1) var transition_speed := 1.0

var _normal_rect: Rect2i
## Box4 稳态下场景自己声明的构件显隐与页脚颜色（见 `BOX4_CHROME_NODES`）。
var _box4_chrome_visible: Dictionary = {}
var _box4_title_visible: bool
var _box4_footer_color: Color


func _ready() -> void:
	$AnimationPlayer.speed_scale = transition_speed
	_normal_rect = _base_rect()
	_box4_title_visible = $Bounds/Title.visible
	_box4_footer_color = $Bounds/Footer.color
	for path: String in BOX4_CHROME_NODES:
		_box4_chrome_visible[path] = (get_node(path) as Control).visible
	$AnimationPlayer.animation_finished.connect(_finished)
	_apply_geometry()
	_sync_membership()


## 可见性就是窗口的开合：整页被宿主收起、关窗动画走到隐藏，都从这里出栈。
func _notification(what: int) -> void:
	if what == NOTIFICATION_VISIBILITY_CHANGED:
		_sync_membership()


## 窗口契约：管理器只认这三个方法，不认具体窗类。
## 相位 0／-4 是「一点窗框都不画」，即使节点还可见也不算开着。
func window_open() -> bool:
	return is_inside_tree() and is_visible_in_tree() and phase != 0 and phase != BoxPhase.CLOSED


## 原生 `Menu_win_Box4_DrawWindow` 是页窗口、`Menu_win_Box2_DrawWindow` 是确认框：
## 两者各占一个槽，所以确认框可以叠在窗口上而不把窗口顶掉。
func window_kind() -> int:
	return UiWindowManager.Kind.DIALOG if kind == BoxKind.BOX2 else UiWindowManager.Kind.WINDOW


## 开本级时旧窗层的去向，由本窗场景里的 `keep_previous` 声明。
func window_previous() -> int:
	return UiWindowManager.Previous.KEEP_HIDDEN if keep_previous else UiWindowManager.Previous.DISMISS


## 自己状态变了就向管理器同步一次；窗口不把栈的规则写在页面里。
func _sync_membership() -> void:
	var manager := _window_manager()
	if manager != null:
		manager.call("sync", self)


## 只要还有窗口／确认框在显示，这个查询就为真；野外据此冻结地图。
static func any_open() -> bool:
	var manager := _window_manager()
	return bool(manager.call("any_open")) if manager != null else false


## 开窗：只播开合动画。入栈／出栈由窗口自己根据相位与可见性同步，背景层由管理器挂，
## 页面（宿主）不再拿 `keep_previous` 或 `kind` 去调登记接口。
## 参数化接口：页面只通过这里配置窗口内容，不直接改 `Bounds`/`Content` 的内部节点。
func set_title(value: String) -> void:
	$Bounds/Title.text = value


## 把页面内容组件挂进窗口内容区：内容在页面 tscn 里是页面根的直属子节点，
## 运行期才交给窗口，避免在 `.tscn` 里写入实例内部节点（导出会丢）。
## 窗框整体透明度（设置页按相位淡入淡出）：组件参数，页面不改 Bounds。
func set_chrome_alpha(alpha: float) -> void:
	$Bounds.modulate.a = alpha


## 标题区图标（世界地图/传送页）：组件参数，页面不再覆盖 Bounds 内部节点。
func set_title_icon(texture: Texture2D) -> void:
	$Bounds/TitleIcon.texture = texture
	$Bounds/TitleIcon.visible = texture != null


func set_content(node: Control) -> void:
	if node.get_parent() != $Content:
		node.reparent($Content, false)


func set_chrome_visible(value: bool) -> void:
	$Bounds.visible = value


## 开窗：先 `show()` 再播开窗。确认框收窗后会 `hide()`（`confirm_box` 的收尾），
## 同一颗窗换页重开（逃跑选页 → 结果页）时只播动画不 show 的话，页面会停在隐藏状态。
func open_window() -> void:
	show()
	$AnimationPlayer.play("open")
	$AnimationPlayer.advance(0)


## 管理器是 autoload；本脚本是 `@tool`，编辑器里没有 autoload 时返回 null。
static func _window_manager() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null or tree.root == null:
		return null
	return tree.root.get_node_or_null("UiWindows")


func close_window() -> void:
	$AnimationPlayer.play("close")
	$AnimationPlayer.advance(0)


func is_transitioning() -> bool:
	return $AnimationPlayer.is_playing()



## 中止开合：把轨道改过的一切落回稳态（相位 4），组件立刻可当作稳态窗用。
func stop_transition() -> void:
	$AnimationPlayer.stop()
	phase = BoxPhase.STABLE
	for node: Control in [$Bounds, $Content, $Bounds/Body, $Bounds/Footer, $Bounds/Interior]:
		node.visible = true
	$Bounds.modulate.a = 1.0


## 宿主逐帧写相位（不播开合动画）时用：把动画轨道负责的显隐落回该相位应有的样子。
## `Content` 在场景里默认隐藏、只由 `open` 轨打开，所以只设 `phase` 不调这里的话，
## 窗框会画出来而正文整块不显示。播动画的页面不需要调。
func sync_phase_visibility() -> void:
	var body := phase in WindowGeometry.BODY_PHASES
	$Bounds.visible = phase != BoxPhase.CLOSED
	$Content.visible = body
	$Bounds/Body.visible = body
	$Bounds/Footer.visible = body
	$Bounds/Interior.visible = body
	$Bounds.modulate.a = WindowGeometry.FADED_ALPHA if phase in WindowGeometry.FADED_PHASES else 1.0


func _apply_geometry() -> void:
	var rect := _rect_for_phase()
	$Bounds.position = Vector2(rect.position)
	$Bounds.size = Vector2(rect.size)
	if content_follows_window:
		$Content.anchor_right = 0.0
		$Content.anchor_bottom = 0.0
		$Content.position = Vector2(rect.position)
		$Content.size = Vector2(rect.size)
	if kind == BoxKind.BOX2:
		_apply_box2_chrome()
	else:
		_apply_box4_chrome()


func _rect_for_phase() -> Rect2i:
	if kind == BoxKind.BOX2:
		return WindowGeometry.box2_window_rect(_normal_rect, phase)
	return WindowGeometry.box4_window_rect(_normal_rect, phase, collapsed_height)


## 原生 `Menu_win_Box4_Draw`：头部白条 3 + header_height，正文两侧各留 side_width 白边，
## 内侧再压 1 像素灰框与 1 像素黑底；条形相位只画条（无标题），正文相位（`0xC4` 掩码）才画标题。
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
	$Bounds/Title.visible = _box4_title_visible and phase in WindowGeometry.BODY_PHASES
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
	transition_finished.emit(animation == &"open")
