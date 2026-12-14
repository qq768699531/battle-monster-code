extends Control
const SaveData = preload("res://game/save/save_data/save_data.gd")
## 队伍页：球列表与怪物资料。

const StatusPortrait = preload("res://game/menu/status/status_portrait/status_portrait.gd")
const DIRECTION_STEPS := {
	"ArrowLeft": -1,
	"ArrowRight": 1,
	"ArrowUp": -6,
	"ArrowDown": 6,
}

signal selected(index: int)

var host: Control

func _ready() -> void:
	host = get_parent()
	$Grid.focused.connect(func(index: int): host._select_party_slot(index))
	$Grid.activated.connect(_open_party_actions)


## 鼠标第一次点击只由 `focused` 移光标；再次点击当前格才打开动作菜单。
func _open_party_actions(index: int) -> void:
	if host.party_actions_open or host.party_equip_open or host.party_details_open \
			or host.party_discard_open or index >= host._party_display_members().size():
		return
	host._select_party_slot(index)
	if selected.get_connections().size() > 0:
		selected.emit(index)
		return
	host.party_actions_open = true
	host.selected_party_action = 0
	host.notice = ""
	host._render_content()


func slot_count() -> int:
	var count: int = host._party_display_members().size()
	var capacity: Variant = SaveData.monster_capacity(host._presentation_progress())
	if capacity is int and capacity >= 0:
		count = maxi(count, capacity)
	# 真实上限只到容量本身；补齐到整页由 `slot_grid` 画成禁用栏位。
	return maxi(1, count)


func selection_geometry() -> Dictionary:
	var grid: Control = $Grid
	var origin := Vector2i(position + grid.position)
	var cells: Array[Rect2i] = []
	for index in range(grid.columns):
		cells.append(Rect2i(origin + Vector2i(int(index * (grid.cell_size.x + grid.horizontal_gap)), 0),
			Vector2i(grid.cell_size)))
	return {"slots": cells, "toggle": $Monster.toggle_rect(Vector2i(position))}


func _move_selection(direction: int) -> void:
	$Grid.move_step(direction)


func handle_key(key: String) -> bool:
	if host.item_target_open:
		return _handle_item_target_key(key)
	if host.party_discard_open:
		return host._pages.party_discard.handle_key(key)
	if host.party_actions_open:
		return $ActionAnchor/Actions.handle_key(key)
	if host.party_equip_open:
		return host._pages.party_equipment.handle_key(key)
	if host.party_details_open:
		return host._pages.party_detail.handle_key(key)
	if not host.party_navigation_open:
		if key in ["ArrowDown", "Enter", "Space"]:
			host.party_navigation_open = true
			host.notice = ""
			host._render_content()
			return true
		return key == "ArrowUp"
	if key in ["Escape", "Backspace"]:
		host.party_navigation_open = false
		host.notice = ""
		host._render_content()
		return true
	if key in ["0", "Digit0"]:
		$Monster.toggle_equipment()
		return true
	if key in ["Enter", "Space"]:
		if host.selected_party_member_index >= host._party_display_members().size():
			return true
		host.party_actions_open = true
		host.selected_party_action = 0
		host.notice = ""
		host._render_content()
		return true
	if key in DIRECTION_STEPS:
		_move_selection(DIRECTION_STEPS[key])
		return true
	return false


## 道具使用／合成的二级选择（原生 `MENU_STATE_PARTY` 的 quest_layer 9／10）：
## 只移动光标、确认、取消，不打开队伍动作表。
func _handle_item_target_key(key: String) -> bool:
	if key in ["Escape", "Backspace"]:
		host.cancel_item_target()
		return true
	if key in ["Enter", "Space"]:
		host.confirm_item_target()
		return true
	if key in DIRECTION_STEPS:
		_move_selection(DIRECTION_STEPS[key])
		return true
	return true


func _render_party() -> void:
	if host.party_equip_open:
		$Portrait.hide()
		$Monster.hide()
		host._pages.party_equipment._render_party_equipment()
		return
	var monsters: Variant = SaveData.monsters(host._presentation_progress())
	if not monsters is Array:
		monsters = []
	var indices: Array[int] = host._party_display_members()
	var displayed: Array = []
	for index in indices:
		if index >= 0 and index < monsters.size():
			displayed.append(monsters[index])
	var order: Array = host.Menu.native_party_order(host._presentation_progress())
	var capacity: Variant = SaveData.monster_capacity(host._presentation_progress())
	_present_summary(monsters, order)
	var navigable: int = ceili(float(slot_count()) / float($Grid.columns)) * $Grid.columns
	host.selected_party_member_index = clampi(host.selected_party_member_index, 0, navigable - 1)
	var selected_index: int = host.selected_party_member_index
	$Grid.focus_enabled = host.party_navigation_open
	$Grid.bind(displayed, slot_count(), _describe_party_member)
	$Grid.set_cursor(selected_index)
	var has_slots: bool = not monsters.is_empty() or (capacity is int and capacity >= 0)
	$EmptyNotice.visible = not has_slots
	$Monster.hide()
	$Error.hide()
	var has_selected_member: bool = host.party_navigation_open and selected_index < displayed.size()
	$ActionAnchor/Actions.present()
	if host.party_actions_open:
		var cell: Control = $Grid.cell(selected_index % 6)
		var actions: Control = $ActionAnchor/Actions
		$ActionAnchor.global_position = Vector2(
			minf(cell.get_global_rect().end.x,
				get_viewport_rect().end.x - actions.position.x - actions.size.x),
			cell.global_position.y)
	$Portrait.visible = has_slots and not host.party_details_open and not host.party_equip_open
	# 立绘由持有它的本页自己画；道具二级窗用的是本页的另一个实例，也走这里。
	var portrait_index := -1
	if host.party_navigation_open and selected_index < indices.size():
		portrait_index = indices[selected_index]
	$Portrait.present_request(host, StatusPortrait.member_request(host, portrait_index))
	if not has_selected_member:
		if has_slots:
			$Monster.present_empty()
			$Monster.visible = not host.party_details_open and not host.party_equip_open
		return
	var member_index: int = indices[selected_index]
	var member: Variant = null
	if member_index >= 0 and member_index < monsters.size():
		member = monsters[member_index]
	var details = host.Menu.native_member_details(host._presentation_progress(), host.gameplay_catalog, member_index)
	if details.get("ok", false):
		$Monster.present(member, details)
		$Monster.visible = not host.party_equip_open
	else:
		$Error.text = "成员详情不可用：%s" % str(details.get("error", "未知原因"))
		$Error.show()


func _describe_party_member(monster: Variant, index: int) -> Dictionary:
	var order: Array = host.Menu.native_party_order(host._presentation_progress())
	return {
		"icon": host._party_icon(monster),
		"grade": host._party_grade_color(monster),
		"marked": order.has(host._party_display_members()[index]),
		"equipped": monster.nativeArguments[3] >= 0,
	}


func _present_summary(monsters: Array, order: Array) -> void:
	var capacity: Variant = SaveData.monster_capacity(host._presentation_progress())
	var capacity_text := "--"
	if capacity is int and capacity >= 0:
		capacity_text = str(capacity)
	$BallCount.present("%d/%s" % [monsters.size(), capacity_text])
	$BallCount.tooltip_text = "当前进度未记录精灵球容量。"
	if capacity_text != "--":
		$BallCount.tooltip_text = ""
	var used: Variant = host.Menu.party_points(host._presentation_progress(), host.gameplay_catalog, order)
	var point_limit: Variant = host.Menu.party_point_limit(host._presentation_progress())
	var used_text := "--"
	if used != null:
		used_text = str(used)
	var point_limit_text := "--"
	if point_limit != null:
		point_limit_text = str(point_limit)
	$PartyUsage.set_value("%s/%s" % [
		used_text,
		point_limit_text,
	])
	if point_limit == null:
		$PartyUsage.tooltip_text = "PARTY 点上限依赖公会档位与原生标准进度。\n" + \
			"当前存档未记录可用的标准进度。"
	else:
		# 原生 `Ball_guildPartys`：档位基数（`Ball_guildGrade` 档位）+ 标准等级 / 20。
		var grade_title: String = str(host._menu_text(
			host.Menu.guild_title_record(host._presentation_progress())))
		$PartyUsage.tooltip_text = "当前公会档位：%s，PARTY 点上限 %d。" % [grade_title, point_limit]
	if used == null:
		$PartyUsage.tooltip_text += "\n出战成员品级资料缺失，已用 PARTY 点也无法确定。"


