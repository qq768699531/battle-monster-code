extends "res://tests/unit/gut_case.gd"

## Prime 的窗口／模态框／栏位弹跳相位按时间推进（原生一步 50 ms），不再按逻辑帧数累加。

const Context = preload("res://game/prime/data/runtime_state/runtime_state.gd")


func test_window_phases_follow_time() -> void:
	var context: RefCounted = Context.new()
	context.window_state = 1
	context.advance_phases(0.02)
	assert_eq(context.window_state, 1, "不到一步还在相位 1")
	context.advance_phases(0.04)
	assert_eq(context.window_state, 2, "累计 60 ms 进相位 2")
	context.advance_phases(0.05)
	assert_eq(context.window_state, 3, "再一步进相位 3")
	context.advance_phases(0.20)
	assert_eq(context.window_state, 4, "相位到 4 就停住")


func test_closing_phases_and_modal_use_the_same_step() -> void:
	var context: RefCounted = Context.new()
	context.window_state = -1
	context.advance_phases(0.06)
	assert_eq(context.window_state, -2, "收窗相位同样按时间走")
	context.modal_state = 1
	context.advance_phases(0.11)
	assert_eq(context.modal_state, 3, "模态框相位按时间推进")


func test_slot_bounce_only_runs_while_active() -> void:
	var context: RefCounted = Context.new()
	context.advance_slot_bounce(0.12, false)
	assert_eq(context.slot_bounce_phase(), 0, "不活跃时弹跳不累计")
	context.advance_slot_bounce(0.12, true)
	assert_eq(context.slot_bounce_phase(), 2, "活跃时按时间走到第 2 步")


## 换选中栏位时页面把 `slot_animation_phase` 清零：同一个计时器要能重新起跳。
func test_slot_bounce_restarts_when_the_page_resets_the_phase() -> void:
	var context: RefCounted = Context.new()
	context.advance_slot_bounce(0.5, true)
	assert_eq(context.slot_bounce_phase(), 3, "走满停在末相位")
	context.advance_slot_bounce(0.2, true)
	assert_eq(context.slot_bounce_phase(), 3, "停在末相位后不再变化")
	context.slot_animation_phase = 0
	context.advance_slot_bounce(0.06, true)
	assert_eq(context.slot_bounce_phase(), 1, "清零后重新按时间走到第 1 步")
