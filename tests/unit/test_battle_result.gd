extends "res://tests/unit/gut_case.gd"

## 战斗结算（`Battle_Win`）的掉落列表滚动：原生 `Battle_Win_mKeyPressed` 子状态 2 用
## 上／下（−1／−2）改 `BattleData.transition_parameter_bits`，三行可视、共 `items − 3`
## 个滚动位；左右键不参与。

const ResultScene = preload("res://game/battle/presentation/result/result.tscn")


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


class FailedActionBattle extends RefCounted:
	var actor := 0
	var balls := [{}]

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
