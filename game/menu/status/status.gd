extends Control
const SaveData = preload("res://game/save/save_data/save_data.gd")
## 状态页：顶部页签下的人物/怪物切换与能力分配入口。

const MonsterAttribute = preload("res://game/monsters/monster_attribute/monster_attribute.gd")
const StatusPortrait = preload("res://game/menu/status/status_portrait/status_portrait.gd")

## 六格流派进度条的几何：`Menu_Hero_Draw1` 逐格调 `Menu_Attr_Draw`，
## 每格传 `w = 99`（`a3`）与行高 13（`a4`）。内轨从 `x + 18` 起、宽 `w − 44`，
## 那 44 = 左内缩 18 + 图标前 5 空隙 + 右侧图标从行右缘起算的 21（`x + w − 21`）。
const GROWTH_ROW_WIDTH := 99
const GROWTH_TRACK_INSET := 44
const GROWTH_TRACK_WIDTH := GROWTH_ROW_WIDTH - GROWTH_TRACK_INSET

var host: Control

func _ready() -> void:
	hide()
	host = get_parent()
	for index in range(4):
		var tab: Button = $Tabs.get_child(index)
		tab.pressed.connect(func(): host._select_status_page(index))
	for index in range(3):
		var card: Button = $Cards.get_child(index)
		card.pressed.connect(func(): host._stage_status_attribute(index))

func handle_key(key: String) -> bool:
	if host.status_confirmation_open:
		return _handle_confirmation_key(key)
	if key in ["0", "Digit0"] and host.status_navigation_open and host.selected_status_page > 0:
		$Monster.toggle_equipment()
		return true
	if key in ["Escape", "Backspace"]:
		if host.status_allocation_open:
			# 原生层 0 的 CLR：有待分配点就开确认窗，否则直接退回本行。
			if host.pending_status_allocation.any(func(value: int) -> bool: return value > 0):
				host._open_status_confirmation()
			else:
				host.status_allocation_open = false
				host.pending_status_allocation.assign([0, 0, 0])
				host.notice = ""
		elif host.status_skill_open:
			host.status_skill_open = false
			host.notice = ""
		elif host.status_navigation_open:
			host.status_navigation_open = false
			host.notice = ""
		else:
			return false
		host._render_content()
		return true
	if key in ["Enter", "Space"]:
		if host.status_skill_open:
			return true
		elif host.status_allocation_open:
			host._stage_status_allocation()
		elif host.status_navigation_open:
			_enter_details()
			host._render_content()
		else:
			host.status_navigation_open = true
			host.selected_status_skill = 0
			host.notice = ""
			host._render_content()
		return true
	if key in ["ArrowLeft", "ArrowRight"]:
		var direction := 1
		if key == "ArrowLeft":
			direction = -1
		if host.status_skill_open:
			host.selected_status_skill = posmod(host.selected_status_skill + direction, 6)
		elif host.status_allocation_open:
			host.selected_status_attribute = posmod(host.selected_status_attribute + direction, 3)
		elif host.status_navigation_open:
			host.selected_status_page = posmod(host.selected_status_page + direction, host._status_page_count())
			host.selected_status_skill = 0
			host.notice = ""
		else:
			return false
		host._render_content()
		return true
	if key in ["ArrowUp", "ArrowDown"]:
		if host.status_allocation_open:
			return true
		if host.status_skill_open:
			if key == "ArrowDown":
				return true
			host.status_skill_open = false
		elif key == "ArrowUp":
			host.status_navigation_open = false
		elif host.status_navigation_open:
			_enter_details()
		else:
			host.status_navigation_open = true
			host.selected_status_skill = 0
		host.notice = ""
		host._render_content()
		return true
	return false


func _enter_details() -> void:
	if host.selected_status_page == 0:
		host.status_allocation_open = true
		host.selected_status_attribute = 0
		host.pending_status_allocation.assign([0, 0, 0])
		host.notice = ""
	elif not host.status_equipment_open:
		host.status_skill_open = true
		host.notice = ""
	else:
		host.notice = "成员状态为只读"


func select_skill(index: int) -> void:
	host.status_navigation_open = true
	host.status_skill_open = true
	host.selected_status_skill = index
	host.notice = ""
	host._render_content()


func _render_status() -> void:
	var order: Array = host.Menu.native_party_order(host.story_runtime.progress)
	if host.selected_status_page > order.size():
		host.selected_status_page = 0
	for slot in range(4):
		var tab: Button = $Tabs.get_child(slot)
		tab.disabled = slot >= host._status_page_count() or host.status_allocation_open or host.status_confirmation_open
		var frame_index := 9
		if slot == 0:
			frame_index = 7
			if host.status_navigation_open and host.selected_status_page == 0:
				frame_index = 0
		elif slot <= order.size() and host.status_navigation_open and host.selected_status_page == slot:
			var member_index := int(order[slot - 1])
			var members: Variant = SaveData.monsters(host.story_runtime.progress)
			if members is Array and member_index >= 0 and member_index < members.size():
				frame_index = host._member_attribute_group(members[member_index])
			if frame_index < 1 or frame_index > 6:
				frame_index = 9
		elif slot <= order.size():
			frame_index = 8
		if frame_index < host._status_frames.size():
			tab.get_node("Icon").texture = host._status_frames[frame_index]
		else:
			tab.get_node("Icon").texture = null
	for node in [$Title, $CharacterName, $Monster, $Error, $MasteryIcon]:
		node.hide()
	var hero: bool = host.selected_status_page == 0
	for node in [$Cards, $Gradient, $Metric0, $Metric1, $Metric2, $Metric3,
			$Points, $GrowthFrame, $Growth]:
		node.visible = hero
	$Portrait.show()
	if host.selected_status_page == 0:
		var parameter: Variant = host.story_runtime.progress.get("parameter", {})
		if not parameter is Dictionary:
			parameter = {}
		$Title.text = host._menu_text(host.Menu.guild_title_record(host.story_runtime.progress))
		$Title.show()
		var identity: Variant = parameter.get("identity")
		if identity is int and identity >= 0 and identity < host._npc_records.size():
			var name_text: Variant = host._npc_records[identity].get("name_text")
			if name_text is String:
				$CharacterName.text = name_text
				$CharacterName.show()
		for index in range(3):
			var card: Button = $Cards.get_child(index)
			card.get_node("Label").text = host._menu_text(146 + index)
			card.disabled = host.status_confirmation_open or \
				not (host.status_navigation_open or host.status_allocation_open)
		_render_hero(parameter, order)
	else:
		var member_index = int(order[host.selected_status_page - 1])
		var members: Variant = SaveData.monsters(host.story_runtime.progress)
		var member: Variant = null
		if members is Array and member_index >= 0 and member_index < members.size():
			member = members[member_index]
		var details = host.Menu.native_member_details(host.story_runtime.progress, host.gameplay_catalog, member_index)
		if details.get("ok", false):
			$Monster.present(member, details)
			$Monster.show()
		else:
			$Error.text = "成员详情不可用：%s" % details.get("error", "未知原因")
			$Error.show()
	_sync_status_portrait()


func _render_hero(parameter: Dictionary, order: Array) -> void:
	var development: Variant = {}
	if parameter is Dictionary:
		development = parameter.get("development", {})
	var allocated: Variant = []
	if development is Dictionary:
		allocated = development.get("allocated", [])
	for index in range(3):
		var card: Control = $Cards.get_child(index)
		var texture: Texture2D = null
		if host._status_choice_frames.size() == 2:
			var choice := 1
			if host.status_allocation_open and index == host.selected_status_attribute:
				choice = 0
			texture = host._status_choice_frames[choice]
		card.get_node("Choice").texture = texture
		var count: Variant = null
		if allocated is Array and index < allocated.size() and \
				allocated[index] is int and allocated[index] >= 0:
			var pending := 0
			if index < host.pending_status_allocation.size():
				pending = host.pending_status_allocation[index]
			if pending >= 0:
				count = allocated[index] + pending
		_present_number(card.get_node("Number"), count)
	for index in range(4):
		var metric: Control = get_node("Metric%d" % index)
		if index < host._status_indicator_frames.size():
			metric.get_node("Icon").texture = host._status_indicator_frames[index]
		else:
			metric.get_node("Icon").texture = null
		var value: Variant = null
		if index == 0:
			value = parameter.get("level")
		elif index == 1:
			value = host.Menu.guild_code(host.story_runtime.progress)
		var denominator := -1
		# 原生 Menu_Hero_Draw1 第一行右侧为 PARTY 已用/上限（Ball_stdGetPartys / Ball_guildPartys）。
		if index == 2:
			var limit: Variant = host.Menu.party_point_limit(host.story_runtime.progress)
			if limit is int:
				value = host.Menu.party_points(host.story_runtime.progress, host.gameplay_catalog, order)
				denominator = limit
		elif index == 3 and development is Dictionary:
			var level: Variant = parameter.get("level")
			if level is int and level > 0:
				value = development.get("experience")
				denominator = 65 * level * level
		_present_number(metric.get_node("Number"), value, denominator)
		metric.get_node("Unknown").visible = not metric.get_node("Number").visible
	if host._status_indicator_frames.size() > 5:
		$Points/Icon.texture = host._status_indicator_frames[5]
	else:
		$Points/Icon.texture = null
	# 原生 `Menu_battleDrawIcon0(destination_x + 3, y + 72, preferred_mastery_index, BOTTOM_LEFT)`：
	# 立绘框左下角画 13×13 的流派图标（BOTTOM_LEFT 锚点 → 图标顶边 = y + 59）。
	var mastery := int(parameter.get("preferredMastery", -1))
	$MasteryIcon.visible = mastery >= 0 and mastery < host._status_attribute_frames.size()
	if $MasteryIcon.visible:
		$MasteryIcon.texture = host._status_attribute_frames[mastery]
	var remaining_points: Variant = null
	if development is Dictionary and development.get("points") is int:
		var spent := 0
		for pending: int in host.pending_status_allocation:
			spent += pending
		remaining_points = int(development["points"]) - spent
	# 原生 `Menu_Hero_Draw1` 的余点行：`ability_points − 待分配点总数`，加点后立刻减。
	_present_number($Points/Number, remaining_points)
	var growth: Variant = []
	var mastery_experience: Variant = []
	if development is Dictionary:
		growth = development.get("growth", [])
		mastery_experience = development.get("masteryExperience", [])
	var preferred_mastery: int = int(parameter.get("preferredMastery", -1))
	for index in range(6):
		var row: Control = $Growth.get_child(index)
		var attribute: Texture2D = null
		if index < host._status_attribute_frames.size():
			attribute = host._status_attribute_frames[index]
		row.set_attribute(attribute)
		row.set_marker(host._status_growth_icon)
		# 右侧数字是 `mastery_progress[i].level`（`Menu_Attr_Draw` 取 `*(u8*)(a6 + 8)`）。
		var level: Variant = null
		if growth is Array and index < growth.size():
			level = growth[index]
		row.present_number(host._assets, level)
		var experience: Variant = null
		if mastery_experience is Array and index < mastery_experience.size():
			experience = mastery_experience[index]
		_present_growth_fill(row, level, experience, preferred_mastery, index)


## 确认窗开着时按键归窗：左右只移光标（原生按光标分配触控键），OK 才落键，CLR 等价「否」。
func _handle_confirmation_key(key: String) -> bool:
	var confirmation: Control = host._pages.status_confirmation
	if confirmation.is_transitioning():
		return true
	match key:
		"ArrowLeft":
			confirmation.move_selection(-1)
		"ArrowRight":
			confirmation.move_selection(1)
		"Enter", "Space":
			confirmation.accept()
		"Escape", "Backspace":
			host._cancel_status_confirmation()
		_:
			return false
	return true


## 进度条填充宽：`Menu_Attr_Draw` 的
## `point_remainder × (w − 44) / next_level_threshold`（整数截断）；阈值 ≤ 0 时不画，
## 对应原生的 `if (*(int *)(a6 + 4) > 0)`。余数与阈值分别对应
## `development.masteryExperience[i]` 与 `Param_expINIT` 的系数 × 等级²。
func _present_growth_fill(row: Control, level: Variant, experience: Variant,
		preferred_mastery: int, index: int) -> void:
	var filled := 0
	if level is int and experience is int and experience >= 0:
		var threshold := MonsterAttribute.threshold(preferred_mastery, index, level)
		if threshold > 0:
			filled = experience * GROWTH_TRACK_WIDTH / threshold
	row.set_fill(filled)


func _present_number(number: Control, value: Variant, denominator: int = -1) -> void:
	number.visible = value is int and value >= 0 and str(value).length() <= 20
	if not number.visible:
		return
	if not number.configure(host._assets):
		push_error("Native status number texture is unavailable.")
		number.hide()
		return
	if denominator >= 0:
		number.present("%d/%d" % [value, denominator])
	else:
		number.present(str(value))
	for glyph: Control in number.get_node("Glyphs").get_children():
		glyph.mouse_filter = Control.MOUSE_FILTER_IGNORE


func _status_portrait_request() -> Dictionary:
	if host.selected_status_page == 0:
		return {"key": "hero", "layers": [
			{"path": "obj/ui_eff", "action": 1, "frame": 0, "direction": 0},
			{"path": "face/fc00", "action": 0, "direction": 1}]}
	var order: Array = host.Menu.native_party_order(host.story_runtime.progress)
	var member_slot: int = host.selected_status_page - 1
	if member_slot < 0 or member_slot >= order.size():
		return {}
	return StatusPortrait.member_request(host, int(order[member_slot]))


func _sync_status_portrait() -> void:
	$Portrait.present_request(host, _status_portrait_request())



