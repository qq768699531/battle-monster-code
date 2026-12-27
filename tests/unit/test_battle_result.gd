extends "res://tests/unit/gut_case.gd"

## 战斗情报复用与战斗结算（`Battle_Win`）的掉落列表滚动：原生 `Battle_Win_mKeyPressed` 子状态 2 用
## 上／下（−1／−2）改 `BattleData.transition_parameter_bits`，三行可视、共 `items − 3`
## 个滚动位；左右键不参与。

const ResultScene = preload("res://game/battle/presentation/result/result.tscn")
const MonsterAcquisition = preload("res://game/monsters/monster_acquisition/monster_acquisition.gd")
const ResultPage = preload("res://game/battle/presentation/result/result.gd")
const PixelBorderScript = preload("res://engine/ui/pixel_border/pixel_border.gd")
const RewardProgress = preload("res://game/rewards/reward_progress/reward_progress.gd")
const Battle = preload("res://game/battle/combat/battle.gd")
const InfoScene = preload("res://game/battle/presentation/info/info.tscn")
const PartyPresentationHost = preload("res://game/menu/party/party_presentation_host.gd")
const Presentation = preload("res://game/battle/presentation/presentation.gd")
const MemberState = preload("res://game/monsters/battle_member_state/battle_member_state.gd")
const StatusPortrait = preload("res://game/menu/status/status_portrait/status_portrait.gd")
const Fixtures = preload("res://tests/unit/gameplay_fixtures.gd")
const BattleActionScene = preload("res://game/battle/presentation/battle_action/battle_action.tscn")
const BattleAction = preload("res://game/battle/presentation/battle_action/battle_action.gd")
const MonsterContent = preload("res://engine/data/monster_content/monster_content.gd")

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


func test_fallen_member_keeps_grave_and_existing_experience_in_result() -> void:
	var page: Control = ResultScene.instantiate()
	add_child_autofree(page)
	page._presentation = StubPresentation.new()
	var row := RewardProgress.make_row("member", 0, 13, 0, 1, 17)
	row.survived = false
	var icon: Node2D = page._rows[1].find_child("Monster", true, false)
	page._place_icon(icon, row)
	assert_true(icon.visible)
	assert_eq(icon.playback_state().identity, "special/battle_grave")
	assert_eq(icon.position, Vector2(11, 29))
	assert_almost_eq(ResultPage._experience_ratio(row, 10, 0.5), 17.0 / 65.0, 0.0001)
	row.survived = true
	page._place_icon(icon, row)
	assert_ne(icon.playback_state().identity, "special/battle_grave")


func test_result_avatar_frames_reuse_pixel_border_and_keep_the_clip() -> void:
	var page: Control = ResultScene.instantiate()
	add_child_autofree(page)
	for index in range(4):
		var row: Control = page.find_child("Row%d" % index, true, false)
		var box: Control = row.find_child("Box", false, false)
		var clip: Control = row.find_child("Clip", false, false)
		assert_eq(box.get_script(), PixelBorderScript, "头像框直接组合共享 PixelBorder 场景")
		assert_eq(box.size, Vector2(24, 24))
		assert_eq(box.get("border_color"), Color.BLACK)
		assert_eq(box.get("bg_color"), Color.TRANSPARENT)
		assert_true(box.get("inset_corners"))
		var background: ColorRect = row.find_child("Background", false, false)
		assert_eq(background.color, Color(0.0941176, 0.0509804, 0.0156863, 1))
		assert_lt(background.get_index(), clip.get_index())
		assert_lt(clip.get_index(), box.get_index(), "头像不能遮盖边框内角")
		assert_true(clip.clip_contents)
		assert_eq(clip.position, Vector2(1, 1))
		assert_eq(clip.size, Vector2(22, 22))


func test_result_upper_frame_reuses_pixel_border_and_keeps_geometry() -> void:
	var page: Control = ResultScene.instantiate()
	add_child_autofree(page)
	var list_frame: Control = page.find_child("ListFrame", true, false)
	var money_band: Control = page.find_child("MoneyBand", true, false)
	var border: Control = list_frame.find_child("InsetPixelBorder", false, false)
	assert_eq(money_band.get_parent(), list_frame, "金币色带作为上框内容绘制")
	assert_lt(money_band.get_index(), border.get_index(), "共享 PixelBorder 位于色带上层")
	assert_eq(border.get_script(), PixelBorderScript)
	assert_eq(border.get("border_color"), Color(0.0980392, 0.392157, 0.521569, 1))
	assert_eq(list_frame.size, Vector2(212, 126))
	assert_eq(money_band.size, Vector2(210, 9))
	assert_eq(money_band.position, Vector2(1, 116))


func test_result_experience_gage_outlines_use_pixel_border() -> void:
	var page: Control = ResultScene.instantiate()
	add_child_autofree(page)
	for index in range(4):
		var row: Control = page.find_child("Row%d" % index, true, false)
		var gage: Control = row.find_child("Gage", false, false)
		var outline: Control = gage.find_child("Outline", false, false)
		assert_lt(gage.find_child("Track", false, false).get_index(), outline.get_index())
		assert_lt(gage.find_child("FillBottom", false, false).get_index(), outline.get_index())
		assert_eq(outline.get_script(), PixelBorderScript)
		assert_eq(outline.size, Vector2(114, 5))
		assert_eq(outline.get("border_color"), Color.BLACK)
		assert_eq(outline.get("bg_color"), Color(0, 0, 0, 0))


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
		assert_eq([info.detail.monster.nickname_label.color, info.detail.monster.name_label.color],
			[Color.YELLOW, Color.YELLOW], "Menu_Monster_DrawDetail 用纯黄色绘制性格和名称")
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
		push_error("动作数据缺失")
		return {}


class RejectedActionBattle extends FailedActionBattle:
	func act(_action: String, _target: int, _frames: Dictionary, _segments: Dictionary,
			_deferred := false) -> Dictionary:
		return {"ok": false, "error": "目标不在有效候选中"}


class ItemUseBattle extends RefCounted:
	func begin_item(_item: Dictionary, _target: int) -> Dictionary:
		return {"ok": true, "code": 0, "consumed": true}


class InvalidItemBattle extends RefCounted:
	func begin_item(_item: Dictionary, _target: int) -> Dictionary:
		return {"ok": false, "error": "道具配置无效"}



class StubCatalog:
	func monster(id: int) -> MonsterDefinition:
		return AssetCatalog.load_gameplay_catalog().monster(id)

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


class CapturePage extends "res://game/battle/presentation/battle_view/battle_view.gd":
	var failure_message := ""

	func _set_note(text: String) -> void:
		failure_message = text



class NoCloneSlots extends Control:
	func content_clone_capacity() -> int:
		return 0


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
	var messages := {Battle.Kind.QUICK: Msg.Id.NETWORK_DEFEAT_QUICK,
		Battle.Kind.RANKED: Msg.Id.NETWORK_DEFEAT_RANKED,
		Battle.Kind.FRIENDLY: Msg.Id.NETWORK_DEFEAT_FRIENDLY,
		Battle.Kind.REMATCH: Msg.Id.NETWORK_DEFEAT_REMATCH}
	for kind: int in messages:
		var view := FixtureBattleView.new()
		var window := DefeatWindow.new()
		window.name = "Defeat"
		view.add_child(window)
		var assets := DefeatAssets.new()
		view.add_child(assets)
		view._assets = assets
		view.battle = DefeatedBattle.new()
		view.battle.kind = kind
		view._progress = {"inventory": {7023: 1}}
		view._open_defeat()
		assert_eq(view._defeat_page, view.DefeatPage.NETWORK)
		assert_eq(window.message, "%d %d " % [messages[kind], Msg.Id.NETWORK_DEFEAT_SUFFIX])
		view._defeat_confirmed()
		assert_true(window.closed)
		view.free()


class WildDefeatView extends FixtureBattleView:
	var resumed := false
	var cheats_enabled := false

	func _free_revive_enabled() -> bool:
		return cheats_enabled

	func _next() -> void:
		phase = "command"

	func _state_25() -> void:
		resumed = true
		phase = "position"


func _wild_defeat_view(roll := 0) -> WildDefeatView:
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
	view.battle = Battle.new([enemy, {}, {}], [party, {}, {}], func(limit: int) -> int: return roll % limit)
	view.battle.allow_flee = true
	view.battle.balls[3].hp = 0
	view.battle.balls[3].sp = 0
	view.battle.result = "lost"
	return view


func test_defeat_without_item_or_cheats_only_confirms_loss() -> void:
	var view := _wild_defeat_view()
	view._progress = {"inventory": {}}
	watch_signals(view)
	view._open_defeat()
	assert_eq(view._defeat_page, view.DefeatPage.EXIT)
	view._defeat_chosen(true)
	assert_eq([view.battle.result, view.battle.balls[3].hp], ["lost", 0])
	view._defeat_confirmed()
	view._defeat_transition_finished(false)
	assert_signal_emitted(view, "completed")
	view.free()


func test_defeat_yes_revives_without_payment_and_resumes_battle() -> void:
	for kind: int in [Battle.Kind.STANDARD, Battle.Kind.WILD, Battle.Kind.GUILD,
			Battle.Kind.GUILD_EVENT, Battle.Kind.CHALLENGE, Battle.Kind.ISLAND]:
		var view := _wild_defeat_view()
		view.cheats_enabled = true
		view.battle.kind = kind
		view.battle.allow_flee = kind == Battle.Kind.WILD
		view._progress = {"parameter": {"moneyBalance": 0}, "inventory": {}}
		var charges: Array = []
		view._consume_item = func(id: int, count: int) -> bool:
			charges.append([id, count])
			return true
		view._open_defeat()
		assert_eq(view._defeat_page, view.DefeatPage.FREE_REVIVE)
		view._defeat_chosen(true)
		assert_eq([view.battle.result, view.battle.balls[3].hp, view.battle.balls[3].sp],
			[null, view.battle.balls[3].max_hp, view.battle.balls[3].max_sp])
		assert_eq([view._progress.parameter.moneyBalance, view._progress.inventory, charges],
			[0, {}, []])
		assert_eq(view._defeat_page, view.DefeatPage.REVIVED)
		view._defeat_confirmed()
		view._defeat_transition_finished(false)
		assert_true(view.resumed and not view._closed and view.phase == "position")
		view.free()


func test_defeat_offers_revive_item_first_and_consumes_once_on_acceptance() -> void:
	for kind: int in [Battle.Kind.WILD, Battle.Kind.STANDARD]:
		var view := _wild_defeat_view()
		view.battle.kind = kind
		view.battle.allow_flee = kind == Battle.Kind.WILD
		view._assets = AssetCatalog
		view._presentation = Presentation.new(AssetCatalog)
		view._progress = {"inventory": {7023: 1}}
		var charges: Array = []
		view._consume_item = func(id: int, count: int) -> bool:
			charges.append([id, count])
			return true
		view._open_defeat()
		assert_eq(view._defeat_page, view.DefeatPage.ITEM)
		view._defeat_chosen(false)
		assert_eq(view._defeat_page, view.DefeatPage.RETURN)
		view._defeat_chosen(false)
		assert_eq(view._defeat_page, view.DefeatPage.ITEM)
		assert_eq(charges, [])
		view._defeat_chosen(true)
		view._defeat_chosen(true)
		assert_eq(charges, [[7023, 1]])
		assert_eq(view._defeat_page, view.DefeatPage.REVIVED)
		assert_eq(view.battle.balls[3].hp, view.battle.balls[3].max_hp)
		view.free()


func test_revive_payment_failure_stops_before_restoring_party() -> void:
	var view: Control = preload("res://game/battle/combat/battle.tscn").instantiate()
	add_child_autofree(view)
	var hero := Battle.make_ball(AssetCatalog.load_gameplay_catalog(), [49, 10, -1, 0, 0, 0, 0, 0, -1, -1], 0)
	var battle := Battle.new([hero.duplicate(true), {}, {}], [hero, {}, {}], func(n): return n - 1)
	battle.balls[3].hp = 0
	battle.select_actor()
	var charges := []
	view.start(battle, null, AssetCatalog, {"inventory": {7023: 1}}, func(id, count):
		charges.append([id, count])
		return false)
	await wait_seconds(0.5)
	view.press("ArrowLeft")
	view.press("Enter")
	view.press("Enter")
	view.press("Book")
	assert_eq([charges, view.auto_mode], [[[7023, 1]], false])
	assert_push_error("复活道具扣除失败")
	assert_eq([view.phase, battle.result, battle.balls[3].hp], ["error", "lost", 0])


func test_wild_defeat_no_preserves_return_confirmation_and_failure_exit() -> void:
	var view := _wild_defeat_view()
	view.cheats_enabled = true
	view._progress = {"parameter": {"moneyBalance": 0}, "inventory": {}}
	watch_signals(view)
	view._open_defeat()
	view._defeat_chosen(false)
	assert_eq(view._defeat_page, view.DefeatPage.RETURN)
	view._defeat_chosen(false)
	assert_eq(view._defeat_page, view.DefeatPage.FREE_REVIVE)
	assert_eq([view.battle.result, view.battle.balls[3].hp], ["lost", 0])
	view._defeat_chosen(false)
	view._defeat_chosen(true)
	view._defeat_transition_finished(false)
	assert_true(view._closed and not view.resumed)
	assert_signal_emitted(view, "completed")
	view.free()


func _capture_page(caught: bool, grant: Callable = Callable()) -> Control:
	var catalog := AssetCatalog.load_gameplay_catalog()
	var enemy := Battle.make_ball(catalog, [49, 10, -1, 0, 0, 0, 0, 0, -1, -1], 0)
	enemy.grade = 0
	var model := Battle.new([enemy, {}, {}], [enemy.duplicate(true), {}, {}],
		func(n: int): return 0 if caught else n - 1)
	model.actor = 3
	model.hero_level = 10
	model.allow_flee = true
	var page: Control = preload("res://game/battle/combat/battle.tscn").instantiate()
	page.set_script(CapturePage)
	page.name = "CaptureBattle"
	add_child_autofree(page)
	page.start(model, null, AssetCatalog, {"inventory": {"5000": 1}},
		func(_id, _count): return true, grant)
	page.selected_item = {"id": 5000, "type": 5, "index": 0}
	page.selected_action = "capture"
	page.phase = "target"
	page.press("Enter")
	$CaptureBattle/Field.target_accepted.emit(0)
	$CaptureBattle/Field.capture_sequence.player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	return page


func test_capture_sounds_follow_outcome_frames() -> void:
	for caught in [false, true]:
		var page := _capture_page(caught, func(_record): return MonsterAcquisition.Outcome.OBTAINED)
		var sounds := []
		var player: AnimationPlayer = $CaptureBattle/Field.capture_sequence.player
		page.exclusive_effect_requested.connect(func(id): sounds.append(id))
		page.effect_requested.connect(func(id): sounds.append(id))
		player.advance(0.29)
		assert_eq(sounds, [])
		player.advance(1.12)
		page.press("Enter")
		player.advance(1.04 if caught else 1.34)
		assert_eq([page.phase, page.battle.turns, sounds], ["capture_effect", 0, [116]],
			"投球后等待结果关键帧，确认键不能提前结算")
		player.advance(0.02)
		assert_eq([page.phase, page.battle.turns, sounds], ["capture_settled", 1, [116, 117 if caught else 118]])
		player.advance(0.55)
		assert_eq([page.phase, page.battle.turns], ["capture_result", 1], "收尾只开窗，不再结算")
		page.free()


## 入包结果：满包是业务提示；资料无效已由入包入口原生报告，战斗停止推进且不往画面写技术错误。
func test_capture_grant_separates_full_bag_from_technical_error() -> void:
	var outcomes: Array[MonsterAcquisition.Outcome] = [
		MonsterAcquisition.Outcome.BAG_FULL, MonsterAcquisition.Outcome.INVALID_DATA]
	var disabled: Array[bool] = []
	var notes: Array[String] = []
	for outcome: MonsterAcquisition.Outcome in outcomes:
		var view := _capture_page(true, func(_record): return outcome)
		var player: AnimationPlayer = $CaptureBattle/Field.capture_sequence.player
		player.advance(1.4)
		player.advance(1.06)
		disabled.append(view.process_mode == Node.PROCESS_MODE_DISABLED)
		notes.append(view.failure_message)
		view.free()
	assert_eq(disabled, [false, true])
	assert_eq(notes, ["怪物背包已满，捕获到的精灵没有入包", ""])


func test_capture_result_resumes_battle_music_when_closed() -> void:
	var view := _capture_page(false)
	var player: AnimationPlayer = $CaptureBattle/Field.capture_sequence.player
	var resumed := []
	view.battle_music_requested.connect(func(): resumed.append(true))
	player.advance(1.4)
	player.advance(1.46)
	var deadline := Time.get_ticks_msec() + 3000
	while $CaptureBattle/CaptureBox.is_transitioning() and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	assert_eq([view.phase, resumed.size()], ["capture_result", 0])
	view.press("Enter")
	while view.phase == "capture_result" and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	assert_eq([view.phase, resumed.size()], ["position", 1])
	player.advance(0.21)
	assert_eq($CaptureBattle/Field/Actors/Party0.modulate.a, 1.0)
	view.free()


func test_invalid_settlement_stops_without_completing_battle() -> void:
	var original: Resource = AssetCatalog.battle_drop_tables
	AssetCatalog.battle_drop_tables = null
	var view: FixtureBattleView = FixtureBattleView.new()
	var actions: Control = Control.new()
	actions.name = "Actions"
	view.add_child(actions)
	view.battle = StubBattle.new()
	view._presentation = SettlementPresentation.new()
	view.phase = "result"
	var completions: Array[Dictionary] = []
	var exits: Array[Dictionary] = []
	view.completed.connect(func(outcome: Dictionary) -> void: completions.append(outcome))
	view.title_requested.connect(func(outcome: Dictionary) -> void: exits.append(outcome))
	view._begin_victory()
	assert_push_error("战斗掉落表未配置或类型无效")
	assert_eq(view.process_mode, Node.PROCESS_MODE_DISABLED)
	assert_eq(view.phase, "error")
	assert_null(view.settlement)
	assert_eq(view.failure_message, "")
	assert_false(view.exit_action.is_valid())
	assert_eq(exits.size(), 0)
	assert_eq(completions.size(), 0, "配置失败不能伪造胜利结算")
	view.free()
	AssetCatalog.battle_drop_tables = original


func test_invalid_action_stops_without_a_title_prompt() -> void:
	var view: FixtureBattleView = FixtureBattleView.new()
	var actions: Control = Control.new()
	actions.name = "Actions"
	view.add_child(actions)
	view.battle = FailedActionBattle.new()
	view.phase = "command"
	view._run("skill", 0)
	assert_push_error("动作数据缺失")
	assert_eq(view.process_mode, Node.PROCESS_MODE_DISABLED)
	assert_eq(view.phase, "error")
	assert_eq(view.failure_message, "")
	assert_false(view.exit_action.is_valid())
	view._action_finished()
	view.free()


func test_rejected_action_does_not_offer_a_title_exit() -> void:
	var view := FixtureBattleView.new()
	var actions := Control.new()
	actions.name = "Actions"
	view.add_child(actions)
	view.battle = RejectedActionBattle.new()
	view.phase = "target_exit"
	view._run("attack", 0)
	assert_push_error("目标不在有效候选中")
	assert_eq(view.process_mode, Node.PROCESS_MODE_DISABLED)
	assert_eq(view.failure_message, "")
	assert_false(view.exit_action.is_valid())
	view.free()


func test_item_consumption_failure_stops_without_a_title_prompt() -> void:
	var view: FixtureBattleView = FixtureBattleView.new()
	view.battle = ItemUseBattle.new()
	view.phase = "target_exit"
	view.selected_item = {"id": 42}
	view._progress = {"inventory": {42: 1}}
	view._consume_item = func(_id: int, _count: int) -> bool: return false
	view._use_item()
	assert_push_error("战斗道具扣除失败")
	assert_eq(view.process_mode, Node.PROCESS_MODE_DISABLED)
	assert_eq(view.phase, "error")
	assert_eq(view.failure_message, "")
	assert_false(view.exit_action.is_valid())
	view.free()


func test_missing_consumption_receiver_is_not_reported_as_empty_inventory() -> void:
	var item_view: FixtureBattleView = FixtureBattleView.new()
	item_view.selected_item = {"id": 42}
	item_view._progress = {"inventory": {42: 1}}
	item_view._use_item()
	assert_push_error("战斗道具记录或扣除入口不可用")
	assert_eq(item_view.process_mode, Node.PROCESS_MODE_DISABLED)
	assert_eq(item_view.failure_message, "")
	item_view.free()
	var capture_view: FixtureBattleView = FixtureBattleView.new()
	capture_view.phase = "target"
	capture_view.selected_item = {"id": 5000}
	capture_view._progress = {"inventory": {5000: 1}}
	capture_view._run_capture()
	assert_push_error("捕获道具记录或扣除入口不可用")
	assert_eq(capture_view.process_mode, Node.PROCESS_MODE_DISABLED)
	assert_eq(capture_view.failure_message, "")
	capture_view.free()


func test_invalid_item_effect_reports_error_without_a_scene_message() -> void:
	var view: FixtureBattleView = FixtureBattleView.new()
	view.battle = InvalidItemBattle.new()
	view.selected_item = {"id": 42}
	view._progress = {"inventory": {42: 1}}
	view._consume_item = func(_id: int, _count: int) -> bool: return true
	view._use_item()
	assert_push_error("战斗道具使用失败：道具配置无效")
	assert_eq(view.process_mode, Node.PROCESS_MODE_DISABLED)
	assert_eq(view.failure_message, "")
	view.free()


func test_capture_payment_failure_stops_before_removing_target() -> void:
	var view := _capture_page(true)
	view._consume_item = func(_id, _count): return false
	$CaptureBattle/Field.capture_sequence.player.advance(1.4)
	assert_push_error("捕获道具扣除失败")
	assert_eq(view.process_mode, Node.PROCESS_MODE_DISABLED)
	assert_eq([view.battle.balls[0].species, view.battle.turns, view.failure_message], [49, 0, ""])
	view.free()


func test_capture_technical_failure_stops_without_a_scene_message() -> void:
	var view := _capture_page(false)
	view.battle.balls[0].native_arguments = []
	$CaptureBattle/Field.capture_sequence.player.advance(1.4)
	assert_push_error("对手没有记录原始参数")
	assert_eq(view.process_mode, Node.PROCESS_MODE_DISABLED)
	assert_eq([view.phase, view.failure_message], ["error", ""])
	view.free()


func test_missing_capture_receiver_preserves_the_target() -> void:
	var view := _capture_page(true)
	var player: AnimationPlayer = $CaptureBattle/Field.capture_sequence.player
	player.advance(1.4)
	player.advance(1.06)
	assert_push_error("捕获入口不可用")
	assert_eq(view.process_mode, Node.PROCESS_MODE_DISABLED)
	assert_eq([view.battle.balls[0].species, view.battle.turns, view.failure_message], [49, 0, ""])
	view.free()


func test_clone_capacity_error_stops_callbacks_without_clearing_evidence() -> void:
	var view: FixtureBattleView = FixtureBattleView.new()
	var field: NoCloneSlots = NoCloneSlots.new()
	field.name = "Field"
	view.add_child(field)
	var action: BattleAction = BattleActionScene.instantiate()
	view.add_child(action)
	view._action = action
	var content: MonsterContent = MonsterContent.new()
	content.clone_events["clone"] = {"all": false}
	view._content_monster = content
	view.phase = "action"
	action.notes.append({"kind": "evidence"})
	view._content_clone(&"clone")
	assert_push_error("精灵分身数量超过表现槽位")
	assert_eq(view.process_mode, Node.PROCESS_MODE_DISABLED)
	assert_eq(view.phase, "error")
	assert_eq(view._content_monster, content)
	assert_false(view.exit_action.is_valid())
	view._action_finished()
	view._action_stepped()
	assert_eq(action.notes, [{"kind": "evidence"}])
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


## Battle_Run_mRun:12–38。选择、关闭和确认分开，只有结果窗关闭后才允许退出。
func test_native_flee_routes() -> void:
	for choice in ["cancel", "success", "failure"]:
		var view := _wild_defeat_view(99 if choice == "failure" else 0)
		var window := DefeatWindow.new()
		window.name = "Flee"
		view.add_child(window)
		view.battle.revive()
		view.battle.actor = 3
		view.phase = "flee"
		var outcomes := []
		view.completed.connect(func(outcome: Dictionary): outcomes.append(outcome.result))
		view._flee_chosen(choice != "cancel")
		view._flee_transition_finished(false)
		assert_true(outcomes.is_empty())
		if choice == "cancel":
			assert_eq(view.phase, "command")
			assert_eq(view.battle.turns, 0)
		else:
			assert_eq(window.message, "8 " if choice == "success" else "9 ")
			view._flee_confirmed()
			assert_true(outcomes.is_empty())
			view._flee_transition_finished(false)
			if choice == "success":
				assert_eq(outcomes, ["escaped"])
			else:
				assert_true(outcomes.is_empty())
				assert_eq(view.phase, "position")
		view.free()


class InfoRequest extends Control:
	var species := -1

	func open_monster(ball: Dictionary, _presentation: Variant) -> void:
		species = ball.species


func test_native_info_skips_delay() -> void:
	var view := _wild_defeat_view()
	view.battle.revive()
	view.battle.actor = 3
	view.battle.balls[3].speed = 250
	var info := InfoRequest.new()
	info.name = "Info"
	view.add_child(info)
	view.selected_action = "info"
	view.target = 0
	view.phase = "target_exit"
	view._target_accepted(0)
	assert_eq(view.phase, "info")
	assert_eq(info.species, 93)
	assert_eq(view.battle.balls[3].speed, 250)
	assert_eq(view.battle.turns, 0)
	view.free()


func test_defeat_dialog_routes_choice_and_single_confirmation() -> void:
	var prompt := preload("res://game/battle/presentation/defeat/defeat.tscn").instantiate()
	add_child_autofree(prompt)
	watch_signals(prompt)
	assert_false(prompt.visible)
	prompt.present_select("继续？", 0)
	prompt.window.advance_transition(0.3)
	prompt.cancel()
	assert_signal_emitted_with_parameters(prompt, "chosen", [false])
	prompt.present_message("已恢复")
	prompt.window.advance_transition(0.3)
	prompt.window.advance_transition(0.3)
	prompt.accept()
	assert_signal_emit_count(prompt, "confirmed", 1)
	assert_signal_emit_count(prompt, "chosen", 1)


func test_native_defeat_confirmation() -> void:
	for decision in ["exit", "revive"]:
		var view := _wild_defeat_view()
		view.cheats_enabled = true
		view._progress = {"parameter": {"moneyBalance": 0}, "inventory": {}}
		var outcomes := []
		view.completed.connect(func(outcome: Dictionary): outcomes.append(outcome.result))
		view._open_defeat()
		view._defeat_transition_finished(true)
		assert_true(outcomes.is_empty())
		assert_false(view.resumed)
		if decision == "exit":
			view._defeat_chosen(false)
			view._defeat_transition_finished(true)
			assert_true(outcomes.is_empty())
			view._defeat_chosen(true)
		else:
			view._defeat_chosen(true)
			assert_false(view.resumed)
			view._defeat_confirmed()
		assert_true(outcomes.is_empty())
		view._defeat_transition_finished(false)
		if decision == "exit":
			assert_eq(outcomes, ["lost"])
			assert_false(view.resumed)
		else:
			assert_eq(view.phase, "position")
			assert_true(outcomes.is_empty())
		view.free()


class ResultAssets extends Node:
	func load_sprite(_id: String) -> AtlasTexture:
		return AtlasTexture.new()

	func text_message(_source: String, _id: int) -> String:
		return "A"

	func load_gameplay_catalog() -> GameplayData:
		return GameplayData.new()


## EFC_mainTouchSTYLE:78–82、189–196。CSWTCH.29[2,3] 和 [8,9] 去 0x400 后均为 0x1800。
## Menu_win_Box_DrawKeyInfo:12–20、116–122 仅注册左侧 OK，发奖和掉落阶段均可确认。
func test_native_result_footer_by_stage() -> void:
	const Transition = preload("res://engine/ui/window_transition/window_transition.gd")
	const Completion = preload("res://game/field/quests/quest_complete/quest_complete.tscn")
	var assets := ResultAssets.new()
	add_child_autofree(assets)
	var table := QuestTable.new()
	table.entries.append({"id": 46, "npc": 1, "goal_kind": 0, "goal_target": 1, "goal_count": 1,
		"reward_experience": 10, "reward_money": 1, "reward_item": 0, "reward_item_count": 0})
	for quest in [false, true]:
		var progress := StoryRuntime.initial_progress(0, 2)
		var container := Completion.instantiate() if quest else ResultScene.instantiate()
		add_child_autofree(container)
		var page: Control = container.view if quest else container
		if quest:
			var log := QuestLog.new()
			assert_true(log.accept(table, 46))
			assert_true(page.present_quest(assets, table, log, 46, progress))
		else:
			var settlement := ClockSettlement.new()
			settlement.rows = [{"kind": "hero", "level": 1, "experience": 0, "experience_left": 10,
				"threshold": 100, "flash": 0}]
			assert_true(page.open(settlement, Presentation.new(assets), progress))
		var window: Control = page.window
		var confirm: Control = window.get_node("Bounds/FooterLeft")
		watch_signals(page)
		assert_eq(page.stage, "opening")
		assert_false(window.footer_available(Transition.FooterSlot.LEFT))
		assert_false(window.footer_available(Transition.FooterSlot.RIGHT))
		assert_false(confirm.is_visible_in_tree())
		window.advance_transition(1.0)
		for expected in ["gain", "items"]:
			assert_eq(page.stage, expected)
			assert_true(window.footer_available(Transition.FooterSlot.LEFT))
			assert_false(window.footer_available(Transition.FooterSlot.RIGHT))
			assert_true(confirm.is_visible_in_tree())
			assert_eq(confirm.mouse_filter, Control.MOUSE_FILTER_STOP)
			assert_signal_not_emitted(page, "finished")
			if expected == "gain" and not quest:
				page.progress_player.advance(1.0)
			else:
				var event := InputEventMouseButton.new()
				event.button_index = MOUSE_BUTTON_LEFT
				event.pressed = true
				confirm.gui_input.emit(event)
		assert_eq(page.stage, "closed")
		assert_signal_emit_count(page, "finished", 1)
		assert_false(window.footer_available(Transition.FooterSlot.LEFT))
		assert_false(confirm.is_visible_in_tree())
		page.reset()
