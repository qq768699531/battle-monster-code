extends Node2D
## 触控面板：方向盘与 OK／CLR 都是真实 `Control`，按下／抬起由控件自己的 `gui_input` 报出键码。
##
## 方向盘整块是 `Pad`（按触点相对中心算四向），四个方向键只是它的贴图与按下动效，键码相同；
## 页面按钮（OK／CLR／菜单自带的页按钮）各用自己根节点上的 `key`。没有坐标命中表：
## 谁被点到，谁就报自己的键。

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


func _wire_controls() -> void:
	for control: Control in _controls():
		var id := control.get_instance_id()
		if not _wired.has(id):
			control.gui_input.connect(_on_control_input.bind(control))
			_wired[id] = true
		# 面板控件天生可点；宿主想让它只画不接点击时调 `set_interactive(false)`。
		control.mouse_filter = Control.MOUSE_FILTER_STOP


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
	if not value and _pointer_index != -1:
		_release_pointer()
	for control: Control in _controls():
		control.mouse_filter = Control.MOUSE_FILTER_STOP if value \
			else Control.MOUSE_FILTER_IGNORE


## `Menu_win_Box_DrawKeyInfo:12`：只有 style 含 `WINDOW_KEYS` 才在窗口内画 OK／BACK，
## 这时 `EFC_mainTouchDRAW` 在 `:29` 直接跳过方向盘与页面按钮。
static func draws_window_keys(style: int) -> bool:
	return style & Mask.WINDOW_KEYS != 0


func _input(event: InputEvent) -> void:
	if _pointer_index == -1:
		return
	if event is InputEventScreenTouch and event.index == _pointer_index and \
			(not event.pressed or event.canceled):
		_release_pointer()
	elif event is InputEventMouseButton and _pointer_index == -2 and \
			event.button_index == MOUSE_BUTTON_LEFT and not event.pressed and \
			event.device != InputEvent.DEVICE_ID_EMULATION:
		_release_pointer()


func _notification(what: int) -> void:
	if _pointer_index != -1 and (what == NOTIFICATION_APPLICATION_FOCUS_OUT or \
			(what == NOTIFICATION_VISIBILITY_CHANGED and not is_visible_in_tree())):
		_release_pointer()


func _release_pointer() -> void:
	if _pointer_index == -1:
		return
	_pointer_index = -1
	var released := held_key
	present(_style, 0)
	if released != 0:
		key_released.emit(released)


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


func _on_control_input(event: InputEvent, control: Control) -> void:
	var pressing := false
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and \
			event.device != InputEvent.DEVICE_ID_EMULATION:
		pressing = event.pressed
		if pressing and _pointer_index != -1:
			return
		if pressing:
			_pointer_index = -2
	elif event is InputEventScreenTouch:
		pressing = event.pressed and not event.canceled
		if pressing and _pointer_index != -1:
			return
		if pressing:
			_pointer_index = event.index
	elif event is InputEventMouseMotion:
		if _pointer_index != -2 or event.device == InputEvent.DEVICE_ID_EMULATION:
			return
	elif event is InputEventScreenDrag:
		if _pointer_index != event.index:
			return
	else:
		return
	var key := key_at(control, event.position)
	if not pressing:
		return
	if key == held_key:
		return
	var previous := held_key
	present(_style, key)
	if previous != 0:
		key_released.emit(previous)
	if key != 0:
		key_pressed.emit(key)


static func field_style(map_group: int, game_mode: int = 12) -> int:
	if map_group == 6:
		return Style.FIELD_GUILD
	return Style.FIELD_TOWN if game_mode in [25, 26] else Style.FIELD_WILD


func present(style: int, pressed_key: int) -> void:
	if style != _style:
		_style = style
		_rebuild()
	held_key = pressed_key
	for button: Dictionary in _buttons:
		button.node.set_pressed(pressed_key == button.key)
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
