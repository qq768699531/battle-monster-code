extends "res://tests/unit/gut_case.gd"

## 战斗页的操作权归属：敌方、AUTO、强制状态及立即行动都不接受手操选招。
## 各窗框借用的整屏布局载体必须是 IGNORE，避免非正文区域拦截其他控件的点击。

const Battle = preload("res://game/battle/combat/battle.gd")
const Fixtures = preload("res://tests/unit/gameplay_fixtures.gd")
const BattleView = preload("res://game/battle/presentation/battle_view/battle_view.gd")
const FieldScene = preload("res://game/battle/field/field.tscn")
const ActionsScene = preload("res://game/battle/combat/actions/actions.tscn")
const BattleActionScene = preload("res://game/battle/presentation/battle_action/battle_action.tscn")
const ItemsScene = preload("res://game/battle/combat/items/items.tscn")
const Presentation = preload("res://game/battle/presentation/presentation.gd")
const BattleScene = preload("res://game/battle/combat/battle.tscn")
const Menu = preload("res://game/menu/screen/menu_model/menu_model.gd")
const Story = preload("res://game/field/runtime/story_runtime/story.gd")
const MessageStack = preload("res://engine/ui/message_stack/message_stack.gd")

class NoticeCapture extends Control:
	var messages: Array[String] = []
	func push(_icon: int, text: String) -> void:
		messages.append(text)


class ResultCapture extends Control:
	signal finished
	signal display_finished
	func open(_model: RefCounted, _presentation: RefCounted, _progress: Dictionary,
			_title: int) -> bool:
		return true

class ClockView extends "res://game/battle/presentation/battle_view/battle_view.gd":
	var poison_completions := 0

	func _refresh_display() -> void:
		pass

	func _finish_poison() -> void:
		poison_completions += 1
		phase = "command"


func test_object_fade_has_one_clock_even_when_display_is_refreshed() -> void:
	var page: Control = BattleScene.instantiate()
	page.set_script(ClockView)
	add_child_autofree(page)
	page.battle = Battle.new([_ball(0), _ball(13)], [], func(_limit: int) -> int: return 0)
	page._display_balls = page.battle.presentation_balls()
	page.phase = "command"
	page._refresh_fade()
	page._fade_player.advance(0.075)
	var sampled: Dictionary = page._fade.duplicate()
	page._refresh_fade()
	assert_eq(page._fade, sampled, "画面刷新不得重复推进淡出")
	page._fade_player.pause()
	await get_tree().process_frame
	await get_tree().process_frame
	assert_eq(page._fade, sampled, "暂停播放器也暂停淡出")
	page._fade_player.play(&"fade")
	page._fade_player.advance(0.35)
	assert_almost_eq(page._fade[1], 7.0, 0.001, "由片段结束归到原生淡出上限")


func test_poison_wait_ends_on_the_scene_clock_without_frame_loss() -> void:
	var page: Control = BattleScene.instantiate()
	page.set_script(ClockView)
	add_child_autofree(page)
	page.phase = "poison"
	page._poison_player.play(&"poison")
	page._poison_player.advance(0.4)
	assert_eq(page.poison_completions, 0)
	page._poison_player.pause()
	await get_tree().process_frame
	await get_tree().process_frame
	assert_eq(page.poison_completions, 0, "暂停期间不能由脚本提前完成")
	page._poison_player.play(&"poison")
	page._poison_player.advance(0.4)
	assert_eq(page.poison_completions, 1, "原生16帧等待在0.8秒结束，不按渲染帧重数")

class TargetSelectionView:
	extends "res://game/battle/presentation/battle_view/battle_view.gd"

	var executed := false
	var executed_target := -1
	var executed_action := ""
	var observed_flashes: Array[Dictionary] = []

	func _ready() -> void:
		pass

	func _exit_tree() -> void:
		pass

	func _run(action: String, chosen_target: int) -> void:
		executed = true
		executed_action = action
		executed_target = chosen_target

	func _clear_buttons() -> void:
		pass

	func _refresh_display() -> void:
		if _action != null:
			observed_flashes.append_array(_action.flashes.duplicate(true))
			_action.clear_effects()


class TouchShortcutView:
	extends "res://game/battle/presentation/battle_view/battle_view.gd"

	var keys: Array[int] = []

	func _touch_command(key: int) -> void:
		keys.append(key)


class ReturnSelectionView:
	extends TargetSelectionView

	var return_started := false

	func _begin_poison() -> bool:
		return false

	func _next() -> void:
		pass

	func _state_25() -> void:
		return_started = true

## 战斗窗框的整屏布局载体（窗口内容区里铺满 400×240 的那个 Body）。
const CARRIERS := {
	"res://game/menu/party/party_detail/party_detail.tscn": "Body",
	"res://game/battle/presentation/result/result.tscn": "Body",
	"res://game/battle/presentation/sys_menu/sys_menu.tscn": "Body",
}

var CATALOG: GameplayData = Fixtures.battle_catalog()


func test_target_banner_fade_finishes_without_field_refresh() -> void:
	var field: Control = FieldScene.instantiate()
	add_child_autofree(field)
	var fade: AnimationPlayer = field._target_fade
	fade.play("target_fade")
	fade.advance(0.0)
	assert_eq(field._target_caption.modulate.a, 0.5)
	fade.advance(0.05)
	assert_almost_eq(field._target_caption.modulate.a, 0.75, 0.001, "目标横幅在帧间淡入")
	fade.advance(0.05)
	assert_eq(field._target_caption.modulate.a, 1.0, "目标横幅淡入无需战斗画面继续刷新")


func test_window_carriers_do_not_eat_panel_taps() -> void:
	# 只看场景文本里的属性，不例化，避免加载全部窗口。
	for path: String in CARRIERS:
		var text := FileAccess.get_file_as_string(path)
		var at := text.find("[node name=\"Body\" type=\"Control\"")
		assert_gt(at, 0, "%s 里找不到整屏布局载体 Body" % path)
		var block := text.substr(at, text.find("\n[", at + 1) - at)
		assert_true(block.contains("mouse_filter = 2"),
			"%s 的布局载体不该吃触控面板的点击" % path)


func test_battle_item_and_capture_windows_clip_body_on_open_and_close() -> void:
	var items: Control = ItemsScene.instantiate()
	add_child_autofree(items)
	var presentation := Presentation.new(AssetCatalog)
	var window: Control = items.get_node("Window")
	var player: AnimationPlayer = window.get_node("AnimationPlayer")
	var clip: Control = window.get_node("Bounds/Content")
	var body: Control = items._body
	assert_true(window.content_follows_window)
	assert_eq(body.mouse_filter, Control.MOUSE_FILTER_IGNORE)
	var original_size := body.size
	assert_true(clip.is_ancestor_of(items._body.cell(0)))
	assert_true(clip.clip_contents)
	for kind in ["capture", "item"]:
		assert_true(items.open_items(kind, {"inventory": {}, "parameter": {"moneyBalance": 0}}, presentation))
		for _sample in range(3):
			assert_almost_eq(clip.get_global_rect().end.y,
				window.window_rect().end.y + window.get_node("Bounds/Body").offset_bottom, 0.01)
			assert_eq(body.size, original_size, "正文尺寸在开窗时保持不变")
			player.advance(0.05)
		items.handle_key("Escape")
		for _sample in range(3):
			assert_almost_eq(clip.get_global_rect().end.y,
				window.window_rect().end.y + window.get_node("Bounds/Body").offset_bottom, 0.01)
			assert_eq(body.size, original_size, "正文尺寸在关窗时保持不变")
			player.advance(0.05)


func test_item_window_wraps_by_visible_grid_rows() -> void:
	var items: Control = ItemsScene.instantiate()
	items.get_node("Body").rows = 2
	add_child_autofree(items)
	items.open_items("item", {"inventory": {}}, Presentation.new(AssetCatalog))
	items.get_node("Window").advance_transition(0.5)
	assert_eq(items.slot_count(), 12)
	items.handle_key("ArrowUp")
	assert_eq(items.selected, 6)
	items.handle_key("ArrowDown")
	assert_eq(items.selected, 0)


func test_item_grid_first_press_selects_second_press_confirms_once() -> void:
	var items: Control = ItemsScene.instantiate()
	add_child_autofree(items)
	var window: Control = items.get_node("Window")
	var progress := {"inventory": {"1001": 1, "7020": 2, "7006": 1, "7007": 1},
		"parameter": {"moneyBalance": 10}}
	var choices := []
	items.chosen.connect(func(item: Dictionary): choices.append(item.id))
	for kind in ["item", "capture"]:
		items.open_items(kind, progress, Presentation.new(AssetCatalog))
		window.advance_transition(0.5)
		var before := choices.size()
		await get_tree().process_frame
		var point: Vector2 = items._body.cell(1).get_global_rect().get_center()
		await _tap_mouse(point)
		assert_eq(items.selected, 1)
		assert_false(window.is_transitioning())
		assert_eq(choices.size(), before)
		await _tap_mouse(point)
		items._body.cell(0).pressed.emit()
		window.advance_transition(0.5)
		assert_eq(choices.size(), before + 1)
		assert_eq(choices.back(), 7020 if kind == "item" else 7007)


func test_item_window_restores_cursor_and_cancels_without_consuming() -> void:
	var items: Control = ItemsScene.instantiate()
	add_child_autofree(items)
	var progress := {"inventory": {"1001": 3, "1019": 1, "7006": 1, "7020": 2},
		"parameter": {"moneyBalance": 0}}
	var before := progress.duplicate(true)
	watch_signals(items)
	items.open_items("item", progress, Presentation.new(AssetCatalog), {"selected": 1})
	var window := UiWindows.top(UiWindows.Kind.WINDOW)
	window.advance_transition(0.5)
	assert_eq([items.rows.size(), items.selected, items.rows[items.selected].id], [2, 1, 7020])
	items.handle_key("Escape")
	window.advance_transition(0.5)
	assert_signal_emit_count(items, "cancelled", 1)
	assert_eq(progress, before)


func test_item_window_gui_controls_and_shake() -> void:
	var page: Control = BattleScene.instantiate()
	add_child_autofree(page)
	var items: Control = page.get_node("Items")
	var window: Control = items.get_node("Window")
	var controls: Node2D = page.get_node("TouchControls")
	var progress := {"inventory": {}, "parameter": {"moneyBalance": 0}}
	items.open_items("item", progress, Presentation.new(AssetCatalog))
	window.advance_transition(0.5)
	page.phase = "items"
	controls.present(BattleView.TouchStyle.SELECT, 0)
	var keys: Array[int] = []
	controls.key_pressed.connect(func(key: int) -> void: keys.append(key))
	await get_tree().process_frame
	var rects: Dictionary = controls.key_rects(true)
	await _tap_mouse(rects[TouchCode.Pad.DOWN].get_center())
	assert_eq(items.selected, 6)
	await _tap_mouse(rects[TouchCode.Key.OK].get_center())
	assert_eq(items.selected, 6)
	assert_false(window.is_transitioning())
	await _tap_mouse(rects[TouchCode.Key.BACK].get_center())
	assert_eq(keys, [TouchCode.Pad.DOWN, TouchCode.Key.OK, TouchCode.Key.BACK])
	assert_true(window.is_transitioning())
	page._shake_hit()
	assert_eq(controls.position, page._field.position)
	assert_ne(controls.position, Vector2.ZERO)
	page.hide()
	assert_false(controls.is_visible_in_tree())
	page.show()
	assert_true(controls.is_visible_in_tree())


func _tap_mouse(point: Vector2) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.position = point
	event.global_position = point
	event.pressed = true
	get_tree().root.push_input(event)
	await get_tree().process_frame
	event = event.duplicate()
	event.pressed = false
	get_tree().root.push_input(event)
	await get_tree().process_frame


func _ball(species: int) -> Dictionary:
	return Battle.make_ball(CATALOG, [species, 50, -1, 0, 0, 0, 0, 0, 64, -1], 0)


func _target_selection_page(model: BattleModel, actions: Control) -> TargetSelectionView:
	var page := TargetSelectionView.new()
	page.add_child(FieldScene.instantiate())
	page.add_child(actions)
	page.add_child(BattleActionScene.instantiate())
	for clock_name in ["PoisonPlayer", "ObjectFade"]:
		var player := AnimationPlayer.new()
		player.name = clock_name
		page.add_child(player)
	add_child_autofree(page)
	page.battle = model
	page.phase = "command"
	return page


func test_enemy_turn_and_auto_reject_manual_commands() -> void:
	var model = Battle.new([_ball(0), _ball(13), _ball(49)],
		[_ball(49), _ball(62), _ball(86)], func(_limit: int) -> int: return 0)
	# 只测判定与早退：不挂进场景树，页面不需要真正跑起来。
	var page = BattleView.new()
	page.battle = model
	page.phase = "command"
	model.actor = 0
	assert_false(page._manual_command(), "敌方回合不接受手操选招")
	page._request_command("attack")
	page.press("Enter")
	assert_eq(page.phase, "command", "敌方回合点攻击／按 OK 都不该进选择流程")
	model.actor = 5
	assert_true(page._manual_command(), "玩家怪的这一手归玩家")
	page.auto_mode = true
	assert_false(page._manual_command(), "AUTO 开着时手操选招让位给自动选择")
	page.free()


func test_last_enemy_escapes_on_failed_capture_with_notice_and_failure_box() -> void:
	var enemy := _ball(0)
	enemy.grade = 5
	var model := Battle.new([enemy, {}, {}], [_ball(49), {}, {}], func(_limit): return 0)
	model.actor = 3
	model.allow_flee = true
	model.hero_level = 50
	model.kind = Battle.Kind.WILD
	var page := BattleScene.instantiate()
	page.name = "EscapeBattle"
	add_child_autofree(page)
	var progress := {"inventory": {"5000": 1}}
	page.start(model, null, AssetCatalog, progress, func(_id, _amount): return true)
	page.selected_item = {"id": 5000, "type": 5, "index": 0}
	page.selected_action = "capture"
	page.phase = "target"
	var notices := NoticeCapture.new()
	add_child_autofree(notices)
	var previous := MessageStack.active
	MessageStack.active = notices
	page.press("Enter")
	var deadline := Time.get_ticks_msec() + 7000
	while page.phase != "capture_result" and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	MessageStack.active = previous
	assert_eq([model.result, model.balls[0].is_empty(), model.is_captured(0)], ["won", true, false])
	assert_eq(notices.messages, ["精灵在抓捕时逃走了"])
	assert_eq($EscapeBattle/CaptureBox.body_text(), "抓捕失败")


func test_capture_rejected_at_target_confirmation_stays_in_selection() -> void:
	var evolved := _ball(0)
	evolved.feel_state = ItemEffect.FeelState.AWAKENED
	var model := Battle.new([evolved, _ball(13), {}], [_ball(49), {}, {}], func(n): return n - 1)
	model.actor = 3
	model.hero_level = 49
	model.allow_flee = true
	var page := BattleScene.instantiate()
	page.name = "CaptureBattle"
	add_child_autofree(page)
	page.start(model, null, AssetCatalog)
	page.phase = "target"
	page.selected_action = "capture"
	page.target = 0
	var notices := NoticeCapture.new()
	add_child_autofree(notices)
	var previous := MessageStack.active
	MessageStack.active = notices
	page.press("Enter")
	model.hero_level = 50
	$CaptureBattle/Field.target_pressed.emit(0)
	page.press("ArrowRight")
	MessageStack.active = previous
	assert_eq([page.phase, page.target, model.turns], ["target", 1, 0])
	assert_eq(notices.messages, ["不能捕获等级高于主角的精灵", "只有在未知岛才能捕获"])


func test_skill_wait_notice_precedes_sp_and_uses_longer_seal() -> void:
	var model := Battle.new([_ball(0), {}, {}], [_ball(49), {}, {}], func(n): return n - 1)
	model.actor = 3
	var actions := ActionsScene.instantiate()
	var page := _target_selection_page(model, actions)
	actions.clear()
	var notices := NoticeCapture.new()
	add_child_autofree(notices)
	var previous := MessageStack.active
	MessageStack.active = notices
	var caster: Dictionary = model.balls[3]
	caster.sp = 0
	caster.ai_target_group = 2
	page.press("ArrowLeft")
	caster.statuses[StatusEffect.Code.SEAL] = {"remaining": 3}
	page.press("ArrowLeft")
	caster.ai_target_group = 0
	caster.statuses[StatusEffect.Code.SEAL].remaining = -3
	page.press("ArrowLeft")
	caster.statuses.clear()
	page.press("ArrowLeft")
	MessageStack.active = previous
	assert_eq(notices.messages, ["2回合之后可以使用", "3回合之后可以使用", "2回合之后可以使用", "SP不足"])
	assert_eq(page.phase, "command")


func test_manual_command_waits_for_wheel_intro() -> void:
	var model = Battle.new([_ball(0), _ball(13), _ball(49)],
		[_ball(49), _ball(62), _ball(86)], func(_limit: int) -> int: return 0)
	model.actor = 5
	var actions: Control = ActionsScene.instantiate()
	var page := _target_selection_page(model, actions)
	actions.add_button(0, "攻击", Callable())
	assert_true(actions.is_intro_playing())
	page._request_command("attack")
	assert_eq(page.phase, "command", "入场过程中不能跳到选择动画")
	var player: AnimationPlayer = actions.get_node("Commands/Art/AnimationPlayer")
	player.advance(0.35)
	assert_false(actions.is_intro_playing())
	page._request_command("attack")
	assert_eq(page.phase, "command_exit", "展开完成后允许选择")


func test_book_action_toggles_auto_in_battle() -> void:
	var model = Battle.new([_ball(0), _ball(13), _ball(49)],
		[_ball(49), _ball(62), _ball(86)], func(_limit: int) -> int: return 0)
	var page := TargetSelectionView.new()
	page.battle = model
	page.phase = "command"
	page._auto_announced = true
	model.actor = 0
	page.press("Book")
	assert_true(page.auto_mode)
	page.press("Book")
	assert_false(page.auto_mode)
	page.free()


func test_auto_notice_and_result_follow_purchased_entitlement() -> void:
	var old_stack := MessageStack.active
	var notices := NoticeCapture.new()
	add_child_autofree(notices)
	MessageStack.active = notices
	var base: Dictionary = Story.initial_progress(0, 2)
	base.monsters = [{"nativeArguments": [49, 50, 0, -1, 0], "level": 50}]
	base.partyOrder = [0]
	var bought: Dictionary = base.duplicate(true)
	assert_true(Menu.buy_network_offer(bought, {"id": 7017, "quantity": 1}).ok)
	var manual_gain := 0
	for scenario in ["manual", "auto", "auto_off", "purchased"]:
		notices.messages.clear()
		var model := Battle.new([_ball(0), _ball(13), _ball(49)],
			[_ball(49), _ball(62), _ball(86)], func(limit: int) -> int: return limit - 1)
		model.actor = 0
		model.result = "won"
		var page := _target_selection_page(model, ActionsScene.instantiate())
		var result := ResultCapture.new()
		result.name = "Result"
		page.add_child(result)
		page._progress = base
		if scenario == "purchased":
			page._progress = bought
		page._presentation = Presentation.new(AssetCatalog)
		if scenario != "manual":
			page.press("Book")
			if scenario == "auto_off":
				page.press("Book")
				page.press("Book")
				page.press("Book")
		var notice_count := 0
		var expected := 1
		if scenario in ["auto", "auto_off"]:
			notice_count = 1
			expected = 0
		assert_eq(notices.messages.size(), notice_count,
			"未购买提示一次，购买后和手操不提示")
		if not notices.messages.is_empty():
			assert_eq(notices.messages[0], AssetCatalog.text_message(Msg.SOURCE, Msg.Id.AUTO_BATTLE))
		page.phase = "result"
		page._open_result()
		if scenario == "manual":
			manual_gain = page.settlement.rows[0].experience_gain
		var expected_gain: int = manual_gain
		if expected != 1:
			expected_gain = manual_gain + int(manual_gain * -40 / 100)
		assert_eq(page.settlement.rows[0].experience_gain, expected_gain,
			"结算使用本场曾启用 AUTO 的标志和购买权益")
	MessageStack.active = old_stack


func test_divine_blessing_heals_and_announces_once_before_first_command() -> void:
	var holder := Battle.make_ball(AssetCatalog.load_gameplay_catalog(),
		[49, 50, -1, 0, 0, 0, 149, 1, -1, -1], 0)
	holder.max_hp = 200
	holder.hp = 85
	var model := Battle.new([_ball(0), _ball(13), _ball(49)],
		[holder, _ball(62), _ball(86)], func(limit: int) -> int: return limit - 1)
	model.actor = 3
	var page: Control = BattleScene.instantiate()
	add_child_autofree(page)
	var old_stack: Node = MessageStack.active
	var notices := NoticeCapture.new()
	add_child_autofree(notices)
	MessageStack.active = notices
	assert_true(page.start(model, null, AssetCatalog))
	var skill: String = AssetCatalog.text_message("common/item_skill.dat", "item_skill.group.149.name")
	var activated: String = AssetCatalog.text_message(Msg.SOURCE, Msg.Id.PASSIVE_ACTIVATED)
	assert_eq([model.balls[3].hp, page.phase, notices.messages],
		[95, "command", ["#PFF0#C0[%s] %s" % [skill, activated]]],
		"首个行动者未中毒也要回血并提示一次，直接进入指令菜单")
	page.press("Book")
	assert_eq(model.balls[3].hp, 95, "同一回合切换 AUTO 重开菜单不重复回血")
	MessageStack.active = old_stack


func test_opening_passive_notice_uses_first_matching_slot_and_owner_color() -> void:
	var old_stack: Node = MessageStack.active
	var notices := NoticeCapture.new()
	add_child_autofree(notices)
	MessageStack.active = notices
	var enemies: Array[Dictionary] = [_ball(0), _ball(13), _ball(49)]
	var party: Array[Dictionary] = [_ball(49), _ball(62), _ball(86)]
	enemies[0].passives[Battle.PRIORITY_PASSIVE] = 100
	enemies[0].passive_slots = [[155, 1], [0, 0], [0, 0], [0, 0], [0, 0], [0, 0]]
	party[2].passives[Battle.PRIORITY_PASSIVE] = 100
	party[2].passive_slots = [[149, 1], [155, 0], [155, 1], [155, 1], [0, 0], [0, 0]]
	var model := Battle.new(enemies, party, func(_limit: int) -> int: return 0)
	var page := _target_selection_page(model, ActionsScene.instantiate())
	page._assets = AssetCatalog
	MessageStack.say("existing")
	page._announce_opening_passive()
	page._announce_opening_passive()
	var name_text: String = AssetCatalog.text_message("common/item_skill.dat",
		"item_skill.group.155.name")
	var activated: String = AssetCatalog.text_message(Msg.SOURCE, Msg.Id.PASSIVE_ACTIVATED)
	assert_eq(notices.messages, ["existing", "#PFF0#C0[%s] %s" % [name_text, activated]],
		"双方命中只提示最后一位，忽略失效槽及重复效果，且不清除已有消息")
	notices.messages.clear()
	model.opening_passive_owner = 0
	page._announce_opening_passive()
	assert_eq(notices.messages, ["#PF00#C0[%s] %s" % [name_text, activated]],
		"敌方提示使用敌方颜色")
	notices.messages.clear()
	model.opening_passive_owner = Battle.NO_TARGET
	page._announce_opening_passive()
	assert_eq(notices.messages, [], "没有发动时不提示")
	MessageStack.active = old_stack


func test_battle_notices_stay_above_party_hud_and_restore_on_exit() -> void:
	Messages.advance(10.0)
	Messages.push(0, "existing")
	var previous_bottom: float = Messages.bottom_limit
	var previous_position: Vector2 = Messages.message_position
	var model := Battle.new([_ball(0), _ball(13), _ball(49)],
		[_ball(49), _ball(62), _ball(86)], func(limit: int) -> int: return limit - 1)
	var page: Control = BattleScene.instantiate()
	add_child(page)
	assert_true(page.start(model, null, AssetCatalog, {"mapId": 0}))
	var hud: Control = page._field.party_cards[0]
	_assert_notices_above_hud(hud, 1)
	Messages.push(0, "second")
	Messages.push(-1, "third")
	_assert_notices_above_hud(hud)
	page._field.position.y = -3.0
	for step in 5:
		Messages.advance(0.025)
		_assert_notices_above_hud(hud)
	page._field.position.y = 0.0
	Messages.advance(1.0)
	var newest: Control = Messages._entries[(Messages._head + MessageStack.SLOT_COUNT - 1) % MessageStack.SLOT_COUNT]
	var bottom: Vector2 = newest.get_global_transform_with_canvas() * Vector2(0, newest.bottom_extent())
	assert_gte(bottom.y, hud.get_global_rect().position.y - 3.0, "稳定后的提示紧邻信息框上沿")
	assert_lte(bottom.y, hud.get_global_rect().position.y, "提示不覆盖信息框")
	assert_eq(Messages.count(), 3, "同名和多条提示仍逐条保留")
	page._field.position.y = -3.0
	_assert_notices_above_hud(hud)
	remove_child(page)
	page.free()
	assert_eq(Messages.message_position, previous_position, "离开战斗恢复野外位置")
	assert_eq(Messages.bottom_limit, previous_bottom, "离开战斗恢复野外提示下边界")
	assert_eq(Messages.count(), 3, "切场景时不清除尚未结束的消息")
	Messages.advance(10.0)


func _assert_notices_above_hud(hud: Control, expected_count := 3) -> void:
	var visible_count := 0
	for entry in Messages._entries:
		if not entry.visible:
			continue
		visible_count += 1
		var bottom: Vector2 = entry.get_global_transform_with_canvas() * Vector2(0, entry.bottom_extent())
		assert_lte(bottom.y, hud.get_global_transform_with_canvas().origin.y,
			"入场、叠放和画面震动时提示均不遮挡信息框")
	assert_eq(visible_count, expected_count)


func test_surviving_poison_restores_icons_after_five_damage_frames() -> void:
	var model := Battle.new([_ball(0), {}, {}], [_ball(49), {}, {}], func(limit: int) -> int: return limit - 1)
	model.actor = 3
	model.balls[3].statuses[27] = {"remaining": 3, "stacks": 1, "value": 10}
	var page: Control = BattleScene.instantiate()
	add_child_autofree(page)
	assert_true(page.start(model, null, AssetCatalog))
	var actor: Control
	var clock: AnimationPlayer
	for child: Node in page.get_children():
		if child.scene_file_path == FieldScene.resource_path:
			actor = child.scene_motion_targets(model.balls)[3]
		if child is AnimationPlayer and child.has_animation(&"poison"):
			clock = child
	clock.advance(0.24)
	assert_false(actor.status_icons.is_visible_in_tree())
	clock.advance(0.02)
	assert_eq([page.phase, actor.status_icons.is_visible_in_tree(),
		actor.battle_pose.monster.playback_state().action], ["poison", true, AniAction.Clip.IDLE],
		"受击 5 帧后重新显示图标，剩下的 11 帧仍等待毒发结束")


func test_return_clears_fallen_statuses_before_revival_event() -> void:
	var model := Battle.new([_ball(0), _ball(13), _ball(49)],
		[_ball(49), _ball(62), _ball(86)], func(limit: int) -> int: return limit - 1)
	var page: Control = BattleScene.instantiate()
	add_child_autofree(page)
	model.actor = 3
	for slot in [0, 3, 4]:
		model.balls[slot].statuses[StatusEffect.Code.SEAL] = {"remaining": 3, "stacks": 1}
	model.balls[0].hp = 0
	model.balls[3].hp = 1
	model.balls[3].statuses[StatusEffect.Code.POISON_HIGH] = {"remaining": 3, "stacks": 1, "value": 100}
	model.balls[3].passives[Battle.REVIVE_PASSIVE] = 50
	assert_true(page.start(model, null, AssetCatalog))
	assert_eq([page.phase, model.balls[3].hp, model.balls[0].statuses, model.balls[3].statuses],
		["position", 0, {}, {}], "毒发致死直接进入回位并清状态，不等存活时的 16 帧")
	assert_eq([page._display_balls[0].statuses, page._display_balls[3].statuses,
		page._display_balls[4].statuses.keys()], [{}, {}, [StatusEffect.Code.SEAL]],
		"回位画面只保留存活队员的状态")


func test_passive_return_revival_uses_scene_event_and_reports_each_side_once() -> void:
	var old_stack: Node = MessageStack.active
	var notices := NoticeCapture.new()
	add_child_autofree(notices)
	MessageStack.active = notices
	var model := Battle.new([_ball(0), _ball(13), _ball(49)],
		[_ball(49), _ball(62), _ball(86)], func(limit: int) -> int: return limit - 1)
	for slot: int in [0, 4]:
		model.balls[slot].hp = 0
		model.balls[slot].passives[Battle.REVIVE_PASSIVE] = 50
		model.balls[slot].passive_slots = [[152, 1], [0, 0], [0, 0], [0, 0], [0, 0], [0, 0]]
	model.result = "won"
	var page := _target_selection_page(model, ActionsScene.instantiate())
	page._assets = AssetCatalog
	page.phase = "position"
	page._return_revivals_pending = true
	page._display_balls = model.presentation_balls()
	page._action.reset_poses(model.balls)
	page._action.return_revival_due.connect(page._return_revival_due)
	page._action.begin_return({}, {})
	page._action._timeline.advance(0.45)
	assert_eq([model.balls[0].hp, model.balls[4].hp, notices.messages.size()],
		[0, 0, 0], "复活事件前不复活或提示")
	page._action._timeline.pause()
	await get_tree().process_frame
	assert_eq(notices.messages.size(), 0, "暂停时不推进复活事件")
	page._action._timeline.play(&"return")
	page._action._timeline.advance(0.09)
	var name_text: String = AssetCatalog.text_message("common/item_skill.dat",
		"item_skill.group.152.name")
	var activated: String = AssetCatalog.text_message(Msg.SOURCE, Msg.Id.PASSIVE_ACTIVATED)
	assert_eq([page.observed_flashes, notices.messages, model.result],
		[[{"slot": 0, "action": AniAction.Effect.REVIVE},
			{"slot": 4, "action": AniAction.Effect.REVIVE}],
			["#PF00#C0[%s] %s" % [name_text, activated],
			"#PFF0#C0[%s] %s" % [name_text, activated]], null],
		"跨过复活事件时按敌我顺序产生特效和提示")
	page._return_revival_due()
	assert_eq([page.observed_flashes.size(), notices.messages.size()], [2, 2],
		"每只精灵只复活一次")
	MessageStack.active = old_stack


func test_return_completion_resolves_revival_when_event_is_skipped() -> void:
	var old_stack: Node = MessageStack.active
	var notices := NoticeCapture.new()
	add_child_autofree(notices)
	MessageStack.active = notices
	var model := Battle.new([_ball(0), _ball(13), _ball(49)],
		[_ball(49), _ball(62), _ball(86)], func(limit: int) -> int: return limit - 1)
	model.balls[0].hp = 0
	model.balls[0].passives[Battle.REVIVE_PASSIVE] = 50
	model.balls[0].passive_slots = [[152, 1], [0, 0], [0, 0], [0, 0], [0, 0], [0, 0]]
	model.result = "won"
	var page: Control = BattleScene.instantiate()
	page.set_script(ReturnSelectionView)
	add_child_autofree(page)
	page.battle = model
	page._assets = AssetCatalog
	page.phase = "position"
	page._return_revivals_pending = true
	page._display_balls = model.presentation_balls()
	page._action.reset_poses(model.balls)
	page._action.return_revival_due.connect(page._return_revival_due)
	page._action.return_finished.connect(page._finish_return)
	page._action.begin_return({}, {})
	page._action._timeline.get_animation(&"return").track_set_enabled(7, false)
	page._action._timeline.advance(0.6)
	assert_eq([page.observed_flashes.size(), notices.messages.size(), model.result],
		[1, 1, null], "结束前补结算一次，再选择下一行动")
	page._return_revival_due()
	assert_eq(notices.messages.size(), 1, "结束后的迟到事件不会重复触发")
	MessageStack.active = old_stack


func test_antidote_removes_poison_on_target_confirmation_and_keeps_other_icons() -> void:
	var model := Battle.new([_ball(0), {}, {}], [_ball(49), _ball(62), {}],
		func(limit: int) -> int: return limit - 1)
	model.actor = 3
	model.balls[0].speed = 100
	model.balls[3].speed = 250
	model.balls[4].speed = 150
	model.balls[4].statuses = {28: {"remaining": 3, "stacks": 1, "value": 50},
		7: {"remaining": -2, "stacks": 1}}
	var page: Control = BattleScene.instantiate()
	add_child_autofree(page)
	var progress := {"inventory": {"1008": 2}}
	assert_true(page.start(model, null, AssetCatalog, progress,
		func(id: int, count: int) -> bool:
			# 目标已经确认，扣药时的方向键不能把效果移到另一名队员。
			page.press("ArrowLeft")
			progress.inventory[str(id)] -= count
			return true))
	var patient: Control
	for child: Node in page.get_children():
		if child.scene_file_path == FieldScene.resource_path:
			patient = child.scene_motion_targets(model.balls)[4]
	await wait_until(func() -> bool:
		if page.phase == "command":
			page.press("ArrowDown")
		elif page.phase == "items":
			page.press("Enter")
		return page.phase == "target", 3.0)
	# 当前队员没有中毒，确认无效时才重新开放选人。
	page.press("Enter")
	await wait_until(func() -> bool: return page.phase == "target", 2.0)
	assert_eq([page.target, progress.inventory["1008"], model.turns], [3, 2, 0])
	page.press("ArrowRight")
	var poison: Node2D = patient.status_icons.get_child(1)
	assert_true(poison.is_visible_in_tree())
	page.press("Enter")
	page.press("Enter")
	await wait_until(func() -> bool: return page.phase == "action", 2.0)
	page.press("ArrowDown")
	page.press("Enter")
	assert_eq([progress.inventory["1008"], page.target, model.balls[4].statuses.keys()], [1, 4, [7]])
	assert_eq([patient.status_icons.get_child_count(), patient.status_icons.get_child(0).is_visible_in_tree()],
		[1, true], "解除中毒当帧仍保留沉默图标")
	assert_eq([model.turns, model.actor], [0, 3], "道具效果播放期间仍由使用者行动")
	await wait_until(func() -> bool: return page.phase == "position", 2.0)
	assert_eq([model.turns, model.actor], [1, 3], "道具演出结束时结算一回合，回位后再选人")
	await wait_until(func() -> bool: return page.phase == "command", 2.0)
	assert_eq([progress.inventory["1008"], model.turns, model.actor, model.balls[3].speed],
		[1, 1, 4, 50], "连按只扣一件、结算一次，回位后由速度最高的队友行动")


func test_item_effects_and_completion_are_driven_by_scene() -> void:
	var model := Battle.new([_ball(0), _ball(13), _ball(49)],
		[_ball(49), _ball(62), _ball(86)], func(limit: int) -> int: return limit - 1)
	var page := _target_selection_page(model, ActionsScene.instantiate())
	var completions := {"count": 0}
	page.target = 3
	page._action.reset_poses(model.balls)
	page._action.stepped.connect(page._action_stepped)
	page._action.finished.connect(func() -> void: completions.count += 1)
	page._begin_item_action(ItemEffect.Code.BOTH)
	assert_eq(page.observed_flashes,
		[{"slot": 3, "action": AniAction.Effect.ITEM_HP},
		{"slot": 3, "action": AniAction.Effect.ITEM_SP}], "治疗效果同时出现")
	page._action._timeline.advance(0.7)
	assert_eq(completions.count, 0, "场景未完成时保持道具演出")
	page._action._timeline.advance(0.2)
	assert_eq(completions.count, 1, "跨过结束点时只结束一次")


func test_skill_banner_finishing_restores_backdrop_without_return_steps() -> void:
	var page: Control = BattleScene.instantiate()
	add_child_autofree(page)
	var field: Control = page._field
	field._dim_backdrop(3)
	assert_true(field._dimmed)
	field.skill_banner.animation_player.play(&"show")
	field.skill_banner.animation_player.advance(1.0)
	assert_false(field._dimmed, "横幅结束信号恢复底图，不等待回位逐帧刷新")


func test_return_selects_next_actor_once_after_revival() -> void:
	var model := Battle.new([_ball(0), _ball(13), _ball(49)],
		[_ball(49), _ball(62), _ball(86)], func(limit: int) -> int: return limit - 1)
	for ball: Dictionary in model.balls:
		ball.speed = 0
	model.balls[0].speed = 300
	model.balls[0].statuses[2] = {"stacks": 1, "remaining": 3}
	model.balls[3].speed = 200
	var page: Control = BattleScene.instantiate()
	page.set_script(ReturnSelectionView)
	add_child_autofree(page)
	page.battle = model
	page._selection_pending = true
	page._finish_return()
	assert_eq(int(model.balls[0].statuses[2].remaining), 2)
	page._finish_return()
	assert_eq(int(model.balls[0].statuses[2].remaining), 2, "回位重复通知不得重复选择")


func test_poison_death_enters_return_before_selecting_next_actor() -> void:
	var model := Battle.new([_ball(0), _ball(13), _ball(49)],
		[_ball(49), _ball(62), _ball(86)], func(limit: int) -> int: return limit - 1)
	var page: Control = BattleScene.instantiate()
	page.set_script(ReturnSelectionView)
	add_child_autofree(page)
	page.battle = model
	model.balls[model.actor].hp = 0
	page._finish_poison()
	assert_true(page.return_started)
	assert_true(page._selection_pending)


func test_low_food_notice_after_win() -> void:
	var old_stack: Node = MessageStack.active
	var notices := NoticeCapture.new()
	add_child_autofree(notices)
	MessageStack.active = notices
	for food in [25, 24, 8, 3]:
		notices.messages.clear()
		var model := Battle.new([_ball(0), _ball(13), _ball(49)],
			[_ball(49), _ball(62), _ball(86)], func(limit: int) -> int: return limit - 1)
		model.balls[4].hp = 0
		var page := _target_selection_page(model, ActionsScene.instantiate())
		page._assets = AssetCatalog
		page._presentation = Presentation.new(AssetCatalog)
		var progress := Story.initial_progress(0, 2)
		progress.monsters.clear()
		progress.partyOrder = [0, 1, 2]
		for slot in 3:
			var species: int = model.balls[slot + 3].species
			progress.monsters.append({"nativeArguments": [species, 50, 0, -1, 0],
				"level": 50, "species": species, "nickname": 0, "food": [mini(25, food + 3), 0, food][slot]})
		page._progress = progress
		page.settlement_ready.connect(func(result: RefCounted) -> void:
			result.apply(progress, Callable(), func(_kind: String, _effect: Dictionary) -> void: pass))
		assert_true(page._prepare_settlement())
		page.phase = "result"
		page._result_opened = true
		page._result_display_finished()
		page._result_display_finished()
		var expected: Array = []
		if food < 25:
			expected.append(AssetCatalog.text_message(Msg.SOURCE, Msg.Id.LOW_FOOD) % maxi(0, food - 5))
		assert_eq(notices.messages, expected, "只提示存活队员结算后的最低饱食度")
		page.queue_free()
	MessageStack.active = old_stack


func test_passive_settlement_notices_remain_in_global_stack() -> void:
	var old_stack: Node = MessageStack.active
	var notices := NoticeCapture.new()
	add_child_autofree(notices)
	MessageStack.active = notices
	var model := Battle.new([_ball(0), _ball(13), _ball(49)],
		[_ball(49), _ball(62), _ball(86)], func(limit: int) -> int: return limit - 1)
	for slot: int in [3, 4]:
		model.balls[slot].passives[24] = 10
		model.balls[slot].passive_slots = [[70, 1], [0, 0], [0, 0], [0, 0], [0, 0], [0, 0]]
	model.balls[4].passives[61] = 10
	model.balls[4].passive_slots[1] = [157, 1]
	var page := _target_selection_page(model, ActionsScene.instantiate())
	page._assets = AssetCatalog
	page._presentation = Presentation.new(AssetCatalog)
	page._progress = Story.initial_progress(0, 2)
	assert_true(page._prepare_settlement())
	assert_eq(notices.messages, [], "准备结算不提前显示被动提示")
	page.phase = "result"
	page._result_opened = true
	page._result_display_finished()
	page._result_display_finished()
	var activated: String = AssetCatalog.text_message(Msg.SOURCE, Msg.Id.PASSIVE_ACTIVATED)
	var growth: String = AssetCatalog.text_message("common/item_skill.dat", "item_skill.group.70.name")
	var money: String = AssetCatalog.text_message("common/item_skill.dat", "item_skill.group.157.name")
	page.queue_free()
	await get_tree().process_frame
	assert_eq(notices.messages, ["#PFF0#C0[%s] %s" % [growth, activated],
		"#PFF0#C0[%s] %s" % [growth, activated],
		"#PFF0#C0[%s] %s" % [money, activated]],
		"同名提示按每次发动入栈，页面退出不清除全局栈")
	MessageStack.active = old_stack


func test_action_passive_notices_resolve_actual_effect_and_preserve_repeats() -> void:
	var old_stack: Node = MessageStack.active
	var notices := NoticeCapture.new()
	add_child_autofree(notices)
	MessageStack.active = notices
	var model := Battle.new([_ball(0), _ball(13), _ball(49)],
		[_ball(49), _ball(62), _ball(86)], func(_limit: int) -> int: return 0)
	model.balls[3].passive_slots = [[73, 1], [88, 1], [0, 0], [0, 0], [0, 0], [0, 0]]
	model.balls[0].passive_slots = [[145, 1], [103, 1], [0, 0], [0, 0], [0, 0], [0, 0]]
	model.balls[3].passives[30] = 100
	model.balls[0].passives[55] = 100
	model.balls[0].passives[35] = 50
	var page := _target_selection_page(model, ActionsScene.instantiate())
	page._assets = AssetCatalog
	model.passive_activated.connect(page._say_effect_activated)
	model._physical_passives(model.balls[3], model.balls[0], 10)
	model._physical_passives(model.balls[3], model.balls[0], 10)
	var activated: String = AssetCatalog.text_message(Msg.SOURCE, Msg.Id.PASSIVE_ACTIVATED)
	var drain: String = AssetCatalog.text_message("common/item_skill.dat", "item_skill.group.88.name")
	var reflect: String = AssetCatalog.text_message("common/item_skill.dat", "item_skill.group.145.name")
	var counter: String = AssetCatalog.text_message("common/item_skill.dat", "item_skill.group.103.name")
	var triplet := ["#PFF0#C0[%s] %s" % [drain, activated],
		"#PF00#C0[%s] %s" % [reflect, activated],
		"#PF00#C0[%s] %s" % [counter, activated]]
	assert_eq(notices.messages, triplet + triplet, "按实际效果查装备，重复发动逐条保留")
	MessageStack.active = old_stack


func test_player_auto_attacks_live_target_and_manual_skill_survives_toggle() -> void:
	var model = Battle.new([_ball(0), _ball(13), _ball(49)],
		[_ball(49), _ball(62), _ball(86)], func(limit: int) -> int: return limit - 1)
	model.actor = 5
	model.balls[5].sp = model.balls[5].max_sp
	model.balls[2].hp = 0
	assert_true(Battle.skill_available(model.balls[5]))
	var actions: Control = ActionsScene.instantiate()
	var page := _target_selection_page(model, actions)
	page.auto_mode = true
	page._auto_pending = true
	actions.add_button(0, "攻击", Callable())
	actions.add_button(1, "技能", Callable())
	page._wheel_intro_finished()
	page._command_finished()
	assert_eq([page.executed_action, page.executed_target], ["attack", 1],
		"AUTO 即使技能可用也只攻击存活的敌人")
	page.phase = "command"
	page._auto_pending = true
	page.press("Book")
	assert_false(page.auto_mode or page._auto_pending, "关闭 AUTO 后恢复手动操作")
	page.executed = false
	var wheel: AnimationPlayer = actions.get_node("Commands/Art/AnimationPlayer")
	wheel.advance(0.35)
	page._request_command("skill")
	page._command_finished()
	assert_eq([page.selected_action, page.phase], ["skill", "target"],
		"关闭 AUTO 后仍可手动选择技能和目标")
	model.actor = 0
	model.balls[0].sp = model.balls[0].max_sp
	page.phase = "command"
	page.auto_mode = true
	page._auto_pending = true
	page._wheel_intro_finished()
	assert_eq(page._auto_choice.action, "skill", "敌方 AI 不受玩家 AUTO 开关影响")


func test_forced_status_remains_automatic_when_auto_is_off() -> void:
	var model = Battle.new([_ball(0), _ball(13), _ball(49)],
		[_ball(49), _ball(62), _ball(86)], func(limit: int) -> int: return limit - 1)
	model.actor = 5
	model.balls[5].sp = model.balls[5].max_sp
	model.balls[5].statuses[StatusEffect.Code.CHARM] = {"stacks": 1, "remaining": 3}
	model.balls[5].statuses[StatusEffect.Code.CONFUSION] = {"stacks": 1, "remaining": 3}
	var actions: Control = ActionsScene.instantiate()
	var page := _target_selection_page(model, actions)
	page.auto_mode = true
	page._auto_pending = true
	page.press("Book")
	assert_true(page._auto_pending and not page._manual_command(),
		"关闭 AUTO 不取消诱惑的强制自动回合")
	page._wheel_intro_finished()
	var choice: Dictionary = page._auto_choice
	assert_eq(choice.action, "skill", "诱惑优先于混乱，满足条件时随机释放技能")
	assert_true(model.action_targets("skill").has(choice.target), "诱惑时技能目标仍须有效")
	model.balls[5].statuses.erase(StatusEffect.Code.CHARM)
	assert_true(not page._manual_command() and model.auto_action(true).action == "guard",
		"混乱在 AUTO 关闭时仍强制选择普攻或防御")
	model.balls[5].statuses.clear()
	model.balls[5].priority = 100
	assert_false(page._manual_command(), "立即行动也不等待手动输入")
	assert_eq(model.auto_action(true).action, "attack", "立即行动直接选择普攻")


func test_battle_shortcuts_use_the_touch_actions() -> void:
	var page := TouchShortcutView.new()
	page.press("Book")
	page.press("Info")
	page.press("Capture")
	assert_eq(page.keys, [BattleView.TouchKey.AUTO, BattleView.TouchKey.MON_INFO,
		BattleView.TouchKey.CAPTURE])
	page.free()


func test_skill_target_selection_uses_species_configuration() -> void:
	var model = Battle.new([_ball(0), _ball(13), _ball(49)],
		[_ball(49), _ball(62), _ball(86)], func(_limit: int) -> int: return 0)
	var page := TargetSelectionView.new()
	page.battle = model
	page.phase = "command"
	model.actor = 4
	model.balls[4]["sp"] = 1
	page._choose("skill")
	assert_true(page.executed, "配置为无需选择目标的技能直接执行")
	page.executed = false
	page.phase = "command"
	model.actor = 5
	model.balls[5]["sp"] = 1
	page._choose("skill")
	assert_false(page.executed, "默认技能不直接执行")
	assert_eq(page.phase, "target", "默认技能进入目标选择")
	page.phase = "command"
	model.balls[5].species = 32
	page._choose("skill")
	assert_false(page.executed, "单体友方技能进入选择")
	assert_eq(page._target_candidates(), [3, 4, 5], "选择同伴而非敌方")
	page.phase = "command"
	model.balls[5].species = 4
	page._choose("skill")
	assert_true(page.executed, "全体友方技能直接执行")
	assert_eq(page.executed_target, 3, "全体友方首目标来自友方候选")
	page.free()
