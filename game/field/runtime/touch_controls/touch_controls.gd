extends Node2D
## 触控面板：方向盘与 OK／CLR 都是真实 `Control`，按下／抬起由控件自己的 `gui_input` 报出键码。
##
## 方向盘整块是 `Pad`：指针落在哪一侧就报那一侧的方向，四颗方向键只是它的贴图与按下动效
## （它们自己不收点击，见 `_apply_filters`）；页面按钮（OK／CLR／菜单自带的页按钮）各用自己
## 根节点上的 `key`。没有坐标命中表：谁被点到，谁就报自己的键。
##
## 按住规则（鼠标与触屏走同一条路，见 `_input` 与 `_hold`）：方向键按住期间**不因出界而松开**
## ——原生 `EFC_mainTouchKEY2` 对命中不到任何响应区的拖动点一个键都不发，`EFC_mainKeyPRESS`
## 又按 `current_key_code` 去重，所以手指拖出方向盘后方向照旧；只有落进另一颗方向键的响应区
## 才换向（先报新键 `key_pressed`、再报旧键 `key_released`，顺序的理由见 `_hold`）。点亮哪一颗
## 只看按住的键（原生 `EFC_mainTouchBUTTON1` 比 `current_key_code`），出界后四颗方向键仍是按下态。
## 抬手由 `_input` 收尾，报唯一的 `key_released`。
## 点按钮不吃这一套：按下只画按下态，正确的抬起才报 `key_pressed`＋`key_released`。

signal key_pressed(key: int)
signal key_released(key: int)

@export var interactive := true

const DIRECTIONS := {TouchCode.Pad.UP: Vector2i.UP, TouchCode.Pad.DOWN: Vector2i.DOWN,
	TouchCode.Pad.LEFT: Vector2i.LEFT, TouchCode.Pad.RIGHT: Vector2i.RIGHT}
## `EFC_mainTouchSTYLE` 返回值的位：`EFC_mainTouchDRAW` 按位画方向盘与页面按钮，
## `Menu_win_Box_DrawKeyInfo` 按位画窗口内的 OK／BACK 图标。
enum Mask {
	PAD = 0x1,            ## 半透明方向盘四向（`EFC_mainTouchBUTTON1(17, h-50, -3)` 一族）
	BACK = 0x2,           ## CLR／返回（`EFC_mainTouchBUTTON2(1, width-25, h-110, -16)`）
	OK = 0x20,            ## OK（`EFC_mainTouchBUTTON1(width-40, h-50, -5)`）
	WINDOW_KEYS = 0x1000, ## 窗口内 OK／BACK 图标（`Menu_win_Box_DrawKeyInfo:12` 的门控位）
}
## 页面用到的整份 style（按钮按各自的 `style_mask` 位选中）：地图页的公会／城镇／野外，
## 游戏内菜单与 OPTION 环境设定的 35（`PAD_KEYS`），Prime 画布默认分支的 4131（`PRIME_WINDOW`）。
enum Style {
	FIELD_GUILD = 0x25,
	FIELD_TOWN = 0x35,
	FIELD_WILD = 0x3d,
	NONE = 0x0,
	ARROWS_BACK = 0x3,
	PAD_KEYS = Mask.PAD | Mask.OK | Mask.BACK,
	PRIME_WINDOW = Mask.WINDOW_KEYS | Mask.PAD | Mask.OK | Mask.BACK,
}

var _buttons: Array[Dictionary] = []
## 页面自带的额外按钮容器（战斗页的战斗专用键）。按钮挂在页面根上、不写进
## `TouchControls` 实例内部，二进制导出才不会丢；`_rebuild()` 把它们一起算进按钮表。
var _extras: Node = null
var _wired: Dictionary = {}
var _style := -1
var held_key := 0
var _pointer_index := -1
## 当前按下的控件：面板里有同键码的两个按钮（MENU 与 CLR 都是 -16），
## 按下状态要按「手指下的那一颗」画，不能按同键码把所有同键按钮一起点亮。
var _pressed_control: Control = null
var _pressed_key := 0


func _ready() -> void:
	set_notify_transform(true)
	_sync_layer()
	_wire_controls()


func _sync_layer() -> void:
	$InteractionLayer.visible = is_visible_in_tree()
	$InteractionLayer.transform = get_global_transform()


## 页面在 `_ready` 里把额外按钮的容器交给本组件；之后再重建一次按钮表。
func set_extra_buttons(node: Node) -> void:
	_extras = node
	_wire_controls()
	if _style != -1:
		_rebuild()


func _control_hosts() -> Array[Node]:
	var hosts: Array[Node] = [$InteractionLayer]
	if _extras != null and is_instance_valid(_extras):
		hosts.append(_extras)
	return hosts


## 可点＝STOP，不可点＝IGNORE。四颗方向键任何时候都不收点击：命中区是 `Pad` 整块——按在
## 箭头控件上会把拖动事件锁死在那颗控件里（鼠标／触控的拖动只发给按下时那颗），按着不放就
## 换不了向。
func _apply_filters(enabled: bool) -> void:
	for control: Control in _controls():
		var clickable := enabled and not _is_pad_arrow(control)
		var filter := Control.MOUSE_FILTER_IGNORE
		if clickable:
			filter = Control.MOUSE_FILTER_STOP
		control.mouse_filter = filter


func _is_pad_arrow(control: Control) -> bool:
	return control != $InteractionLayer/Pad and DIRECTIONS.has(int(control.get("key")))


func _wire_controls() -> void:
	for control: Control in _controls():
		var id := control.get_instance_id()
		if not _wired.has(id):
			control.gui_input.connect(_on_control_input.bind(control))
			_wired[id] = true
	_apply_filters(interactive)


func _controls() -> Array[Control]:
	var result: Array[Control] = []
	for host: Node in _control_hosts():
		for child in host.get_children():
			if child is Control:
				result.append(child)
	return result


## 运行期开关：某些页面（Prime 窗口）把面板留在窗口外的两侧，只负责画、不接点击。
func set_interactive(value: bool) -> void:
	if value == interactive:
		return
	interactive = value
	if not is_node_ready():
		return
	# 变成不可点击时保留按住状态：手指还在屏上，抬起事件仍会经 `_input` 进来。
	_apply_filters(value)


## `Menu_win_Box_DrawKeyInfo:12`：只有 style 含 `WINDOW_KEYS` 才在窗口内画 OK／BACK，
## 这时 `EFC_mainTouchDRAW` 在 `:29` 直接跳过方向盘与页面按钮。
static func draws_window_keys(style: int) -> bool:
	return style & Mask.WINDOW_KEYS != 0


func key_rects(include_pad := false) -> Dictionary:
	var result := {TouchCode.Key.OK: Rect2i($InteractionLayer/Confirm.get_rect()),
		TouchCode.Key.BACK: Rect2i($InteractionLayer/Clear.get_rect())}
	if include_pad:
		for arrow: Control in [$InteractionLayer/Up, $InteractionLayer/Down,
				$InteractionLayer/Left, $InteractionLayer/Right]:
			result[arrow.key] = Rect2i(arrow.get_rect())
	return result


func _input(event: InputEvent) -> void:
	if _pointer_index == -1:
		return
	if event is InputEventScreenTouch and event.index == _pointer_index and \
			(not event.pressed or event.canceled):
		_release_pointer(event.position)
	elif event is InputEventMouseButton and _pointer_index == -2 and \
			event.button_index == MOUSE_BUTTON_LEFT and not event.pressed and \
			event.device != InputEvent.DEVICE_ID_EMULATION:
		_release_pointer(event.position)


func _notification(what: int) -> void:
	if what in [NOTIFICATION_VISIBILITY_CHANGED, NOTIFICATION_TRANSFORM_CHANGED] and is_node_ready():
		_sync_layer()
	# 只在整窗失焦时清指针：页面收起只是 `visible = false`，抬起事件仍会经 `_input`
	# 进来；若这时替用户「松开」，按住 MENU／CLR 的按钮会在手指没抬时弹回。
	# 万一真的漏了抬起，`_on_control_input` 的下一次按下会自愈。
	if _pointer_index != -1 and what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		_release_pointer()


## 抬起：只有「正确的抬起」才触发后续事件——同一次按下的指针、且抬起点还在同一颗控件里。
## 拖出控件、指针不匹配、或页面切换导致的清理，都只清按下态，不报键。
## 方向盘是按住走：按下即报 key_pressed，抬手才报 key_released（按住期间出界不松开，
## 见 `_hold`）；其它按钮是点按，抬起才报 key_pressed。
func _release_pointer(point := Vector2(-1.0, -1.0)) -> void:
	if _pointer_index == -1:
		return
	var key := _pressed_key
	var control := _pressed_control
	_pointer_index = -1
	_pressed_control = null
	_pressed_key = 0
	present(_style, 0)
	if key == 0:
		return
	if DIRECTIONS.has(key):
		key_released.emit(key)
		return
	if control != null and is_instance_valid(control) and Rect2(Vector2.ZERO, control.size).has_point(
			control.get_global_transform_with_canvas().affine_inverse() * point):
		# 先让「抬起后」的面板画出去，再执行事件：否则事件里做的快照（遇敌转场、窗口底图）
		# 会拍到按钮还按着的上一帧。
		_emit_after_frame(key)


func _emit_after_frame(key: int) -> void:
	await get_tree().process_frame
	if not is_inside_tree():
		return
	key_pressed.emit(key)
	key_released.emit(key)


## 控件 → 键码：方向盘按触点相对中心取四向，其它控件用自己的 `key`。
## 落在控件矩形外返回 0，含义是「没命中任何响应区」。方向盘把它当成「方向不变」而不是松开
## （原生按矩形判点，出界那一下一个键都不发），见 `_hold`。
func key_at(control: Control, local_point: Vector2) -> int:
	if not Rect2(Vector2.ZERO, control.size).has_point(local_point):
		return 0
	if control == $InteractionLayer/Pad:
		var pad := $InteractionLayer/Pad as Control
		var offset: Vector2 = local_point - pad.size * 0.5
		if absf(offset.x) < absf(offset.y):
			if offset.y < 0:
				return TouchCode.Pad.UP
			return TouchCode.Pad.DOWN
		if offset.x < 0:
			return TouchCode.Pad.LEFT
		return TouchCode.Pad.RIGHT
	return int(control.get("key"))


## 按下与拖动都走这里：指针落到的区域决定当前按住的键（见 `_hold`）。
## 抬起不在这里——`_input` 才有屏幕坐标，能判「抬手点是否还在按钮里」。
func _on_control_input(event: InputEvent, control: Control) -> void:
	var holding := false
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and \
			event.device != InputEvent.DEVICE_ID_EMULATION:
		holding = event.pressed
		if holding and _pointer_index != -1:
			# 上一次按下的抬起事件可能已丢失（页面被收起／禁用）：这里自愈一次，
			# 否则面板会一直卡在「按住」状态，后续点击全部被忽略。
			_release_pointer()
		if holding:
			_pointer_index = -2
	elif event is InputEventScreenTouch:
		holding = event.pressed and not event.canceled
		if holding and _pointer_index != -1:
			_release_pointer()
		if holding:
			_pointer_index = event.index
	elif event is InputEventMouseMotion:
		# 触屏会同时给出模拟鼠标事件（device 为 −1），那一路不能当成第二个指针。
		if _pointer_index != -2 or event.device == InputEvent.DEVICE_ID_EMULATION:
			return
		holding = true
	elif event is InputEventScreenDrag:
		if _pointer_index != event.index:
			return
		holding = true
	else:
		return
	if not holding:
		return
	_hold(control, key_at(control, event.position))


## 按住态的唯一入口。方向键（`$Pad`）的键只跟「指针现在落进哪颗方向键的响应区」变：
## - 出界或落回同一颗方向键（`key` 为 0／同键）：什么都不发，方向、点亮态与跑步状态一起保持；
##   原生 `EFC_mainTouchKEY2` 对命中不到任何响应区的点一个键都不发，`EFC_mainKeyPRESS` 又按
##   `current_key_code` 去重，点亮态比的也是它（`EFC_mainTouchBUTTON1`）。
## - 落进另一颗方向键：**先**报新键 `key_pressed`、**再**报旧键 `key_released`。顺序是刻意的：
##   野外按住走是一份方向栈（`field_runtime._walk_stack`），栈一空就把跑步状态清掉；先按新的，
##   栈里始终留着一个方向，「跑着换向不掉回走、抬起手指才停」这条行为才成立。
## 点按钮不吃这一套：只更新按下态，等正确的抬起才报（见 `_release_pointer`）。
func _hold(control: Control, key: int) -> void:
	var arrow := control == $InteractionLayer/Pad or DIRECTIONS.has(_pressed_key)
	if not arrow:
		if control == _pressed_control and key == _pressed_key:
			return
		_pressed_control = control
		_pressed_key = key
		present(_style, key)
		return
	if key == _pressed_key or not DIRECTIONS.has(key):
		return
	var previous := _pressed_key
	_pressed_control = control
	_pressed_key = key
	present(_style, key)
	key_pressed.emit(key)
	if DIRECTIONS.has(previous):
		key_released.emit(previous)


## 要点亮哪一颗：方向键的响应区在 `Pad` 上，按住的键是方向时反过来找对应的那颗箭头。
func _lit_control() -> Control:
	if DIRECTIONS.has(_pressed_key):
		return _arrow_for(_pressed_key)
	return _pressed_control


func _arrow_for(key: int) -> Control:
	for button: Dictionary in _buttons:
		if int(button.key) == key:
			return button.node
	return null


static func field_style(map_group: int, game_mode: int = 12) -> int:
	if map_group == 6:
		return Style.FIELD_GUILD
	if game_mode in [25, 26]:
		return Style.FIELD_TOWN
	return Style.FIELD_WILD


func present(style: int, pressed_key: int) -> void:
	if style != _style:
		_style = style
		_rebuild()
	held_key = _pressed_key
	if pressed_key != 0:
		held_key = pressed_key
	var lit := _lit_control()
	for button: Dictionary in _buttons:
		# 按下态只认「手指下那颗控件」：MENU 与 CLR 共用 -16，按键码点亮会把两颗一起点亮。
		button.node.set_pressed(button.node == lit)
	visible = style != 0


func _rebuild() -> void:
	_buttons.clear()
	$InteractionLayer/Pad.visible = _style & Mask.PAD != 0
	for host: Node in _control_hosts():
		for button in host.get_children():
			if button == $InteractionLayer/Pad:
				continue
			button.visible = _style & button.style_mask != 0
			if not button.visible:
				continue
			_buttons.append({"key": button.key, "node": button, "sprites": button.sprites})
