extends Node2D
## 触控面板：方向盘与 OK／CLR 都是真实 `Control`，按下／抬起由控件自己的 `gui_input` 报出键码。
##
## 方向盘整块是 `Pad`：指针落在哪一侧就报那一侧的方向，四颗方向键只是它的贴图与按下动效
## （它们自己不收点击，见 `_apply_filters`）；页面按钮（OK／CLR／菜单自带的页按钮）各用自己
## 根节点上的 `key`。没有坐标命中表：谁被点到，谁就报自己的键。
##
## 按住规则（鼠标与触屏走同一条路，见 `_input` 与 `_hold`）：指针按着期间，键只由「指针现在
## 落在哪个响应区」决定——换到别的方向先报 `key_released` 再报 `key_pressed`（按住不放也能
## 转向）；离开响应区立即报 `key_released`，按住走因此不会停不下来，面板也不留按住态。
## 点按钮不吃这一套：按下只画按下态，正确的抬起才报 `key_pressed`＋`key_released`。

signal key_pressed(key: int)
signal key_released(key: int)

@export var interactive := false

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
	_wire_controls()


## 页面在 `_ready` 里把额外按钮的容器交给本组件；之后再重建一次按钮表。
func set_extra_buttons(node: Node) -> void:
	_extras = node
	_wire_controls()
	if _style != -1:
		_rebuild()


func _control_hosts() -> Array[Node]:
	var hosts: Array[Node] = [self]
	if _extras != null and is_instance_valid(_extras):
		hosts.append(_extras)
	return hosts


## 可点＝STOP，不可点＝IGNORE。四颗方向键任何时候都不收点击：命中区是 `Pad` 整块——按在
## 箭头控件上会把拖动事件锁死在那颗控件里（鼠标／触控的拖动只发给按下时那颗），按着不放就
## 换不了向。
func _apply_filters(enabled: bool) -> void:
	for control: Control in _controls():
		var clickable := enabled and not _is_pad_arrow(control)
		control.mouse_filter = Control.MOUSE_FILTER_STOP if clickable else Control.MOUSE_FILTER_IGNORE


func _is_pad_arrow(control: Control) -> bool:
	return control != $Pad and DIRECTIONS.has(int(control.get("key")))


func _wire_controls() -> void:
	for control: Control in _controls():
		var id := control.get_instance_id()
		if not _wired.has(id):
			control.gui_input.connect(_on_control_input.bind(control))
			_wired[id] = true
	# 面板控件天生可点；宿主想让它只画不接点击时调 `set_interactive(false)`。
	_apply_filters(true)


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
	# 只在整窗失焦时清指针：页面收起只是 `visible = false`，抬起事件仍会经 `_input`
	# 进来；若这时替用户「松开」，按住 MENU／CLR 的按钮会在手指没抬时弹回。
	# 万一真的漏了抬起，`_on_control_input` 的下一次按下会自愈。
	if _pointer_index != -1 and what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		_release_pointer()


## 抬起：只有「正确的抬起」才触发后续事件——同一次按下的指针、且抬起点还在同一颗控件里。
## 拖出控件、指针不匹配、或页面切换导致的清理，都只清按下态，不报键。
## 方向盘是按住走：按下即报 key_pressed，抬起（或按住期间离开响应区，见 `_hold`）报
## key_released；其它按钮是点按，抬起才报 key_pressed。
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
	if control != null and is_instance_valid(control) and control.get_global_rect().has_point(point):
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
## 拖出控件范围就不算按键（原生按矩形判点，出界即抬起）。
func key_at(control: Control, local_point: Vector2) -> int:
	if not Rect2(Vector2.ZERO, control.size).has_point(local_point):
		return 0
	if control == $Pad:
		var pad := $Pad as Control
		var offset: Vector2 = local_point - pad.size * 0.5
		if absf(offset.x) < absf(offset.y):
			return TouchCode.Pad.UP if offset.y < 0 else TouchCode.Pad.DOWN
		return TouchCode.Pad.LEFT if offset.x < 0 else TouchCode.Pad.RIGHT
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


## 按住态的唯一入口。键只由「指针现在落在哪个响应区」决定：
## - 换了区：先松开旧键再按下新键，按住不放也能转向；
## - 落到区外（`key` 为 0）：立即松开，面板不留按住态；
## - 仍在同一颗点按钮里／同一颗里挪动：只更新按下态，等正确的抬起才报（见 `_release_pointer`）。
func _hold(control: Control, key: int) -> void:
	var direction_hold := control == $Pad or DIRECTIONS.has(_pressed_key)
	if direction_hold and key == _pressed_key and control == _pressed_control:
		return
	if direction_hold and DIRECTIONS.has(_pressed_key):
		key_released.emit(_pressed_key)
	_pressed_control = control
	_pressed_key = key
	present(_style, key)
	if direction_hold and DIRECTIONS.has(key):
		key_pressed.emit(key)


## 要点亮哪一颗：方向键的响应区在 `Pad` 上，按住的键是方向时反过来找对应的那颗箭头。
func _lit_control() -> Control:
	return _arrow_for(_pressed_key) if DIRECTIONS.has(_pressed_key) else _pressed_control


func _arrow_for(key: int) -> Control:
	for button: Dictionary in _buttons:
		if int(button.key) == key:
			return button.node
	return null


static func field_style(map_group: int, game_mode: int = 12) -> int:
	if map_group == 6:
		return Style.FIELD_GUILD
	return Style.FIELD_TOWN if game_mode in [25, 26] else Style.FIELD_WILD


func present(style: int, pressed_key: int) -> void:
	if style != _style:
		_style = style
		_rebuild()
	held_key = pressed_key if pressed_key != 0 else _pressed_key
	var lit := _lit_control()
	for button: Dictionary in _buttons:
		# 按下态只认「手指下那颗控件」：MENU 与 CLR 共用 -16，按键码点亮会把两颗一起点亮。
		button.node.set_pressed(button.node == lit)
	visible = style != 0


func _rebuild() -> void:
	_buttons.clear()
	for host: Node in _control_hosts():
		for button in host.get_children():
			if button == $Pad:
				continue
			button.visible = _style & button.style_mask != 0
			if not button.visible:
				continue
			_buttons.append({"key": button.key, "node": button, "sprites": button.sprites})
