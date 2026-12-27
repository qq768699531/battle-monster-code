extends "res://tests/unit/gut_case.gd"

const Battle = preload("res://game/battle/combat/battle.gd")
const BattleActionProfile = preload("res://game/battle/combat/battle_action_profile/battle_action_profile.gd")
const MonsterTraits = preload("res://game/monsters/monster_traits/monster_traits.gd")
const BattleSettlement = preload("res://game/battle/combat/battle_settlement/battle_settlement.gd")
const MonsterAnimation = preload("res://engine/anim/monster_animation/monster_animation.gd")
const BattleActionScene = preload("res://game/battle/presentation/battle_action/battle_action.tscn")
const Fixtures = preload("res://tests/unit/gameplay_fixtures.gd")
const NetworkBattleSetup = preload("res://game/prime/network/battle_setup/battle_setup.gd")
const BattleZoneRuntime = preload("res://game/prime/title/battle_zone_runtime/battle_zone_runtime.gd")
const PrimeContext = preload("res://game/prime/title/prime_title_runtime/prime_title_runtime.gd")
const BattlePages = preload("res://game/prime/pages/battle_pages/battle_pages.tscn")
const BattleLogRow = preload("res://game/prime/pages/battle_pages/battle_log_row.gd")
const BattleZoneScene = preload("res://game/prime/title/battle_zone/battle_zone.tscn")
const BattlePageView = preload("res://game/prime/pages/battle_pages/battle_pages.gd")
const WindowTransition = preload("res://engine/ui/window_transition/window_transition.gd")
const WindowPhase = WindowTransition.BoxPhase
const PrimeLayout = preload("res://game/prime/ui/layout/layout.gd")
const NumberPad = preload("res://engine/input/virtual_number_pad.gd")

var CATALOG: GameplayData = Fixtures.battle_catalog()


func test_high_species_id_and_awakening_are_independent() -> void:
	var catalog: GameplayData = CATALOG.duplicate()
	catalog.monsters = CATALOG.monsters.duplicate()
	var species: MonsterDefinition = CATALOG.monster(49).duplicate(true)
	species.id = 100049
	var boosted_abilities: Array[int] = species.ability_inputs.duplicate()
	boosted_abilities[0] += 20
	species.awakened_data = {"ability_inputs": boosted_abilities}
	catalog.monsters.append(species)
	var normal := Battle.make_ball(catalog, [100049, 10, 0, 0, 0, 0, 0, 0, -1, 0], 0)
	var awakened := Battle.make_ball(catalog, [100049, 10, 0, 0, 0, 1, 0, 0, -1, 0], 0)
	assert_eq([normal.species, awakened.species], [100049, 100049])
	assert_false(Battle.is_awakened(normal))
	assert_true(Battle.is_awakened(awakened))
	assert_gt(awakened.stats[0], normal.stats[0])
	assert_ne(species.ability_inputs, boosted_abilities, "觉醒不能修改共享物种定义")
	var normal_rating := Battle.capture_rating(normal, {}, 99, 0, -1, 0)
	assert_eq(Battle.capture_rating(awakened, {}, 99, 0, -1, 0), normal_rating / 8)
	assert_eq(Battle.capture_rating(awakened, {"type": 7, "index": 30}, 99, 0, -1, 0), 100)
	assert_eq(Battle.capture_record(awakened).nativeArguments[2], 1)


class LogResultOutput extends Control:
	var icon: Texture2D

	func set_icons(_icons: Array[Texture2D]) -> void:
		pass

	func present_result(_values: Array[String], _detail: String, _mode: Texture2D,
			result: Texture2D, _selected: bool) -> void:
		icon = result


func test_rank_display_prefers_position_change_over_elo() -> void:
	var payload := {"rank": 3, "rank_delta": -2, "rank_change": -17}
	assert_eq(BattleZoneRuntime._battle_zone_stats(payload).rank_change, -2)
	payload.rank_delta = 0
	assert_eq(BattleZoneRuntime._battle_zone_stats(payload).rank_change, 0)
	payload.erase("rank_delta")
	assert_eq(BattleZoneRuntime._battle_zone_stats(payload).rank_change, -17)


func test_battle_zone_home_panel_and_record_units() -> void:
	var view = BattleZoneScene.instantiate()
	add_child_autofree(view)
	assert_true(view.configure(AssetCatalog))
	view.present({"scene": 15, "window_state": 4, "network_battle_zone": true,
		"network_battle_stats": {"rank": 12, "rank_change": 340, "ranked_wins": 18,
			"ranked_losses": 12, "friendly_wins": 3, "friendly_losses": 4,
			"offline_wins": 1, "offline_losses": 2}})
	assert_eq(Rect2i(view.statistics_panel.get_global_rect()), Rect2i(96, 44, 120, 156),
		"战绩底板不叠加默认偏移，不再超出窗框遮住按钮和页脚")
	var rank = view.stat_rows[0]
	var ranked = view.stat_rows[1]
	assert_true(rank.left_cell.unit.visible, "排名单位已确认为位")
	assert_eq(rank.left_cell.unit.text, "位")
	assert_eq([rank.left_cell.number.text, rank.right_cell.number.text,
		rank.left_cell.unit.text, rank.right_cell.unit.visible],
		["12", "340", AssetCatalog.text_message(Msg.SOURCE, Msg.Id.BATTLE_ZONE_RANK_UNIT), false])
	assert_eq([ranked.left_cell.unit.text, ranked.right_cell.unit.text,
		ranked.left_cell.unit.visible, ranked.right_cell.unit.visible, ranked.right_cell.unit.color],
		[AssetCatalog.text_message(Msg.SOURCE, Msg.Id.BATTLE_ZONE_WIN_UNIT),
			AssetCatalog.text_message(Msg.SOURCE, Msg.Id.BATTLE_ZONE_LOSS_UNIT),
			true, true, Color("#fdc217")], "胜负单位使用原文，败场单位为黄色")
	var frame = load("res://engine/ui/window_transition/window_transition.tscn").instantiate()
	add_child_autofree(frame)
	frame.window_size = Vector2i(228, 212)
	view.attach_window(frame)
	view.present({"scene": 15, "window_state": WindowPhase.BAR_FADED, "network_battle_zone": true})
	frame.present_player_phase(WindowPhase.BAR_FADED)
	frame.advance_transition(0.06)
	assert_true(view.visible)
	assert_eq(view.statistics_panel.global_position, frame.window_rect().position + Vector2(10, 30))
	frame.present_player_phase(WindowPhase.CLOSING_BODY)
	frame.advance_transition(0.06)
	assert_eq(view.statistics_panel.global_position, frame.window_rect().position + Vector2(10, 30),
		"正文在收窗动画中由通用窗口实时定位，无需再次 present")
	view.present({"scene": 15, "window_state": WindowPhase.STABLE, "network_battle_zone": false})
	assert_false(view.statistics_panel.is_visible_in_tree(), "离开战斗区域后隐藏已挂载的正文")


func test_battle_pages_open_target_return_and_expose_touch_rows() -> void:
	var context := PrimeContext.new()
	var zone := context.battle_zone_runtime
	zone.open(context, {})
	assert_true(zone.complete(context, "battle-ranked", {"entries": [
		{"username": "rival", "rank": 2, "display_name": "Rival", "wins": 1}]}))
	context.window_state = 4
	var view := BattlePages.instantiate()
	add_child_autofree(view)
	assert_true(view.configure(AssetCatalog))
	var paint := {"scene": 15, "window_state": 4}
	zone.paint_page(paint)
	view.present(paint)
	assert_true(view.visible)
	assert_eq(view.regions(paint).size(), 6, "行、上下箭头及 OK／FRIEND／BACK")
	var body_clip: Control = view._body_clip
	var body: Control = body_clip.get_child(0)
	# BodyClip 挂在稳态 Layout 下，实际随窗口缩放裁切的是外层 Content。
	var clip: Control = body_clip.get_parent().get_parent()
	var original_size := body.size
	for phase in [WindowPhase.BAR_FADED, WindowPhase.CLOSING_BODY]:
		paint.window_state = phase
		view.present(paint)
		var frame: Control = view.presentation_window()
		frame.advance_transition(0.075)
		assert_almost_eq(frame.phase_fraction(), 0.5, 0.01)
		assert_true(frame.is_ancestor_of(clip))
		assert_true(body_clip.clip_contents)
		assert_true(clip.clip_contents)
		assert_almost_eq(clip.get_global_rect().end.y,
			frame.window_rect().end.y + frame.get_node("Bounds/Body").offset_bottom, 0.01)
		assert_eq(body.size, original_size)
		frame.advance_transition(1.0)
	zone.dispatch(context, TouchCode.Key.OK)
	assert_eq(context._pending_effects.back().username, "rival")
	var own := {"username": "self", "display_name": "Self", "rank": 1,
		"wins": 0, "losses": 0, "team": []}
	var rival := {"username": "rival", "display_name": "Rival", "rank": 2,
		"wins": 1, "losses": 0, "team": [{"species": 49, "level": 5,
			"nativeArguments": [49, 5, 0, -1, 0]}]}
	assert_false(zone.complete(context, "battle-target", {"username": "rival", "team": rival.team}))
	assert_true(zone.complete(context, "battle-target",
		{"username": "rival", "team": rival.team, "own": own, "opponent": rival}))
	zone.refresh_records(context, {"username": "self", "rank": 1, "rank_change": 16})
	context.window_state = 4
	paint = {"scene": 15, "window_state": 4}
	zone.paint_page(paint)
	view.present(paint)
	assert_true(view.visible)
	zone.dispatch(context, TouchCode.Key.BACK)
	assert_eq(zone.page, BattleZoneRuntime.Page.TARGET, "收窗期间保留当前页面")
	assert_eq(context.window_state, WindowPhase.CLOSING_BODY)
	zone.dispatch(context, TouchCode.Key.BACK)
	assert_eq(zone.page, BattleZoneRuntime.Page.TARGET, "收窗期间不能重复返回")
	context.window_state = WindowPhase.CLOSED
	zone.run(context)
	assert_eq(zone.page, BattleZoneRuntime.Page.RANKED)
	assert_eq(context.window_state, WindowPhase.BAR_FADED, "上一级通过通用窗口重新展开")
	assert_eq(context._pending_effects.back().action, "battle-ranked",
		"排名战战绩刷新后，返回排名战列表时重新请求对手")
	assert_true(zone.complete(context, "battle-ranked", {"entries": [
		{"username": "rival", "rank": 1, "display_name": "Rival", "wins": 1,
			"rating": 1016}]}))
	assert_eq(zone.entries[0].rank, 1, "使用战后刷新后的排名列表")


func test_native_battle_footer_availability() -> void:
	var context := PrimeContext.new()
	var zone := context.battle_zone_runtime
	zone.open(context, {"username": "self"})
	var view := BattlePages.instantiate()
	add_child_autofree(view)
	assert_true(view.configure(AssetCatalog))
	context.window_state = WindowPhase.STABLE
	for page in [zone.Page.RANKED, zone.Page.FRIENDLY, zone.Page.LOG, zone.Page.RANKING]:
		zone.page = page
		_check_battle_keys(zone, view, page != zone.Page.RANKING)
	zone.page = zone.Page.CHALLENGE
	_check_battle_keys(zone, view, false)
	var completed := {zone.Challenge.KEY: {"version": 1, "active": false, "wins": 10,
		"completed_at": 2000000000, "service_id": "a".repeat(32), "username": "self"}}
	assert_true(zone.configure_challenge(completed, 2000000000))
	_check_battle_keys(zone, view, false)
	zone.dispatch(context, TouchCode.Key.OK)
	assert_true(context._pending_effects.is_empty())
	assert_eq(context.window_state, WindowPhase.STABLE)
	assert_true(zone.configure_challenge(completed, 2000086400))
	_check_battle_keys(zone, view, true)
	zone.dispatch(context, TouchCode.Key.OK)
	assert_eq(context._pending_effects.back().action, "battle-challenge")


func _check_battle_keys(zone: RefCounted, view: Node2D, ok: bool) -> void:
	var paint := {"scene": 15, "window_state": WindowPhase.STABLE}
	zone.paint_page(paint)
	view.present(paint)
	var keys: Array = view.regions(paint).map(func(hit: Dictionary): return hit.key)
	var window: Control = view.presentation_window()
	assert_eq(window.footer_available(WindowTransition.FooterSlot.LEFT), ok, str(zone.page))
	assert_eq(keys.has(TouchCode.Key.OK), ok, str(zone.page))
	assert_true(window.footer_available(WindowTransition.FooterSlot.RIGHT))
	assert_true(keys.has(TouchCode.Key.BACK))


func test_challenge_description_and_ready_team_preview() -> void:
	var context := PrimeContext.new()
	var zone := context.battle_zone_runtime
	zone.open(context, {"username": "self"})
	assert_true(zone.configure_challenge({}, 2000000000))
	zone.network_battle_selected = 3
	zone.dispatch(context, TouchCode.Key.OK)
	context.window_state = 4
	var view := BattlePages.instantiate()
	add_child_autofree(view)
	assert_true(view.configure(AssetCatalog))
	var paint := {"scene": 15, "window_state": 4}
	zone.paint_page(paint)
	view.present(paint)
	assert_true(view.challenge_view.visible)
	assert_eq([view.challenge_view.description_frame.bg_color.a,
		view.challenge_view.status_frame.bg_color.a], [0.0, 0.0],
		"说明与今日状态只画边框，不遮住窗口后的背景")
	assert_string_contains(view.challenge_view.status_label.text, "[color=#90D060]NO[/color]")
	zone.dispatch(context, TouchCode.Key.OK)
	assert_eq(context._pending_effects.back().action, "battle-challenge")
	assert_true(zone.complete(context, "battle-challenge",
		{"entries": [{"username": "rival", "rank": 24}]}))
	var monster := {"species": 13, "level": 5, "nativeArguments": [13, 5, 1, -1, 0]}
	var normal := {"species": 13, "level": 5, "nativeArguments": [13, 5, 0, -1, 0]}
	var own := {"username": "self", "display_name": "Self", "rank": 12,
		"wins": 18, "losses": 12, "team": [monster, normal]}
	var rival := {"username": "rival", "display_name": "Rival", "rank": 24,
		"id": "13912349000", "wins": 8, "losses": 10, "team": [monster]}
	assert_true(zone.complete(context, "battle-target",
		{"username": "rival", "team": rival.team, "own": own, "opponent": rival}))
	context.window_state = 4
	paint = {"scene": 15, "window_state": 4}
	zone.paint_page(paint)
	view.present(paint)
	assert_eq([view.own_team.panel.members[0].visible, view.own_team.panel.members[1].visible,
		view.own_team.panel.members[2].visible, view.opponent_team.panel.members[1].visible],
		[true, true, false, false], "上下复用同一面板，不足三个的槽不显示")
	assert_eq(view.own_team.panel.members[0].portrait.animation._identity, "mon2/m_b_013_2")
	assert_eq(view.own_team.panel.members[1].portrait.animation._identity, "mon2/m_b_013_1")
	assert_eq(view.opponent_team.panel.members[0].portrait.animation._identity, "mon2/m_b_013_2")
	assert_true(view.own_team.panel.members[0].portrait.animation._running)
	assert_eq(view.opponent_team.panel.identity_label.text, "139-XXXX-9000")
	assert_string_contains(view.own_team.panel.left_stat.text, "18")
	assert_string_contains(view.own_team.panel.left_stat.text, "胜")
	assert_eq(view.regions(paint).map(func(region: Dictionary) -> int: return region.key),
		[TouchCode.Key.OK, view.UI.PanelKey.MIDDLE, TouchCode.Key.BACK],
		"准备页保留 OK／FRIEND／BACK")
	zone.dispatch(context, view.UI.PanelKey.MIDDLE)
	assert_eq([zone.modal_action, zone.modal_subject], ["battle-friend-add", "rival"])
	zone.dispatch(context, TouchCode.Key.OK)
	assert_eq([context._pending_effects.back().action, context._pending_effects.back().mode],
		["battle-start", "challenge"])
	zone.dispatch(context, TouchCode.Key.BACK)
	assert_eq(zone.page, BattleZoneRuntime.Page.TARGET)
	context.window_state = WindowPhase.CLOSED
	zone.run(context)
	assert_eq(zone.page, BattleZoneRuntime.Page.CHALLENGE)
	paint = {"scene": 15, "window_state": 4}
	zone.paint_page(paint)
	view.present(paint)
	assert_false(view.own_team.panel.members[0].visible, "离开准备页释放头像")
	assert_false(view.opponent_team.panel.members[0].visible)
	view.challenge_view.present(null)
	assert_true(view.challenge_view.status_label.text.ends_with("--"), "未绑定存档时不伪造为 NO")
	var completed := {zone.Challenge.KEY: {"version": 1, "active": false, "wins": 10,
		"completed_at": 2000000000, "service_id": "a".repeat(32), "username": "self"}}
	assert_true(zone.configure_challenge(completed, 2000000000))
	assert_true(zone.challenge_completed)
	assert_true(zone.configure_challenge(completed, 2000086400))
	assert_false(zone.challenge_completed, "跨日刷新后，昨日的十连胜不显示 YES")


func test_ranking_uses_shared_list_and_fixed_self_row() -> void:
	var context := PrimeContext.new()
	var zone := context.battle_zone_runtime
	zone.open(context, {})
	var entries: Array = []
	for index in range(8):
		entries.append({"username": "rival%d" % index, "rank": index + 1,
			"rating": 340, "id": "13812348000"})
	var own := {"username": "self", "rank": 12.0, "rating": 340.0, "id": "13912349000"}
	assert_true(zone.complete(context, "battle-ranking", {"entries": entries, "own": own}))
	zone.selected = 7
	context.window_state = 4
	var view := BattlePages.instantiate()
	add_child_autofree(view)
	assert_true(view.configure(AssetCatalog))
	var paint := {"scene": 15, "window_state": 4}
	zone.paint_page(paint)
	view.present(paint)
	assert_eq([view.ranking_list.get_script(), view.ranking_list.rows[0].get_script()],
		[view.ranked_list.get_script(), view.ranking_own.get_script()], "列表与本人行复用已有组件")
	assert_eq([view.ranking_list.first_visible, view.ranking_list.rows.size()], [3, 5])
	assert_eq(view.ranking_own.identity_label.text, AssetCatalog.text_message(Msg.SOURCE, 231))
	assert_eq(Rect2i(view.ranking_own.get_global_rect()), Rect2i(99, 179, 202, 24))
	var regions: Array = view.regions(paint)
	assert_false(regions.any(func(region: Dictionary) -> bool:
		return region.key == TouchCode.Key.OK and region.y >= 211), "排行页无 OK 页脚")
	assert_true(regions.any(func(region: Dictionary) -> bool: return region.key == view.UI.PanelKey.MIDDLE))
	assert_eq(paint.network_battle_ranking_own, own)


func test_battle_page_scroll_and_invalid_or_legacy_records() -> void:
	var context := PrimeContext.new()
	var zone := context.battle_zone_runtime
	zone.open(context, {})
	var entries := []
	for index in 8:
		entries.append({"username": "rival%d" % index, "rank": index + 1})
	assert_true(zone.complete(context, "battle-ranked", {"entries": entries}))
	zone.selected = 7
	var paint := {"scene": 15, "window_state": 4}
	zone.paint_page(paint)
	var view := BattlePages.instantiate()
	add_child_autofree(view)
	assert_true(view.configure(AssetCatalog))
	view.present(paint)
	var regions: Array = view.regions(paint)
	assert_eq(regions.size(), 11)
	assert_eq(regions[0].repeats, 5)
	assert_eq(regions[5].key, TouchCode.Key.OK)
	assert_eq(view.ranked_list.first_visible, 2, "选中第八行时共用列表滚动到第三行")
	assert_false(zone.complete(context, "battle-ranked",
		{"entries": [{"username": "rival", "rank": "invalid"}]}))
	assert_true(zone.complete(context, "battle-log",
		{"log": [{"mode": "ranked", "result": "win"}]}))
	zone.dispatch(context, TouchCode.Key.OK)
	assert_true(context.warning_text.contains("对手"))


func test_battle_lists_bind_score_identity_and_share_friend_actions() -> void:
	assert_eq(BattlePageView.score_values({"rank": 12.0, "rating": 340.0, "id": "13812348000"}),
		["12", "340", "138-XXXX-8000"], "JSON 数值绑定图标数字，不把胜场当成积分")
	assert_eq(BattlePageView.score_values({"wins": 340}), ["XXXX", "--", "XXX-XXXX-XXXX"])
	var context := PrimeContext.new()
	var zone := context.battle_zone_runtime
	zone.open(context, {"username": "self"})
	for operation: String in ["battle-ranked", "battle-log"]:
		var payload := {"log": [{"opponent": "rival", "rank": 12, "id": "13812348000",
				"at": 1796097600, "mode": "ranked", "result": "loss"}]}
		if operation == "battle-ranked":
			payload = {"entries": [{"username": "rival", "rank": 12, "rating": 340,
				"id": "13812348000"}]}
		assert_true(zone.complete(context, operation, payload))
		context.modal_state = 0
		zone.dispatch(context, 48)
		assert_eq([zone.modal_id, zone.modal_subject], [271, "rival"],
			"排名战与记录的 FRIEND 均操作选中的真实对手")
	var view := BattlePages.instantiate()
	add_child_autofree(view)
	assert_true(view.configure(AssetCatalog))
	var paint := {"scene": 15, "window_state": 4}
	zone.paint_page(paint)
	view.present(paint)
	assert_true(view.log_list.visible and view.log_list.rows.size() == 1,
		"记录中的日期、号码与结果图标均能实例化并绑定")


func test_battle_log_result_uses_only_known_icons() -> void:
	var row := BattleLogRow.new()
	var output := LogResultOutput.new()
	output.name = "Row"
	row.add_child(output)
	add_child_autofree(row)
	row.loss_icon = PlaceholderTexture2D.new()
	row.present({"result": "loss"}, false)
	assert_eq(output.icon, row.loss_icon, "失败仍显示图标")
	for result in ["win", "draw", ""]:
		row.present({"result": result}, false)
		assert_null(output.icon, "%s 没有已确认的结果图标" % result)


func test_friendly_list_uses_shared_scrolling_and_full_add_row() -> void:
	var view := BattlePages.instantiate()
	add_child_autofree(view)
	assert_true(view.configure(AssetCatalog))
	var entries := []
	for index in 7:
		entries.append({"username": "rival%d" % index, "rank": index + 1, "rating": 340})
	var paint := {"scene": 15, "window_state": 4, "network_battle_zone": true,
		"network_battle_page": BattleZoneRuntime.Page.FRIENDLY, "network_battle_entries": entries,
		"network_battle_list_selected": 6}
	view.present(paint)
	await get_tree().process_frame
	assert_eq([view.friendly_list.first_visible,
		Rect2i(view.friendly_list.rows[0].get_global_rect()), view.id_input.row.get_rect()],
		[2, Rect2i(99, 39, 189, 26), Rect2(8, 168, 212, 26)])
	var regions: Array = view.regions(paint)
	var add_region: Dictionary = regions.filter(func(region: Dictionary) -> bool:
		return region.key == BattleZoneRuntime.FRIEND_INPUT_KEY)[0]
	assert_eq(Rect2i(add_region.x, add_region.y, add_region.width, add_region.height),
		Rect2i(94, 182, 212, 26),
		"添加整行可点击，包含右侧复用加号")


func test_battle_zone_uses_lifetime_counts_when_log_is_truncated() -> void:
	var stats := BattleZoneRuntime._battle_zone_stats({"rank": 3, "log": [],
		"wins": 101, "losses": 1, "draws": 0, "mode_counts": {
			"ranked": {"wins": 101, "losses": 0},
			"friendly": {"wins": 0, "losses": 1},
			"offline": {"wins": 0, "losses": 0}}})
	assert_eq(stats.ranked_wins, 101)
	assert_eq(stats.friendly_losses, 1)


func test_battle_friend_confirmation_and_refresh() -> void:
	var context := PrimeContext.new()
	var zone := context.battle_zone_runtime
	zone.open(context, {"username": "self"})
	assert_true(zone.complete(context, "battle-ranking", {"entries": [
		{"username": "other", "display_name": "Other", "rank": 2}]}))
	zone.dispatch(context, 48)
	assert_eq(zone.modal_id, 271)
	context.modal_state = 4
	zone.dispatch_modal(context, TouchCode.Key.OK)
	context.modal_state = -4
	zone.run(context)
	assert_eq(context._pending_effects.back().action, "battle-friend-add")
	assert_true(zone.complete(context, "battle-friend-add", {"friends": ["other"]}))
	assert_eq(context.warning_kind, 1)
	context.warning_kind = 0
	context.modal_state = 0
	assert_true(zone.complete(context, "battle-friendly", {"entries": [
		{"username": "other", "display_name": "Other", "rank": 2}]}))
	zone.dispatch(context, 48)
	assert_eq(zone.modal_id, 278)
	assert_eq(context.modal_selection, 1)
	context.modal_state = 4
	zone.dispatch_modal(context, TouchCode.Pad.LEFT)
	zone.dispatch_modal(context, TouchCode.Key.OK)
	context.modal_state = -4
	zone.run(context)
	assert_eq(context._pending_effects.back().action, "battle-friend-delete")
	assert_true(zone.complete(context, "battle-friend-delete", {"friends": []}))
	assert_eq(context._pending_effects.back().action, "battle-friendly")


func test_friend_id_input_opens_confirmation() -> void:
	var context := PrimeContext.new()
	var zone := context.battle_zone_runtime
	zone.open(context, {"username": "self"})
	assert_true(zone.complete(context, "battle-friendly", {"entries": []}))
	zone.dispatch(context, BattleZoneRuntime.FRIEND_INPUT_KEY)
	assert_true(zone.friend_input)
	zone.dispatch(context, TouchCode.Key.OK)
	zone.friend_name = "01987654321"
	zone.dispatch(context, TouchCode.Key.OK)
	zone.dispatch(context, TouchCode.Key.OK)
	assert_false(zone.friend_input)
	assert_eq(zone.modal_id, 271)
	context.modal_state = 4
	zone.dispatch_modal(context, TouchCode.Key.OK)
	context.modal_state = -4
	zone.run(context)
	assert_eq(context._pending_effects.back().username, "01987654321")
	assert_false(zone.complete(context, "battle-friend-add", {
		"friends": ["legacy"], "friend": "legacy", "id": "01123456789"}))
	assert_true(zone.complete(context, "battle-friend-add", {
		"friends": ["legacy"], "friend": "legacy", "id": "01987654321"}))
	assert_eq(context._pending_effects.back().action, "battle-friendly")


func test_friend_number_pad_input_and_navigation() -> void:
	var context := PrimeContext.new()
	var zone := context.battle_zone_runtime
	zone.open(context, {"username": "self"})
	assert_true(zone.complete(context, "battle-friendly", {"entries": []}))
	zone.dispatch(context, BattleZoneRuntime.FRIEND_INPUT_KEY)
	context.scene = context.NETWORK
	context.window_state = WindowPhase.STABLE
	zone.dispatch(context, PrimeLayout.NUMBER_PAD_DIGIT_0 + 1)
	assert_eq(zone.friend_name, "", "未进入编辑前不接受数字")
	zone.dispatch(context, context.device_keycode_to_native(KEY_ENTER))
	assert_true(context.number_pad_active())
	zone.dispatch(context, context.device_keycode_to_native(KEY_RIGHT))
	zone.dispatch(context, context.device_keycode_to_native(KEY_SPACE))
	zone.dispatch(context, PrimeLayout.NUMBER_PAD_DIGIT_0 + 3)
	assert_eq(zone.friend_name, "23")
	zone.dispatch(context, NumberPad.Key.DELETE)
	assert_eq(zone.friend_name, "2", "CLR 删除最后一位")
	zone.dispatch(context, TouchCode.Key.BACK)
	assert_eq(zone.friend_name, "", "返回撤销草稿并回到选中态")
	assert_false(zone.friend_editing)
	zone.dispatch(context, TouchCode.Key.OK)
	zone.friend_name = "2".repeat(11)
	zone.dispatch(context, PrimeLayout.NUMBER_PAD_DIGIT_0 + 1)
	assert_eq(zone.friend_name.length(), 11, "编号最多输入 11 位")
	zone.friend_name = "2"
	zone.dispatch(context, TouchCode.Key.OK)
	assert_true(zone.friend_submit_selected, "完成输入后焦点前进")
	assert_eq(zone.friend_editor.state, zone.IdInput.State.INACTIVE, "焦点离开时输入控件不再选中")
	assert_eq(zone.modal_id, 0)
	zone.dispatch(context, TouchCode.Key.BACK)
	assert_eq(zone.friend_editor.state, zone.IdInput.State.SELECTED, "返回数值行时重新选中")
	zone.dispatch(context, TouchCode.Key.OK)
	zone.dispatch(context, TouchCode.Key.OK)
	zone.dispatch(context, TouchCode.Key.OK)
	assert_eq(zone.modal_id, 0)
	assert_true(zone.friend_input, "无效编号保留输入")


func test_friend_number_pad_uses_shared_touch_controls() -> void:
	var page = BattlePages.instantiate()
	add_child_autofree(page)
	assert_true(page.configure(AssetCatalog))
	var paint := {"scene": 15, "window_state": 4, "network_battle_zone": true,
		"network_battle_page": BattleZoneRuntime.Page.FRIENDLY, "network_battle_friend_input": true,
		"network_battle_friend_editing": true}
	page.present(paint)
	assert_true(page.id_input.number_pad.is_visible_in_tree())
	assert_true(page.id_input.touch_keys.is_visible_in_tree())
	assert_eq(BattlePageView.regions(paint).size(), 12, "十个数字和 OK／CLR 均有触控区域")
	paint["network_battle_friend_name"] = "0198765432"
	page.present(paint)
	assert_eq(page.id_input.row.value_text(), "019-876-5432")
	paint["modal_state"] = 1
	page.present(paint)
	assert_false(page.id_input.number_pad.visible, "确认框打开时隐藏数字键盘")
	assert_false(page.id_input.touch_keys.visible)


func test_network_battle_builds_isolated_parties_and_rejects_bad_records() -> void:
	var member := {"species": 49, "level": 5, "nativeArguments": [49, 5, 0, -1, 0],
		"nickname": 0, "hp": 1, "sp": 1}
	var progress := {"monsters": [member], "partyOrder": [0], "parameter": {"level": 5}}
	progress.parameter["development"] = {"growth": [4, 4, 4, 4, 4, 4]}
	var result := NetworkBattleSetup.create(CATALOG, progress, [member], Battle.Kind.QUICK,
		func(_limit: int) -> int: return 0)
	assert_true(result.ok, str(result.get("error", "")))
	if result.ok:
		assert_eq(result.battle.balls[0].hp, result.battle.balls[0].max_hp)
		assert_eq(result.battle.balls[3].hp, result.battle.balls[3].max_hp)
		assert_eq(member.hp, 1, "准备战斗不修改原存档")
		assert_true(result.battle.balls[1].is_empty())
		assert_eq(result.battle.kind, Battle.Kind.QUICK)
		var expected := Battle.make_ball(CATALOG, [49, 5, 4, 0, 0, 0, 0, 0, -1, -1], 0)
		assert_eq(result.battle.balls[3].stats, expected.stats)
		assert_ne(result.battle.balls[0].stats, expected.stats, "对手不套用己方流派")
	assert_false(NetworkBattleSetup.create(CATALOG, progress, [], Battle.Kind.QUICK, Callable()).ok)
	var invalid := member.duplicate(true)
	invalid.passiveSlots = [[9999, 1], [0, 0], [0, 0], [0, 0], [0, 0], [0, 0]]
	assert_false(NetworkBattleSetup.create(CATALOG, progress, [invalid], Battle.Kind.QUICK, Callable()).ok)
	invalid = member.duplicate(true)
	invalid.food = "bad"
	assert_false(NetworkBattleSetup.create(CATALOG, progress, [invalid], Battle.Kind.QUICK, Callable()).ok)


func test_monster_traits_are_shared_with_battle() -> void:
	var roll := func(limit: int) -> int: return limit - 1
	assert_eq(MonsterTraits.nickname_or_roll(-1, roll), Battle.nickname_or_roll(-1, roll),
		"剧情建档与战斗使用相同性格掷骰")
	assert_eq(MonsterTraits.nickname_or_roll(8, roll), 8, "越界正数原样记录")
	assert_eq(MonsterTraits.nickname_bias_row(8), [0, 0, 0, 0, 0, 0], "消费时回落中性")


func test_party_vitals_are_isolated_and_other_member_data_is_live() -> void:
	var battle := Battle.new(_battle_enemies(), _battle_party(),
		func(_limit: int) -> int: return 0)
	var progress := {"monsters": []}
	for slot in range(3, 6):
		var ball: Dictionary = battle.balls[slot]
		progress.monsters.append({"hp": int(ball.hp), "sp": int(ball.sp), "feel": 50,
			"food": 10, "nativeArguments": [int(ball.species), int(ball.level), 0, -1, 0]})
	battle.bind_party(progress, [0, 1, 2])
	var member: Dictionary = progress.monsters[0]
	battle.balls[3].hp = 0
	battle.balls[3].sp = 0
	assert_false(Battle.skill_available(battle.balls[3]),
		"战斗使用自己的生命和技能点")
	assert_true(int(member.hp) > 0 and int(member.sp) > 0,
		"战斗损耗不会立即修改队员生命和技能点")
	battle.revive_by_passive()
	battle.result = "lost"
	battle.revive()
	var taste: int = ItemEffect.FOOD_ATTRIBUTES.find(int(battle.balls[3].attribute))
	battle.use_item({"id": 1000 + ItemEffect.ITEM_FIRST_FOOD + taste, "detail_slots": []}, 3)
	assert_eq([member.feel, member.food], [80, ItemEffect.FOOD_MAX],
		"食物效果直接写入成员记录")
	battle.balls[3].hp = 7
	battle.balls[3].sp = 1
	battle.commit_party_vitals()
	assert_eq([member.hp, member.sp], [7, 1], "普通战斗在写回边界保存损耗")
	battle.commit_party_vitals(true)
	assert_eq([member.hp, member.sp], [battle.balls[3].max_hp, battle.balls[3].max_sp],
		"公会战胜利不保留战斗损耗")


func test_deferred_hits_update_battle_vitals_on_the_hit_step() -> void:
	var battle := Battle.new(_battle_enemies(), _battle_party(),
		func(_limit: int) -> int: return 0)
	battle.actor = 0
	battle.balls[0].species = 49
	battle.balls[0].stats[0] = 10000
	var target: Dictionary = battle.balls[3]
	target.hp = 10000
	target.max_hp = 10000
	var response: Dictionary = battle.act("attack", 3,
		{49: MonsterAnimation.frame_counts("mon2/m_b_049_1")}, {}, true)
	assert_true(response.ok, str(response.get("error", "")))
	assert_eq([target.hp, battle.turns], [10000, 0], "准备行动不会提前扣血或切换回合")
	var display := battle.presentation_balls()
	var action: Node = BattleActionScene.instantiate()
	get_tree().root.add_child(action)
	action.reset_poses(battle.balls)
	action.play(response.steps, display, battle.balls, battle.resolve_action_step)
	var reached_hit := false
	for index in range(response.steps.size()):
		if index > 0:
			action._apply(index)
		assert_eq(int(display[3].hp), int(target.hp), "画面与命中结算同步")
		if not response.steps[index].hits.is_empty():
			reached_hit = true
			assert_true(int(target.hp) < 10000, "命中步骤才修改战斗生命")
			break
		assert_eq(int(target.hp), 10000, "命中前的步骤不修改生命")
	assert_true(reached_hit, "行动包含实际命中步骤")
	action.stop()
	action.free()
	battle.finish_deferred_action()
	assert_eq(battle.turns, 1, "行动结束后才推进回合")


func test_passive_events_report_every_effect_in_native_order() -> void:
	var battle := Battle.new(_battle_enemies(), _battle_party(),
		func(_limit: int) -> int: return 0)
	var events: Array[Dictionary] = []
	battle.passive_activated.connect(func(owner: int, effect: int) -> void:
		events.append({"owner": owner, "effect": effect}))
	var attacker: Dictionary = battle.balls[3]
	var defender: Dictionary = battle.balls[0]
	attacker.passives[30] = 100
	defender.passives[55] = 100
	defender.passives[35] = 50
	battle._physical_passives(attacker, defender, 20)
	battle._physical_passives(attacker, defender, 20)
	assert_eq(events, [{"owner": 3, "effect": 30}, {"owner": 0, "effect": 55},
		{"owner": 0, "effect": 35}, {"owner": 3, "effect": 30},
		{"owner": 0, "effect": 55}, {"owner": 0, "effect": 35}],
		"反吸血与反击均按每次生效顺序提示，不按角色去重")
	events.clear()
	attacker.passives[30] = 0
	defender.passives[55] = 0
	defender.passives[35] = 0
	battle._physical_passives(attacker, defender, 20)
	assert_eq(events, [], "未发动的效果不提示")


func test_inflicted_status_can_reflect_twice_in_native_order() -> void:
	var battle := Battle.new(_battle_enemies(), _battle_party(),
		func(_limit: int) -> int: return 0)
	var events: Array[Dictionary] = []
	battle.passive_activated.connect(func(owner: int, effect: int) -> void:
		events.append({"owner": owner, "effect": effect}))
	battle.balls[3].passives[25] = 100
	battle.balls[3].passives[48] = 100
	battle.balls[0].passives[48] = 100
	var status: Dictionary = battle._passive_status(3, 0, 10, 10)
	assert_eq(events, [{"owner": 3, "effect": 25}, {"owner": 3, "effect": 48},
		{"owner": 0, "effect": 48}], "嵌套抗性先于外层抗性提示")
	assert_eq(int(status.hit.target), 0, "两次反弹后状态回到原目标")
	events.clear()
	status = battle._passive_status(3, 0, 10, 0)
	assert_false(status.hit.has("status"), "反弹目标没有伤害池时状态不生效")
	assert_eq(events, [{"owner": 3, "effect": 25}, {"owner": 0, "effect": 48}])


func test_status_snapshots_follow_freeze_and_reflection() -> void:
	var battle := Battle.new(_battle_enemies(), _battle_party(),
		func(_limit: int) -> int: return 0)
	var events: Array[Dictionary] = []
	battle.passive_activated.connect(func(owner: int, effect: int) -> void:
		events.append({"owner": owner, "effect": effect}))
	var display := battle.presentation_balls()
	var action: Node = BattleActionScene.instantiate()
	add_child_autofree(action)
	action.reset_poses(battle.balls)
	action.play([], display, battle.balls)
	var frozen: Dictionary = battle._skill_status_hit(3, 0, 2, 2, 10)
	action._apply_hit(frozen)
	assert_true(display[0].statuses.has(2), "冻结命中时立即显示状态")
	var damage: Dictionary = battle._percent_hp_hit(3, 0, 0, 100, {0: 10}, {}, false)[0]
	action._apply_hit(damage)
	assert_false(display[0].statuses.has(2), "受到伤害解除冻结时同步移除效果")
	battle.balls[3].passives[25] = 100
	battle.balls[0].passives[48] = 100
	var reflected: Dictionary = battle._percent_hp_hit(3, 0, 0, 100, {0: 10, 3: 10}, {}, false)[0]
	action._apply_hit(reflected)
	reflected = battle._percent_hp_hit(3, 0, 0, 100, {0: 10, 3: 10}, {}, false)[0]
	action._apply_hit(reflected)
	assert_true(display[3].statuses.has(StatusEffect.Code.POISON_HIGH), "反弹状态显示在攻击者")
	assert_eq(events.slice(-4), [{"owner": 3, "effect": 25}, {"owner": 0, "effect": 48},
		{"owner": 3, "effect": 25}, {"owner": 0, "effect": 48}], "同一角色多次发动均保留")


func test_deferred_action_selects_only_after_revival() -> void:
	var battle := Battle.new(_battle_enemies(), _battle_party(),
		func(limit: int) -> int: return limit - 1)
	for ball: Dictionary in battle.balls:
		ball.speed = 0
	battle.balls[0].speed = 300
	battle.balls[0].statuses[2] = {"stacks": 1, "remaining": 3}
	battle.balls[3].speed = 200
	battle.balls[4].hp = 0
	battle.balls[4].passives[Battle.REVIVE_PASSIVE] = 50
	battle._deferred_action = {"actor": 3, "action": "attack"}
	battle.finish_deferred_action()
	assert_eq(int(battle.balls[0].statuses[2].remaining), 3, "回位前不提前消费受控状态")
	assert_eq(battle.revive_by_passive(), [4])
	battle.select_actor()
	assert_eq(int(battle.balls[0].statuses[2].remaining), 2, "复活后仅选择一次并消费一次状态")


func test_passive_revival_invalidates_defeat_only_once() -> void:
	var battle := Battle.new(_battle_enemies(), [_ball(49, 66), {}, {}],
		func(limit: int) -> int: return limit - 1)
	battle.balls[3].passives[Battle.REVIVE_PASSIVE] = 50
	battle.balls[3].hp = 0
	battle.select_actor()
	assert_eq(battle.result, "lost")
	assert_eq([battle.revive_by_passive(), battle.result], [[3], null])
	battle.balls[3].hp = 0
	battle.select_actor()
	assert_eq([battle.revive_by_passive(), battle.result], [[], "lost"])


func test_content_hits_are_settled_only_when_requested() -> void:
	var battle := Battle.new(_battle_enemies(), _battle_party(),
		func(_limit: int) -> int: return 0)
	battle.actor = 0
	battle.balls[0].species = 49
	battle.balls[0].stats[0] = 10000
	var target: Dictionary = battle.balls[3]
	target.hp = 10000
	target.max_hp = 10000
	var hit := {"percent": 50, "all": false, "behind": false}
	var invalid: Dictionary = battle.act("attack", 3, {}, {}, true, [{"power": 50}])
	assert_push_error("内容动作命中配置无效")
	assert_true(invalid.is_empty())
	assert_eq([target.hp, battle.turns], [10000, 0])
	var response := battle.act("attack", 3, {}, {}, true, [hit])
	assert_true(response.ok, str(response.get("error", "")))
	assert_true(response.steps.is_empty(), "内容动作由精灵场景驱动，不创建第二套时间轴")
	assert_eq([target.hp, battle.turns], [10000, 0])
	var first := battle.resolve_action_step({"pending_hits": [hit], "sounds": []})
	assert_eq(first.size(), 1)
	var after_first: int = target.hp
	assert_lt(after_first, 10000)
	battle.resolve_action_step({"pending_hits": [hit], "sounds": []})
	assert_lt(int(target.hp), after_first)
	battle.finish_deferred_action()
	assert_eq(battle.turns, 1)


func test_blue_mouse_slow_skill_reduces_speed_and_shows_effect() -> void:
	var battle := Battle.new(_battle_enemies(), _battle_party(),
		func(_limit: int) -> int: return 0)
	battle.actor = 3
	battle.balls[3].species = 68
	battle.balls[3].sp = 10
	battle.balls[3].stats[2] = 10000
	battle.balls[0].hp = 10000
	battle.balls[0].max_hp = 10000
	battle.balls[0].stats[3] = 0
	battle.balls[0].stats[5] = 300
	battle.balls[0].speed = 200
	var target_hp := int(battle.balls[0].hp)
	var response: Dictionary = battle.act("skill", 0,
		{68: MonsterAnimation.frame_counts("mon2/m_b_068_1")}, {}, true)
	assert_true(response.ok, str(response.get("error", "")))

	var display := battle.presentation_balls()
	var action: Node = BattleActionScene.instantiate()
	get_tree().root.add_child(action)
	action.reset_poses(battle.balls)
	action.play(response.steps, display, battle.balls, battle.resolve_action_step)
	var slow_effect_seen := false
	for index in range(response.steps.size()):
		if index > 0:
			action._apply(index)
		for flash: Dictionary in action.flashes:
			if int(flash.get("slot", -1)) == 0 and \
					int(flash.get("action", -1)) == AniAction.Effect.SLOW:
				slow_effect_seen = true
		if slow_effect_seen:
			break
	assert_eq([int(battle.balls[0].speed), int(battle.balls[0].hp), slow_effect_seen],
		[110, target_hp, true], "蓝纹鼠技能按速度上限减速 30%，不造成伤害，并播放减速特效")
	action.stop()
	action.free()
	battle.finish_deferred_action()


func test_capture_uses_hero_level_before_spending_ultimate_ball() -> void:
	var battle := Battle.new(_battle_enemies(), _battle_party(), func(n): return n - 1)
	battle.actor = 3
	battle.allow_flee = true
	battle.hero_level = 99
	battle.balls[0].level = 100
	var spent := []
	var consume := func(id, _count):
		spent.append(id)
		return true
	var item := {"id": 7030, "type": 7, "index": 30}
	var rejected := battle.capture(item, 0, consume)
	assert_eq([rejected.ok, spent.size(), battle.actor, battle.turns], [false, 0, 3, 0])
	if rejected.ok:
		return
	battle.hero_level = 40
	battle.balls[0].level = 41
	assert_false(battle.capture(item, 0, consume).ok)
	battle.hero_level = 41
	assert_true(battle.capture(item, 0, consume).caught)


func test_capture_rejects_missing_technical_data_without_consuming_item() -> void:
	var battle: Battle = Battle.new(_battle_enemies(), _battle_party(),
		func(_limit: int) -> int: return 0)
	battle.allow_flee = true
	var consumed: Array[int] = []
	var consume: Callable = func(_id: int, _count: int) -> bool:
		consumed.append(1)
		return true
	var item: Dictionary = {"id": 5000, "type": 5, "index": 0}
	battle.standard_level = -1
	assert_true(battle.capture(item, 0, consume).is_empty())
	assert_push_error("标准进度未记录")
	battle.standard_level = 0
	assert_true(battle.capture({}, 0, consume).is_empty())
	assert_push_error("捕获道具记录不可用")
	battle.balls[0]["native_arguments"] = []
	assert_true(battle.capture(item, 0, consume).is_empty())
	assert_push_error("对手没有记录原始参数")
	assert_true(consumed.is_empty())


func test_failed_capture_consumes_action_before_the_next_ally_captures() -> void:
	var outcomes: Array[int] = [999, 0]
	var battle := Battle.new(_battle_enemies(), _battle_party(),
		func(limit: int) -> int:
			if limit == 1000:
				return outcomes.pop_front()
			return limit - 1)
	battle.allow_flee = true
	battle.hero_level = 41
	for ball: Dictionary in battle.balls:
		ball.speed = 50
		ball.priority = 0
		ball.passives[65] = 0
	battle.balls[3].speed = 200
	battle.balls[4].speed = 150
	battle.balls[5].speed = 100
	battle.select_actor()
	var inventory := {"5000": 2}
	var consume := func(_id: int, count: int) -> bool:
		if inventory["5000"] < count:
			return false
		inventory["5000"] -= count
		return true
	var item := {"id": 5000, "type": 5, "index": 0}
	var first: Dictionary = battle.capture(item, 0, consume)
	assert_false(battle.is_captured(0) or not battle.targets().has(0))
	assert_eq([first.ok, first.caught,
		battle.turns, battle.actor, inventory["5000"], int(battle.balls[3].speed)],
		[true, false, 1, 4, 1, 0], "首次失败扣球并消耗行动，轮到下一只我方精灵")
	var second: Dictionary = battle.capture(item, 0, consume)
	assert_true(battle.is_captured(0) and not battle.targets().has(0) and battle.targets().has(1))
	assert_eq([second.ok, second.caught,
		battle.turns, battle.actor, inventory["5000"], battle.balls[0].is_empty()],
		[true, true, 2, 5, 0, true], "下一只精灵重新判定捕获，不沿用失败结果")
	var exhausted: Dictionary = battle.capture(item, 2, consume)
	assert_eq([exhausted.ok, battle.turns, battle.actor, int(battle.balls[5].speed)],
		[false, 2, 5, 100], "背包不足、未执行捕获时不消耗行动")


func _action_sounds(species: int, kind: String, force_miss: bool) -> Array:
	var battle := Battle.new(_battle_enemies(), _battle_party(),
		func(_limit: int) -> int: return 0)
	battle.actor = 0
	battle.balls[0].species = species
	battle.balls[0].sp = 10
	battle.balls[0].stats[2] = 10000
	battle.balls[3].hp = 10000
	battle.balls[3].max_hp = 10000
	var clip := int(AniAction.Clip.ATTACK)
	if kind == "skill":
		clip = int(AniAction.Clip.SKILL)
	var response: Dictionary = battle.act(kind, 3, {species: {clip: 16}}, {}, true)
	assert_true(response.ok, str(response.get("error", "")))
	if force_miss:
		battle._deferred_action.pool[3] = 0
		battle._deferred_action.healing_pool[3] = 0
	var action: Node = BattleActionScene.instantiate()
	get_tree().root.add_child(action)
	action.reset_poses(battle.balls)
	var sounds: Array = []
	action.effect_requested.connect(func(id: int): sounds.append([action.current_step, id]))
	action.play(response.steps, battle.presentation_balls(), battle.balls, battle.resolve_action_step)
	for index in range(1, response.steps.size()):
		action._apply(index)
	action.stop()
	action.free()
	battle.finish_deferred_action()
	return sounds


func test_species_sound_frames_and_miss() -> void:
	assert_eq(_action_sounds(1, "attack", false), [[4, 129]], "普攻命中使用该物种的音效")
	assert_eq(_action_sounds(1, "attack", true), [[4, 138]], "未命中不播放命中音效")
	assert_eq(_action_sounds(1, "skill", false), [[2, 131], [6, 130]],
		"技能准备和命中音效分别按原生帧播放")
	assert_eq(_action_sounds(1, "skill", true), [[2, 131], [6, 138]],
		"技能未命中仍保留准备音效")
	assert_eq(_action_sounds(10, "attack", false), [[6, 135], [10, 135]],
		"共享命中分支的多段攻击逐次播放")


func test_unsupported_party_does_not_bind_incomplete_records() -> void:
	var party := _battle_party()
	party[0] = {"species": 49, "hp": null}
	var battle := Battle.new(_battle_enemies(), party, func(_limit: int) -> int: return 0)
	var progress := {"monsters": [{}, {}, {}]}
	battle.bind_party(progress, [0, 1, 2])
	assert_false(battle.unavailable.is_empty(), "缺少数值的队员应显式拒绝战斗")
	assert_eq(progress.monsters, [{}, {}, {}], "不可用战斗不能改写成员记录")


func test_legacy_suite() -> void:
	var party := [Battle.make_ball(CATALOG, [49, 66, -1, 0, 0, 0, 0, 0, 64, -1], 0)]
	assert_true(party[0]["stats"] == [346, 146, 368, 140, 744, 825], str(party[0]))
	# 性格越界按原生「照存 + 消费方回落」：`Ball_stdNickAbils` 行 18 对 `n6 > 6` 取第 0 行
	# （六项全 0），所以越界球的数值与性格 0 的球逐项相同；负值由 `Ball_stdSet` 掷一次。
	var out_of_range := Battle.make_ball(CATALOG, [49, 66, -1, 0, 0, 0, 0, 0, 64, -1],
		Battle.NICKNAMES.size())
	assert_eq([out_of_range["nickname"], out_of_range["stats"]],
		[Battle.NICKNAMES.size(), party[0]["stats"]],
		"越界的性格号照存，偏置按 Ball_stdNickAbils 回落第 0 行")
	assert_eq(Battle.nickname_or_roll(Battle.NICKNAME_UNSPECIFIED,
		func(limit: int) -> int: return limit - 1), Battle.NICKNAMES.size() - 1,
		"缺省 -1 等价于掷一次（Ball_stdSet 的 EFC_mainGetRAND() % 7）")
	var battle = Battle.new(_battle_enemies(), _battle_party(), func(_limit: int) -> int: return 0)
	assert_true(battle.actor == 5 and battle.get_manual(), "highest current speed acts first")
	battle.actor = 3
	var result: Dictionary = battle.act("skill", 0, {49: {AniAction.Clip.SKILL: 16,
		AniAction.Clip.CLONE_B: 3}})
	assert_true(result.ok and battle.turns == 1 and
		int(battle.balls[0]["hp"]) < int(battle.balls[0]["max_hp"]),
		"a skill resolves one turn and damages the target")
	# 捕获（`Battle_Capture_Action_IsCapture`）：品级 0、满血、无加成 = 90 − 30 = 60%；
	# 同属性球 ×1.5（物种 93 的属性是 4，即 type 5 index 5），血越少越高（50% → +15）。
	var target := _ball(93, 41)
	var plain := {"id": 5000, "type": 5, "index": 0}
	assert_true(Battle.capture_rating(target, plain, 99, 0, -1, 0) == 60 and
		Battle.capture_rating(target, {"type": 5, "index": 5}, 99, 0, -1, 0) == 90,
		"capture rating uses the grade base and the matching attribute ball")
	assert_eq([Battle.capture_rating(target, {"type": 7, "index": 6}, 99, 0, -1, 0),
		Battle.capture_rating(target, {"type": 7, "index": 7}, 99, 0, -1, 0),
		Battle.capture_rating(target, {"type": 7, "index": 8}, 99, 0, -1, 0)],
		[132, 168, 60], "capture ball multipliers apply only to their native indices")
	target.hp = int(target.max_hp) / 2
	assert_eq(Battle.capture_rating(target, plain, 99, 0, -1, 0), 75)
	var capture := Battle.new(_battle_enemies(), _battle_party(),
		func(_limit: int) -> int: return 0)
	capture.allow_flee = true
	capture.hero_level = 41
	var inventory := {"5000": 2}
	var consume := func(item_id: int, count: int) -> bool:
		var key := str(item_id)
		if int(inventory.get(key, 0)) < count:
			return false
		inventory[key] -= count
		return true
	var original_hp: int = capture.balls[0].hp
	var attempt: Dictionary = capture.capture(plain, 0, consume)
	assert_true(attempt.ok and attempt.caught and capture.balls[0].is_empty() and
		int(capture.settlement_enemy(0).hp) == original_hp and
		int(attempt.record.species) == 93 and inventory["5000"] == 1,
		"捕获保留结算记录，不把目标体力清零")
	var failed_capture := Battle.new(_battle_enemies(), _battle_party(),
		func(limit: int) -> int: return limit - 1)
	failed_capture.allow_flee = true
	failed_capture.hero_level = 41
	var failed_attempt: Dictionary = failed_capture.capture(plain, 0, consume)
	assert_true(failed_attempt.ok and not failed_attempt.caught and inventory["5000"] == 0,
		"failed capture consumes the ball immediately")
	assert_true(failed_attempt.record.is_empty())
	var empty_attempt: Dictionary = failed_capture.capture(plain, 0, consume)
	assert_true(not empty_attempt.ok and not failed_capture.balls[0].is_empty(),
		"an empty inventory cannot capture a target")
	# 败北后的复活（`Battle_Die_Revival` 的 0 档）：`Ball_stdInit(state, -1, 100, 100,
	# 100, 100)` 把速度／HP／SP 回满，随后这场战斗继续（`Battle_Die_mRun` 的 4／8 段
	# `BattleCanvas_SetNext(BATTLE_STATE_POSITION)`），所以 `result` 必须回到 null。
	var down := Battle.new(_battle_enemies(), _battle_party(),
		func(_limit: int) -> int: return 0)
	for index in range(3, down.balls.size()):
		down.balls[index].hp = 0
	down.result = "lost"
	down.revive()
	assert_null(down.result, "revival resumes the battle")
	assert_eq([int(down.balls[3].hp), int(down.balls[5].sp), int(down.balls[4].speed)],
		[int(down.balls[3].max_hp), int(down.balls[5].max_sp), int(down.balls[4].stats[5])],
		"revival refills speed, HP and SP")
	# 战斗内道具（`Ball_stdUse` 的第 1 组分支）：HP 满返回 2、对倒下的对象用回复药返回 35、
	# 复活道具（索引 17／18）对活着的不生效（10），只对倒下的按百分比回 HP（9）。
	var items := Battle.new(_battle_enemies(), _battle_party(),
		func(_limit: int) -> int: return 0)
	var heal := {"id": 1000, "detail_slots": [0, 0, 0, 0, 0, 0, 0, 0, 30, 0, 0, 0, 0, 0]}
	var revive_item := {"id": 1017, "detail_slots": [0, 0, 0, 0, 0, 0, 0, 0, 10, 0, 0, 0, 0, 0]}
	var full := int(items.use_item(heal, 3).get("code", 0))
	items.balls[3].hp = 0
	items.balls[3].statuses = {27: {"remaining": -2, "stacks": 1, "value": 100},
		33: {"remaining": 1, "stacks": 1}}
	var downed := int(items.use_item(heal, 3).get("code", 0))
	var alive := int(items.use_item(revive_item, 4).get("code", 0))
	var recovered: Dictionary = items.use_item(revive_item, 3)
	assert_true(items.balls[3].statuses.is_empty(), "复活道具连防御等非异常效果一起清除")
	assert_eq([full, downed, alive, int(recovered.get("code", 0)), int(items.balls[3].hp)],
		[ItemEffect.Code.HP_FULL, ItemEffect.Code.TARGET_DOWN, ItemEffect.Code.NOT_DOWN, ItemEffect.Code.REVIVED,
			int(items.balls[3].max_hp) * 10 / 100],
		"battle items return the native Ball_stdUse codes and only revive downed members")
	# 经验 +20% 窗口（`Ball_stdUse:1060-1070` 的第 7 组第 18 号）：第一次开窗 1 小时并扣道具，
	# 窗口还在时再用返回 36 且不重置；行上的 `parameter` 是存档参数表的同一份引用。
	var window := {StoryRuntime.EXP_BONUS_KEY: 0}
	var bonus_item := {"id": ItemKind.id_of(ItemKind.Kind.CASH_ITEM, ItemEffect.EXP_BONUS_INDEX),
		"detail_slots": [], "parameter": window}
	var opened: Dictionary = ItemEffect.apply(items.balls[4].duplicate(true), bonus_item)
	var reopened: Dictionary = ItemEffect.apply(items.balls[4].duplicate(true), bonus_item)
	assert_eq([int(opened.get("code", 0)), bool(opened.get("consumed", false)),
		int(reopened.get("code", 0)), bool(reopened.get("consumed", false)),
		int(window[StoryRuntime.EXP_BONUS_KEY])],
		[ItemEffect.Code.EXP_BONUS, true, ItemEffect.Code.EXP_BONUS_ACTIVE, false,
			StoryRuntime.EXP_BONUS_MILLISECONDS],
		"the exp bonus item opens a 3600000 ms window once and refuses to reset it")
	# `Ball_stdUseEx:205-208` 的 `case 36` 只给一条 509「已在使用中.」；28 原生无提示。
	assert_eq([ItemEffect.message_id(ItemEffect.Code.EXP_BONUS_ACTIVE),
		ItemEffect.message_id(ItemEffect.Code.EXP_BONUS)],
		[Msg.Id.ITEM_BONUS_ACTIVE, 0],
		"only the already-active code has a message record")
	# 窗口内的战斗经验是基础值的 ×1.2（`Battle_Win_SetResult:180-181` 把 20 并进 `n20`）。
	var plain_gain: int = BattleSettlement._base_experience(items, false, {})
	var boosted_gain: int = BattleSettlement._base_experience(items, false,
		{StoryRuntime.EXP_BONUS_KEY: StoryRuntime.EXP_BONUS_MILLISECONDS})
	assert_eq([plain_gain, boosted_gain],
		[plain_gain, plain_gain + plain_gain / StoryRuntime.EXP_BONUS_DIVISOR],
		"an active exp bonus window adds a fifth of the battle experience")
	var permanent := {StoryRuntime.AUTO_EXPERIENCE_BONUS_KEY: true}
	var permanent_and_red := {StoryRuntime.AUTO_EXPERIENCE_BONUS_KEY: true,
		StoryRuntime.EXP_BONUS_KEY: StoryRuntime.EXP_BONUS_MILLISECONDS}
	assert_eq(BattleSettlement._base_experience(items, true, permanent), plain_gain,
		"永久加成抵消自动战斗的经验惩罚")
	assert_eq(BattleSettlement._base_experience(items, true, permanent_and_red), boosted_gain,
		"绿色与红色经验加成按百分比相加")
	assert_eq(BattleSettlement._base_experience(items, false, permanent), plain_gain,
		"绿色加成不影响手动战斗")
	# 食物／心情道具（`Ball_stdUse` 的 31–36／37／第 7 组 20 三段）：31–36 按物种属性判口味，
	# 对口味时饥饿（`food <= 30`）心情 +30、吃饱（`food > 30`）只 +10，不对口味固定 +5，
	# 两者都把饱食度补满；37 号只补饱食度，`food > 99` 时返回 18「饥饿度已达上限」；
	# 7020 饥饿时心情 +140。
	var fed := Battle.new(_battle_enemies(), _battle_party(),
		func(_limit: int) -> int: return 0)
	var taste: int = ItemEffect.FOOD_ATTRIBUTES.find(int(fed.balls[3].attribute))
	var food_item := func(slot: int) -> Dictionary:
		return {"id": 1000 + ItemEffect.ITEM_FIRST_FOOD + slot, "detail_slots": []}
	fed.balls[3].food = 10
	var good := int(fed.use_item(food_item.call(taste), 3).get("code", 0))
	var hungry_feel := int(fed.balls[3].feel)
	var wrong := int(fed.use_item(food_item.call((taste + 1) % 6), 3).get("code", 0))
	var full_feel := int(fed.balls[3].feel)
	var stuffed := int(fed.use_item({"id": 1000 + ItemEffect.ITEM_LAST_FOOD, "detail_slots": []}, 3).get("code", 0))
	fed.balls[3].food = 50
	var restored := int(fed.use_item({"id": 1000 + ItemEffect.ITEM_LAST_FOOD, "detail_slots": []}, 3).get("code", 0))
	fed.balls[3].food = 20
	var marble := int(fed.use_item({"id": ItemEffect.super_marble_id(), "detail_slots": []}, 3).get("code", 0))
	assert_eq([good, hungry_feel, wrong, full_feel, stuffed, restored, marble, int(fed.balls[3].feel)],
		[ItemEffect.Code.FEEL_GOOD, 30, ItemEffect.Code.FEEL_BAD, 35, ItemEffect.Code.FOOD_STUFFED,
			ItemEffect.Code.FOOD_RESTORED, ItemEffect.Code.FEEL_GOOD, 175],
		"food items follow the native taste table and the food/feel clamps")
	# 被动 21（`Ball_stdUse` 的 `0x86ed6`／`0x87178`）：心情增量再叠加该值。
	fed.balls[3].passives.fill(0)
	fed.balls[3].passives[ItemEffect.FEEL_PASSIVE] = 40
	fed.balls[3].passive_slots[0] = [63, 1]
	fed.balls[3].food = 10
	var before_passive := int(fed.balls[3].feel)
	var fed_result: Dictionary = fed.use_item(food_item.call(taste), 3)
	assert_eq(int(fed.balls[3].feel) - before_passive, 30 + 40,
		"passive 21 adds its value to the food feel gain")
	assert_eq(fed_result.passive_slots_before[0], [63, 1], "提示保留觉醒前的技能槽")
	# 原生是 `if ((char)v106[21] > 0)`：负的被动 21 不加（也不减）心情。
	fed.balls[3].passives[ItemEffect.FEEL_PASSIVE] = -40
	fed.balls[3].food = 10
	var before_negative := int(fed.balls[3].feel)
	fed.use_item(food_item.call(taste), 3)
	assert_eq(int(fed.balls[3].feel) - before_negative, 30,
		"a negative passive 21 is ignored, not subtracted")
	# 心情到 999 的觉醒（`Ball_stdFeel` 的 LABEL_5）：状态码置 3、物种号不变、
	# 心情退回旧状态码 0、标准被动槽 2–5 清空、`Ball_stdBasic` 重算后 HP／SP 回满。
	# 这里是 `n999 > 999` 那一支（998 + 30 = 1028）：第 20 行把 `feel_value` 夹到 999 后
	# 顺序落进 `LABEL_5`，溢出同样觉醒。
	var evolving := Battle.new(_battle_enemies(),
		[Battle.make_ball(CATALOG, [49, 66, -1, 0, 0, 0, 3, 1, -1, -1], 0,
			[[3, 1], [39, 1], [3, 2], [39, 1], [0, 0], [0, 0]]), _ball(62, 60),
			_ball(86, 62)], func(_limit: int) -> int: return 0)
	evolving.catalog = CATALOG
	watch_signals(evolving)
	var grown: Dictionary = evolving.balls[3]
	var passive_effect := int(CATALOG.passive(3).effect)
	var before_awaken := int(grown.passives[passive_effect])
	grown.feel = ItemEffect.FEEL_MAX - 1
	grown.food = 10
	var awakening: Dictionary = evolving.use_item(
		food_item.call(ItemEffect.FOOD_ATTRIBUTES.find(int(grown.attribute))), 3)
	assert_eq(get_signal_parameters(evolving, "evolution_requested"), [49, 0],
		"战斗里实际觉醒只发一次进化事件")
	assert_eq([int(grown.species), int(grown.feel_state), int(grown.feel),
		before_awaken, int(grown.passives[passive_effect]), int(grown.hp), int(grown.max_hp),
		bool(awakening.get("evolved", false))],
		[49, ItemEffect.FeelState.AWAKENED, 0,
			int(CATALOG.passive(3).base) + int(CATALOG.passive(3).increment), int(CATALOG.passive(3).base),
			int(grown.max_hp), int(grown.max_hp), true],
		"feel 999 awakens without changing species, clears passive slots and restores HP")
	assert_eq(grown.passive_slots, [[3, 1], [39, 1], [0, 0], [0, 0], [0, 0], [0, 0]],
		"awakening clears slots, not passive IDs")
	# 吃饱（`food > 30`）时对口味只 `feel += 10`（`Ball_stdUse` 的 31–36 分支）。
	var satisfied_gain := 10
	var below := Battle.new(_battle_enemies(), _battle_party(),
		func(_limit: int) -> int: return 0)
	below.catalog = CATALOG
	below.balls[3].feel = ItemEffect.FEEL_MAX - 100
	below.use_item(food_item.call(taste), 3)
	assert_eq([int(below.balls[3].species), int(below.balls[3].feel_state), int(below.balls[3].feel)],
		[49, ItemEffect.FeelState.NORMAL, ItemEffect.FEEL_MAX - 100 + satisfied_gain],
		"a feel gain below 999 keeps the species, the state code and adds the gain")
	# `Ball_stdFeel` 的另一条进 `LABEL_5` 的路是恰好 `== 999`（第 41–42 行的
	# `(int16)n999 == 999`）：饱食时不减半的 10 点刚好把 989 顶到 999，同样觉醒。
	var exact := Battle.new(_battle_enemies(), _battle_party(),
		func(_limit: int) -> int: return 0)
	exact.catalog = CATALOG
	exact.balls[3].passives.fill(0)
	exact.balls[3].food = ItemEffect.FOOD_MAX
	exact.balls[3].feel = ItemEffect.FEEL_MAX - satisfied_gain
	var exact_before: int = int(exact.balls[3].feel)
	var exact_result: Dictionary = exact.use_item(food_item.call(taste), 3)
	var exact_species: int = int(exact.balls[3].species)
	assert_eq([exact_before + satisfied_gain, bool(exact_result.get("evolved", false)),
		exact_species, int(exact.balls[3].feel_state), int(exact.balls[3].feel)],
		[ItemEffect.FEEL_MAX, true, 49,
			ItemEffect.FeelState.AWAKENED, 0],
		"feel that lands exactly on 999 also awakens")
	# 阵亡扣心情（`Param_dmgNUMBER` 在 HP 归零、原来非 0 时 `Ball_stdFeel(ball, -20)`）。
	var dying := Battle.new(_battle_enemies(), _battle_party(),
		func(_limit: int) -> int: return 0)
	dying.balls[0].feel = 50
	dying.balls[0].hp = 1
	dying._percent_hp_hit(3, 0, 0, 100, {0: 999}, {}, false)
	assert_eq(int(dying.balls[0].feel), 30, "a defeated monster loses 20 feel")
	# 饱食度 0 时 `atk1/atk2` 与 `def1/def2` 的百分比减半（`Param_dmg1BASIC`／`Param_dmg2BASIC`）。
	var hungry := Battle.new(_battle_enemies(), _battle_party(),
		func(_limit: int) -> int: return 0)
	var fed_damage := int(hungry._base_damage(hungry.balls[3], hungry.balls[0], false))
	hungry.balls[3].food = 0
	var hungry_attack := int(hungry._base_damage(hungry.balls[3], hungry.balls[0], false))
	hungry.balls[3].food = ItemEffect.FOOD_MAX
	hungry.balls[0].food = 0
	var hungry_defense := int(hungry._base_damage(hungry.balls[3], hungry.balls[0], false))
	assert_true(fed_damage > 0 and hungry_attack < fed_damage and hungry_defense > fed_damage,
		"an empty stomach halves the attack and defense percentages")
	# 相性倍率只缩放技能（`Param_dmg2BASIC:98-105`：有利 `+40%`、不利 `−60%`）。普攻走
	# `Param_dmg1BASIC`，同一张表（`CSWTCH.95_0`）的两列在那里只当 0／1 闸门
	# （有利掷攻击方 39、不利掷受方 33／36），不参与伤害算术，所以三档普攻伤害相同。
	var odds := Battle.new(_battle_enemies(), _battle_party(),
		func(_limit: int) -> int: return 0)
	odds.balls[3].passives.fill(0)
	odds.balls[0].passives.fill(0)
	odds.balls[3].attribute = 0
	odds.balls[0].attribute = 1
	var favored := int(odds._base_damage(odds.balls[3], odds.balls[0], false))
	var favored_skill := int(odds._base_damage(odds.balls[3], odds.balls[0], true))
	odds.balls[0].attribute = 3
	var neutral := int(odds._base_damage(odds.balls[3], odds.balls[0], false))
	var neutral_skill := int(odds._base_damage(odds.balls[3], odds.balls[0], true))
	odds.balls[0].attribute = 5
	var opposed := int(odds._base_damage(odds.balls[3], odds.balls[0], false))
	var opposed_skill := int(odds._base_damage(odds.balls[3], odds.balls[0], true))
	assert_eq([favored > 0, favored, neutral, opposed], [true, neutral, neutral, neutral],
		"普攻不按相性缩放（Param_dmg1BASIC 的两列只是 39／33／36 的闸门）")
	assert_eq([favored_skill, opposed_skill],
		[neutral_skill + int(Battle.SKILL_ADVANTAGE_DAMAGE_PERCENT * neutral_skill / 100),
			neutral_skill + int(Battle.SKILL_DISADVANTAGE_DAMAGE_PERCENT * neutral_skill / -100)],
		"技能的相性倍率是有利 +40%、不利 −60%（Param_dmg2BASIC）")
	# 被动效果编号必须与模型真正读到的读取点一致：普攻／技能攻击加成 0–7、防守加成 12–19、
	# 暴击 8–11、速度削减 26、经验 23、金钱 61（读取点见 `battle.gd` 的常量注释）。
	var passive := Battle.new(_battle_enemies(), _battle_party(),
		func(_limit: int) -> int: return 0)
	passive.balls[3].passives.fill(0)
	passive.balls[3].passives[4] = 20
	passive.balls[3].passives[61] = 50
	var supported := Battle.SUPPORTED_PASSIVE_EFFECTS
	assert_true(passive.support_error().is_empty() and supported.has(4) and
		supported.has(61) and supported.has(48) and supported.has(39) and supported.has(45) and
		supported.has(3) and supported.has(7) and supported.has(21) and supported.has(57) and
		supported.has(59) and supported.has(64),
		"the supported passive list matches the effect numbers the model reads")
	# 3／7 在出货二进制里恒不生效（`ext[537]` 全库无写入点），所以带它们的怪不再被挡住。
	passive.balls[3].passives[3] = 50
	assert_true(passive.support_error().is_empty(), "passive 3 no longer blocks the battle")
	# 被动 64（`Battle_Delay_init` 的 `0x34dfe`）：技能这一手把 `ext[536]`
	# （`Battle.AiTargetGroup`）写成这一手的目标组，`Battle_Menu_Auto` 在它非 0 时不再选技能；
	# 掷中被动 64 就把刚写的清回 0，AI 才能连着放技能。
	var backoff = Battle.new(_battle_enemies(), _battle_party(),
		func(value: int) -> int: return value - 1)
	backoff.actor = 3
	backoff.act("skill", 0, {49: {AniAction.Clip.SKILL: 16, AniAction.Clip.CLONE_B: 3}})
	var written := int(backoff.balls[3]["ai_target_group"])
	backoff.actor = 3
	backoff.balls[3].sp = int(backoff.balls[3].max_sp)
	var gated := String(backoff.auto_action()["action"])
	backoff.balls[3]["ai_target_group"] = Battle.AiTargetGroup.NONE
	var ungated := String(backoff.auto_action()["action"])
	assert_eq([written, gated, ungated], [Battle.AiTargetGroup.SINGLE, "attack", "skill"],
		"a single-target skill queues the AI backoff and the non-zero group blocks the next skill")
	backoff.actor = 3
	backoff.balls[3].passives[Battle.SKILL_BACKOFF_PASSIVE] = 100
	backoff.act("skill", 0, {49: {AniAction.Clip.SKILL: 16, AniAction.Clip.CLONE_B: 3}})
	assert_eq(int(backoff.balls[3]["ai_target_group"]), Battle.AiTargetGroup.NONE,
		"passive 64 clears the backoff it was queued with on the same turn")
	# 普攻侧的被动（`Param_dmg1BASIC`）：37／38／39 是必杀（伤害 = 目标最大 HP）、
	# 31／32／33 是无效化（伤害归零）、30 把伤害记进攻击方的吸血池（命中时按段回血）、
	# 35／36 让受方立即反击（把自己的 `ext[539]` 置成 35、锁住攻击方，见下方断言）。
	var brutal := Battle.new(_battle_enemies(), _battle_party(),
		func(_limit: int) -> int: return 0)
	brutal.balls[3].passives[37] = 100
	var lethal := int(brutal._base_damage(brutal.balls[3], brutal.balls[0], false))
	brutal.balls[3].passives.fill(0)
	brutal.balls[0].passives[31] = 100
	var blocked := int(brutal._base_damage(brutal.balls[3], brutal.balls[0], false))
	brutal.balls[0].passives[31] = 0
	brutal.balls[3].passives[30] = 100
	var drained := int(brutal._base_damage(brutal.balls[3], brutal.balls[0], false))
	assert_eq([lethal, blocked, drained, int(brutal.balls[3].drain)],
		[int(brutal.balls[0].max_hp), 0, drained, drained],
		"passive 37 kills, 31 negates and 30 fills the drain pool with the same damage")
	# 被动 59（`Battle_Ready_Set`）：开场逐只掷 `rand()%100 < passives[59]`，命中写
	# `ext[539] = 100` 与 `obj+264`；两条阵营链共用一个「上一只」寄存器，所以只留最后一只。
	var ready_enemies := _battle_enemies()
	var ready_party := _battle_party()
	ready_enemies[0].passives[Battle.PRIORITY_PASSIVE] = 100
	ready_party[2].passives[Battle.PRIORITY_PASSIVE] = 100
	var ready := Battle.new(ready_enemies, ready_party, func(_limit: int) -> int: return 0)
	assert_eq([int(ready.balls[0].priority), int(ready.balls[5].priority),
		int(ready.balls[5].designated_target), ready.actor, ready.opening_passive_owner],
		[0, Battle.PRIORITY_BOOST, 0, 5, 5],
		"passive 59 keeps the first-strike priority only on the last roller")
	# 35／36（`Param_dmg1BASIC` 的 `0x79938`／`0x79ab0`）：受方被普攻打中后把自己的
	# `ext[539]` 置成 35、`obj+264` 指向攻击方（相性不利时再叠加 36，上限 255）。
	var counter := Battle.new(_battle_enemies(), _battle_party(),
		func(_limit: int) -> int: return 0)
	counter.balls[0].passives[Battle.COUNTER_PRIORITY_PASSIVE] = 60
	counter._base_damage(counter.balls[3], counter.balls[0], false)
	assert_eq([int(counter.balls[0].priority), int(counter.balls[0].designated_target)],
		[60, 3], "passive 35 makes the defender strike back at whoever hit it")
	# 539 的「跳过延迟」（`Battle_Delay_Proc` 的 `0x34ade`）：清 0 后直接返回，不扣 200 速度。
	var skipping := Battle.new(_battle_enemies(), _battle_party(),
		func(_limit: int) -> int: return 0)
	var striking: Dictionary = skipping.balls[3]
	striking.priority = Battle.PRIORITY_BOOST
	var before_delay := int(striking.speed)
	skipping.actor = 3
	skipping.skip_missing_target()
	var ordinary: Dictionary = skipping.balls[4]
	skipping.actor = 4
	skipping.skip_missing_target()
	assert_eq([int(striking.speed), int(striking.priority),
		int(ordinary.stats[5]) - int(ordinary.speed)],
		[before_delay, 0, 200],
		"a priority turn skips the native 200-speed delay")
	# 技能侧按属性吸收（40–45）与「倒下后自动复活一次」的 58（`Battle_Position_mRun`）。
	var warded := Battle.new(_battle_enemies(), _battle_party(),
		func(_limit: int) -> int: return 0)
	warded.balls[0].passives[40 + int(warded.balls[3].attribute)] = 100
	warded.balls[4].passives[58] = 50
	warded.balls[4].hp = 0
	assert_eq([int(warded._base_damage(warded.balls[3], warded.balls[0], true)),
		warded.revive_by_passive(), int(warded.balls[4].hp)],
		[0, [4], int(int(warded.balls[4].max_hp) * 50 / 100)],
		"passive 40-45 negates a skill by the attacker attribute and 58 revives a fainted member")
	# 命中附状态（`Param_dmg1PASSIVE`）：攻击方被动 25 掷中 → 目标中毒，目标被动 48
	# 抗性掷中时把状态反弹回攻击者；本次伤害不小于目标当前 HP（一击必杀）时不附状态。
	# 返回值是这次要报「被动发动」的对象序号（原生两组 `Param_atkPASSIVE`：攻击方的 25–29、
	# 受方抵抗成立时的 48／49／50／53／54）。
	var inflicting := Battle.new(_battle_enemies(), _battle_party(),
		func(_limit: int) -> int: return 0)
	var passive_events: Array[Dictionary] = []
	inflicting.passive_activated.connect(func(owner: int, effect: int) -> void:
		passive_events.append({"owner": owner, "effect": effect}))
	inflicting.balls[3].passives[25] = 100
	var poisoned_target: Dictionary = inflicting._passive_status(3, 0, 10)
	inflicting.balls[1].passives[48] = 100
	var rebounded: Dictionary = inflicting._passive_status(3, 1, 10, 10)
	assert_true(int(poisoned_target.hit.target) == 0 and
		inflicting.balls[0].statuses.has(StatusEffect.Code.POISON_HIGH) and
		int(rebounded.hit.target) == 3 and
		passive_events == [{"owner": 3, "effect": 25}, {"owner": 3, "effect": 25},
			{"owner": 1, "effect": 48}] and
		inflicting.balls[3].statuses.has(StatusEffect.Code.POISON_HIGH) and
		inflicting._passive_status(3, 2, int(inflicting.balls[2].hp)).is_empty(),
		"passive 25 inflicts poison, the 48 resistance rebounds it, and a lethal hit carries none")
	# 同一份名单要随命中结果交给界面（`battle_view` 据此推 556「发动」）。
	passive_events.clear()
	inflicting._percent_hp_hit(3, 0, 0, 100, {0: int(inflicting.balls[0].hp) / 2}, {}, false)
	assert_eq(passive_events, [{"owner": 3, "effect": 25}],
		"the landed hit carries the passive owner for the 556 notice")
	# 技能附状态时的反弹（`Param_dmg2SKILL` 的 `case 1`／`0x18–1A`／`case 6`）：受方被动
	# 掷中就改附给施术者，强度档换成攻击方的 `v33`（攻击方相性不利才 +3）；没这条被动就照常附给受方。
	var reflecting := Battle.new(_battle_enemies(), _battle_party(),
		func(_limit: int) -> int: return 0)
	reflecting.balls[0].passives[Battle.REFLECT_SKILL_6_PASSIVE] = 100
	var reflected: Dictionary = reflecting._skill_status_hit(3, 0, 6, 6)
	var relation := int(reflecting._strength(reflecting.balls[3], reflecting.balls[0]))
	var expected_remaining := -3
	if relation == -1:
		expected_remaining = 3
	assert_true(int(reflected.target) == 3 and reflecting.balls[3].statuses.has(6) and
		not reflecting.balls[0].statuses.has(6) and
		int(reflecting.balls[3].statuses[6].remaining) == expected_remaining,
		"passive 52 sends the skill-6 status back to the caster with the v33 tier")
	reflecting.balls[0].passives[Battle.REFLECT_SKILL_6_PASSIVE] = 0
	reflecting.balls[0].passives[Battle.REFLECT_SKILL_18_PASSIVE] = 100
	assert_eq([int(reflecting._skill_status_hit(3, 0, 6, 6).target),
		int(reflecting._skill_status_hit(3, 0, 25, BattleActionProfile.SKILL_CODE_UNRECORDED).target)],
		[0, 0], "without the matching passive, or without a recorded skill code, nothing rebounds")
	assert_eq([BattleActionProfile.skill_code(BattleActionProfile.segments(90, true)[0]["hits"][0]),
		BattleActionProfile.skill_code({})],
		[6, BattleActionProfile.SKILL_CODE_UNRECORDED],
		"the export carries the native n0x31 skill code and reports the missing one")
	# 技能码 6 的技能整支不兑现伤害：`Battle_Skill_init` 只把池子预算进 `PINFO`，兑现只发生在
	# `Param_dmg2SKILL` 的 `LABEL_20`／`LABEL_21`，`case 6` 附完状态就 `break`。
	var casting: Dictionary = Battle.make_ball(CATALOG, [49, 66, -1, 0, 0, 0, 0, 0, -1, -1], 0)
	casting["species"] = 90
	var casting_party := _battle_party()
	casting_party[0] = casting
	var cast = Battle.new(_battle_enemies(), casting_party, func(_limit: int) -> int: return 0)
	cast.actor = 3
	var untouched := int(cast.balls[0].hp)
	assert_true(cast.act("skill", 0, {90: {AniAction.Clip.SKILL: 16}}).ok and
		int(cast.balls[0].hp) == untouched and cast.balls[0].statuses.has(6),
		"skill code 6 attaches its slot without touching HP")
	# 中毒（状态码 27／28／29 = 主动效果槽 `球记录 + 60 + 12 × 码`）：`Param_dmgPOISON` 的
	# 伤害 = 强度 × 等级百分比 × 层数 / 100，第一段的等级 1／2／3 分别 10／30／50%；结算后槽的
	# id 递减（3 → 2 → 1 → 清槽），所以同一槽逐回合减弱、第三档结算完就消失。
	var poisoned := Battle.new(_battle_enemies(), _battle_party(),
		func(_limit: int) -> int: return 0)
	poisoned.balls[0].statuses = {StatusEffect.Code.POISON_HIGH:
		{"stacks": 2, "remaining": 3, "value": 300}}
	var first: Dictionary = poisoned.settle_poison(0)
	var second: Dictionary = poisoned.settle_poison(0)
	assert_eq([int(first.damage), int(second.damage), int(poisoned.balls[0].hp)],
		[300, 180, int(poisoned.balls[0].max_hp) - 480],
		"poison settles with the native tier table and drops one tier per turn")
	var third: Dictionary = poisoned.settle_poison(0)
	assert_true(int(third.damage) == 60 and
		not poisoned.balls[0].statuses.has(StatusEffect.Code.POISON_HIGH),
		"the last poison tier settles at 10% and then clears the slot")
	# 被动 57（`Battle_Poison_init` 的 `0x385d6`）：毒回合先按上限的 `值%` 回血、再结算毒伤。
	var healing := Battle.new(_battle_enemies(), _battle_party(),
		func(_limit: int) -> int: return 0)
	var healer: Dictionary = healing.balls[3]
	var heal_percent := 20
	var poison_value := 100
	var poison_tier := 3
	healer.passives.fill(0)
	healer.passives[Battle.POISON_HEAL_PASSIVE] = heal_percent
	healer.statuses = {StatusEffect.Code.POISON_HIGH: {
		"stacks": 1, "remaining": poison_tier, "value": poison_value}}
	healer.hp = int(healer.max_hp) / 2
	var before_heal := int(healer.hp)
	var healed: Dictionary = healing.settle_poison(3)
	var expected_tick := poison_value * \
		int(Battle.POISON_PERCENT[StatusEffect.POISON_CODES.find(StatusEffect.Code.POISON_HIGH)]
			[poison_tier - 1]) / 100
	assert_eq([int(healed.damage), int(healer.hp), bool(healed.passive_healed)],
		[expected_tick, before_heal + int(healer.max_hp) * heal_percent / 100 - expected_tick, true],
		"passive 57 heals before the poison tick")
	# 主动效果槽的读取（`Param_atk1ACTIVE`／`Param_atk2ACTIVE`／
	# `Param_def1ACTIVE`）：普攻攻击加成读槽 12／13（每层 ×(rand%2+2)／×(rand%3+2)），
	# 技能攻击加成读槽 14–17（每层 +100／150／200／250%），两组都读弱点 21（每层
	# `20 × (1 − |id|) − 10`）；防御读槽 9／10／11（−50／−60／−70 每层）与槽 33 防御（+100 每层）。
	var slotted := Battle.new(_battle_enemies(), _battle_party(),
		func(_limit: int) -> int: return 0)
	slotted.balls[3].statuses[12] = {"stacks": 1, "remaining": 3}
	slotted.balls[3].statuses[StatusEffect.Code.WEAKNESS] = {"stacks": 1, "remaining": 3}
	assert_eq([slotted._active_attack(slotted.balls[3], false),
		slotted._active_attack(slotted.balls[3], true)], [200 - 50, 100 - 50],
		"attack slots follow the native atk1/atk2ACTIVE tables")
	slotted.balls[4].statuses[StatusEffect.Code.DEFENCE] = {"stacks": 1, "remaining": 1}
	slotted.balls[4].statuses[9] = {"stacks": 1, "remaining": 3}
	assert_eq(slotted._active_defense(slotted.balls[4]), 100 + 100 - 50,
		"defence and shield slots follow the native def1ACTIVE table")
	# 索引 8 清三段毒槽并返回 7，没有可治疗的状态时返回 8。
	var curable := Battle.new(_battle_enemies(), _battle_party(),
		func(_limit: int) -> int: return 0)
	curable.balls[3].statuses = {
		StatusEffect.Code.POISON_HIGH: {"stacks": 1, "remaining": 3, "value": 200},
		StatusEffect.Code.WEAKNESS: {"stacks": 1, "remaining": 3}}
	var cure := {"id": 1008, "detail_slots": [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]}
	assert_eq([int(curable.use_item(cure, 3).get("code", 0)), curable.balls[3].statuses.size()],
		[ItemEffect.Code.CURED, 1], "the curse item clears the poison slots and keeps the weakness")
	var remedy := {"id": 1016, "detail_slots": []}
	var no_cure := curable.use_item(remedy, 3)
	assert_eq([no_cure.code, no_cure.consumed], [ItemEffect.Code.CURE_NONE, false],
		"只有攻击降低时不消耗万能药")
	var slowed := Battle.new(_battle_enemies(), _battle_party(),
		func(_limit: int) -> int: return 0)
	var slow_hit: Dictionary = slowed._status_hit(3, 0, 39)
	var loss := int(slowed.balls[0].stats[5]) / 2
	assert_true(int(slow_hit.damage) == 0 and int(slow_hit.speed_loss) == loss and
		int(slowed.balls[0].speed) == int(slowed.balls[0].stats[5]) - loss,
		"the slow status removes half of maximum speed without damage")
	# 状态码 35（原生 `case 0x23`）清目标的八组异常，不动攻防加成槽；
	# 36／37／49（`LABEL_21`）按预先计算的伤害／治疗池结算。
	var purged := Battle.new(_battle_enemies(), _battle_party(),
		func(_limit: int) -> int: return 0)
	purged.balls[0].statuses = {
		StatusEffect.Code.POISON_HIGH: {"stacks": 1, "remaining": 3, "value": 100},
		StatusEffect.Code.SEAL: {"stacks": 1, "remaining": 3}, 12: {"stacks": 1, "remaining": 3}}
	purged._status_hit(3, 0, 35)
	assert_eq(purged.balls[0].statuses.keys(), [12],
		"the purge skill clears exactly the 17 native slots")
	var recoil := Battle.new(_battle_enemies(), _battle_party(),
		func(_limit: int) -> int: return 0)
	var target_hp := int(recoil.balls[0].hp)
	var actor_hp := int(recoil.balls[3].hp)
	var shares: Array = recoil._percent_hp_hit(3, 0, 36, 50, {0: 120, 3: 20}, {})
	assert_eq([shares.size(), target_hp - int(recoil.balls[0].hp),
		actor_hp - int(recoil.balls[3].hp)],
		[2, 72, 10],
		"the critical target hit increases damage, but recoil consumes its base budget")


func test_percent_skill_critical_scales_healing_but_not_pool_consumption() -> void:
	var battle := Battle.new(_battle_enemies(), _battle_party(),
		func(_limit: int) -> int: return 0)
	battle.balls[0].hp = 1
	battle.balls[3].passives[60] = 30
	var healing := {0: 100}
	var result: Array = battle._percent_hp_hit(3, 0, 36, 50, {}, healing)
	assert_eq(int(battle.balls[0].hp), 76)
	assert_eq(int(healing[0]), 50)
	assert_true(result[0].critical)
	var normal := Battle.new(_battle_enemies(), _battle_party(),
		func(limit: int) -> int: return limit - 1)
	normal.balls[0].hp = 1
	var normal_pool := {0: 100}
	var normal_result: Array = normal._percent_hp_hit(3, 0, 36, 50, {}, normal_pool)
	assert_eq(int(normal.balls[0].hp), 51)
	assert_eq(int(normal_pool[0]), 50)
	assert_false(normal_result[0].critical)


func test_skill_drain_and_reflection_use_the_damage_pool() -> void:
	var battle := Battle.new(_battle_enemies(), _battle_party(),
		func(_limit: int) -> int: return 0)
	var attacker: Dictionary = battle.balls[3]
	var target: Dictionary = battle.balls[0]
	attacker.attribute = 0
	target.attribute = 0
	attacker.stats[2] = 1000
	target.stats[3] = 0
	target.passives[40] = 100
	var damage := battle._base_damage(attacker, target, true, 41)
	assert_true(damage > 0, "吸血技能不走普通技能的属性免疫")
	assert_eq(int(attacker.drain), damage * 50 / 100)
	attacker.drain = 0
	target.passives[55] = 100
	assert_eq(battle._base_damage(attacker, target, true, 41), 0)
	assert_eq([int(attacker.pending), int(target.drain)], [damage, damage * 50 / 100])
	var missed := Battle.new(_battle_enemies(), _battle_party(),
		func(limit: int) -> int:
			if limit == 1000:
				return 999
			return 0)
	missed.balls[3].level = 1
	missed.balls[0].level = 99
	assert_eq(missed._base_damage(missed.balls[3], missed.balls[0], true, 41), 0)
	assert_eq(int(missed.balls[3].get("drain", 0)), 0, "未命中不建立吸血池")


func test_skill_drain_is_settled_on_hit() -> void:
	var battle := Battle.new(_battle_enemies(), _battle_party(),
		func(_limit: int) -> int: return 0)
	battle.actor = 3
	battle.balls[3].species = 117
	battle.balls[3].max_hp = 10000
	battle.balls[3].hp = 1000
	battle.balls[0].max_hp = 10000
	battle.balls[0].hp = 10000
	var result: Dictionary = battle.act("skill", 0, {117: {AniAction.Clip.SKILL: 16}}, {}, true)
	assert_true(result.ok, str(result.get("error", "")))
	var critical := false
	for step: Dictionary in result.steps:
		for hit: Dictionary in battle.resolve_action_step(step):
			if hit.target == 0 and hit.damage > 0:
				critical = critical or bool(hit.critical)
	assert_true(critical, "固定掷点下，技能伤害通过实际命中步骤产生暴击")
	assert_true(int(battle.balls[3].hp) > 1000, "命中后按比例消费施术者的治疗池")
	assert_true(int(battle.balls[0].hp) < 10000, "吸血技能仍对目标造成伤害")
	var reflected := Battle.new(_battle_enemies(), _battle_party(),
		func(_limit: int) -> int: return 0)
	reflected.actor = 3
	reflected.balls[3].species = 117
	reflected.balls[3].max_hp = 10000
	reflected.balls[3].hp = 10000
	reflected.balls[0].max_hp = 10000
	reflected.balls[0].hp = 5000
	reflected.balls[0].passives[55] = 100
	var countered: Dictionary = reflected.act("skill", 0, {117: {AniAction.Clip.SKILL: 16}})
	assert_true(countered.ok, str(countered.get("error", "")))
	assert_true(int(reflected.balls[3].hp) < 10000, "反吸血伤害由施术者承受")
	assert_true(int(reflected.balls[0].hp) > 5000, "反吸血治疗目标")


func test_skill_lethal_and_reflection_use_current_hp() -> void:
	var battle := Battle.new(_battle_enemies(), _battle_party(),
		func(_limit: int) -> int: return 0)
	var attacker: Dictionary = battle.balls[3]
	var target: Dictionary = battle.balls[0]
	attacker.attribute = 0
	target.attribute = 0
	attacker.stats[2] = 1000
	target.stats[3] = 0
	attacker.hp = 700
	target.hp = 900
	target.passives[40] = 100
	assert_eq(battle._base_damage(attacker, target, true, 45), 900,
		"必杀技能使用目标当前 HP，不走普通技能属性免疫")
	target.passives[47] = 100
	assert_eq(battle._base_damage(attacker, target, true, 45), 0)
	assert_eq(int(attacker.pending), 700, "反必杀使用施术者当前 HP")

	var normal := Battle.new(_battle_enemies(), _battle_party(),
		func(limit: int) -> int:
			if limit == 100:
				return 99
			return 0)
	normal.balls[3].attribute = 0
	normal.balls[0].attribute = 0
	normal.balls[3].stats[2] = 1000
	normal.balls[0].stats[3] = 0
	var base := normal._base_damage(normal.balls[3], normal.balls[0], true)
	assert_eq(normal._base_damage(normal.balls[3], normal.balls[0], true, 45), base / 2,
		"未触发必杀时伤害减半")


func test_skill_lethal_reflection_is_settled_on_hit() -> void:
	var battle := Battle.new(_battle_enemies(), _battle_party(),
		func(_limit: int) -> int: return 0)
	battle.actor = 3
	battle.balls[3].species = 30
	battle.balls[3].max_hp = 10000
	battle.balls[3].hp = 1000
	battle.balls[0].max_hp = 10000
	battle.balls[0].hp = 10000
	battle.balls[0].passives[47] = 100
	var result: Dictionary = battle.act("skill", 0, {30: {AniAction.Clip.SKILL: 20}})
	assert_true(result.ok, str(result.get("error", "")))
	assert_eq(int(battle.balls[3].hp), 0, "命中时结算施术者的必杀反噬池")
	assert_eq(int(battle.balls[0].hp), 10000, "反噬时目标不受伤")


func test_status_skill_uses_hit_pool_without_dealing_damage() -> void:
	var missed := Battle.new(_battle_enemies(), _battle_party(),
		func(limit: int) -> int:
			if limit == 1000:
				return 999
			return 0)
	missed.actor = 3
	missed.balls[3].species = 2
	missed.balls[3].level = 1
	missed.balls[0].level = 99
	missed.balls[3].stats[2] = 2000
	missed.balls[0].stats[3] = 0
	var target_hp := int(missed.balls[0].hp)
	var failed: Dictionary = missed.act("skill", 0, {2: {AniAction.Clip.SKILL: 16}})
	assert_true(failed.ok, str(failed.get("error", "")))
	assert_false(missed.balls[0].statuses.has(1), "未命中不附状态")
	assert_eq(int(missed.balls[0].hp), target_hp)

	var landed := Battle.new(_battle_enemies(), _battle_party(),
		func(_limit: int) -> int: return 0)
	landed.actor = 3
	landed.balls[3].species = 2
	landed.balls[3].stats[2] = 2000
	landed.balls[0].stats[3] = 0
	target_hp = int(landed.balls[0].hp)
	var result: Dictionary = landed.act("skill", 0, {2: {AniAction.Clip.SKILL: 16}})
	assert_true(result.ok, str(result.get("error", "")))
	assert_true(landed.balls[0].statuses.has(1), "伤害池大于零时附状态")
	assert_eq(int(landed.balls[0].hp), target_hp, "状态技能不消费伤害池")


func test_skill_status_reflection_and_poison_power() -> void:
	for entry: Array in [[7, 53], [8, 54], [9, 50], [27, 48], [38, 49]]:
		var battle := Battle.new(_battle_enemies(), _battle_party(),
			func(_limit: int) -> int: return 0)
		var code: int = entry[0]
		battle.balls[0].passives[entry[1]] = 100
		var hit: Dictionary = battle._skill_status_hit(3, 0, code, code, 100)
		assert_eq(int(hit.target), 3, "反弹状态 %d" % code)
		if code == 27:
			assert_eq(int(battle.balls[3].statuses[code].value), 100,
				"中毒强度来自目标的命中池")
		if code == 38:
			assert_true(int(battle.balls[3].speed) < int(battle.balls[3].stats[5]),
				"减速反弹到施术者")


func test_skill_overkill_preserves_damage_across_hits() -> void:
	for critical: bool in [false, true]:
		var battle := Battle.new(_battle_enemies(), _battle_party(),
			func(limit: int) -> int:
				if critical:
					return 0
				return limit - 1)
		battle.balls[3].passives[60] = 0
		var target: Dictionary = battle.balls[0]
		target.hp = 100
		target.feel = 50
		var pool := {0: 1000}
		var expected_damage := 500
		if critical:
			expected_damage = 600
		var first: Array = battle._percent_hp_hit(3, 0, 0, 50, pool, {})
		assert_eq([first.size(), int(first[0].damage), bool(first[0].critical),
			bool(first[0].native_success), int(target.hp), int(target.feel), int(pool[0])],
			[1, expected_damage, critical, true, 0, 30, 500],
			"过量伤害保留完整数值和暴击，HP 夹到零且只扣一次阵亡心情")
		var next: Array = battle._percent_hp_hit(3, 0, 0, 100, pool, {})
		assert_eq([next.size(), int(next[0].damage), bool(next[0].critical),
			bool(next[0].native_success), int(target.hp), int(target.feel), int(pool[0])],
			[1, expected_damage, critical, true, 0, 30, 0],
			"HP 归零后仍消费剩余伤害池并显示伤害，不变成 MISS")


func test_skill_zero_damage_still_misses() -> void:
	var battle := Battle.new(_battle_enemies(), _battle_party(),
		func(limit: int) -> int: return limit - 1)
	var previous_hp := int(battle.balls[0].hp)
	var hits: Array = battle._percent_hp_hit(3, 0, 0, 100, {0: 0}, {})
	assert_eq([hits.size(), int(hits[0].damage), bool(hits[0].critical),
		bool(hits[0].native_success), int(battle.balls[0].hp)],
		[1, 0, false, false, previous_hp], "真正的零伤害仍显示 MISS")


func test_freeze_changes_damage_pool_not_hp() -> void:
	var battle := Battle.new(_battle_enemies(), _battle_party(),
		func(limit: int) -> int: return limit - 1)
	var target: Dictionary = battle.balls[0]
	target.max_hp = 10000
	target.hp = 10000
	target.statuses = {2: {"stacks": 1}, 9: {"stacks": 1}, 24: {"stacks": 1},
		StatusEffect.Code.DEFENCE: {"stacks": 1}}
	var pool := {0: 100}
	var hit: Dictionary = battle._percent_hp_hit(3, 0, 0, 50, pool, {}, false)[0]
	assert_eq(int(hit.damage), 75, "槽 2 增加整份伤害池，再消费 50%")
	assert_eq([int(target.hp), int(pool[0])], [9925, 75])
	assert_false(target.statuses.has(2))
	assert_false(target.statuses.has(9))
	assert_false(target.statuses.has(StatusEffect.Code.DEFENCE))
	assert_true(target.statuses.has(24), "变蛙不在伤害结算时清除")
	target.statuses[2] = {"stacks": 1}
	target.statuses[9] = {"stacks": 1}
	target.statuses[StatusEffect.Code.DEFENCE] = {"stacks": 1}
	assert_eq(battle._freeze(target, 0), 0)
	assert_true(target.statuses.has(2) and target.statuses.has(9), "零伤害保留冻结与睡眠")
	assert_false(target.statuses.has(StatusEffect.Code.DEFENCE), "零伤害仍清除防御槽")
	var skill_pool := {0: 100}
	battle._percent_hp_hit(3, 0, 36, 50, skill_pool, {})
	assert_eq(int(skill_pool[0]), 75, "技能同样先放大伤害池再分段消费")


## 原生 `Object_procCURR` 先跑 procPosition（把 x 写回落点）再跑物种 procCurr 的冲刺加法，
## 所以每帧位移是单帧的 `dash * (n + k)`，不是逐帧累加（累加会让怪物飞出画面）。
func test_dash_offset_is_per_frame() -> void:
	assert_eq([Battle.dash_offset(1, 0, 16, 1), Battle.dash_offset(1, 1, 16, 1),
		Battle.dash_offset(1, 6, 16, 1)], [-16.0, -32.0, -112.0],
		"我方冲刺每帧 −dash×(n+k)，第 6 帧是 −112 而不是满和 −448")
	assert_eq(Battle.dash_offset(2, 6, 32, 1), 224.0, "敌方朝 +x 冲刺")


## 冲刺用的 `n` 是**动作内**的绝对帧号（`same_animation_request_count * frame_count + frame_index`）：
## `Object_objANI` 换 animation_id 时把 `same_animation_request_count` 清 0，所以第二段从 0 重数。
## 绿海龟（物种 0）的技能是 15 的 16 帧接 21 的 16 帧：第二段如果拿到整回合步号（16 起），
## `dash * (n + k)` 会算成 −272…−368px，而原生是 −16…−256px（本体被推出槽位）。
## 第二段的 16 帧来自场景里的 `metadata/native_frames`（`procNext` 的 `req <= 2` → 4 遍 × 4 帧）。
func test_action_frame_restarts_at_each_segment() -> void:
	var battle = Battle.new(_battle_enemies(),
		[_ball(0, 60), _ball(62, 60), _ball(86, 62)],
		func(_limit: int) -> int: return 0)
	battle.actor = 3
	battle.balls[3].sp = 10
	var skill: Dictionary = battle.act("skill", 0,
		{0: MonsterAnimation.frame_counts("mon2/m_b_000_1")},
		{0: MonsterAnimation.segment_frames("mon2/m_b_000_1")})
	assert_true(skill.get("ok", false), str(skill.get("error", "")))
	var steps: Array = skill.steps
	assert_eq(steps.size(), 32, "15 的 16 帧 + 21 的 4 遍 × 4 帧")
	assert_eq([int(steps[0].action), int(steps[0].counter), int(steps[15].counter)],
		[4, 0, 15], "第一段是技能本体，n 从 0 数到 15")
	assert_eq([int(steps[16].action), int(steps[16].counter), int(steps[31].counter)],
		[6, 0, 15], "第二段换动作后 n 从 0 重数，共 4 遍 × 4 帧")
	assert_eq([int(steps[16].frame), int(steps[19].frame), int(steps[20].frame)], [0, 3, 0],
		"显示帧每 4 帧回卷（原生 frame_index 每遍从 0 重数）")
	assert_eq(steps[22].sounds, [130], "第二段按动作内第 6 帧播放技能音效")
	assert_eq(Battle.dash_offset(1, int(steps[31].counter), 16, 1), -256.0,
		"末帧冲刺位移 −16×(15+1)，而不是整回合步号那份 −16×(31+1)")


func test_red_ghost_projectile_overlaps_attack_damage() -> void:
	var catalog: GameplayData = AssetCatalog.load_gameplay_catalog()
	var ghost := Battle.make_ball(catalog, [121, 60, -1, 0, 0, 0, 0, 0, -1, -1], 0)
	var battle = Battle.new(_battle_enemies(),
		[ghost, {}, {}], func(_limit: int) -> int: return 0)
	battle.actor = 3
	var identity := MonsterAnimation.battle_identity_for(121, false)
	var attack: Dictionary = battle.act("attack", 0,
		{121: MonsterAnimation.frame_counts(identity)},
		{121: MonsterAnimation.segment_frames(identity)})
	assert_true(attack.ok, str(attack.get("error", "")))
	var steps: Array = attack.steps
	assert_false(steps[4].has("auxiliary"), "分身不能在原生第 5 帧之前抢跑")
	assert_eq([steps[5].auxiliary[0].frame, steps[7].auxiliary[0].frame], [0, 2],
		"第 7 帧命中时分身应仍在第一遍的第 2 帧")
	assert_gt(steps[7].hits.size(), 0, "保持原生第 7 帧的伤害结算")
	assert_eq(steps[11].auxiliary[0].frame, 6, "分身第二遍不能被片段的 4 帧长度截断")
	assert_eq([MonsterAnimation.segment_frames(identity)[AniAction.Clip.CLONE_A],
		MonsterAnimation.segment_frames(MonsterAnimation.battle_identity_for(121, true))[AniAction.Clip.CLONE_A]],
		[8, 8], "基础和觉醒形态都使用原生分身的 8 帧寿命")


func test_awakened_profile_changes_skill_targets_and_segments() -> void:
	var monster: MonsterDefinition = AssetCatalog.load_gameplay_catalog().monster(0)
	var original := monster.awakened_data
	var segment := {"animation": 14, "hits": [], "clones": []}
	monster.awakened_data = {"battle_profile": {"attack": [segment], "skill": [segment],
		"status": 0, "skill_target_flags": 34}}
	var awakened := Battle.make_ball(CATALOG, [0, 60, -1, 0, 0, 1, 0, 0, -1, -1], 1)
	var battle = Battle.new([_ball(93, 41), {}, {}], [awakened, _ball(49, 60), {}],
		func(_limit: int) -> int: return 0)
	battle.actor = 3
	battle.balls[3].sp = 10
	assert_eq(battle.action_targets("skill"), [3, 4], "觉醒技能选择友方")
	var response: Dictionary = battle.act("skill", 4, {0: {AniAction.Clip.ATTACK: 2}})
	assert_true(response.ok, str(response.get("error", "")))
	if response.ok:
		assert_eq(response.steps[0].action, AniAction.Clip.ATTACK, "播放觉醒形态的分段")
	monster.awakened_data = original
	BattleActionProfile.has(0)


## C001 · Battle_Target_Next:3–25 → Battle_Delay_init:17 → Battle_Delay_Proc:36–44。
## 不带先手与免延迟，确认目标后扣 200，命中记录区分普攻和技能。
func test_cure_all_only_removes_the_eight_ailment_groups() -> void:
	var battle := Battle.new(_battle_enemies(), _battle_party(), func(limit: int) -> int: return limit - 1)
	battle.actor = 3
	var patient: Dictionary = battle.balls[4]
	for code in range(1, 34):
		patient.statuses[code] = {"remaining": 3, "stacks": 1}
	var response := battle.use_item({"id": 1016, "detail_slots": []}, 4)
	assert_eq(response.get("cleared"), 17)
	assert_eq(patient.statuses.keys(), [12, 13, 14, 15, 16, 17, 18, 19, 20, 21, 22, 23, 30, 31, 32, 33])


func test_cure_items_include_every_native_slot() -> void:
	var battle := Battle.new(_battle_enemies(), _battle_party(), func(limit: int) -> int: return limit - 1)
	battle.actor = 3
	var patient: Dictionary = battle.balls[4]
	# Ball_stdUse 按小端字节逐槽读取，单独命中组内任意一槽就应消耗道具。
	for sample in [[1008, 28], [1012, 9], [1013, 3], [1015, 25]]:
		patient.statuses = {sample[1]: {"remaining": -2, "stacks": 1}, 21: {"remaining": 3, "stacks": 1}}
		var response := battle.use_item({"id": sample[0], "detail_slots": []}, 4)
		assert_eq([response.code, response.consumed, patient.statuses.keys()],
			[ItemEffect.Code.CURED, true, [21]], str(sample))


func test_native_return_delay_on_failed_flee_and_empty_target_list() -> void:
	for reason in ["flee", "empty", "confused"]:
		var battle := Battle.new(_battle_enemies(), _battle_party(),
			func(limit: int) -> int:
				assert_gt(limit, 0)
				return maxi(0, limit - 1))
		for ball: Dictionary in battle.balls:
			ball.speed = 0
			ball.passives[63] = 0
		battle.actor = 3
		battle.balls[3].speed = 300
		battle.balls[3].ai_target_group = 2
		battle.balls[3].passives[65] = 0
		battle.balls[3].statuses = {
			StatusEffect.Code.SEAL: {"stacks": 1, "remaining": -2},
			12: {"stacks": 1, "remaining": 1}, 14: {"stacks": 1, "remaining": 1}}
		if reason == "flee":
			battle.balls[0].speed = 200
			battle.allow_flee = true
			assert_false(battle.flee().escaped)
			assert_eq(battle.actor, 0)
		else:
			for i in 3:
				battle.balls[i].hp = 0
			if reason == "confused":
				battle.balls[3].statuses[StatusEffect.Code.CONFUSION] = {"stacks": 1, "remaining": 3}
			assert_true(battle.auto_action(true).is_empty())
			battle.select_actor()
			assert_eq(battle.result, "won")
		assert_eq(battle.balls[3].speed, 100)
		assert_eq(battle.balls[3].ai_target_group, 1)
		var statuses: Dictionary = battle.balls[3].statuses
		assert_true(not statuses.has(StatusEffect.Code.SEAL) and statuses.has(12) and statuses.has(14),
			"%s 应消耗最后一手沉默，保留普攻和技能增益" % reason)
		assert_eq(battle.turns, 1)


func test_native_attack_and_skill_start_delay_on_target_selection() -> void:
	for action in ["attack", "skill"]:
		var battle := Battle.new(_battle_enemies(), _battle_party(), func(limit: int) -> int: return limit - 1)
		battle.actor = 3
		battle.balls[3].species = 1
		battle.balls[3].speed = 250
		var hit := {"percent": 100, "all": false, "behind": false, "sound": 129}
		assert_true(battle.act(action, 0, {}, {}, true, [hit]).ok)
		assert_eq(battle.balls[3].speed, 50)
		var hits := battle.resolve_action_step({"pending_hits": [hit], "sounds": []})
		assert_eq(hits[0].skill, action == "skill")


## C006 · Battle_Target_Next:20–22、Battle_Delay_Proc:36–44。
func test_native_capture_returns_outcome_and_spends_action_without_animation_steps() -> void:
	var battle := Battle.new(_battle_enemies(), _battle_party(), func(limit: int) -> int: return limit - 1)
	battle.actor = 3
	battle.allow_flee = true
	battle.hero_level = 41
	battle.balls[3].speed = 250
	var consume := func(id: int, count: int) -> bool: return id == 5000 and count == 1
	var result := battle.capture({"id": 5000, "type": 5, "index": 0}, 0, consume)
	assert_true(result.ok)
	assert_false(result.has("steps"), "捕捉模型只返回结算结果")
	assert_eq(battle.balls[3].speed, 50)


## C012 · Battle_Menu_Auto:50–64。手动队伍无强制行动时，三个槽位都应等待指令。
func test_native_manual_party_waits_for_command() -> void:
	var battle := Battle.new(_battle_enemies(), _battle_party(), func(limit: int) -> int: return limit - 1)
	for slot in [3, 4, 5]:
		battle.actor = slot
		assert_true(battle.get_manual() and not battle.forced_auto())


## C015 · Battle_Ready_Set:20–74。两队共用上一名命中者，只有最后通过的成员取得先手。
func test_native_priority_collision_across_both_teams() -> void:
	var enemies := _battle_enemies()
	var party := _battle_party()
	for team in [enemies, party]:
		for slot in range(3):
			team[slot].passives[59] = int(slot < 2) * 100
	var battle := Battle.new(enemies, party, func(_limit: int) -> int: return 0)
	assert_eq(battle.balls.map(func(ball: Dictionary) -> int: return ball.priority), [0, 0, 0, 0, 100, 0])
	assert_eq([battle.actor, battle.opening_passive_owner], [4, 4])


## C016–C019 · Param_dmgIsRATE:8–32。石化让每次命中固定扣 1 HP，
## 排除防御抵消、伤害浮动和属性相克对命中边界的干扰（Param_dmg1BASIC:61–102）。
func test_native_physical_hit_level_boundaries() -> void:
	for sample in [[-20, 849, 1], [-20, 850, 0], [-19, 899, 1], [-19, 900, 0],
			[-10, 899, 1], [-10, 900, 0], [-9, 949, 1], [-9, 950, 0],
			[0, 949, 1], [0, 950, 0], [10, 949, 1], [10, 950, 0], [11, 999, 1]]:
		var random := func(limit: int) -> int:
			if limit == 1000:
				return sample[1]
			return limit - 1
		var battle := Battle.new(_battle_enemies(), _battle_party(), random)
		battle.actor = 3
		battle.balls[3].level = battle.balls[0].level + sample[0]
		battle.balls[0].statuses[StatusEffect.Code.PETRIFY] = {"stacks": 1, "remaining": 3}
		var hp_before := int(battle.balls[0].hp)
		var hit := {"percent": 100, "all": false, "behind": false, "sound": 129}
		assert_true(battle.act("attack", 0, {}, {}, true, [hit]).ok)
		battle.resolve_action_step({"pending_hits": [hit], "sounds": []})
		assert_eq(hp_before - int(battle.balls[0].hp), sample[2],
			"等级差 %d，千分随机值 %d" % [sample[0], sample[1]])


func _ball(species: int, level: int, equipment: int = -1) -> Dictionary:
	return Battle.make_ball(CATALOG, [species, level, -1, 0, 0, 0, 0, 0, equipment, -1], 0)


func _battle_enemies() -> Array:
	return [_ball(93, 41),
		Battle.make_ball(CATALOG, [99, 41, -1, 0, 0, 1, 0, 0, -1, -1], 0), _ball(13, 41)]


func _battle_party() -> Array:
	return [_ball(49, 66), _ball(62, 60), _ball(86, 62)]

## C130 · Param_dmg1BASIC:91–93、Param_dmgBASIC:13–20。
## 石化物理命中只提供一点伤害；先截断份额再算暴击，下一段仍可消费余下的一点。
func test_petrified_physical_damage_is_shared_between_hits() -> void:
	var battle := Battle.new(_battle_enemies(), _battle_party(), func(_limit: int) -> int: return 0)
	battle.actor = 3
	battle.balls[0].hp = 500
	battle.balls[0].statuses[StatusEffect.Code.PETRIFY] = {"stacks": 1, "remaining": 3}
	var first := {"percent": 99, "all": false, "behind": false, "sound": 129}
	var last := first.duplicate()
	last.percent = 100
	assert_true(battle.act("attack", 0, {}, {}, true, [first, last]).ok)
	battle.resolve_action_step({"pending_hits": [first], "sounds": []})
	assert_eq(battle.balls[0].hp, 500)
	battle.resolve_action_step({"pending_hits": [last], "sounds": []})
	assert_eq(battle.balls[0].hp, 499)


## 石化（槽 6）：命中时将基础伤害池设为 1。
func test_petrify_caps_damage_at_one() -> void:
	var battle = Battle.new(_battle_enemies(), _battle_party(),
		func(_limit: int) -> int: return 0)
	battle.balls[0].statuses[StatusEffect.Code.PETRIFY] = {"stacks": 1, "remaining": 3}
	battle.actor = 3
	var hit := {"percent": 100, "all": false, "behind": false, "sound": 129}
	assert_true(battle.act("attack", 0, {}, {}, true, [hit]).ok)
	var step := {"pending_hits": [hit], "sounds": []}
	var attack: Array = battle.resolve_action_step(step)
	assert_eq([attack[0].damage, attack[0].skill, step.sounds], [1, false, [129]])
	var split := Battle.new(_battle_enemies(), _battle_party(),
		func(limit: int) -> int: return limit - 1)
	split.balls[3].attribute = 0
	split.balls[0].attribute = 0
	split.balls[0].statuses[StatusEffect.Code.PETRIFY] = {"stacks": 1, "remaining": 3}
	split.balls[0].passives[40] = 100
	var budget := split._base_damage(split.balls[3], split.balls[0], true)
	assert_eq(budget, 1, "石化在初始化时将普通技能池设为 1，跳过属性免疫")
	split.actor = 3
	split.balls[3].species = 1
	var before := int(split.balls[0].hp)
	var partial := {"percent": 50, "all": false, "behind": false, "sound": 130, "skill_code": 0, "miss_sound": true}
	var last := partial.duplicate()
	last.percent = 100
	assert_true(split.act("skill", 0, {}, {}, true, [partial, last]).ok)
	step = {"pending_hits": [partial], "sounds": []}
	split.resolve_action_step(step)
	assert_eq([int(split.balls[0].hp), step.sounds], [before, [Battle.HIT_FAILURE_SOUND]])
	step = {"pending_hits": [last], "sounds": []}
	var hits := split.resolve_action_step(step)
	assert_eq([int(split.balls[0].hp), hits[0].damage, hits[0].skill, step.sounds],
		[before - 1, 1, true, [130]])


## 诱惑（槽 8）：原生 Battle_objARMY／ENEMY 把目标翻到自己一侧（±3）。
func test_charm_redirects_targets_to_the_same_side() -> void:
	var battle = Battle.new(_battle_enemies(), _battle_party(),
		func(_limit: int) -> int: return 0)
	assert_eq([battle._charm_target(3, 0), battle._charm_target(3, 4),
		battle._charm_target(0, 4), battle._charm_target(0, 1)], [3, 4, 1, 1],
		"我方被诱惑打我方 0 号，敌方被诱惑打敌方 1 号；已在本侧的不动")


func test_skill_target_groups_follow_native_flags() -> void:
	var battle = Battle.new(_battle_enemies(), _battle_party(),
		func(_limit: int) -> int: return 0)
	battle.balls[3].species = 32
	battle.balls[4].species = 4
	battle.actor = 3
	assert_eq(battle.action_targets("attack"), [0, 1, 2])
	assert_eq(battle.action_targets("skill"), [3, 4, 5], "单体友方可选择自己")
	battle.balls[4].hp = 0
	assert_eq(battle.action_targets("skill"), [3, 5], "倒下的同伴不进入候选")
	battle.balls[3].statuses[StatusEffect.Code.CHARM] = {"stacks": 1, "remaining": 3}
	assert_eq(battle.action_targets("skill"), [0, 1, 2, 3], "诱惑交换友方阵营并保留自身")
	assert_eq(battle.action_targets("attack"), [5], "诱惑下敌方候选排除自己")
	battle.balls[5].hp = 0
	assert_eq(battle.action_targets("attack"), [0, 1, 2], "诱惑时没有候选则回退敌方")
	battle.balls[3].statuses.clear()
	battle.actor = 5
	assert_eq(battle.action_targets("skill"), [0, 1, 2], "全体敌方使用同一候选表")


func test_allied_skill_applies_only_to_selected_allies() -> void:
	var battle = Battle.new(_battle_enemies(), _battle_party(),
		func(_limit: int) -> int: return 0)
	battle.balls[3].species = 32
	battle.balls[4].species = 4
	battle.balls[5].species = 65
	battle.actor = 3
	var result: Dictionary = battle.act("skill", 4, {32: {AniAction.Clip.SKILL: 20}})
	assert_true(result.ok, str(result.get("error", "")))
	assert_true(battle.balls[4].statuses.has(12), "单体增益作用于所选同伴")
	assert_false(battle.balls[0].statuses.has(12), "敌方不受友方增益")
	assert_eq(int(battle.balls[4].statuses[12].remaining), 1)

	battle.actor = 5
	for index in range(3, 6):
		battle.balls[index].hp = int(battle.balls[index].max_hp) / 2
	var before := [battle.balls[3].hp, battle.balls[4].hp, battle.balls[5].hp]
	var healing: Dictionary = battle.act("skill", 3, {65: {AniAction.Clip.SKILL: 20}})
	assert_true(healing.ok, str(healing.get("error", "")))
	for index in range(3, 6):
		assert_true(int(battle.balls[index].hp) > int(before[index - 3]), "全体友方技能治疗每个候选")
	assert_eq(int(battle.balls[5].ai_target_group), Battle.AiTargetGroup.ALL)


func test_parallel_clones_hit_each_enemy_once_per_frame() -> void:
	var battle = Battle.new(_battle_enemies(), _battle_party(),
		func(_limit: int) -> int: return 0)
	battle.actor = 3
	battle.balls[3].species = 106
	var result: Dictionary = battle.act("skill", 2,
		{106: {AniAction.Clip.SKILL: 12, AniAction.Clip.CLONE_B: 8}})
	assert_true(result.ok, str(result.get("error", "")))
	assert_eq(int(result.target), 0, "并行分身的本体始终指向首目标")
	var hit_counts := [0, 0, 0]
	var cloned_targets: Array = []
	var body_hidden := false
	var effect_seen := false
	for step: Dictionary in result.steps:
		body_hidden = body_hidden or bool(step.get("body_hidden", false))
		for hit: Dictionary in step.hits:
			hit_counts[int(hit.target)] += 1
		for clone: Dictionary in step.get("auxiliary", []):
			if int(clone.action) == AniAction.Clip.SKILL and not cloned_targets.has(int(clone.target)):
				cloned_targets.append(int(clone.target))
			effect_seen = effect_seen or int(clone.action) == AniAction.Clip.CLONE_B
	assert_eq(hit_counts, [2, 2, 2], "本体和分身每次命中各自的目标")
	assert_eq(cloned_targets, [1, 2], "第一目标由本体处理，其余由分身处理")
	assert_false(body_hidden, "首目标由本体承担时不能隐藏本体")
	assert_true(effect_seen, "原生动作 23 应映射到 ANI 动作 6")
	var frames := BattleActionProfile.draw_animation_frames(106, AniAction.Clip.CLONE_B)
	assert_eq(frames["0"][0].height, 3, "分身的首帧携带原生光柱")


func test_tero_skill_uses_native_parallel_timeline() -> void:
	var catalog: GameplayData = AssetCatalog.load_gameplay_catalog()
	for awakened: bool in [false, true]:
		for actor: int in [0, 3]:
			var teams := _tero_skill_teams(catalog, awakened)
			var battle = Battle.new(teams[0], teams[1], func(_limit: int) -> int: return 0)
			battle.actor = actor
			var identity := MonsterAnimation.battle_identity_for(106, awakened)
			var counts := {106: MonsterAnimation.frame_counts(identity)}
			var segments := {106: MonsterAnimation.segment_frames(identity)}
			var target := 0
			if actor == 0:
				target = 3
			var result: Dictionary = battle.act("skill", target, counts, segments)
			assert_true(result.ok, str(result.get("error", "")))
			var steps: Array = result.steps
			var timeline_events := _tero_skill_timeline_events(steps)
			assert_eq(steps.size(), 15, "动作 15 立即切换，不播放额外的 15 帧")
			assert_eq(timeline_events.beam_targets, [target, target + 1, target + 2],
				"第 7 帧本体及每个分身各创建一束光柱")
			assert_eq(timeline_events.hit_frames, [8, 11],
				"两次命中使用原生 21／22 动作的帧号")
			assert_eq([steps[8].hits.size(), steps[11].hits.size()], [3, 3],
				"每次命中覆盖所有目标")
			assert_eq(int(steps[7].auxiliary.size()), 5, "第 7 帧两具分身和三束光柱并存")
			assert_false(bool(steps[7].get("body_hidden", false)), "光柱不能隐藏本体")


func _tero_skill_teams(catalog: GameplayData, awakened: bool) -> Array:
	var teams: Array = []
	for side in range(2):
		var members: Array = []
		for index in range(3):
			var species := 35
			if index == 0:
				species = 106
			var ball := Battle.make_ball(catalog,
				[species, 41, -1, 0, 0, int(awakened), 0, 0, -1, -1], side)
			ball.hp = 100000
			ball.max_hp = 100000
			members.append(ball)
		teams.append(members)
	return teams


func _tero_skill_timeline_events(steps: Array) -> Dictionary:
	var beam_targets: Array[int] = []
	var hit_frames: Array[int] = []
	for frame in range(steps.size()):
		for clone: Dictionary in steps[frame].get("auxiliary", []):
			if int(clone.action) == AniAction.Clip.CLONE_B and int(clone.frame) == 0:
				beam_targets.append(int(clone.target))
		if not steps[frame].hits.is_empty():
			hit_frames.append(frame)
	return {"beam_targets": beam_targets, "hit_frames": hit_frames}


func test_tero_skill_with_fewer_targets() -> void:
	var catalog: GameplayData = AssetCatalog.load_gameplay_catalog()
	for target_count in [1, 2]:
		var enemies: Array = []
		for index in range(3):
			if index < target_count:
				var enemy := Battle.make_ball(catalog,
					[35, 41, -1, 0, 0, 0, 0, 0, -1, -1], 0)
				enemy.hp = 100000
				enemy.max_hp = 100000
				enemies.append(enemy)
			else:
				enemies.append({})
		var party := Battle.make_ball(catalog, [106, 41, -1, 0, 0, 0, 0, 0, -1, -1], 1)
		var battle = Battle.new(enemies, [party, {}, {}], func(_limit: int) -> int: return 0)
		battle.actor = 3
		var identity := MonsterAnimation.battle_identity_for(106, false)
		var result: Dictionary = battle.act("skill", 0,
			{106: MonsterAnimation.frame_counts(identity)},
			{106: MonsterAnimation.segment_frames(identity)})
		assert_true(result.ok, str(result.get("error", "")))
		var beams := 0
		for clone: Dictionary in result.steps[7].get("auxiliary", []):
			if int(clone.action) == AniAction.Clip.CLONE_B:
				beams += 1
		assert_eq(beams, target_count, "每个有效目标恰有一束光柱")
		assert_false(bool(result.steps[7].get("body_hidden", false)))


func test_skill_hit_uses_per_frame_code_for_recoil() -> void:
	var battle = Battle.new(_battle_enemies(), _battle_party(),
		func(_limit: int) -> int: return 0)
	battle.actor = 3
	battle.balls[3].species = 18
	battle.balls[3].max_hp = 10000
	battle.balls[3].hp = 10000
	battle.balls[3].pending = 100
	var result: Dictionary = battle.act("skill", 0,
		{18: {AniAction.Clip.SKILL: 1, AniAction.Clip.CLONE_B: 12}})
	assert_true(result.ok, str(result.get("error", "")))
	var recoil: Array[int] = []
	for step: Dictionary in result.steps:
		for hit: Dictionary in step.hits:
			if int(hit.target) == 3 and int(hit.damage) > 0:
				recoil.append(int(hit.damage))
	assert_eq(recoil, [30, 35, 35], "普通命中与后续 49 号命中分段消费施术者的伤害池")
	assert_eq(int(battle.balls[3].hp), 9900)

func test_control_statuses_skip_actions_and_expire() -> void:
	for code: int in [2, 3, 4, 5, 6, 9, 10, 11, 24, 25, 26]:
		var battle := Battle.new(_battle_enemies(), _battle_party(),
			func(limit: int) -> int: return limit - 1)
		for ball: Dictionary in battle.balls:
			ball.speed = 0
		battle.balls[0].speed = 300
		battle.balls[3].speed = 200
		battle.balls[0].statuses[code] = {"stacks": 1, "remaining": 3}
		battle.balls[0].statuses[12] = {"stacks": 1, "remaining": 1}
		battle.balls[0].statuses[14] = {"stacks": 1, "remaining": 1}
		battle.select_actor()
		assert_eq([battle.actor, int(battle.balls[0].speed),
			int(battle.balls[0].statuses[code].remaining)], [3, 100, 2],
			"受控槽 %d 跳过行动并消费一次延迟" % code)
		assert_true(battle.balls[0].statuses.has(12) and battle.balls[0].statuses.has(14),
			"跳过行动不消耗普攻／技能专属增益")

	var all_controlled := Battle.new(_battle_enemies(), _battle_party(),
		func(limit: int) -> int: return limit - 1)
	for ball: Dictionary in all_controlled.balls:
		ball.statuses[25] = {"stacks": 1, "remaining": 1}
	all_controlled.select_actor()
	assert_false(all_controlled.balls[all_controlled.actor].statuses.has(25),
		"全员变蛙时也能消费控制并选到已恢复者，不会永久卡住")


func test_control_consumes_priority_without_ticking_and_keeps_non_control_buffs() -> void:
	var battle := Battle.new(_battle_enemies(), _battle_party(),
		func(limit: int) -> int: return limit - 1)
	for ball: Dictionary in battle.balls:
		ball.speed = 0
	battle.balls[0].speed = 300
	battle.balls[3].speed = 200
	battle.balls[0].priority = 100
	battle.balls[0].designated_target = 3
	battle.balls[0].statuses[24] = {"stacks": 1, "remaining": 3}
	battle.select_actor()
	assert_eq([battle.actor, int(battle.balls[0].priority),
		int(battle.balls[0].statuses[24].remaining)], [3, 0, 2],
		"抢先机会只清优先级，随后正常跳过才递减控制")
	battle.balls[0].statuses = {
		1: {"stacks": 1, "remaining": 3}, 7: {"stacks": 1, "remaining": 3},
		12: {"stacks": 1, "remaining": 1}, 30: {"stacks": 1, "remaining": 3},
		33: {"stacks": 1, "remaining": 1},
	}
	battle.balls[0].speed = 300
	battle.select_actor()
	assert_eq(battle.actor, 0, "混乱、封印、攻防增益不禁止整手行动")
	battle._tick_statuses(0, 9)
	assert_true(battle.balls[0].statuses.has(33) and
		int(battle.balls[0].statuses[30].remaining) == 2,
		"防御槽保留到受击清理，狂暴槽正常递减")


## 状态槽按行动 tick（原生 Battle_Delay_Proc）：3 → 2 → 1 → 清；12／13 只在普攻后、14–17 只在技能后。
func test_status_ids_tick_per_action() -> void:
	var battle = Battle.new(_battle_enemies(), _battle_party(),
		func(_limit: int) -> int: return 0)
	battle.balls[3].statuses = {
		6: {"stacks": 1, "remaining": 3},
		14: {"stacks": 1, "remaining": 3},
		27: {"stacks": 1, "remaining": 3},
	}
	battle._tick_statuses(3, 1)
	assert_eq([int(battle.balls[3].statuses[6].remaining),
		int(battle.balls[3].statuses[14].remaining),
		int(battle.balls[3].statuses[27].remaining)], [2, 3, 3],
		"普攻后只 tick 通用槽；技能槽与毒槽不动")
	battle._tick_statuses(3, 2)
	assert_eq([int(battle.balls[3].statuses[6].remaining),
		int(battle.balls[3].statuses[14].remaining),
		int(battle.balls[3].statuses[27].remaining)], [1, 2, 3],
		"技能后再 tick 通用槽与技能槽")
	battle._tick_statuses(3, 2)
	assert_false(battle.balls[3].statuses.has(6), "槽 id 到 1 再被 tick 就清掉")

## 混乱（槽 1）：原生 Battle_Menu_Auto 只取 1（普攻）或 3（防御），不会选技能。
func test_confusion_limits_auto_action_to_attack_or_guard() -> void:
	var always_last = Battle.new(_battle_enemies(), _battle_party(),
		func(limit: int) -> int: return limit - 1)
	always_last.actor = 3
	always_last.balls[3].statuses[StatusEffect.Code.CONFUSION] = {"stacks": 1, "remaining": 3}
	assert_eq(always_last.auto_action().action, "guard", "掷中时只防御")
	var always_first = Battle.new(_battle_enemies(), _battle_party(),
		func(_limit: int) -> int: return 0)
	always_first.actor = 3
	always_first.balls[3].statuses[StatusEffect.Code.CONFUSION] = {"stacks": 1, "remaining": 3}
	assert_eq(always_first.auto_action().action, "attack", "没掷中时只普攻")


## `Battle_Defence_mRun`：`run_counter > 20` 才切 POSITION，所以防御指令是 21 帧的 DEFENCE 状态；
## 槽在 `Battle_Defence_init` 就写好，所以第 0 步就带新的状态表（图标从第一帧开始画）。
func test_guard_holds_the_defence_state_and_reveals_its_slot_at_once() -> void:
	var battle = Battle.new(_battle_enemies(), _battle_party(), func(_limit: int) -> int: return 0)
	battle.actor = 3
	var guard: Dictionary = battle.act("guard", 0)
	assert_true(bool(guard.get("ok", false)), str(guard.get("error", "")))
	assert_eq(guard.steps.size(), Battle.DEFENCE_FRAMES,
		"防御要占满 DEFENCE 的 21 帧，不能一帧就滑回")
	assert_true(guard.steps[0].get("statuses", {}).has(StatusEffect.Code.DEFENCE)
		and not guard.steps[1].has("statuses"),
		"防御槽在状态入场时写好，图标从第 0 步就在")
	var deferred := Battle.new(_battle_enemies(), _battle_party(),
		func(_limit: int) -> int: return 0)
	deferred.actor = 3
	var pending: Dictionary = deferred.act("guard", 0, {}, {}, true)
	assert_true(pending.ok and pending.steps[0].has("sounds"),
		"延迟防御步骤提供音效字段")
	assert_true(deferred.resolve_action_step(pending.steps[0]).is_empty(),
		"延迟防御步骤可安全通过命中结算")
	deferred.finish_deferred_action()


func test_divine_blessing_heals_each_turn_without_poison() -> void:
	var battle := Battle.new(_battle_enemies(), _battle_party())
	var holder: Dictionary = battle.balls[3]
	holder.max_hp = 200
	holder.hp = 85
	holder.passives[Battle.POISON_HEAL_PASSIVE] = 5
	for expected_hp in [95, 105]:
		var result := battle.settle_poison(3)
		assert_eq([holder.hp, result.passive_healed, result.damage], [expected_hp, true, 0],
			"神之祝福在未中毒的每个自身回合也应恢复最大 HP 的 5%")


## Param_dmgPOISON:18–124，三个槽各自截断、消耗，最后合计扣血。
func test_native_poison_tiers() -> void:
	for sample in [[27, 50, 30, 10], [28, 60, 40, 20], [29, 70, 40, 20]]:
		var battle := Battle.new(_battle_enemies(), _battle_party())
		var ball: Dictionary = battle.balls[0]
		ball.hp = 500
		ball.statuses[sample[0]] = {"value": 100, "stacks": 1, "remaining": 3}
		for step in range(1, 4):
			assert_eq(battle.settle_poison(0).damage, sample[step])
			assert_eq(ball.statuses.get(sample[0], {}).get("remaining", 0), 3 - step)
		assert_true(ball.statuses.is_empty())
		ball.statuses[sample[0]] = {"value": 100, "stacks": 1, "remaining": -3}
		assert_eq(battle.settle_poison(0).damage, sample[1])
		assert_eq(ball.statuses[sample[0]].remaining, -2)


func test_native_poison_accumulation() -> void:
	var battle := Battle.new(_battle_enemies(), _battle_party())
	var ball: Dictionary = battle.balls[0]
	ball.hp = 100
	for code in [27, 28, 29]:
		ball.statuses[code] = {"value": 19, "stacks": 1, "remaining": 1}
	assert_eq(battle.settle_poison(0).damage, 7)
	assert_eq(ball.hp, 93)
	assert_true(ball.statuses.is_empty())
	ball.statuses[27] = {"value": 19, "stacks": 2, "remaining": 1}
	assert_eq(battle.settle_poison(0).damage, 3)
	assert_eq(ball.hp, 90)
	assert_true(ball.statuses.is_empty())
	assert_eq(battle.settle_poison(0).damage, 0)
	battle.balls[0] = {}
	assert_eq(battle.settle_poison(0).damage, 0)


func test_native_lethal_poison_only_penalizes_first_death() -> void:
	var battle := Battle.new(_battle_enemies(), _battle_party())
	var ball: Dictionary = battle.balls[3]
	ball.hp = 10
	ball.feel = 100
	for base in [100, 10]:
		ball.statuses[27] = {"value": base, "stacks": 1, "remaining": 1}
		assert_eq(battle.settle_poison(3).damage, base / 10)
		assert_eq(ball.hp, 0)
		assert_eq(ball.feel, 80)


func test_flee_counts_fallen_party_member_but_not_vacant_slot() -> void:
	for present in [true, false]:
		var party := _battle_party()
		party[0].passives[63] = 0
		party[1].passives[63] = 50
		party[1].hp = 0
		if not present:
			party[1] = {}
		party[2] = {}
		var battle := Battle.new(_battle_enemies(), party, func(limit: int) -> int: return 70 % limit)
		battle.actor = 3
		battle.allow_flee = true
		battle.hero_level = 41
		var events := []
		battle.passive_activated.connect(func(owner: int, effect: int): events.append([owner, effect]))
		var outcome := battle.flee()
		assert_eq([outcome.escaped, events], [present, [[4, 63]] if present else []],
			"同级基础逃亡率 50%，倒下但仍在队的成员额外提供 50%")


## Param_atkIsRUNAWAY:13–56，比较敌方最高等级，逐只累计逃跑被动。
func test_native_flee_thresholds() -> void:
	for sample in [[4, 70], [-3, 50], [3, 50], [-7, 30], [-4, 30], [-8, 10], [0, 75]]:
		for roll in [sample[1] - 1, sample[1]]:
			var random := func(limit: int) -> int: return roll % limit
			var battle := Battle.new([_ball(93, 1), _ball(99, 20), _ball(13, 2)], _battle_party(), random)
			battle.actor = 3
			battle.allow_flee = true
			battle.hero_level = 20 + sample[0]
			var events := []
			battle.passive_activated.connect(func(owner: int, effect: int): events.append([owner, effect]))
			for i in [3, 4, 5]:
				battle.balls[i].passives[63] = 0
			if sample[0] == 0:
				battle.balls[3].passives[63] = 10
				battle.balls[4].passives[63] = 15
			var outcome := battle.flee()
			assert_eq(outcome.escaped, roll < sample[1])
			assert_eq(battle.result == "escaped", roll < sample[1])
			if sample[0] == 0:
				assert_eq(events, [[3, 63], [4, 63]])


## Battle_Capture_Action_IsCapture:33–128。先判定能力，再取整到百分比，最终严格小于千分阈值。
func test_native_capture_ability_breakpoints() -> void:
	for ability in [0, 1, 30, 31]:
		for roll in [9, 10, 19, 20]:
			var rating := Battle.capture_rating({"grade": 2, "attribute": 0}, {}, roll, ability, 1, 1)
			var expected := 20
			if ability == 31 and roll < 20:
				expected = 24
			elif roll < 10:
				expected = 23
			assert_eq(rating, expected)


func test_native_capture_grade_and_level() -> void:
	for grade in 6:
		_check_capture_threshold([600, 500, 200, 0, -230, -250][grade], grade)
	for sample in [[39, 200], [40, 210], [79, 210], [80, 220]]:
		_check_capture_threshold(sample[1], 2, sample[0])


func test_native_capture_attributes_and_health() -> void:
	for sample in [[91, 200], [90, 230], [81, 230], [80, 260], [10, 470], [1, 470]]:
		_check_capture_threshold(sample[1], 2, 1, sample[0])
	_check_capture_threshold(340, 2, 1, 90, 5, 1)
	_check_capture_threshold(230, 2, 1, 90, 5, 2)
	_check_capture_threshold(220, 2, 1, 100, 5, 0, false, 0, [210])
	_check_capture_threshold(200, 2, 1, 100, 5, 0, false, 1, [210])


func test_native_capture_special_ball_before_awakening() -> void:
	_check_capture_threshold(440, 2, 1, 100, 7, 6)
	_check_capture_threshold(560, 2, 1, 100, 7, 7)
	_check_capture_threshold(50, 2, 1, 100, 7, 6, true)


func _check_capture_threshold(threshold: int, grade: int, level := 1, hp := 100,
		kind := 5, index := 0, awakened := false, preferred := 1, rolls := []) -> void:
	if rolls.is_empty():
		rolls = [threshold - 1, threshold] if threshold > 0 else [0]
	for roll in rolls:
		var random := func(limit: int) -> int: return roll if limit == 1000 else limit - 1
		var battle := Battle.new(_battle_enemies(), _battle_party(), random)
		battle.actor = 3
		battle.allow_flee = true
		battle.hero_level = 41
		battle.standard_level = level
		battle.allow_awakened_capture = awakened
		battle.preferred_mastery = preferred
		var target: Dictionary = battle.balls[0]
		target.grade = grade
		target.attribute = 0
		target.hp = hp
		target.max_hp = 100
		target.feel_state = 3 if awakened else 0
		var stock := [2]
		var consume := func(id: int, count: int) -> bool:
			stock[0] -= count
			return id == kind * 1000 + index
		var result := battle.capture({"id": kind * 1000 + index, "type": kind, "index": index}, 0, consume)
		assert_eq(result.rating * 10, threshold)
		assert_eq(result.caught, roll < threshold)
		assert_eq(stock[0], 1)


## Battle_Target_Next:8–10 与 Battle_Menu_Auto:8–76。
func test_native_guard_delay() -> void:
	var battle := Battle.new(_battle_enemies(), _battle_party())
	battle.actor = 3
	battle.balls[3].speed = 250
	var action := battle.act("guard", 0, {}, {}, true)
	assert_true(action.ok)
	assert_true(action.steps[0].statuses.has(StatusEffect.Code.DEFENCE))
	assert_eq(battle.balls[3].speed, 50)


func test_native_removed_actor_waits() -> void:
	var battle := Battle.new(_battle_enemies(), _battle_party())
	battle.actor = 1
	battle.balls[1] = {}
	assert_true(battle.auto_action().is_empty())


func test_native_enemy_choice_precedence() -> void:
	for roll in [0, 1]:
		var battle := Battle.new(_battle_enemies(), _battle_party(),
			func(limit: int) -> int: return roll % limit)
		battle.actor = 0
		var ball: Dictionary = battle.balls[0]
		ball.sp = 10
		ball.ai_target_group = 0
		assert_eq(battle.auto_action().action, ["attack", "skill"][roll])
		ball.ai_target_group = 1
		assert_eq(battle.auto_action().action, "attack")
		ball.ai_target_group = 0
		ball.sp = 0
		assert_eq(battle.auto_action().action, "attack")
		ball.sp = 10
		ball.statuses[StatusEffect.Code.SEAL] = {"remaining": 3}
		assert_eq(battle.auto_action().action, "attack")
		ball.statuses.clear()
		ball.statuses[StatusEffect.Code.CONFUSION] = {"remaining": 3}
		assert_eq(battle.auto_action().action, ["attack", "guard"][roll])
		ball.statuses[StatusEffect.Code.CHARM] = {"remaining": 3}
		assert_eq(battle.auto_action().action, ["attack", "skill"][roll])


func test_native_forced_party_attack() -> void:
	var battle := Battle.new(_battle_enemies(), _battle_party(), func(limit: int) -> int: return limit - 1)
	for slot in [3, 4, 5]:
		battle.actor = slot
		battle.balls[slot].sp = 10
		assert_eq(battle.auto_action(true).action, "attack")
		battle.balls[slot].priority = 100
		battle.balls[slot].designated_target = 1
		assert_true(battle.forced_auto())
		assert_eq(battle.auto_action(true).action, "attack")


func test_opening_priority_ignores_vacant_slots_on_both_sides() -> void:
	# 目标只有一只时，原版按参战人数取余。按固定三槽取余会选中空位。
	for owner in [0, 3]:
		var enemy: Dictionary = _battle_enemies()[0]
		var ally: Dictionary = _battle_party()[0]
		var holder := enemy if owner == 0 else ally
		var opponent := ally if owner == 0 else enemy
		holder.speed = 100
		holder.passives[Battle.PRIORITY_PASSIVE] = 70
		opponent.speed = 1000
		opponent.passives[Battle.PRIORITY_PASSIVE] = 0
		var battle := Battle.new([enemy, {}, {}], [ally, {}, {}],
			func(limit: int) -> int: return 2 % limit)
		assert_eq([battle.opening_passive_owner, battle.actor, holder.designated_target],
			[owner, owner, 3 - owner], "先发制人命中时应锁定对方唯一参战者并抢先行动")


func test_native_opening_probability() -> void:
	for roll in [29, 30]:
		var enemies := _battle_enemies()
		var party := _battle_party()
		for ball in enemies + party:
			ball.passives[59] = 0
		party[1].passives[59] = 30
		var battle := Battle.new(enemies, party, func(limit: int) -> int: return roll % limit)
		assert_eq(battle.balls[4].priority, 100 if roll == 29 else 0)
		if roll == 29:
			assert_true(battle.balls[4].designated_target in [0, 1, 2])


## Param_passiveSet:11–65 逐槽赋值。零级槽跳过，后置的有效槽覆盖相同效果。
func test_native_passive_level_per_slot() -> void:
	var data := Fixtures.battle_catalog()
	data.passives.append(Fixtures.passive({"id": 8, "effect": 2, "base": 7, "increment": 3}))
	for slot in 6:
		for level in [0, 1, 3]:
			var slots := [[0, 0], [0, 0], [0, 0], [0, 0], [0, 0], [0, 0]]
			slots[slot] = [8, level]
			var ball := Battle.make_ball(data, [49, 10, -1, 0, 0, 0, 0, 0, -1, -1], 0, slots)
			assert_eq(ball.passives[2], {0: 0, 1: 7, 3: 13}[level])


func test_native_passive_duplicate_effect() -> void:
	var data := Fixtures.battle_catalog()
	data.passives.append(Fixtures.passive({"id": 8, "effect": 2, "base": 7, "increment": 3}))
	for level in [1, 0]:
		var slots := [[8, 3], [0, 0], [0, 0], [0, 0], [0, 0], [8, level]]
		var ball := Battle.make_ball(data, [49, 10, -1, 0, 0, 0, 0, 0, -1, -1], 0, slots)
		assert_eq(ball.passives[2], 7 if level == 1 else 13)


func test_native_effective_stats_with_nickname() -> void:
	for index in 4:
		var ball := _ball(49, 10)
		ball.stats[index] = 101
		ball.nickname = index + 1
		ball.percentages[index] = index % 2
		assert_eq(Battle.effective_stat(ball, index), 106 if index % 2 == 0 else 108)


func test_native_defeat_full_revival() -> void:
	var battle := Battle.new(_battle_enemies(), _battle_party())
	for ball in battle.balls.slice(3):
		ball.max_hp = 100
		ball.max_sp = 100
		ball.stats[5] = 100
		ball.hp = 0
		ball.sp = 1
		ball.speed = 1
		ball.ai_target_group = 1
	battle.select_actor()
	assert_eq(battle.result, "lost")
	battle.revive()
	assert_null(battle.result)
	for ball in battle.balls.slice(3):
		assert_eq([ball.hp, ball.sp, ball.speed, ball.ai_target_group], [100, 100, 100, 0])


## Battle_Capture_Action_mRun:100–129。判断失败后按品级和该目标累计失败次数再判逃走。
func test_native_capture_failure_escape() -> void:
	for sample in [[29, true], [30, false]]:
		var battle := Battle.new(_battle_enemies(), _battle_party(),
			func(limit: int) -> int: return sample[0] if limit == 100 else limit - 1)
		battle.allow_flee = true
		battle.hero_level = 41
		battle.balls[0].grade = 5
		battle.actor = 3
		var answer := battle.capture({"id": 5000, "type": 5, "index": 0}, 0,
			func(_id: int, _amount: int) -> bool: return true)
		assert_false(answer.caught)
		assert_eq(battle.balls[0].is_empty(), sample[1])
		assert_false(battle.is_captured(0))
		assert_eq(battle.settlement_enemy(0).species, 93)
		if not sample[1]:
			assert_eq(battle.balls[0].get("capture_failures", 0), 1)


func test_native_capture_failure_saturation() -> void:
	var battle := Battle.new(_battle_enemies(), _battle_party(), func(limit: int) -> int: return limit - 1)
	battle.allow_flee = true
	battle.hero_level = 41
	battle.balls[0].grade = 5
	for attempt in [1, 2, 3]:
		battle.actor = 3
		var answer := battle.capture({"id": 5000, "type": 5, "index": 0}, 0,
			func(_id: int, _amount: int) -> bool: return true)
		assert_false(answer.caught)
		assert_eq(battle.balls[0].is_empty(), attempt == 3)
		assert_false(battle.is_captured(0))


func test_native_ally_skill_skips_accuracy_roll() -> void:
	var rolls := []
	var battle := Battle.new(_battle_enemies(), _battle_party(), func(limit: int) -> int:
		if limit == 1000:
			rolls.append(999)
		return limit - 1)
	battle.actor = 3
	battle.balls[3].species = 32
	battle.balls[3].level = 10
	battle.balls[4].level = 40
	var response := battle.act("skill", 4, {32: {AniAction.Clip.SKILL: 20}})
	assert_true(response.ok)
	assert_true(battle.balls[4].statuses.has(12))
	assert_true(rolls.is_empty())
