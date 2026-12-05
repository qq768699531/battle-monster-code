extends "res://tests/unit/gut_case.gd"

const BoxScene = preload("res://engine/ui/confirm_box/confirm_box.tscn")
const Box = preload("res://engine/ui/confirm_box/confirm_box.gd")
const Msg = preload("res://engine/ui/msg/msg.gd")

var _box


func before_each() -> void:
	super()
	_box = BoxScene.instantiate()
	add_child_autofree(_box)


## 原生 `Menu_win_Box2_DrawSelect`：窗高 `13 × 折行数 + 33 + 11`，点线在正文末行下 5 px，
## 两颗 44×16 键在点线下 5 px；确定页换成一颗居中键。
func test_select_layout_matches_the_native_box2() -> void:
	_box.present_select("要逃跑吗?")
	var yes: Button = _box.get_node("ContentClip/ConfirmBody/Yes")
	var no: Button = _box.get_node("ContentClip/ConfirmBody/No")
	var confirm: Button = _box.get_node("ContentClip/ConfirmBody/Confirm")
	assert_eq(_box.window_size, Vector2i(160, 13 + 33 + 11), "单行 160 窗高 57")
	assert_eq([_box.get_node("ContentClip/ConfirmBody/Divider").offset_top, yes.offset_top], [29.0, 34.0],
		"点线与按键按 ConfirmLayout 的 5 px 间隔摆")
	assert_eq([yes.visible, no.visible, confirm.visible], [true, true, false],
		"选择页是「是／否」，没有确定键")


## 几何由脚本落定，不依赖实例根上的场景覆盖：导出转二进制时覆盖一旦丢掉，
## Content 会退化成 0×0、正文与是/否全叠在原点（导出版本里出现过）。
func test_select_geometry_comes_from_the_script() -> void:
	_box.present_select("前往飞艇吗?", 0)
	var content: Control = _box.get_node("ContentClip")
	var body: Control = content.get_node("ConfirmBody")
	var lines: Control = body.get_node("Lines")
	assert_eq([content.size, lines.offset_left, lines.offset_right,
		body.get_node("Yes").position.x, body.get_node("No").position.x],
		[Vector2(154, 51), 8.0, -8.0, 18.0, 98.0],
		"窗宽、正文留白与是/否位置都由脚本给")
	assert_eq(body.size, Vector2(160, 57), "正文按完整窗框布局")
	assert_eq(body.get_parent(), content, "正文父节点由场景声明")


func test_open_and_close_clip_content_above_box2_bottom_border() -> void:
	_box.present_select("要逃跑吗?", 1)
	var frame: Control = _box.get_node("WindowFrame/Bounds")
	var content: Control = _box.get_node("ContentClip")
	var player: AnimationPlayer = _box.get_node("WindowFrame/AnimationPlayer")
	_box.open_window()
	player.advance(0.05)
	assert_true(content.clip_contents)
	assert_eq(content.mouse_filter, Control.MOUSE_FILTER_IGNORE, "裁剪容器不阻挡触控")
	assert_eq(content.get_rect(), frame.get_rect().grow(-3.0), "展开时裁剪到三层边框内侧")
	_box.set_chrome_alpha(0.5)
	assert_almost_eq(content.modulate.a, 0.5, 0.001, "内容跟随窗口透明度")
	_box.modulate.a = 0.5
	assert_almost_eq(content.modulate.a, 0.5, 0.001, "父节点淡出不改变局部透明度")
	_box.modulate.a = 1.0
	player.advance(0.1)
	_box.window.hide()
	assert_false(content.visible, "隐藏窗框时隐藏同级正文")
	_box.window.show()
	assert_true(content.visible, "恢复窗框时恢复同级正文")
	_box.close_window()
	player.advance(0.1)
	assert_eq(content.get_rect(), frame.get_rect().grow(-3.0), "收起时使用同一个裁剪边界")


func test_ok_form_swaps_to_the_single_confirm_key() -> void:
	_box.present_message("全部复活了")
	var confirm: Button = _box.get_node("ContentClip/ConfirmBody/Confirm")
	assert_eq([_box.form(), _box.get_node("ContentClip/ConfirmBody/Yes").visible,
		_box.get_node("ContentClip/ConfirmBody/Confirm").visible], [Box.Form.OK, false, true],
		"确定页只留确定键")
	assert_eq(confirm.get_node("Choice/Caption").text,
		_box.get_node("/root/AssetCatalog").text_message(Msg.SOURCE, Msg.Id.CONFIRM_OK),
		"确定键文案取原生 85／86 之外的 OK")


func test_status_matches_native_message_geometry_and_has_no_actions() -> void:
	var answers: Array = []
	_box.confirmed.connect(func() -> void: answers.append(true))
	_box.chosen.connect(func(_accepted: bool) -> void: answers.append(true))
	_box.present_status("连接中... -__")
	assert_eq(_box.window_size, Vector2i(160, 31), "DrawMessage 单行窗高 13 + 18")
	_box.accept()
	_box.cancel()
	assert_true(answers.is_empty(), "等待窗不能由确认／取消提前结束")
	_box.present_status("第一行\n第二行")
	assert_eq(_box.window_size, Vector2i(160, 44), "多行仍按 DrawMessage 定高")

## 通用对话框正文支持原生颜色码：带 `#C5` 的行走 Rich（逐字带色），控制码不进正文。
func test_body_accepts_native_color_codes() -> void:
	_box.present_message("#C5任务标题")
	var row: Control = _box.get_node("ContentClip/ConfirmBody/Lines").get_node("Line0")
	assert_true(row.get_node("Line/Normal/Rich").visible, "带颜色的行走 native_label")
	assert_false(row.get_node("Line/Normal/Plain").visible, "Plain 标签关闭")
	var line: Dictionary = row.get_node("Line/Normal/Rich").get("_line")
	assert_eq(String(line.glyphs[0].character), "任", "控制码不占字位")
	assert_eq(line.glyphs[0].color, Color8(0xFF, 0xFF, 0x00), "首字是调色板 5 的黄")


## 收窗动画播完要真正隐藏：否则下一次 `open_window()` 会和上一单残留的 `transition_finished`
## 抢同一个窗口，表现为付款窗一闪而过、购买完毕窗瞬间消失（NET 连续购买那次）。
func test_close_hides_the_window() -> void:
	_box.present_select("要购买吗?", 1)
	_box.show()
	_box.open_window()
	_box.get_node("WindowFrame/AnimationPlayer").advance(1.0)
	_box.close_window()
	_box.get_node("WindowFrame/AnimationPlayer").advance(1.0)
	assert_false(_box.visible, "关窗动画播完后隐藏")