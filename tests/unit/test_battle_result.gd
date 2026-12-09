extends "res://tests/unit/gut_case.gd"

## 战斗情报复用与战斗结算（`Battle_Win`）的掉落列表滚动：原生 `Battle_Win_mKeyPressed` 子状态 2 用
## 上／下（−1／−2）改 `BattleData.transition_parameter_bits`，三行可视、共 `items − 3`
## 个滚动位；左右键不参与。

const ResultScene = preload("res://game/battle/presentation/result/result.tscn")
const ResultPage = preload("res://game/battle/presentation/result/result.gd")
const RewardProgress = preload("res://game/rewards/reward_progress/reward_progress.gd")
const Battle = preload("res://game/battle/combat/battle.gd")
const InfoScene = preload("res://game/battle/presentation/info/info.tscn")
const PartyPresentationHost = preload("res://game/menu/party/party_presentation_host.gd")
const Presentation = preload("res://game/battle/presentation/presentation.gd")
const MemberState = preload("res://game/monsters/battle_member_state/battle_member_state.gd")
const StatusPortrait = preload("res://game/menu/status/status_portrait/status_portrait.gd")
const Fixtures = preload("res://tests/unit/gameplay_fixtures.gd")
const BattleActionScene = preload("res://game/battle/presentation/battle_action/battle_action.tscn")

class ClockSettlement extends RefCounted:
	var rows: Array = []
	var items: Array = []
	var money_left := 20
	var gain_frames := 0

	func step(fast: bool) -> Dictionary:
		if fast:
			gain_frames = 20
		else:
			gain_frames += 1
		return {"level_ups": [], "done": gain_frames >= 20}

	func shown_money() -> int:
		return gain_frames


func test_settlement_and_preview_follow_the_same_scene_progress() -> void:
	var page: Control = ResultScene.instantiate()
	add_child_autofree(page)
	var model := ClockSettlement.new()
	page.settlement = model
	page.stage = "gain"
	page.progress_player.play(&"gain")
	page.progress_player.advance(0.125)
	assert_eq(model.gain_frames, 2, "场景进度只结算已到达的完整帧")
	page.progress_player.pause()
	page._process(10.0)
	assert_eq(model.gain_frames, 2, "显示刷新不能另行推进结算")
	page.progress_player.play(&"gain")
	page.progress_player.advance(0.875)
	assert_eq(model.gain_frames, 20, "一秒完成原生20帧结算")
	page.progress_player.advance(0.25)
	assert_eq(model.gain_frames, 20, "末尾高亮收敛不能多发经验或金币")


func test_experience_preview_interpolates_without_changing_settlement() -> void:
	var row := RewardProgress.make_row("hero", 0, 0, 0, 1, 10)
	row.experience_left = 40
	var original := row.duplicate()
	assert_almost_eq(ResultPage._experience_ratio(row, 0, 0.5), 11.0 / 65.0, 0.0001)
	assert_eq(row, original, "预览不能提前发经验或升级")
	row.experience = 64
	assert_eq(ResultPage._experience_ratio(row, 0, 1.0), 1.0, "升级前经验条最多填满")
	row.level = 99
	row.experience = 0
	assert_eq(ResultPage._experience_ratio(row, 0, 0.5), 0.0, "满级后不预览经验增长")


func test_battle_info_reuses_party_detail_with_live_read_only_values() -> void:
	var info: Control = InfoScene.instantiate()
	add_child_autofree(info)
	assert_true(info is PartyPresentationHost, "战斗情报使用共用详情数据宿主，不替换详情窗口脚本")
	if not info is PartyPresentationHost:
		return
	var presentation := Presentation.new(AssetCatalog)
	var ball := Battle.make_ball(presentation.catalog,
		[93, 41, -1, 0, 0, 0, 0, 0, -1, -1], 1)
	var member := {"experience": 321, "feel": 42, "food": 67, "brainCurrent": 0}
	MemberState.bind(ball, member)
	ball.hp = 123
	ball.sp = 2
	ball.speed = 77
	ball.stats[0] = 999
	assert_true(info.open_monster(ball, presentation))
	assert_eq(info.detail.scene_file_path,
		"res://game/menu/party/party_detail/party_detail.tscn", "直接组合共用详细情报窗口")
	assert_eq([info._details.ball.hp, info._details.ball.sp, info._details.ball.speed,
		info._details.ball.stats[0], info.story_progress.monsters[0].experience,
		info.story_progress.monsters[0].feel], [123, 2, 77, 999, 321, 42],
		"详情使用本手战斗数值和持久记录，不重算成另一份属性")
	info.detail.window.stop_transition()
	info.handle_key("ArrowRight")
	info.handle_key("0")
	assert_eq([info.selected_party_detail_skill, info.party_equipment_display_open,
		ball.hp, ball.sp, member.experience, member.feel], [1, true, 123, 2, 321, 42],
		"技能与装备切换交给共用详情，不修改战斗或存档")
	watch_signals(info)
	info.handle_key("Escape")
	await wait_until(func() -> bool: return not info.visible, 1.0)
	assert_false(info.party_details_open, "收窗后退出情报状态")
	assert_signal_emitted(info, "closed", "复用窗口关闭后仍通知战斗宿主")


func test_battle_info_keeps_awakened_wild_monster_portrait() -> void:
	var info: Control = InfoScene.instantiate()
	add_child_autofree(info)
	assert_true(info is PartyPresentationHost)
	if not info is PartyPresentationHost:
		return
	var presentation := Presentation.new(AssetCatalog)
	for expected: Array in [[9, "mon2/m_b_009_2"], [93, "mon2/m_b_093_2"]]:
		var ball := Battle.make_ball(presentation.catalog,
			[expected[0], 41, -1, 0, 0, 1, 0, 0, -1, -1], 1)
		var before := ball.duplicate(true)
		info.open_monster(ball, presentation)
		var portrait := StatusPortrait.member_request(info, 0)
		assert_eq(portrait.layers[1].path, expected[1],
			"野生精灵没有队伍记录，共用立绘请求仍沿用战斗形态资源选择")
		assert_eq(info.detail.monster.name_label.color, Color("#fccf45"), "觉醒精灵名称描黄")
		assert_eq(ball, before, "查看情报不为野生精灵补写存档字段")
	var normal := Battle.make_ball(presentation.catalog, [93, 41, -1, 0, 0, 0, 0, 0, -1, -1], 1)
	info.open_monster(normal, presentation)
	assert_eq(info.detail.monster.name_label.color, Color.WHITE, "复用面板时普通精灵恢复白色")


class StubBattle extends RefCounted:
	var result := "won"
	var _random := Callable()


class SettlementPresentation extends RefCounted:
	var catalog := GameplayData.new()


class FixtureBattleView extends "res://game/battle/presentation/battle_view/battle_view.gd":
	var failure_message := ""
	var exit_action := Callable()

	func _set_note(text: String) -> void:
		failure_message = text

	func _button(_x: float, _text: String, callback: Callable, _enabled := true) -> void:
		exit_action = callback

	func _clear_buttons() -> void:
		pass

	func _refresh_display() -> void:
		pass

	func _state_25() -> void:
		pass


class FailedActionBattle extends RefCounted:
	var actor := 0
	var balls := [{"species": 0}]

	func presentation_balls() -> Array:
		return balls.duplicate(true)

	func act(_action: String, _target: int, _frames: Dictionary, _segments: Dictionary,
			_deferred := false) -> Dictionary:
		return {"ok": false, "error": "动作数据缺失"}


class StubCatalog:
	func item(_id: int) -> ItemDefinition:
		return null


class StubPresentation:
	var catalog := StubCatalog.new()

	func item_texture(_row: Dictionary) -> Texture2D:
		return null


class StubSettlement:
	var items: Array = []
	var rows: Array = []

	func shown_money() -> int:
		return 0


class CaptureField extends Control:
	func capture_frame(_stage: int, _frame: int) -> void:
		pass

	func capture_end() -> void:
		pass


class DefeatWindow extends Control:
	var message := ""
	var closed := false

	func present_select(text: String, _selected: int) -> void:
		message = text

	func present_message(text: String) -> void:
		message = text

	func open_window() -> void:
		pass

	func close_window() -> void:
		closed = true

	func is_replacing() -> bool:
		return false


class DefeatAssets extends Node:
	func text_message(_source: String, id: int) -> String:
		return str(id) + " "


class DefeatedBattle extends RefCounted:
	var result := "lost"
	var kind := Battle.Kind.QUICK


func test_network_defeat_uses_native_message_and_finishes_after_confirmation() -> void:
	var view := FixtureBattleView.new()
	var window := DefeatWindow.new()
	window.name = "Defeat"
	view.add_child(window)
	var assets := DefeatAssets.new()
	view.add_child(assets)
	view._assets = assets
	view.battle = DefeatedBattle.new()
	view._open_defeat()
	assert_eq(view._defeat_page, view.DefeatPage.NETWORK)
	assert_eq(window.message, "%d %d " % [Msg.Id.NETWORK_DEFEAT_QUICK, Msg.Id.NETWORK_DEFEAT_SUFFIX])
	view._defeat_confirmed()
	assert_true(window.closed)
	view.free()


class WildDefeatView extends FixtureBattleView:
	var resumed := false

	func _state_25() -> void:
		resumed = true
		phase = "position"


func _wild_defeat_view() -> WildDefeatView:
	var view := WildDefeatView.new()
	var window := DefeatWindow.new()
	window.name = "Defeat"
	view.add_child(window)
	var result := Control.new()
	result.name = "Result"
	view.add_child(result)
	var assets := DefeatAssets.new()
	view.add_child(assets)
	view._assets = assets
	var action: Node = BattleActionScene.instantiate()
	add_child_autofree(action)
	view._action = action
	var catalog: GameplayData = Fixtures.battle_catalog()
	var enemy := Battle.make_ball(catalog, [93, 41, -1, 0, 0, 0, 0, 0, -1, -1], 0)
	var party := Battle.make_ball(catalog, [49, 66, -1, 0, 0, 0, 0, 0, -1, -1], 0)
	view.battle = Battle.new([enemy, {}, {}], [party, {}, {}], func(_limit: int) -> int: return 0)
	view.battle.allow_flee = true
	view.battle.balls[3].hp = 0
	view.battle.balls[3].sp = 0
	view.battle.result = "lost"
	return view


func test_wild_defeat_yes_revives_without_payment_and_resumes_battle() -> void:
	for balance: int in [0, 500]:
		var view := _wild_defeat_view()
		view._progress = {"parameter": {"moneyBalance": balance}, "inventory": {7023: 1}}
		var charges: Array = []
		view._consume_item = func(id: int, count: int) -> bool:
			charges.append([id, count])
			return true
		view._open_defeat()
		assert_eq(view._defeat_page, view.DefeatPage.WILD_REVIVE)
		view._defeat_chosen(true)
		assert_eq([view.battle.result, view.battle.balls[3].hp, view.battle.balls[3].sp],
			[null, view.battle.balls[3].max_hp, view.battle.balls[3].max_sp])
		assert_eq([view._progress.parameter.moneyBalance, view._progress.inventory[7023], charges],
			[balance, 1, []])
		assert_eq(view._defeat_page, view.DefeatPage.REVIVED)
		view._defeat_confirmed()
		view._defeat_transition_finished(false)
		assert_true(view.resumed and not view._closed and view.phase == "position")
		view.free()


func test_wild_defeat_no_preserves_return_confirmation_and_failure_exit() -> void:
	var view := _wild_defeat_view()
	view._progress = {"parameter": {"moneyBalance": 0}, "inventory": {}}
	watch_signals(view)
	view._open_defeat()
	view._defeat_chosen(false)
	assert_eq(view._defeat_page, view.DefeatPage.RETURN)
	view._defeat_chosen(false)
	assert_eq(view._defeat_page, view.DefeatPage.WILD_REVIVE)
	assert_eq([view.battle.result, view.battle.balls[3].hp], ["lost", 0])
	view._defeat_chosen(false)
	view._defeat_chosen(true)
	view._defeat_transition_finished(false)
	assert_true(view._closed and not view.resumed)
	assert_signal_emitted(view, "completed")
	view.free()


func test_capture_sounds_follow_outcome_frames() -> void:
	var view := FixtureBattleView.new()
	var field := CaptureField.new()
	field.name = "Field"
	view.add_child(field)
	var sounds: Array[int] = []
	var exclusive: Array[int] = []
	view.effect_requested.connect(func(id: int): sounds.append(id))
	view.exclusive_effect_requested.connect(func(id: int): exclusive.append(id))
	view._capture_monster = func(_record: Dictionary) -> String: return ""
	view._capture_caught = false
	view._show_capture_stage(Battle.CaptureStage.HIDE, 0, 0)
	assert_eq(exclusive, [], "退场期间不提前播放捕获音效")
	view._show_capture_stage(Battle.CaptureStage.WAIT, 0, 0)
	view._show_capture_stage(Battle.CaptureStage.WAIT, 1, 0)
	assert_eq(exclusive, [116], "进入捕获动作时播放一次捕获音效")
	view._show_capture_stage(Battle.CaptureStage.RESULT, 21, 0)
	view._show_capture_stage(Battle.CaptureStage.RESULT, 27, 0)
	assert_eq(sounds, [118], "失败音效只在结果第 27 帧播放")
	sounds.clear()
	view._capture_caught = true
	view._show_capture_stage(Battle.CaptureStage.OBTAINED, 21, 0)
	view._show_capture_stage(Battle.CaptureStage.RESULT, 27, 0)
	assert_eq(sounds, [117], "成功音效只在入包帧播放")
	view.free()


func test_capture_result_resumes_battle_music_when_closed() -> void:
	var view := FixtureBattleView.new()
	var field := CaptureField.new()
	field.name = "Field"
	view.add_child(field)
	var box := Control.new()
	box.name = "CaptureBox"
	view.add_child(box)
	var resumed: Array[bool] = []
	view.battle_music_requested.connect(func(): resumed.append(true))
	view.phase = "capture_result"
	view._capture_caught = false
	view._capture_box_finished(true)
	assert_eq(resumed.size(), 0, "结果窗打开时不恢复音乐")
	view._capture_box_finished(false)
	assert_eq(resumed.size(), 1, "失败结果窗关闭并回到战斗时恢复音乐")
	view.free()


func test_invalid_settlement_offers_title_without_completing_battle() -> void:
	var original: Resource = AssetCatalog.battle_drop_tables
	AssetCatalog.battle_drop_tables = null
	var view := FixtureBattleView.new()
	var actions := Control.new()
	actions.name = "Actions"
	view.add_child(actions)
	view.battle = StubBattle.new()
	view._presentation = SettlementPresentation.new()
	view.phase = "result"
	var completions := []
	var exits := []
	view.completed.connect(func(outcome: Dictionary) -> void: completions.append(outcome))
	view.title_requested.connect(func(outcome: Dictionary) -> void: exits.append(outcome))
	view._open_result()
	assert_push_error("战斗掉落表未配置或类型无效")
	assert_eq(view.phase, "settlement_error")
	assert_string_contains(view.failure_message, "读取存档")
	assert_true(actions.visible)
	assert_true(view.exit_action.is_valid())
	view.press("Enter")
	assert_eq(exits.size(), 1)
	assert_eq(completions.size(), 0, "配置失败不能伪造胜利结算")
	view.free()
	AssetCatalog.battle_drop_tables = original


func test_failed_action_offers_title_instead_of_freezing() -> void:
	var view := FixtureBattleView.new()
	var actions := Control.new()
	actions.name = "Actions"
	view.add_child(actions)
	view.battle = FailedActionBattle.new()
	view.phase = "command"
	view._run("skill", 0)
	assert_eq(view.phase, "settlement_error")
	assert_string_contains(view.failure_message, "动作数据缺失")
	assert_true(view.exit_action.is_valid())
	view.free()


func test_drop_list_scrolls_with_up_down() -> void:
	var result: Control = ResultScene.instantiate()
	get_tree().root.add_child(result)
	await get_tree().process_frame
	var model := StubSettlement.new()
	model.items = [{"id": 0, "count": 1}, {"id": 0, "count": 1}, {"id": 0, "count": 1},
		{"id": 0, "count": 1}, {"id": 0, "count": 1}]
	result.settlement = model
	result._presentation = StubPresentation.new()
	result.stage = "items"
	result.handle_key("ArrowDown")
	assert_eq(int(result.scroll), 1, "下键滚一行")
	result.handle_key("ArrowRight")
	assert_eq(int(result.scroll), 1, "左右键不滚（原生只认上下）")
	result.handle_key("ArrowDown")
	result.handle_key("ArrowDown")
	assert_eq(int(result.scroll), 2, "底部夹住（items − 3）")
	result.handle_key("ArrowDown")
	assert_eq(int(result.scroll), 2, "到底后不越界")
	result.handle_key("ArrowUp")
	assert_eq(int(result.scroll), 1, "上键回滚一行")
	result.handle_key("ArrowUp")
	result.handle_key("ArrowUp")
	assert_eq(int(result.scroll), 0, "顶部夹住")
	result.handle_key("ArrowUp")
	assert_eq(int(result.scroll), 0, "到顶后不越界")
