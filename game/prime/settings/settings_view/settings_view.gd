extends Control

@onready var window: Control = $Window
@onready var _rows: Control = $Body/Rows
## 环境设定页：原生 Box4 窗框、五行选项与标题／页脚。
##
## 窗口主体复用 `components/window_transition.tscn`：正文尺寸由场景里的 `window.window_size`
## （原生 228×208）声明，paint 携带公共场景播放器的开合轨道值。标题在 `Bounds` 里，
## 选项行按正文内框裁切；页脚独立于正文裁切区，跟随窗口底部移动。
## 页脚 OK／BACK 图标本身就是原生的窗口内按键行（`Menu_win_Box_DrawKeyInfo`），只有
## paint 里的 `settings_touch_style` 含 `Mask.WINDOW_KEYS` 时才画；游戏内 OPTION 的 style 35
## 不画它，改用窗外的半透明摇杆与 OK／CLR。

const Msg = preload("res://engine/ui/msg/msg.gd")
const WindowTransition = preload("res://engine/ui/window_transition/window_transition.gd")
const Footer = preload("res://engine/ui/window_footer/window_footer.gd")
const PrimeLayout = preload("res://game/prime/ui/layout/layout.gd")
const TouchControls = preload("res://game/field/runtime/touch_controls/touch_controls.gd")
const TOUCH_CONTROLS := preload("res://game/field/runtime/touch_controls/touch_controls.tscn")
const SCENE := 12
const ROW_COUNT := PrimeLayout.SETTINGS_ROW_COUNT
const OPEN_PHASE := PrimeLayout.WINDOW_PHASE.STABLE
## 原生 style 35（`EFC_mainTouchDRAW` 的 `style & 1`）只画半透明方向盘与 OK／CLR：
## 命中区读 `components/touch_controls.tscn` 里摆好的控件矩形，不另抄一套坐标。
const TOUCH_DIRECTIONS := {"Left": TouchCode.Pad.LEFT, "Up": TouchCode.Pad.UP,
	"Right": TouchCode.Pad.RIGHT, "Down": TouchCode.Pad.DOWN}
const TOUCH_KEYS := {"Confirm": TouchCode.Key.OK, "Clear": TouchCode.Key.BACK}
## 未选中行的箭头用底槽色替换掉原调色板里的高亮色。
const NATIVE_TRACK_VALUE := Color("#196485")
const ARROW_SPRITES: Array[String] = ["common/ui_name/frame-001", "common/ui_name/frame-002"]
const ARROW_SOURCE_COLORS: Array[Color] = [Color("#00DBFF"), Color("#FFB251")]

var _active_arrows: Array[Texture2D] = []
var _inactive_arrows: Array[Texture2D] = []
var _touch_panel: Array[Dictionary] = []
var _catalog: Object

func configure(catalog: Object) -> bool:
	_catalog = catalog
	if not _load_arrows(catalog):
		return false
	for index in range(ROW_COUNT):
		_rows.get_child(index).configure(catalog)
	return window.configure_footer(catalog, WindowTransition.FooterSlot.LEFT, Footer.Glyph.OK) and \
		window.configure_footer(catalog, WindowTransition.FooterSlot.RIGHT, Footer.Glyph.BACK)


## 环境设定页自己的命中区：窗口内的 OK／BACK，或游戏内入口的面板（原生 `EFC_mainTouch` 两种 style）。
func regions(paint: Dictionary) -> Array[Dictionary]:
	if int(paint.get("scene", -1)) != SCENE:
		return []
	return live_regions(paint)


func live_regions(paint: Dictionary) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if not visible or int(paint.get("window_state", PrimeLayout.WINDOW_PHASE.HIDDEN)) != OPEN_PHASE:
		return result
	var selected: int = int(paint.get("settings_selected", 0))
	for index in range(ROW_COUNT):
		var row: Node2D = _rows.get_child(index)
		var areas := ["Select"]
		if index == selected:
			areas = ["Decrease", "Increase"]
		for area_name: String in areas:
			var key := -3
			if area_name == "Increase":
				key = -4
			elif index < selected:
				key = TouchCode.Pad.UP
			elif index != selected:
				key = TouchCode.Pad.DOWN
			var area: Control = row.get_node(area_name)
			var region := PrimeLayout._region(key, Rect2i(area.get_global_rect()))
			region.repeats = maxi(1, absi(index - selected))
			result.append(region)
	if TouchControls.draws_window_keys(_touch_style(paint)):
		result.append(PrimeLayout._region(TouchCode.Key.OK, window.footer_rect(WindowTransition.FooterSlot.LEFT)))
		result.append(PrimeLayout._region(TouchCode.Key.BACK, window.footer_rect(WindowTransition.FooterSlot.RIGHT)))
	else:
		result.append_array(_touch_panel_regions())
	return result


## 游戏内入口（原生 style 35）没有窗口内图标，底部改用面板：方向盘四向与 OK／CLR。
func _touch_panel_regions() -> Array[Dictionary]:
	if _touch_panel.is_empty():
		var probe: Node = TOUCH_CONTROLS.instantiate()
		for node_name: String in TOUCH_DIRECTIONS:
			var control: Control = probe.get_node(node_name)
			_touch_panel.append(PrimeLayout._region(TOUCH_DIRECTIONS[node_name],
				Rect2i(control.get_rect())))
		for node_name: String in TOUCH_KEYS:
			var control: Control = probe.get_node(node_name)
			_touch_panel.append(PrimeLayout._region(TOUCH_KEYS[node_name],
				Rect2i(control.get_rect())))
		probe.free()
	return _touch_panel


func _touch_style(paint: Dictionary) -> int:
	return int(paint.get("settings_touch_style", TouchControls.Style.PRIME_WINDOW))


func presentation_window() -> Control:
	return window


func present(paint: Dictionary) -> void:
	var state: int = int(paint.get("window_state", PrimeLayout.WINDOW_PHASE.HIDDEN))
	visible = paint.scene == SCENE and state not in [PrimeLayout.WINDOW_PHASE.CLOSED, PrimeLayout.WINDOW_PHASE.HIDDEN]
	if not visible:
		return
	window.present_player_phase(state)
	window.set_title(_catalog.text_message(Msg.SOURCE, Msg.Id.SETTINGS_TITLE))
	var window_keys := TouchControls.draws_window_keys(_touch_style(paint))
	window.set_footer_visible(WindowTransition.FooterSlot.LEFT, window_keys)
	window.set_footer_visible(WindowTransition.FooterSlot.RIGHT, window_keys)
	# 行文字每帧都填：首次打开的第一帧就得有字，不能等相位爬满 4（那时窗已经淡入了）。
	# 内容显隐由窗口组件根据播放器的相位处理，页面不按相位扣文字。
	var selected: int = int(paint.get("settings_selected", 0))
	for index in range(ROW_COUNT):
		_rows.get_child(index).present(index, paint.settings, selected,
			_active_arrows, _inactive_arrows)


func _load_arrows(catalog: Object) -> bool:
	_active_arrows.clear()
	_inactive_arrows.clear()
	for index in range(ARROW_SPRITES.size()):
		var sprite_id := ARROW_SPRITES[index]
		var arrow: Texture2D = catalog.load_sprite(sprite_id)
		if arrow == null or arrow.get_size() != Vector2(4, 5):
			push_error("Native Prime settings arrow is unavailable: %s" % sprite_id)
			return false
		var image := arrow.get_image()
		if image == null or image.get_size() != Vector2i(4, 5):
			push_error("Native Prime settings arrow image is invalid: %s" % sprite_id)
			return false
		var inactive := _inactive_arrow_image(image, index, sprite_id)
		if inactive == null:
			return false
		_active_arrows.append(arrow)
		_inactive_arrows.append(ImageTexture.create_from_image(inactive))
	return true


func _inactive_arrow_image(image: Image, index: int, sprite_id: String) -> Image:
	var inactive := image.duplicate()
	for y in range(5):
		for x in range(4):
			var pixel := image.get_pixel(x, y)
			if pixel.a == 0.0:
				continue
			if not pixel.is_equal_approx(ARROW_SOURCE_COLORS[index]):
				push_error("Native Prime settings arrow palette is invalid: %s" % sprite_id)
				return null
			inactive.set_pixel(x, y, NATIVE_TRACK_VALUE)
	return inactive


func _ready() -> void:
	window.set_content($Body)
	window.set_body_content(_rows)
