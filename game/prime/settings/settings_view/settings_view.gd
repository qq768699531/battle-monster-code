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
const SettingRow = preload("res://game/prime/settings/settings_row/settings_row.gd")
const SCENE := 12
const ROW_COUNT := PrimeLayout.SETTINGS_ROW_COUNT
const OPEN_PHASE := PrimeLayout.WINDOW_PHASE.STABLE
## 未选中行的箭头用底槽色替换掉原调色板里的高亮色。
const NATIVE_TRACK_VALUE := Color("#196485")
const ARROW_SPRITES: Array[String] = ["common/ui_name/frame-001", "common/ui_name/frame-002"]
const ARROW_SOURCE_COLORS: Array[Color] = [Color("#00DBFF"), Color("#FFB251")]

signal region_pressed(key: int, repeats: int)
signal region_released

var _active_arrows: Array[Texture2D] = []
var _inactive_arrows: Array[Texture2D] = []
var _catalog: Object
var _selected := 0

func configure(catalog: Object) -> bool:
	_catalog = catalog
	if not _load_arrows(catalog):
		return false
	for index in range(ROW_COUNT):
		var row: Node2D = _rows.get_child(index)
		row.configure(catalog)
	return window.configure_footer(catalog, WindowTransition.FooterSlot.LEFT, Footer.Glyph.OK) and \
		window.configure_footer(catalog, WindowTransition.FooterSlot.RIGHT, Footer.Glyph.BACK)


## 输入由设置行、窗口页脚及外部触控面板各自的控件处理。
func regions(_paint: Dictionary) -> Array[Dictionary]:
	return []


func live_regions(_paint: Dictionary) -> Array[Dictionary]:
	return []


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
	var interactive := state == OPEN_PHASE and \
		int(paint.get("modal_state", 0)) == 0 and int(paint.get("warning_kind", 0)) == 0
	window.set_footer_interactive(WindowTransition.FooterSlot.LEFT, interactive and window_keys)
	window.set_footer_interactive(WindowTransition.FooterSlot.RIGHT, interactive and window_keys)
	# 行文字每帧都填：首次打开的第一帧就得有字，不能等相位爬满 4（那时窗已经淡入了）。
	# 内容显隐由窗口组件根据播放器的相位处理，页面不按相位扣文字。
	_selected = int(paint.get("settings_selected", 0))
	for index in range(ROW_COUNT):
		_rows.get_child(index).present(paint.settings, _selected,
			_active_arrows, _inactive_arrows, interactive)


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


func _on_footer_pressed(slot: int) -> void:
	var key := TouchCode.Key.BACK
	if slot == WindowTransition.FooterSlot.LEFT:
		key = TouchCode.Key.OK
	region_pressed.emit(key, 1)


func _on_footer_released() -> void:
	region_released.emit()


func _on_row_interaction(setting: SettingRow.Setting, action: SettingRow.Interaction) -> void:
	match action:
		SettingRow.Interaction.SELECT:
			var key := TouchCode.Pad.DOWN
			if int(setting) < _selected:
				key = TouchCode.Pad.UP
			region_pressed.emit(key, maxi(1, absi(int(setting) - _selected)))
		SettingRow.Interaction.DECREASE:
			region_pressed.emit(TouchCode.Pad.LEFT, 1)
		SettingRow.Interaction.INCREASE:
			region_pressed.emit(TouchCode.Pad.RIGHT, 1)
		SettingRow.Interaction.RELEASE:
			region_released.emit()
