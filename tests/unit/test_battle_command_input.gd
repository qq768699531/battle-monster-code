extends "res://tests/unit/gut_case.gd"

## 战斗页的操作权归属：手操选招只属于「玩家怪 + AUTO 关」这一手，敌方回合与 AUTO 期间的
## 轮盘只是演出（原生 `Battle_Menu_Auto` 对 0–2 号对象恒 `return 1`）。
## 另外，各窗框借用的整屏布局载体必须是 IGNORE：窗层在树里排在触控面板之后，铺满整屏的
## Control 会把盖在下层的 OK／CLR／方向盘点击全吃掉（道具窗「点不到 OK 和 CLR」就是这条）。

const Battle = preload("res://game/battle/combat/battle.gd")
const Fixtures = preload("res://tests/unit/gameplay_fixtures.gd")
const BattleView = preload("res://game/battle/presentation/battle_view/battle_view.gd")

## 战斗窗框的整屏布局载体（窗口内容区里铺满 400×240 的那个 Body）。
const CARRIERS := {
	"res://game/menu/party/party_equipment/party_equipment.tscn": "Body",
	"res://game/menu/party/party_detail/party_detail.tscn": "Body",
	"res://game/battle/presentation/result/result.tscn": "Body",
	"res://game/battle/presentation/sys_menu/sys_menu.tscn": "Body",
}

var CATALOG: GameplayData = Fixtures.battle_catalog()


func test_window_carriers_do_not_eat_panel_taps() -> void:
	# 只看场景文本里的属性，不例化：这四扇窗框加起来加载要几百毫秒，超出单项预算。
	for path: String in CARRIERS:
		var text := FileAccess.get_file_as_string(path)
		var at := text.find("[node name=\"Body\" type=\"Control\" parent=\".\"]")
		assert_gt(at, 0, "%s 里找不到整屏布局载体 Body" % path)
		var block := text.substr(at, text.find("\n[", at + 1) - at)
		assert_true(block.contains("mouse_filter = 2"),
			"%s 的布局载体不该吃触控面板的点击" % path)


func _ball(species: int) -> Dictionary:
	return Battle.make_ball(CATALOG, [species, 50, -1, 0, 0, 0, 0, 0, 64, -1], 0)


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
