extends "res://tests/unit/gut_case.gd"

## 状态页能力分配：确认窗是标准 Box2 选择页（默认「否」），模型按原生
## `Param_abilPlus`／`Param_abilApply` 的规则一次一点、上限 240；
## 真实菜单里的全流程（进分配 → 加点 → 确认窗 → 应用／取消，含鼠标路径）也在这一份里。
## （原先拆在 `test_status_allocation.gd` 与 `test_status_allocation_flow.gd`，这里并成一份。）

const ConfirmationScene = preload("res://game/menu/status/status_confirmation/status_confirmation.tscn")
const MenuScene = preload("res://game/menu/screen/menu/menu.tscn")
const Menu = preload("res://game/menu/screen/menu_model/menu_model.gd")
const Story = preload("res://game/field/runtime/story_runtime/story.gd")


func _visible_glyphs(number: Control) -> int:
	var count := 0
	for glyph: Control in number.get_node("Glyphs").get_children():
		if glyph.visible:
			count += 1
	return count


func test_confirmation_is_a_box2_select_defaulting_to_no() -> void:
	var dialog: Control = ConfirmationScene.instantiate()
	add_child_autofree(dialog)
	var chosen: Array[bool] = []
	dialog.chosen.connect(func(accepted: bool) -> void: chosen.append(accepted))
	dialog.present_confirmation("要分配能力点吗?")
	assert_eq([dialog.form(), dialog.selection(), dialog.kind], [1, 1, 1],
		"原生层 5：Box2 选择页、光标默认「否」")
	var yes: Button = dialog.get_node("WindowFrame/Bounds/Content/Layout/ConfirmBody/Yes")
	yes.pressed.emit()
	assert_eq([dialog.selection(), chosen.size()], [0, 0], "第一次点只把光标移到「是」")
	yes.pressed.emit()
	assert_eq(chosen, [true] as Array[bool], "光标已在「是」，第二次点才确认")


func test_preview_spends_one_point_and_apply_writes_it_back() -> void:
	var progress: Dictionary = Story.initial_progress(0, 2)
	progress["parameter"]["development"]["points"] = 2
	var first := Menu.status_allocation_preview(progress, [0, 0, 0], 2)
	assert_eq([first.ok, first.pending], [true, [0, 0, 1]], "一次 OK 只加一点")
	var second := Menu.status_allocation_preview(progress, first.pending, 2)
	assert_eq([second.ok, second.remaining], [true, 0], "第二点用完后余 0")
	assert_false(Menu.status_allocation_preview(progress, second.pending, 2).ok,
		"没有可用点数时不能再加")
	var applied := Menu.apply_status_allocation(progress, second.pending)
	var development: Dictionary = applied.progress["parameter"]["development"]
	assert_eq([applied.ok, applied.spent, development["points"], development["allocated"][2]],
		[true, 2, 0, 2], "应用后待分配点写进已分配值、可用点扣光")


func test_preview_stops_at_the_native_cap() -> void:
	var progress: Dictionary = Story.initial_progress(0, 2)
	progress["parameter"]["development"]["points"] = 1
	progress["parameter"]["development"]["allocated"][0] = 239
	var preview := Menu.status_allocation_preview(progress, [0, 0, 0], 0)
	assert_true(preview.ok)
	assert_true(Menu.apply_status_allocation(progress, preview.pending).ok)
	assert_eq(progress.parameter.development.allocated[0], 240)
	progress.parameter.development.points = 1
	assert_false(Menu.status_allocation_preview(progress, [0, 0, 0], 0).ok,
		"已分配值到 240 后不能再加")


func test_allocation_flow_in_the_real_menu() -> void:
	var assets := get_node("/root/AssetCatalog")
	var menu: Control = MenuScene.instantiate()
	add_child_autofree(menu)
	var progress: Dictionary = Story.initial_progress(0, 2)
	progress["parameter"]["development"]["points"] = 10
	progress["parameter"]["preferredMastery"] = 3
	menu.bind(menu_fixture_story(progress), assets.load_gameplay_catalog(), null)
	menu.status_navigation_open = true
	menu._select_status_attribute(0)
	assert_true(menu.status_allocation_open, "在主角页选卡后进入分配")
	# 原生 `Menu_battleDrawIcon0`：立绘左下角画当前流派的 13×13 图标。
	var mastery_icon: Control = menu.get_node("status/MasteryIcon")
	assert_true(mastery_icon.visible and menu._status_attribute_frames.size() == 6 and
		mastery_icon.texture == menu._status_attribute_frames[3], "立绘左下画出流派图标")
	# 原生 `JC_grpSetCHANGE(0, 0, 0xFF00FF)` 是数字图的透明色键，不是数字颜色：保持原色。
	var card_number: Control = menu.get_node("status/Cards/Card0/Number")
	var metric_number: Control = menu.get_node("status/Metric0/Number")
	assert_eq([card_number.modulate, metric_number.modulate],
		[Color(1, 1, 1, 1), Color(1, 1, 1, 1)], "能力卡与资料数字不被染成品红")
	var status: Control = menu.get_node("status")
	var points_number: Control = status.get_node("Points/Number")
	assert_eq(_visible_glyphs(points_number), 2, "余点行先显示 10（两位）")
	status.handle_key("Enter")
	assert_eq([menu.pending_status_allocation, _visible_glyphs(points_number)],
		[[1, 0, 0], 1], "加点后余点立刻从 10 减到 9")
	status.handle_key("ArrowRight")
	status.handle_key("Enter")
	assert_eq(menu.pending_status_allocation, [1, 1, 0],
		"Enter 加一点，左右只移光标，第二点加到第二张卡")
	status.handle_key("Escape")
	assert_true(menu.status_confirmation_open, "有待分配点时 CLR 开确认窗")
	var confirmation: Control = menu.get_node("status_confirmation")
	assert_true(confirmation.is_transitioning(), "确认窗打开时先播开窗动画")
	assert_false(status._status_portrait_request().is_empty(),
		"确认窗开着时立绘仍然有请求（不消失）")
	confirmation.get_node("WindowFrame/AnimationPlayer").advance(1.0)
	assert_eq(confirmation.selection(), 1, "确认窗默认停在「否」")
	status.handle_key("ArrowLeft")
	assert_eq(confirmation.selection(), 0, "第一次按左只把光标移到「是」")
	status.handle_key("Enter")
	confirmation.get_node("WindowFrame/AnimationPlayer").advance(1.0)
	var development: Dictionary = menu.story_runtime.progress["parameter"]["development"]
	assert_eq([menu.status_allocation_open, menu.status_confirmation_open,
		development["allocated"], int(development["points"])], [true, false, [1, 1, 0], 8],
		"确认「是」后待分配点写进已分配值、可用点从 10 扣到 8，仍停在能力分配页")
	assert_false(confirmation.visible, "关窗动画播完后确认窗隐藏")
	# 取消路径：再进分配、加一点、在确认窗直接回车（默认「否」）→ 待分配点清 0、数值不变。
	menu.status_navigation_open = true
	menu._select_status_attribute(1)
	status.handle_key("Enter")
	status.handle_key("Escape")
	confirmation.get_node("WindowFrame/AnimationPlayer").advance(1.0)
	status.handle_key("Enter")
	confirmation.get_node("WindowFrame/AnimationPlayer").advance(1.0)
	assert_eq([menu.status_confirmation_open, menu.status_allocation_open,
		menu.pending_status_allocation, int(development["points"])],
		[false, true, [0, 0, 0], 8], "确认「否」只退回待分配点、不写存档，仍停在分配页")
	# 鼠标：第一下点卡只选卡，第二下点当前卡才加一点。
	menu.status_navigation_open = true
	menu.status_allocation_open = false
	menu.pending_status_allocation.assign([0, 0, 0])
	var cards: Control = menu.get_node("status/Cards")
	cards.get_child(2).pressed.emit()
	assert_eq([menu.status_allocation_open, menu.selected_status_attribute], [true, 2],
		"点卡进分配并选中该卡")
	cards.get_child(2).pressed.emit()
	assert_eq(menu.pending_status_allocation, [0, 0, 1], "再点当前卡才加点")
	status.handle_key("Escape")
	confirmation.get_node("WindowFrame/AnimationPlayer").advance(1.0)
	status.handle_key("Enter")
	confirmation.get_node("WindowFrame/AnimationPlayer").advance(1.0)
	assert_eq(menu.pending_status_allocation, [0, 0, 0], "取消后待分配点清 0")
	assert_true(menu.status_allocation_open, "取消后仍停在能力分配页，不回 Status 顶层")
