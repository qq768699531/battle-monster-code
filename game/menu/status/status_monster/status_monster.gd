extends Control
## 怪物面板（状态页／队伍页／队伍详情页共用）。
##
## 布局变体：`party_monster.tscn`、`party_detail_monster.tscn` 是本场景的紧凑布局副本（技能格换成
## `status_skill_compact.tscn`），三份共用本脚本；字段逻辑只改这里，布局差异改各自的场景。
## 怪物资料页：数值、技能与装备显示切换。

const Battle = preload("res://game/battle/combat/battle.gd")
const TextLayout = preload("res://engine/ui/native_text_layout/native_text_layout.gd")
const Settlement = preload("res://game/battle/combat/battle_settlement/battle_settlement.gd")
const PartyPresentation = preload("res://game/menu/party/party_presentation.gd")
const SkillSlot = preload("res://game/menu/status/status_skill/status_skill.gd")
const RewardGrant = preload("res://game/rewards/reward_grant/reward_grant.gd")

## 记录缺失这四项时的占位：原生直接画记录里的字节，本工程取不到就不伪造数值。
const BRAIN_UNKNOWN := "--/--"
const EXPERIENCE_UNKNOWN := "--/--"
const FEEL_UNKNOWN := "--/%d" % ItemEffect.FEEL_MAX

@export var rarity_frames: Array[Texture2D] = []
@export var attribute_frames: Array[Texture2D] = []
@export var equipment_icons: Array[Texture2D] = []
@export var party_view := false
@export var detail_view := false
@export var controller_path := NodePath("..")

@onready var nickname_label: Control = $Nickname
@onready var name_label: Control = $Name
@onready var attribute_icon: TextureRect = $Vitals/Attribute
@onready var toggle: Button = $Toggle
@onready var _equip_toggle: TextureRect = $Toggle/Equip
@onready var _passive_toggle: TextureRect = $Toggle/Passive
@onready var _equipment_name_color: Color = $Equipment/Name.color
@onready var _controller: Control = get_node(controller_path)

var _toggle_requested_visible := true
var _toggle_mounted := false


func _ready() -> void:
	toggle.pressed.connect(toggle_equipment)
	for index in range(6):
		var slot: Button = $Skills/Slots.get_child(index)
		if party_view and not detail_view:
			slot.mouse_filter = Control.MOUSE_FILTER_IGNORE
		else:
			slot.mouse_filter = Control.MOUSE_FILTER_STOP
		if not party_view or detail_view:
			slot.pressed.connect(func(): _controller.select_skill(index))


func toggle_equipment() -> void:
	if detail_view:
		_controller.toggle_equipment()
		return
	var host: Control = _controller.host
	if party_view and (not host.party_navigation_open or host.party_actions_open \
			or host.party_discard_open):
		return
	if not party_view and not host.status_navigation_open:
		return
	if party_view:
		host.party_equipment_display_open = not host.party_equipment_display_open
	else:
		host.status_equipment_open = not host.status_equipment_open
		if host.status_equipment_open:
			host.status_skill_open = false
	host._render_content()


func mount_toggle(window: Control) -> void:
	_toggle_requested_visible = toggle.visible
	_toggle_mounted = true
	window.set_footer_content(toggle)
	visibility_changed.connect(_sync_toggle_visibility)
	_sync_toggle_visibility()


func set_toggle_visible(value: bool) -> void:
	_toggle_requested_visible = value
	_sync_toggle_visibility()


func _sync_toggle_visibility() -> void:
	toggle.visible = _toggle_requested_visible
	if _toggle_mounted:
		toggle.visible = _toggle_requested_visible and is_visible_in_tree()


func toggle_rect(origin: Vector2i) -> Rect2i:
	if not is_node_ready():
		return Rect2i(origin + Vector2i(position + $Toggle.position), Vector2i($Toggle.size))
	var local_position: Vector2 = get_global_transform().affine_inverse() * toggle.global_position
	return Rect2i(origin + Vector2i(position + local_position), Vector2i(toggle.size))


func present(member: Dictionary, details: Dictionary) -> void:
	var host: Control = _controller.host
	var args: Array = member.nativeArguments
	var species: MonsterDefinition = host._party_species_record(int(args[0]))
	var rarity: Variant = null
	if species != null:
		rarity = species.attribute_entry
	var equipment: Variant = details.get("equipment")
	var equipment_open: bool
	if party_view:
		equipment_open = host.party_equipment_display_open
	else:
		equipment_open = host.status_equipment_open
	var skill_selected: bool
	var selected_skill: int
	if detail_view:
		skill_selected = host.party_details_open and not equipment_open
		selected_skill = host.selected_party_detail_skill
	else:
		skill_selected = not party_view and host.status_navigation_open and \
			host.status_skill_open and not equipment_open
		selected_skill = host.selected_status_skill
	var nickname: Variant = member.get("nickname")
	var slots: Array[int] = []
	var skills: Array[Dictionary] = []
	var passive_slots: Array = Battle.member_passive_slots(member)
	for index in 6:
		var entry: Array = passive_slots[index]
		var skill: Dictionary = {}
		var state := SkillSlot.State.UNKNOWN
		if args[2] in [0, 1]:
			if index < 2 or args[2] == 1:
				state = SkillSlot.State.EMPTY
			else:
				state = SkillSlot.State.LOCKED
		if int(entry[1]) <= 0:
			slots.append(state)
			skills.append(skill)
			continue
		var book: ItemDefinition = host.gameplay_catalog.item(
			ItemKind.id_of(ItemKind.Kind.SKILL_BOOK, int(entry[0])))
		if book == null:
			push_error("被动技能 %d 缺少技能书记录" % int(entry[0]))
			state = SkillSlot.State.UNKNOWN
		elif book.grade_index not in range(RewardGrant.ITEM_GRADE_COLORS.size()):
			push_error("被动技能 %d 的品级无效" % int(entry[0]))
			state = SkillSlot.State.UNKNOWN
		else:
			state = SkillSlot.State.LEARNED
			var icon_texture: Texture2D = host._assets.item_icon(book.icon)
			if icon_texture == null:
				push_error("被动技能 %d 的图标不可用" % int(entry[0]))
			skill = {"icon": icon_texture, "level": int(entry[1]), "book": book}
		slots.append(state)
		skills.append(skill)
	var description := "--"
	if slots[selected_skill] != SkillSlot.State.UNKNOWN:
		var message_id := 150
		if slots[selected_skill] == SkillSlot.State.EMPTY:
			message_id = 151
		description = host._menu_text(message_id)
	if slots[selected_skill] == SkillSlot.State.LEARNED:
		var selected_book: ItemDefinition = skills[selected_skill].book
		var name_source := "common/item_basic.dat"
		if selected_book.result_name_record.begins_with("item_skill."):
			name_source = "common/item_skill.dat"
		var skill_name := AssetCatalog.text_message(name_source, selected_book.result_name_record)
		var description_source := "common/item_basic.dat"
		if selected_book.result_description_record.begins_with("item_skill."):
			description_source = "common/item_skill.dat"
		var skill_description := AssetCatalog.text_message(description_source,
			selected_book.result_description_record)
		description = "%s[%s]#C6%s" % [
			RewardGrant.ITEM_GRADE_COLORS[selected_book.grade_index], skill_name, skill_description]
	var grade: Variant = null
	var icon: int = -1
	if equipment is Dictionary:
		grade = equipment.get("grade_index")
		if not equipment.is_empty():
			icon = host._item_icon_id(int(equipment["id"]))
	var level := int(args[1])
	var species_id := int(args[0])
	var presentation := {"species": species, "awakened": Battle.record_awakened(member)}
	presentation["party_cost"] = null
	if rarity is int and rarity in range(6):
		presentation["party_cost"] = host.Menu.PARTY_COSTS[rarity]
	if nickname is int and nickname in range(1, 7):
		presentation["nickname"] = host._menu_text(471 + nickname)
	elif nickname is int and nickname == 0:
		presentation["nickname"] = ""
	else:
		presentation["nickname"] = "--"
	presentation["attribute"] = host._member_attribute_group(member)
	presentation["equipment_open"] = equipment_open
	if party_view:
		presentation["toggle_visible"] = host.party_navigation_open
	else:
		presentation["toggle_visible"] = host.status_navigation_open
	presentation["equipment_empty"] = args[3] == -1
	presentation["empty_text"] = host._menu_text(149)
	if equipment is Dictionary:
		presentation["equipment_name"] = host._native_item_name(equipment)
	else:
		presentation["equipment_name"] = "--"
	presentation["equipment_color"] = null
	if grade is int:
		presentation["equipment_color"] = host._native_grade_color(grade, false)
	presentation["equipment_icon"] = host._assets.item_icon(icon)
	presentation["slots"] = slots
	presentation["skill_selected"] = skill_selected
	presentation["selected_skill"] = selected_skill
	presentation["skills"] = skills
	presentation["skill_description"] = description
	# `Menu_detailDrawAbil1` 右侧三项与左列 FOOD 都直接取记录里的字段；
	# EXP 的上限不是记录字段，而是 `Ball_stdEXPS` 按等级重算的 `65 × 等级²`。
	presentation["metrics"] = {
		"brain_current": int(member.get("brainCurrent", Battle.BRAIN_CURRENT_INITIAL)),
		"brain_limit": int(member.get("brainLimit", Battle.BRAIN_LIMIT)),
		"experience": int(member.get("experience", 0)),
		"experience_threshold": Settlement.EXPERIENCE_PER_LEVEL * level * level,
		"food": int(member.get("food", ItemEffect.FOOD_MAX)),
		"feel": int(member.get("feel", 0)),
	}
	present_record(species_id, level, details, presentation)


func present_record(_species_id: int, level: int, details: Dictionary, presentation: Dictionary) -> void:
	$Vitals.show()
	$Skills/Arrow.show()
	$Skills/ActiveClip.show()
	var species: MonsterDefinition = presentation.species
	$Nickname.text = presentation.nickname
	if species != null:
		$Name.text = species.name_text(AssetCatalog)
	else:
		$Name.text = "--"
	var name_color := Color.WHITE
	if presentation.get("awakened", false):
		# Battle_Info_mPaint 复用 Menu_Monster_DrawDetail，详情标题的性格和名称都用 0xFFFF00。
		name_color = Color.YELLOW if detail_view else PartyPresentation.AWAKENED_NAME_COLOR
	nickname_label.color = name_color
	name_label.color = name_color
	var rarity: Variant = null
	if species != null:
		rarity = species.attribute_entry
	$Rarity.visible = rarity is int and rarity in range(rarity_frames.size())
	if $Rarity.visible:
		$Rarity.texture = rarity_frames[rarity]
	_present_metric($Level, level)
	_present_metric($Party, presentation.party_cost)
	# 原生 `Menu_detailDrawAbil1`：BRAIN 取 `brain_current/brain_limit`、EXP 取
	# `experience_current/experience_threshold`、FEEL 取 `feel_value/999`，FOOD 是单值。
	# 原生 `Menu_Abil_Draw1` 没有 `--` 分支，缺记录时画 `0`／`0/0`；
	# 正常展示统一经 present() 传入成员指标，战斗情报也使用这条链路。
	var metrics: Dictionary = presentation.get("metrics", {})
	_present_ratio($Brain, metrics.get("brain_current"), metrics.get("brain_limit"), BRAIN_UNKNOWN)
	_present_ratio($Experience, metrics.get("experience"), metrics.get("experience_threshold"),
		EXPERIENCE_UNKNOWN)
	_present_metric($Food, metrics.get("food"))
	_present_ratio($Feel, metrics.get("feel"), ItemEffect.FEEL_MAX, FEEL_UNKNOWN)
	var ball: Variant = details.get("ball")
	var values: Array = [null, null, null, null, null, null]
	if ball is Dictionary:
		for index in range(4):
			values[index] = Battle.effective_stat(ball, index)
		values[4] = ball.max_hp
		values[5] = ball.speed
	for index in range(6):
		_present_metric($Stats.get_child(index), values[index])
	var group: int = presentation.attribute
	$Vitals/Attribute.visible = group in range(1, 7)
	if $Vitals/Attribute.visible:
		$Vitals/Attribute.texture = attribute_frames[group - 1]
	var max_hp: Variant = null
	if ball is Dictionary:
		max_hp = ball.get("max_hp")
	_present_vital($Vitals/HP, details.get("hp"), max_hp, false)
	var max_sp: Variant = null
	if ball is Dictionary:
		max_sp = ball.get("max_sp")
	_present_vital($Vitals/SP, details.get("sp"), max_sp, true)
	var active := ""
	if species != null:
		active = species.skill_text(AssetCatalog)
	_present_active(active)
	_present_mode(presentation)
	var equipment_open: bool = $Equipment.visible
	$Equipment/Empty.visible = presentation.equipment_empty
	$Equipment/Empty.text = presentation.empty_text
	var equipment: Variant = details.get("equipment")
	$Equipment/Name.visible = not presentation.equipment_empty
	if equipment is Dictionary:
		$Equipment/Name.text = "[ %s ]" % presentation.equipment_name
	else:
		$Equipment/Name.text = "--"
	$Equipment/Name.color = _equipment_name_color
	$Equipment/Item.visible = equipment is Dictionary
	if equipment is Dictionary:
		var item: ItemCell = $Equipment/Item
		var grade: Variant = presentation.equipment_color
		item.set_grade(grade)
		if grade is Color:
			$Equipment/Name.color = grade
		item.icon_view.visible = presentation.equipment_icon != null
		item.icon_view.texture = presentation.equipment_icon
	for index in range(14):
		var metric: Control = $Equipment/Stats.get_child(index)
		var slots: Array = []
		if equipment is Dictionary:
			slots = equipment.get("detail_slots", [])
		var value: Variant = null
		if index < slots.size():
			value = slots[index]
		metric.visible = value is int and value != 0
		metric.get_node("Icon").texture = equipment_icons[index]
		if metric.visible:
			_present_metric(metric, value, "--", true)
	var skill_selected: bool = presentation.skill_selected and not equipment_open
	var selected_skill: int = presentation.selected_skill
	for index in range(6):
		var slot: SkillSlot = $Skills/Slots.get_child(index)
		var state: int = presentation.slots[index]
		var skill: Dictionary = presentation.skills[index]
		slot.present(state, skill_selected and selected_skill == index, detail_view,
			skill.get("icon"), int(skill.get("level", 0)))
	if skill_selected:
		$Skills/Description.present(presentation.skill_description)
	else:
		$Skills/Description.present("")


func present_empty() -> void:
	var host: Control = _controller.host
	$Nickname.text = ""
	$Name.text = ""
	$Rarity.hide()
	$Vitals.hide()
	# Native empty slots draw a cleared record; these are not recorded monster stats.
	for metric: Control in [$Level, $Party, $Food] + $Stats.get_children():
		_present_metric(metric, 0)
	_present_metric($Brain, null, "0/0")
	_present_metric($Experience, null, "0/0")
	_present_metric($Feel, null, "0/999")
	$Skills/Arrow.hide()
	$Skills/ActiveClip.hide()
	$Skills/ActiveClip.present("")
	$Skills/Description.present("")
	for slot: SkillSlot in $Skills/Slots.get_children():
		slot.present(SkillSlot.State.EMPTY, false, detail_view)
	_present_mode()
	$Equipment/Empty.show()
	$Equipment/Empty.text = host._menu_text(149)
	$Equipment/Name.hide()
	$Equipment/Item.hide()
	for metric: Control in $Equipment/Stats.get_children():
		metric.hide()


func _present_mode(presentation: Dictionary = {}) -> void:
	var equipment_open: bool
	var toggle_visible: bool
	if presentation.is_empty():
		var host: Control = _controller.host
		if party_view:
			equipment_open = host.party_equipment_display_open
			toggle_visible = host.party_navigation_open
		else:
			equipment_open = host.status_equipment_open
			toggle_visible = host.status_navigation_open
	else:
		equipment_open = presentation.equipment_open
		toggle_visible = presentation.toggle_visible
	$Skills.visible = not equipment_open
	$Equipment.visible = equipment_open
	set_toggle_visible(toggle_visible)
	_equip_toggle.visible = not equipment_open
	_passive_toggle.visible = equipment_open


func _present_metric(metric: Control, value: Variant, unknown := "--", percentage := false) -> void:
	var available: bool = value is int and (value >= 0 or percentage)
	var text := unknown
	if available:
		if percentage:
			text = "%d%%" % value
		else:
			text = str(value)
	metric.present_text(text)


## 原生 `Menu_Abil_Draw1` 里 `a6 == 1` 那条：`Menu_numDrawNumber` 的 1 号格式
## 就是 `"%d/%d"`，两个值都右对齐到格子 `x + width − 1`（`Menu_numDrawNumber2` 的
## `GRP_IMAGE_ANCHOR_MIDDLE_RIGHT`）。
func _present_ratio(metric: Control, current: Variant, maximum: Variant, unknown: String) -> void:
	var available: bool = current is int and current >= 0 and maximum is int and maximum >= 0
	var text := unknown
	if available:
		text = "%d/%d" % [current, maximum]
	metric.present_text(text)


func _present_vital(vital: Control, current: Variant, maximum: Variant, ratio: bool) -> void:
	var available: bool = current is int and current >= 0 and maximum is int and maximum > 0
	var number: Control = vital.get_node("Number")
	var current_text := "--"
	if current is int and current >= 0:
		current_text = str(current)
	var maximum_text := "--"
	if maximum is int and maximum > 0:
		maximum_text = str(maximum)
	if ratio:
		number.present("%s/%s" % [current_text, maximum_text])
	else:
		number.present(current_text)
	var track: Control = vital.get_node("Gauge/Track")
	var fill: ColorRect = track.get_node("Fill")
	fill.visible = available
	if available:
		fill.offset_right = floorf(track.size.x * clampf(float(current) / float(maximum), 0.0, 1.0))
	else:
		fill.offset_right = 0.0


func _present_active(source: String) -> void:
	var parts := source.split("/", true, 1)
	var title: String = "--"
	if not source.is_empty():
		title = "[%s]" % parts[0]
	var text := title
	if parts.size() > 1:
		text += parts[1]
	var label: Control = $Skills/ActiveClip
	var markup := "[color=#%s]%s[/color][color=#%s]%s[/color]" % [
		label.default_color.to_html(false), title, Color.WHITE.to_html(false), text.substr(title.length())]
	label.present(markup)
