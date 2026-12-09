extends RefCounted
## Prime 几何、文字定位、输入区域与窗口相位的计算，不绘制页面。
## `follow_window_title` 是唯一会写控件的一处（跟着开合窗框改标题偏移）。

const PANEL := Rect2i(86, 14, 228, 212)
const SETTINGS_ROW_COUNT := 5
const UI_THEME = preload("res://engine/ui/native_label/ui_theme.tres")
const TextLayout = preload("res://engine/ui/native_text_layout/native_text_layout.gd")
const WindowGeometry = preload("res://engine/ui/window_transition/window_geometry.gd")
const TEXT_CELL_HEIGHT := TextLayout.TEXT_CELL_HEIGHT
const ICON_WIDTHS := [15, 31, 36, 38, 40, 24, 42, 36, 42, 35, 15, 29, 10]
## prime 页面的面板按钮键码（正数）。负数码统一用 `TouchCode.Key`／`TouchCode.Pad`。
## 48 是窗口页脚的中键（原生 `Menu_win_Box_DrawKeyInfo` 里的 `EFC_mainTouchSET(48, 1, …)`）：
## 键码固定，图标由 `EFC_mainTouchSTYLE` 的位选（0x40＝DELETE、0x80000＝FAVOURITE／加喜欢），
## 所以调用处按自己的动作挑图标，不把 48 当删除键。
## 可见中键统一由空格／手柄 X 触发；Enter/A 与 Esc/B 仍分别负责确认与返回。
enum PanelKey {
	MIDDLE = 48,
}

## 数字键绕开 Prime 对原生数字键码的方向键归一化。
const NUMBER_PAD_DIGIT_0 := preload("res://engine/input/virtual_number_pad.gd").DIGIT_0
const NUMBER_PAD_KEYS := [NUMBER_PAD_DIGIT_0 + 1, NUMBER_PAD_DIGIT_0 + 2,
	NUMBER_PAD_DIGIT_0 + 3, NUMBER_PAD_DIGIT_0 + 4, NUMBER_PAD_DIGIT_0 + 5,
	NUMBER_PAD_DIGIT_0 + 6, NUMBER_PAD_DIGIT_0 + 7, NUMBER_PAD_DIGIT_0 + 8,
	NUMBER_PAD_DIGIT_0 + 9, TouchCode.Key.BACK, NUMBER_PAD_DIGIT_0, TouchCode.Key.OK]


static func control_rect(control: Control, parent: Rect2i = Rect2i()) -> Rect2i:
	var start := Vector2(parent.position) + Vector2(parent.size) * Vector2(
		control.anchor_left, control.anchor_top) + Vector2(control.offset_left, control.offset_top)
	var end := Vector2(parent.position) + Vector2(parent.size) * Vector2(
		control.anchor_right, control.anchor_bottom) + Vector2(control.offset_right, control.offset_bottom)
	return Rect2i(Vector2i(start), Vector2i(end - start))

static var FONT_SIZE: int:
	get: return UI_THEME.default_font_size
static var UI_FONT: Font:
	get: return UI_THEME.default_font


## 折行按可见正文量宽度；颜色跨度处理由 NativeTextLayout 负责。
static func wrap_text(text: String, width: float, font: Font) -> Array[String]:
	return TextLayout.wrap_text(text, width, font, FONT_SIZE)


## 正文可用宽：内容框宽加上 `Lines` 控件自身的左右内缩（各页把正文左右留白写在场景偏移里）。
static func content_text_width(content_width: float, lines: Control) -> int:
	return int(content_width + lines.offset_right - lines.offset_left)


static func _region(key: int, rect: Rect2i) -> Dictionary:
	return {"x": rect.position.x, "y": rect.position.y, "width": rect.size.x,
		"height": rect.size.y, "key": key, "repeats": 1}


static func menu_geometry(bounds: Control, buttons: VBoxContainer, footers: Array[Control]) -> Dictionary:
	var panel := _tree_or_local_rect(bounds)
	var rects: Array[Rect2i] = []
	if buttons.is_inside_tree():
		buttons.notification(Container.NOTIFICATION_SORT_CHILDREN)
		for button: Control in buttons.get_children():
			rects.append(Rect2i(button.get_global_rect()))
	else:
		var column := control_rect(buttons, panel)
		var y := column.position.y
		for button: Control in buttons.get_children():
			var minimum := Vector2i(button.get_combined_minimum_size())
			rects.append(Rect2i(column.position.x, y, column.size.x, minimum.y))
			y += minimum.y + buttons.get_theme_constant("separation")
	var footer_rects: Array[Rect2i] = []
	for footer in footers:
		footer_rects.append(_tree_or_local_rect(footer, panel))
	return {"panel": panel, "buttons": rects, "footers": footer_rects}


static func _tree_or_local_rect(control: Control, parent: Rect2i = Rect2i()) -> Rect2i:
	if control.is_inside_tree():
		return Rect2i(control.get_global_rect())
	return control_rect(control, parent)


static var _scene_geometries: Dictionary = {}


# 网络页（未知岛／邮箱／市场）共用：静态取几何时实例一次页面，读取其真实控件矩形。
static func scene_geometry(scene_path: String) -> Dictionary:
	if not _scene_geometries.has(scene_path):
		var page: Node = load(scene_path).instantiate()
		_scene_geometries[scene_path] = page.layout_geometry()
		page.free()
	return _scene_geometries[scene_path]


static func page_geometry(page: Node) -> Dictionary:
	var footers: Array[Control] = []
	footers.append(page.get_node("Bounds/Accept") as Control)
	footers.append(page.get_node("Bounds/Back") as Control)
	return menu_geometry(page.get_node("Bounds") as Control,
		page.get_node("Bounds/BodyClip/Body/Buttons") as VBoxContainer, footers)


static func menu_regions(data: Dictionary, selected: int, state: int) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if state != WINDOW_PHASE.STABLE:
		return result
	for index in range(data.buttons.size()):
		var region := _region(selection_key(index, selected), data.buttons[index])
		region.repeats = maxi(1, absi(index - selected))
		result.append(region)
	if state == WINDOW_PHASE.STABLE:
		result.append(_region(TouchCode.Key.OK, data.footers[0]))
		result.append(_region(TouchCode.Key.BACK, data.footers[1]))
	return result


static func selection_key(index: int, selected: int) -> int:
	if index == selected:
		return TouchCode.Key.OK
	if index < selected:
		return TouchCode.Pad.UP
	return TouchCode.Pad.DOWN


static func nonnegative_integer_text(value: Variant) -> String:
	if value is int and int(value) >= 0:
		return str(int(value))
	return "--"


static func box4_footer_rect(panel: Rect2i, icon: int) -> Rect2i:
	var position_x := panel.end.x - 46
	if icon == 0:
		position_x = panel.position.x + 4
	return Rect2i(position_x, panel.end.y - 15, 42, 12)


static func box4_footer_regions(panel: Rect2i) -> Array[Dictionary]:
	return [_region(TouchCode.Key.OK, box4_footer_rect(panel, 0)), _region(TouchCode.Key.BACK, box4_footer_rect(panel, 1))]


static func window_rect(rect: Rect2i, state: int, title_height: int = 16) -> Rect2i:
	if state in [-3, -2, 1]:
		var height := title_height + 6
		return Rect2i(rect.position.x, int((240 - height) / 2), rect.size.x, height)
	if state in [-1, 2]:
		return Rect2i(rect.position - Vector2i(0, 6), rect.size + Vector2i(0, 12))
	return rect


const BODY_PHASES := WindowGeometry.BODY_PHASES
const WINDOW_PHASE = preload("res://engine/ui/window_transition/window_transition.gd").BoxPhase


static func box4_window_rect(rect: Rect2i, state: int, collapsed_height: int = 22) -> Rect2i:
	return WindowGeometry.box4_window_rect(rect, state, collapsed_height)


static func phase_alpha(state: int) -> float:
	return WindowGeometry.phase_alpha(state)


static func follow_window_title(title: Control, delta_y: float, applied_delta: float) -> float:
	return WindowGeometry.follow_window_title(title, delta_y, applied_delta)


static func box4_window_frame(size: Vector2i) -> Rect2i:
	return WindowGeometry.box4_window_frame(size)
