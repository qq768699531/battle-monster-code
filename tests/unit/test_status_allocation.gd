extends "res://tests/unit/gut_case.gd"

## 状态页能力分配：确认窗是标准 Box2 选择页（默认「否」），模型按原生
## `Param_abilPlus`／`Param_abilApply` 的规则一次一点、上限 239。

const ConfirmationScene = preload("res://game/menu/status/status_confirmation/status_confirmation.tscn")
const Menu = preload("res://game/menu/screen/menu_model/menu_model.gd")
const Story = preload("res://engine/data/story/story.gd")


func test_confirmation_is_a_box2_select_defaulting_to_no() -> void:
	var dialog: Control = ConfirmationScene.instantiate()
	add_child_autofree(dialog)
	var chosen: Array[bool] = []
	dialog.chosen.connect(func(accepted: bool) -> void: chosen.append(accepted))
	dialog.present_confirmation("要分配能力点吗?")
	assert_eq([dialog.form(), dialog.selection(), dialog.kind], [1, 1, 1],
		"原生层 5：Box2 选择页、光标默认「否」")
	var yes: Button = dialog.get_node("Content/Yes")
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
	progress["parameter"]["development"]["allocated"][0] = Menu.STATUS_ATTRIBUTE_MAX
	assert_false(Menu.status_allocation_preview(progress, [0, 0, 0], 0).ok,
		"已分配值到 239 后不能再加")
