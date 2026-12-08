extends "res://game/menu/party/party_presentation_host.gd"
## 战斗情报只适配战斗快照；标题、技能、装备、立绘与输入均交给共用详细情报窗口。
## 派生属性使用当前战斗球，不能用菜单重建的初始数值覆盖战斗中的变化。

signal closed

const MemberState = preload("res://game/monsters/battle_member_state/battle_member_state.gd")

@onready var detail: Control = $Detail

var _details: Dictionary


func open_monster(ball: Dictionary, presentation: RefCounted) -> bool:
	if not configure_presentation(presentation.assets):
		push_error("战斗详细情报资源不可用")
		return false
	var shown := MemberState.snapshot(ball)
	var arguments: Array = shown.native_arguments
	var member: Dictionary = {}
	if ball.has(MemberState.RECORD_KEY):
		member = ball[MemberState.RECORD_KEY].duplicate(true)
	member.merge({
		"nativeArguments": [arguments[0], shown.level, arguments[5], arguments[8], arguments[2]],
		"nickname": shown.nickname, "brainCurrent": shown.brain_current,
		"brainLimit": shown.brain_limit, "feel": shown.feel, "food": shown.food,
		"hp": shown.hp, "sp": shown.sp, "passiveSlots": shown.passive_slots,
	}, true)
	story_progress = {"monsters": [member], "monsterCapacity": 1, "partyOrder": []}
	_details = Menu.native_member_details(story_progress, gameplay_catalog, 0)
	_details["ball"] = shown
	selected_party_member_index = 0
	selected_party_detail_skill = 0
	party_equipment_display_open = false
	party_details_open = true
	show()
	detail.show()
	_render_content()
	detail.window.open_window()
	return true


func handle_key(key: String) -> void:
	detail.handle_key(key)


func _render_content() -> void:
	if party_details_open:
		detail.present(story_progress.monsters[0], _details)


func _on_closed() -> void:
	hide()
	closed.emit()

