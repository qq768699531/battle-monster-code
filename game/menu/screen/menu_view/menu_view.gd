extends "res://engine/ui/self_drawn_window/self_drawn_window.gd"

const MessageStack = preload("res://engine/ui/message_stack/message_stack.gd")
## 管理菜单的展示与导航状态机；进度持久化与运行时接入由 host（field_runtime）负责。
##
## 两层导航：顶部页签（selected_tab）→ 页内层级。每个 `*_open` 标志表示「已进入该页的内层」，
## 内层的 CLR/Up 先退回外层，只有顶层的 CLR 才真正关闭菜单。
## 所有会改动进度的操作都通过 progress_changed 交回 host 校验，菜单本身不写存档。
## 道具目标使用在宿主接受重放后才提示成功；拒绝时保留宿主回滚后的状态与提示。

signal close_requested
signal title_requested
signal shared_page_requested(page: int)
signal save_requested(progress: Dictionary)
signal progress_changed(progress: Dictionary)
signal touch_key_pressed(key: int)
## 第 7 组 16「专家的印章」：道具已扣，宿主须关菜单、开原生 `CHARACTER_SELECT_17` 流派页。
signal mastery_change_requested

const Menu = preload("res://game/menu/screen/menu_model/menu_model.gd")
const RewardGrant = preload("res://game/rewards/reward_grant/reward_grant.gd")
const Story = preload("res://game/field/runtime/story_runtime/story.gd")
const ItemInventoryRules = preload("res://game/inventory/item_inventory_rules/item_inventory_rules.gd")
const TouchControls = preload("res://game/field/runtime/touch_controls/touch_controls.gd")
const PrimeSettingsStore = preload("res://game/prime/settings/prime_settings_store/prime_settings_store.gd")
const FieldActors = preload("res://game/field/runtime/field_actors/field_actors.gd")
const WorldResources = preload("res://game/field/world_resources/world_resources.gd")
const SlotFrames = preload("res://game/menu/party/slot_frames/slot_frames.gd")
const SlotGrade = preload("res://game/menu/party/slot_grade/slot_grade.gd")
const PartyPresentation = preload("res://game/menu/party/party_presentation.gd")
const TAB_LABELS := ["状态", "道具", "队伍", "任务", "选项", "网络"]
## 标题条（`window_frame_001`，159×10）每段的取图矩形：状态段 33 宽，之后 1px 间隔，道具段从 34 起；
## 五、六两段是网络与选项（原生 NET 排在 OPTION 前面）。
const TAB_LABEL_REGIONS := [
	Rect2i(0, 0, 33, 5),
	Rect2i(34, 0, 19, 5),
	Rect2i(53, 0, 29, 5),
	Rect2i(82, 0, 27, 5),
	Rect2i(109, 0, 17, 5),
	Rect2i(126, 0, 33, 5),
]
const TAB_NATIVE_INDICES := Menu.TAB_NATIVE_INDICES
## 原生 `Ball_stdIsPartyOn` 三条组队拒绝对应的 `msg` 记录。
const PARTY_JOIN_REJECTIONS: Dictionary[Menu.PartyChange, int] = {
	Menu.PartyChange.PARTY_FULL: Msg.Id.PARTY_FULL,
	Menu.PartyChange.POINTS_SHORT: Msg.Id.PARTY_POINTS_SHORT,
	Menu.PartyChange.LEVEL_GAP: Msg.Id.PARTY_LEVEL_GAP,
}
const QUEST_LABEL_WIDTHS := [68, 74, 60]
const OPTION_MESSAGE_IDS := [197, 33, 34, 35]
## OPTION 保存复用野外 save_view，文案、开合时序和确认行为均由该组件维护。
@onready var option_save_view: Control = $OptionSave
const SaveData = preload("res://game/save/save_data/save_data.gd")
## 该袋在原生道具列表里只有一行（袋号 3 本身的含义未确认，这里只记录列表高度差异）。
const ITEM_SINGLE_ROW_BAG := 3
const WINDOW_RULE := Color("#196485")

var story_progress: Dictionary = {}
## 菜单只声明「做了哪个操作」，宿主持活状态用 `MenuModel.replay_operation` 重放对账；
## 随机球／技能书把本次种子一并带出，回放才能得到同一只怪／同一本书。
var last_progress_operation: Dictionary = {}
var _progress_change_rejected := false
func item_capacity(category: int = -1) -> int:
	var bag := category
	if category < 0:
		bag = selected_bag_category
	return SaveData.item_capacity(story_progress, bag)


## 原生 `Menu_Option_mKeyPressed:37-40`：`ParamData.current_event_resource_id <= 2` 时存档项
## 不开窗（层号不置 1），只推一条 `common/msg.fxt` 198「现在无法存档」。本项目事件号推进与
## 原生不等价，宿主按 `field_runtime.save_blocked()`（教程没走完／没有稳定快照）
## 折算成这道门，开菜单时写进本字段。
var option_save_blocked := false
var gameplay_catalog: GameplayData
var text_resource: Variant
## `Menu_Quest_init` 复制的主线瞬时进度，由野外宿主在绑定时清点，不属于可提交的存档副本。
var main_quest_progress := 0
var selected_tab := MenuModel.Tab.STATUS
var selected_status_page := 0
var status_navigation_open := false
var status_equipment_open := false
var status_skill_open := false
var selected_status_skill := 0
var status_allocation_open := false
var status_confirmation_open := false
var selected_status_attribute := 0
var pending_status_allocation: Array[int] = [0, 0, 0]
var selected_bag_category := ItemInventoryRules.Bag.ITEMS
var item_navigation_open := false
var item_focus := 0
var selected_item_index := 0
var item_scroll_start := 0
var item_target_open := false
var item_actions_open := false
var selected_item_action := 0
## 二级选择窗锁定的道具（原生 `ItemData.item_action_record`）：进窗时快照一份，
## 连按 OK 时一直用同一件，不会因为背包行位置变化而换成别的道具。
var item_target_item: Dictionary = {}
var item_discard_open := false
var item_discard_item: Dictionary = {}
var item_discard_count := 1
var item_discard_step := 0
var selected_item_discard := 1
var _item_discard_decision_pending := false
var selected_party_member_index := 0
var party_navigation_open := false
var party_actions_open := false
var selected_party_action := 0
var party_equip_open := false
var equipment_scroll_start := 0
var party_equipment_display_open := false
var selected_equipment_index := 0
var party_details_open := false
var selected_party_detail_skill := 0
var party_discard_open := false
var party_discard_index := -1
var party_discard_target: Dictionary = {}
var selected_party_discard := 1
var selected_option_index := 0
var option_navigation_open := false
var option_return_open := false
var selected_option_return := 1
var option_return_accepted := false
var selected_setting_index := 0
var settings_open := false
var help_open := false
var help_page_index := 0
var help_scroll_line := 0
var quest_detail_open := false
var world_map_open := false
var quest_navigation_open := false
var selected_quest_index := 0
var network_navigation_open := false
var selected_network_index := 0
var network_scroll_start := 0
var settings_path := PrimeSettingsStore.SETTINGS_PATH
var closed := false
var notice := "":
	set(value):
		notice = value
		if value.is_empty():
			return
		MessageStack.say(value)
var _pages: Dictionary = {}

var _tab_buttons: Array[MenuTab] = []
var _tab_icons: Array[Array] = []
var _tab_label_frames: Array[Array] = []
var _status_frames: Array[Texture2D] = []
var _status_attribute_frames: Array[Texture2D] = []
var _status_indicator_frames: Array[Texture2D] = []
var _status_choice_frames: Array[Texture2D] = []
var _status_growth_icon: Texture2D
var _status_attribute_error := ""
var _item_frames: Array[Array] = []
var _party_frames: Array[Texture2D] = []
var _quest_label_slices: Array[Texture2D] = []
var _number_texture: Texture2D
var _quest_labels: Texture2D
var _quest_status_icons: Texture2D
var _window_texture: Texture2D
var _item_texture: Texture2D
var _item_names: Dictionary = {}
var _npc_records: Array = []
var _settings: Dictionary = {}
var _native_ui_error := ""
var _assets: Node
var _native_outline_style: StyleBoxFlat


func _ready() -> void:
	for name in ["status", "status_confirmation", "items", "item_target", "item_discard", "party",
			"party_detail", "party_equipment", "party_discard", "quest", "quest_detail",
			"world_map", "options", "network"]:
		_pages[name] = get_node(name)
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	set_process(true)
	_native_outline_style = _rounded_outline_style(WINDOW_RULE, 1)
	_assets = get_node_or_null("/root/AssetCatalog")
	_load_item_names()
	_load_native_ui()
	_load_status_npc_records()
	if not _status_attribute_error.is_empty():
		push_error(_status_attribute_error)
	_pages.world_map.close_requested.connect(_close_world_map)
	_pages.status_confirmation.chosen.connect(_resolve_status_confirmation)
	_pages.item_discard.decided.connect(_on_item_discard_decided)
	_pages.item_discard.cancelled.connect(_on_item_discard_cancelled)
	_pages.item_discard.quantity_changed.connect(_on_item_discard_quantity_changed)
	_pages.item_discard.selection_changed.connect(_on_item_discard_selection_changed)
	_pages.item_discard.transition_finished.connect(_on_item_discard_transition_finished)
	_pages.party_discard.decided.connect(_on_party_discard_decided)
	_pages.party_discard.cancelled.connect(_on_party_discard_cancelled)
	_pages.party_discard.selection_changed.connect(_on_party_discard_selection_changed)
	if not _native_ui_error.is_empty():
		push_error(_native_ui_error)
	_build_frame()
	_render_content()


func bind(progress: Dictionary, catalog: GameplayData, text: Variant, quest_count := 0) -> void:
	if settings_open or help_open:
		return
	story_progress = progress
	gameplay_catalog = catalog
	text_resource = text
	main_quest_progress = quest_count
	selected_status_page = 0
	status_navigation_open = false
	status_equipment_open = false
	status_skill_open = false
	selected_status_skill = 0
	status_allocation_open = false
	status_confirmation_open = false
	selected_status_attribute = 0
	pending_status_allocation = [0, 0, 0]
	_reset_status_confirmation()
	selected_party_member_index = 0
	party_navigation_open = false
	party_actions_open = false
	selected_party_action = 0
	var party_order := Menu.native_party_order(story_progress)
	if not party_order.is_empty():
		selected_party_member_index = int(party_order[0])
	party_equip_open = false
	equipment_scroll_start = 0
	party_equipment_display_open = false
	selected_equipment_index = 0
	item_navigation_open = false
	item_focus = 0
	item_target_open = false
	item_actions_open = false
	selected_item_action = 0
	item_target_item = {}
	item_discard_open = false
	item_discard_item = {}
	item_discard_count = 1
	item_discard_step = 0
	selected_item_discard = 1
	party_details_open = false
	selected_party_detail_skill = 0
	party_discard_open = false
	party_discard_index = -1
	party_discard_target = {}
	selected_party_discard = 1
	selected_option_index = 0
	option_navigation_open = false
	option_return_open = false
	selected_option_return = 1
	option_return_accepted = false
	selected_setting_index = 0
	settings_open = false
	help_open = false
	quest_detail_open = false
	world_map_open = false
	quest_navigation_open = false
	selected_quest_index = 0
	network_navigation_open = false
	selected_network_index = 0
	network_scroll_start = 0
	notice = ""
	closed = false
	if is_node_ready():
		_render_content()


## 宿主只复用正常关到顶层的菜单；每次重开仍从默认页和最新文本开始。
func prepare_reopen() -> void:
	selected_tab = MenuModel.Tab.STATUS
	selected_bag_category = ItemInventoryRules.Bag.ITEMS
	selected_item_index = 0
	item_scroll_start = 0
	help_page_index = 0
	help_scroll_line = 0
	last_progress_operation.clear()
	_progress_change_rejected = false
	_settings.clear()
	_item_names.clear()
	_load_item_names()
	_load_status_npc_records()


func can_reuse_after_close() -> bool:
	return closed and not option_save_view.visible and not item_target_open and \
		not item_actions_open and not item_discard_open and not party_actions_open and \
		not party_equip_open and not party_details_open and not party_discard_open and \
		not quest_detail_open and not world_map_open and not option_return_open and \
		not _pages.item_target.is_active()


func open(progress: Dictionary, catalog: GameplayData, text: Variant) -> void:
	bind(progress, catalog, text)
	show()


func select_tab(index: int) -> void:
	if not _may_leave_party(selected_tab, index):
		return
	if index < 0 or index >= Menu.MENU_TABS.size() or closed or option_save_view.visible or \
			status_allocation_open or status_confirmation_open or party_actions_open or party_equip_open \
			or item_actions_open or item_discard_open or party_details_open or party_discard_open or quest_detail_open \
			or option_return_open:
		return
	if settings_open or help_open:
		return
	if selected_tab == MenuModel.Tab.QUEST and index != 3:
		quest_detail_open = false
	if selected_tab == MenuModel.Tab.PARTY and index != 2:
		party_equip_open = false
		party_details_open = false
		party_equipment_display_open = false
	if selected_tab == MenuModel.Tab.ITEMS and index != 1:
		item_target_open = false
	selected_tab = index
	option_navigation_open = false
	network_navigation_open = false
	quest_navigation_open = false
	party_navigation_open = false
	selected_status_page = 0
	status_navigation_open = false
	status_equipment_open = false
	status_skill_open = false
	selected_status_skill = 0
	status_allocation_open = false
	status_confirmation_open = false
	selected_status_attribute = 0
	pending_status_allocation = [0, 0, 0]
	item_navigation_open = false
	item_focus = 0
	selected_item_index = 0
	item_scroll_start = 0
	help_open = false
	settings_open = false
	notice = ""
	_render_content()


func select_tab_at(x: float, y: float) -> bool:
	for index in range(_tab_buttons.size()):
		if _tab_buttons[index].get_rect().has_point(Vector2(x, y)):
			select_tab(index)
			return true
	return false


func _on_touch_key_pressed(key: int) -> void:
	touch_key_pressed.emit(key)
	press({-1: "ArrowUp", -2: "ArrowDown", -3: "ArrowLeft",
		-4: "ArrowRight", -5: "Enter", -16: "Escape"}[key])


func set_touch_key(key: int) -> void:
	var style: int = TouchControls.Style.PAD_KEYS
	if help_open:
		style = TouchControls.Style.NONE
	elif selected_tab == MenuModel.Tab.STATUS and status_skill_open or selected_tab == MenuModel.Tab.PARTY and party_details_open:
		style = TouchControls.Style.ARROWS_BACK
	$TouchControls.present(style, key)


func request_save() -> void:
	if not closed:
		save_requested.emit(story_progress.duplicate(true))


func finish_save(error: int) -> void:
	option_save_view.finish_save(error)


## 原生 `Menu_Party_mKeyPressed@0x4D37C:41-42`：队伍页按 −16 时先看 `Ball_stdPartys()`，
## 队伍为空就 `Game_warnSet(2)`（fxt 133「请组建队伍」）留在本页，不切页也不关菜单。
func _may_leave_party(current: int, target: int) -> bool:
	if current != MenuModel.Tab.PARTY or target == MenuModel.Tab.PARTY:
		return true
	if not Menu.native_party_order(story_progress).is_empty():
		return true
	notice = _menu_text(Msg.Id.PARTY_REQUIRED)
	_render_content()
	return false


func close_menu() -> void:
	if closed:
		return
	if not _may_leave_party(selected_tab, -1):
		return
	if settings_open or help_open:
		return
	status_navigation_open = false
	status_skill_open = false
	item_navigation_open = false
	status_allocation_open = false
	status_confirmation_open = false
	pending_status_allocation = [0, 0, 0]
	closed = true
	quest_navigation_open = false
	quest_detail_open = false
	network_navigation_open = false
	_reset_status_confirmation()
	hide()
	close_requested.emit()


func move_selected_party_member_last() -> bool:
	var order: Array = Menu.native_party_order(story_progress)
	if order.is_empty():
		notice = "当前没有可调整的出战成员"
		_render_content()
		return false
	if Menu.move_party_member_last(story_progress, selected_party_member_index) != \
			Menu.PartyChange.CHANGED:
		return false
	notice = "已调整队伍顺序"
	progress_changed.emit(story_progress.duplicate(true))
	_render_content()
	return true


func leave_selected_party_member() -> bool:
	if Menu.leave_party(story_progress, selected_party_member_index) != Menu.PartyChange.CHANGED:
		return false
	party_actions_open = false
	notice = "已离开队伍"
	progress_changed.emit(story_progress.duplicate(true))
	_render_content()
	return true


func join_selected_party_member() -> bool:
	var result: Menu.PartyChange = Menu.join_party(story_progress, gameplay_catalog,
		selected_party_member_index)
	if result == Menu.PartyChange.INVALID_DATA:
		return false
	if result != Menu.PartyChange.CHANGED:
		notice = _menu_text(PARTY_JOIN_REJECTIONS[result])
		_render_content()
		return false
	party_actions_open = false
	notice = "已设定出战队伍"
	progress_changed.emit(story_progress.duplicate(true))
	_render_content()
	return true


func open_party_detail() -> void:
	if selected_tab != MenuModel.Tab.PARTY or party_details_open or party_equip_open \
			or selected_party_member_index >= _party_display_members().size():
		return
	party_actions_open = false
	party_details_open = true
	selected_party_detail_skill = 0
	notice = ""
	_render_content()
	_pages.party_detail.window.open_window()


func open_party_discard() -> void:
	if selected_tab != MenuModel.Tab.PARTY or party_discard_open or party_details_open or party_equip_open:
		return
	var index: int = selected_party_member_index
	var preview: Dictionary = story_progress.duplicate(true)
	var result: Menu.Discard = Menu.discard_party_member(preview, index)
	if result == Menu.Discard.INVALID_DATA:
		return
	if result == Menu.Discard.IN_PARTY:
		notice = Menu.DISCARD_IN_PARTY_NOTICE
		_render_content()
		return
	party_actions_open = false
	party_discard_open = true
	party_discard_index = index
	party_discard_target = story_progress.monsters[index].duplicate(true)
	selected_party_discard = 1
	if int(party_discard_target.nativeArguments[3]) >= 0:
		notice = "丢弃会同时销毁身上的装备，不返还背包。"
	else:
		notice = ""
	_render_content()
	_pages.party_discard.window.open_window()


func _on_party_discard_decided(_count: int) -> void:
	if not party_discard_open:
		return
	var members: Array = story_progress.monsters
	var index: int = party_discard_index
	if index < 0 or index >= members.size() or members[index] != party_discard_target:
		notice = "所选成员已变化，未丢弃；请取消后重新选择。"
	else:
		notice = _discard_party_member(index)
	party_discard_open = false
	party_discard_index = -1
	party_discard_target = {}
	selected_party_discard = 1
	_render_content()


## 确认丢弃：出战中返回业务提示；数据损坏已原生报错，不写提示。
func _discard_party_member(index: int) -> String:
	var result: Menu.Discard = Menu.discard_party_member(story_progress, index)
	if result == Menu.Discard.IN_PARTY:
		return Menu.DISCARD_IN_PARTY_NOTICE
	if result == Menu.Discard.DISCARDED:
		progress_changed.emit(story_progress.duplicate(true))
	return ""


func _on_party_discard_cancelled() -> void:
	party_discard_open = false
	party_discard_index = -1
	party_discard_target = {}
	selected_party_discard = 1
	notice = ""
	_render_content()


func _on_party_discard_selection_changed(_step: int, selection: int) -> void:
	selected_party_discard = selection


func open_party_equipment() -> void:
	if party_equip_open:
		return
	var monsters: Variant = SaveData.monsters(story_progress)
	if not monsters is Array or selected_party_member_index < 0 or \
			selected_party_member_index >= monsters.size():
		return
	var details := Menu.native_member_details(story_progress, gameplay_catalog,
		selected_party_member_index)
	var equipment: Variant = details.get("member", {}).get("nativeArguments", [])
	if equipment is Array and equipment.size() >= 4 and equipment[3] is int and \
			equipment[3] >= 0:
		notice = "成员已装备；请先卸下当前装备。"
		_render_content()
		return
	party_equip_open = true
	party_actions_open = false
	selected_equipment_index = 0
	equipment_scroll_start = 0
	notice = ""
	_render_content()
	_pages.party_equipment.window.open_window()


func equip_selected_party_member() -> bool:
	if not party_equip_open or _pages.party_equipment.window.is_transitioning():
		return false
	var rows := Menu.native_inventory_rows(story_progress, gameplay_catalog, 1)
	if selected_equipment_index < 0 or selected_equipment_index >= rows.size():
		return false
	var result: Dictionary = Menu.equip_party_member(story_progress, gameplay_catalog,
		selected_party_member_index,
		int(rows[selected_equipment_index].id))
	if result.status != Menu.PartyChange.CHANGED:
		return false
	notice = "已装备 %s" % _native_item_name(result.item)
	_pages.party_equipment.window.close_window()
	progress_changed.emit(story_progress.duplicate(true))
	return true


func unequip_selected_party_member() -> bool:
	var result: Dictionary = Menu.unequip_party_member(story_progress, gameplay_catalog,
		selected_party_member_index)
	if result.status == Menu.PartyChange.INVALID_DATA:
		return false
	if result.status == Menu.PartyChange.EQUIPMENT_BAG_FULL:
		notice = Menu.EQUIPMENT_BAG_FULL_NOTICE
		_render_content()
		return false
	party_actions_open = false
	notice = "已卸下 %s" % _native_item_name(result.item)
	progress_changed.emit(story_progress.duplicate(true))
	_render_content()
	return true


func press(key: String) -> void:
	if closed:
		return
	if option_save_view.visible:
		option_save_view.press(key)
		return
	# 二级选择窗（含开关动画）自己收键，菜单页签与道具页此时不可操作。
	if _pages.item_target.is_active():
		_pages.item_target.handle_key(key)
		return
	var page: Control = _pages[Menu.TAB_PAGE_NAMES[selected_tab]]
	if page.handle_key(key):
		return
	if key in ["Escape", "Backspace"]:
		close_menu()
	elif key in ["ArrowLeft", "ArrowRight"]:
		var native_index: int = TAB_NATIVE_INDICES[selected_tab]
		var step := 1
		if key == "ArrowLeft":
			step = -1
		select_tab(TAB_NATIVE_INDICES.find(posmod(native_index + step, Menu.MENU_TABS.size())))


func _process(_delta: float) -> void:
	if visible and not closed:
		queue_redraw()
		for page in _pages.values():
			page.queue_redraw()


func _load_native_ui() -> void:
	_window_texture = _load_window_frame(0, Vector2(210, 70))
	var tab_label_strip := _load_window_frame(1, Vector2(159, 10))
	var status_sheet := _load_window_frame(2, Vector2(330, 30))
	var status_indicator_sheet := _load_window_frame(7,
		Vector2(29, 50))
	var status_choice_sheet := _load_window_frame(3,
		Vector2(41, 26))
	var status_growth_sheet := _load_window_frame(5, Vector2(49, 7))
	for index in range(6):
		var frame := _slice_sprite(status_indicator_sheet,
			Rect2i(0, index * 5, 29, 5))
		if frame == null:
			_native_ui_error = "Native status indicator slicing failed at index %d." % index
			break
		_status_indicator_frames.append(frame)
	for index in range(2):
		var frame := _slice_sprite(status_choice_sheet,
			Rect2i(0, index * 13, 41, 13))
		if frame == null:
			_native_ui_error = "Native status choice slicing failed at index %d." % index
			break
		_status_choice_frames.append(frame)
	_status_growth_icon = _slice_sprite(status_growth_sheet, Rect2i(0, 0, 11, 5))
	if _status_growth_icon == null:
		_native_ui_error = "Native status growth marker slicing failed."
	var status_attribute_sheet: Variant = null
	if _assets != null and _assets.has_method("load_sprite"):
		status_attribute_sheet = _assets.call("load_sprite", "common/ui_battle/frame-000")
	if status_attribute_sheet is Texture2D and \
			status_attribute_sheet.get_width() >= 78 and status_attribute_sheet.get_height() >= 13:
		for index in range(6):
			var frame := _slice_sprite(status_attribute_sheet,
				Rect2i(index * 13, 0, 13, 13))
			if frame == null:
				_status_attribute_error = "Native status attribute icon slicing failed at index %d." % index
				break
			_status_attribute_frames.append(frame)
	else:
		_status_attribute_error = "Native status attribute icon sheet is unavailable or too small."
	_quest_labels = _load_window_frame(13, Vector2(202, 6))
	_item_texture = _load_window_frame(14, Vector2(198, 60))
	_quest_status_icons = _load_window_frame(17, Vector2(51, 17))
	_number_texture = _load_ui_sprite("common/ui_number/frame-000", Vector2(87, 28))
	if not _native_ui_error.is_empty():
		return
	if _native_ui_error.is_empty():
		for index in range(Menu.MENU_TABS.size()):
			_tab_icons.append([
				_slice_sprite(_window_texture, Rect2i(index * 35, 0, 35, 35)),
				_slice_sprite(_window_texture, Rect2i(index * 35, 35, 35, 35)),
			])
			var label_region: Rect2i = TAB_LABEL_REGIONS[index]
			_tab_label_frames.append([
				_slice_sprite(tab_label_strip, label_region),
				_slice_sprite(tab_label_strip, Rect2i(label_region.position + Vector2i(0, 5),
					label_region.size)),
			])
			_item_frames.append([
				_slice_sprite(_item_texture, Rect2i(index * 33, 0, 33, 30)),
				_slice_sprite(_item_texture, Rect2i(index * 33, 30, 33, 30)),
			])
			if _tab_icons[index].has(null) or _tab_label_frames[index].has(null) or \
					_item_frames[index].has(null):
				_native_ui_error = "Native menu frame slicing failed at index %d." % index
				return
		for index in range(10):
			var frame: Texture2D = _slice_sprite(status_sheet, Rect2i(index * 33, 0, 33, 30))
			if frame == null:
				_native_ui_error = "Native menu status frame slicing failed at index %d." % index
				return
			_status_frames.append(frame)
		_party_frames = SlotFrames.frames()
		var label_x := 0
		for label_width: int in QUEST_LABEL_WIDTHS:
			var label: Texture2D = _slice_sprite(_quest_labels,
					Rect2i(label_x, 0, label_width, 6))
			if label == null:
				_native_ui_error = "Native menu quest label slicing failed."
				return
			_quest_label_slices.append(label)
			label_x += label_width


func _load_item_names() -> void:
	for source in ["common/item_basic.dat", "common/item_skill.dat"]:
		_item_names.merge(_assets.text_messages(source))


func _load_status_npc_records() -> void:
	if not is_instance_valid(_assets):
		push_error("Native status NPC name catalog is unavailable.")
		return
	var world := WorldResources.new()
	if not world.initialize(_assets):
		return
	var records: Variant = world.npc_bindings()
	if not records is Array:
		return
	_npc_records = records


func _native_item_name(item: Dictionary) -> String:
	return PartyPresentation.item_name(item, _item_names)


func _load_ui_sprite(sprite_id: String, expected_size: Vector2) -> Texture2D:
	if _assets == null or not _assets.has_method("load_sprite"):
		_native_ui_error = "Native menu asset catalog is unavailable."
		return null
	var texture: Variant = _assets.call("load_sprite", sprite_id)
	if not texture is Texture2D or texture.get_size() != expected_size:
		_native_ui_error = "Native menu sprite is unavailable or has invalid size: %s" % sprite_id
		return null
	return texture


func _load_window_frame(index: int, expected_size: Vector2) -> Texture2D:
	if _assets == null or not _assets.has_method("load_window_frame"):
		_native_ui_error = "Native menu asset catalog is unavailable."
		return null
	var texture: Variant = _assets.call("load_window_frame", index)
	if not texture is Texture2D or texture.get_size() != expected_size:
		_native_ui_error = "Native window frame is unavailable or has invalid size: %d" % index
		return null
	return texture


func _slice_sprite(texture: Texture2D, region: Rect2i) -> Texture2D:
	if texture == null or region.position.x < 0 or region.position.y < 0 or \
			region.end.x > texture.get_width() or region.end.y > texture.get_height():
		return null
	var sliced := AtlasTexture.new()
	if texture is AtlasTexture:
		var source := texture as AtlasTexture
		sliced.atlas = source.atlas
		sliced.region = Rect2i(Vector2i(source.region.position) + region.position, region.size)
	else:
		sliced.atlas = texture
		sliced.region = region
	return sliced


func _build_frame() -> void:
	for index in range(TAB_LABELS.size()):
		var button := get_node("Tab%d" % index) as MenuTab
		button.pressed.connect(func(): select_tab(index))
		_tab_buttons.append(button)


## 统一刷新：决定「当前显示哪一页／哪一层弹窗」，再让该页用自己的 _render_* 绑定数据。
## 固定布局由各页 Scene 决定，这里不改动任何控件的位置或尺寸。
func _render_content() -> void:
	if not is_node_ready():
		return
	# 模态层会盖住页签与底框，避免与下面的页面同时可见。
	var option_modal := selected_tab == MenuModel.Tab.OPTIONS and (help_open or settings_open)
	# 环境设定是从菜单开出的 Prime 页（`main._open_field_page`）：原生 style 35 把半透明方向盘
	# 与 OK／CLR 留在 228×208 窗口外的两侧（`EFC_mainTouchDRAW`），所以只收菜单 chrome、
	# 不收触控面板；命中判据在 Prime 侧（`settings_view.live_regions`），面板本身交出输入。
	var option_settings := selected_tab == MenuModel.Tab.OPTIONS and settings_open
	var status_modal := selected_tab == MenuModel.Tab.STATUS and (status_allocation_open or status_confirmation_open)
	var party_modal := selected_tab == MenuModel.Tab.PARTY and (party_equip_open or party_details_open)
	# `Menu_Quest_mPaint`：overlay 2（世界地图）连 `Menu_win_DrawBasic` 都不调，
	# 菜单窗框、六个页签与页脚键提示整段不画，只剩 `Map_Copy` 的背景与世界地图窗口。
	var world_map_modal := selected_tab == MenuModel.Tab.QUEST and world_map_open
	# 道具使用／合成的二级选择是独立窗口（原生 quest_layer 9／10 不画 `Menu_win_DrawBasic`）：
	# 它开着（含关窗动画）时菜单窗框与页签整段收起，屏幕上只有这一个窗口。
	var item_target_active: bool = item_target_open or _pages.item_target.is_active()
	var chrome_visible := not option_modal and not party_modal and not world_map_modal \
		and not item_target_active
	$Frame.visible = chrome_visible
	for index in range(_tab_buttons.size()):
		var button := _tab_buttons[index]
		button.visible = chrome_visible
		button.disabled = status_modal or party_actions_open or party_modal or item_actions_open \
			or item_discard_open or party_discard_open or quest_detail_open or option_return_open
		button.present(_tab_icons, _tab_label_frames, index == selected_tab, _tab_focused(index))
	set_touch_key($TouchControls.held_key)
	$TouchControls.visible = not option_modal or option_settings
	$TouchControls.set_interactive(not option_settings)
	# Prime 页（帮助／环境设定）由 `main._open_field_page` 打开，点击归 Prime 侧的命中区按钮；
	# 菜单这一层不再收触控（原生此时只有 Prime 画布判点，见 `EFC_mainTouch`）。
	if option_modal:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
	else:
		mouse_filter = Control.MOUSE_FILTER_STOP
	for page in _pages.values():
		# `item_target` 自己驱动显隐（窗口内置一份 `party`，不借用菜单里这一页）；
		# 确认窗的开合也由窗自己播，不在刷新时被动 show/hide。
		if page != _pages.item_target and page != _pages.status_confirmation:
			page.hide()
	if not item_target_active:
		var name: String = Menu.TAB_PAGE_NAMES[selected_tab]
		if selected_tab == MenuModel.Tab.PARTY and party_details_open:
			name = "party_detail"
		var page: Control = _pages[name]
		page.show()
		page.call("_render_" + name)
		if option_modal:
			page.hide()
	if party_equip_open and selected_tab == MenuModel.Tab.PARTY and not party_details_open:
		_pages.party.hide()
		_pages.party_equipment.show()
	if quest_detail_open and selected_tab == MenuModel.Tab.QUEST:
		_pages.quest_detail.show()
	if world_map_open and selected_tab == MenuModel.Tab.QUEST:
		_pages.world_map.show()
	if party_discard_open and selected_tab == MenuModel.Tab.PARTY:
		_pages.party_discard.render()
	if item_discard_open and selected_tab == MenuModel.Tab.ITEMS:
		_pages.item_discard.render()
	# 静态提示行已退役：`notice` 的 setter 会把非空值推到提示栈（原生 `Game_infoInit`），
	# 菜单页脚不再承载提示文本。
	$Notice.visible = false
	_sync_item_target_window()
	queue_redraw()
	for child in _pages.values():
		child.queue_redraw()


## 二级选择窗开／关的驱动：`item_target_open` 为真时开窗并刷新窗口内的 `party` 页；
## 转假后走关窗动画，动画结束由窗口隐藏并回调本函数恢复菜单窗框。
func _sync_item_target_window() -> void:
	if item_target_open:
		_pages.item_target.open_target()
		_pages.item_target.refresh()
	else:
		_pages.item_target.close_target()


## 倒计时由野外宿主持有；菜单副本必须同步剩余时间，才能与宿主重放结果对账。
func sync_exp_bonus_remaining(remaining: int) -> void:
	story_progress["parameter"][Story.EXP_BONUS_KEY] = remaining


func open_selected_item_actions() -> bool:
	if item_discard_open or item_target_open or _selected_inventory_item().is_empty():
		return false
	selected_item_action = 0
	item_actions_open = true
	notice = ""
	_render_content()
	return true


## 原生状态 11 选「使用」：进 quest_layer 9 的二级选择窗（`Menu_Item_mPaint` 在 9／10
## 开独立窗），候选是全部持有精灵；窗口一直开到 CLR 才退出。
func use_selected_item() -> bool:
	var item := _selected_inventory_item()
	if item.is_empty():
		return false
	item_actions_open = false
	if not Menu.item_use_supported(item):
		# 原生 `Ball_stdUseEx` 的 default 分支：只提示 510，不扣道具。
		notice = _menu_text(Msg.Id.ITEM_UNUSABLE)
		_render_content()
		return false
	if not Menu.item_needs_target(item):
		# 原生第二层状态 5：`Ball_stdUseEx(0, 0, record)` —— 不选精灵，效果直接结算。
		# 随机球／随机书这类结果由种子决定，_menu_progress_changed 会按 last_progress_operation
		# 重放一次校核，所以种子必须记进操作里，否则重放结果不同、整单会被拒。
		var direct_seed := randi()
		var direct: Dictionary = Menu.use_item(story_progress, gameplay_catalog, int(item.id), -1,
			direct_seed)
		if direct.get("status") == RewardGrant.ItemStatus.ERROR:
			return false
		if not bool(direct.get("ok", false)):
			notice = str(direct.get("error", _menu_text(Msg.Id.ITEM_UNUSABLE)))
			_render_content()
			return false
		notice = ""
		# 原生 `Ball_stdUseEx` 的返回码照样要拼 `common/msg.fxt`：忘却的咒语书（第 7 组 15）
		# → 500「主人公能力值初始化.」／501「没有可初始化的主人公能力值.」；随机球／书、
		# 经验窗口这类 `message_id()` 为 0 的返回码没有额外结果提示；随机球／书另推获得消息。
		var direct_notice: String = ItemEffect.describe(int(direct.get("code", 0)),
			item.get("detail_slots", []), func(id: int) -> String: return _menu_text(id))
		if int(direct.get("code", 0)) == ItemEffect.Code.FAILED \
				and not bool(direct.get("consumed", false)):
			notice = direct_notice
			_render_content()
			return false
		last_progress_operation = {"kind": "use", "item_id": int(item.id), "member": -1,
			"seed": direct_seed}
		_progress_change_rejected = false
		progress_changed.emit(story_progress.duplicate(true))
		if _progress_change_rejected:
			_render_content()
			return false
		notice = direct_notice
		if int(direct.get("code", 0)) == ItemEffect.Code.MASTERY_SELECT:
			# 原生 `Ball_stdUse`：扣一件后 `SetNext(CHARACTER_SELECT_17, preferred_mastery_index)`；
			# 页面由宿主开，本页不再 _render_content（宿主会关菜单）。
			item_target_open = false
			party_navigation_open = false
			item_target_item = {}
			mastery_change_requested.emit()
			return true
		_render_content()
		return true
	var monsters: Variant = SaveData.monsters(story_progress)
	if not monsters is Array or monsters.is_empty():
		notice = "当前没有可选择的精灵。"
		_render_content()
		return false
	selected_party_member_index = 0
	item_target_item = item.duplicate(true)
	party_navigation_open = true
	party_actions_open = false
	item_target_open = true
	notice = ""
	_render_content()
	return true


## 原生状态 11 选「丢弃」：数量从持有总数起算，堆叠上限为 1 的道具跳过数量选择。
func open_item_discard() -> bool:
	var item := _selected_inventory_item()
	if item.is_empty():
		return false
	item_actions_open = false
	item_discard_item = item
	if Menu.item_stack_limit(item) == 1:
		item_discard_step = 1
	else:
		item_discard_step = 0
	if item_discard_step == 1:
		item_discard_count = 1
	else:
		item_discard_count = maxi(1, int(item.get("quantity", 1)))
	selected_item_discard = 1
	_item_discard_decision_pending = false
	item_discard_open = true
	notice = ""
	_render_content()
	_pages.item_discard.window.open_window()
	return true


## 原生状态 7 的确认（`Item_stdDels`）：扣除后回到道具列表。
func discard_selected_item() -> bool:
	var result := Menu.discard_inventory_item(story_progress, item_discard_item,
		item_discard_count)
	if not result.get("ok", false):
		notice = str(result.get("error", "道具丢弃失败"))
		_render_content()
		return false
	notice = "已丢弃 %s ×%d" % [_native_item_name(item_discard_item), item_discard_count]
	last_progress_operation = {"kind": "discard", "item_id": int(item_discard_item.id),
		"count": item_discard_count, "category": selected_bag_category}
	progress_changed.emit(story_progress.duplicate(true))
	_render_content()
	return true


func _on_item_discard_decided(count: int) -> void:
	if not item_discard_open or _item_discard_decision_pending:
		return
	_item_discard_decision_pending = true
	item_discard_count = count
	selected_item_discard = _pages.item_discard.selected
	if selected_item_discard == 0:
		discard_selected_item()
	else:
		item_discard_open = false
		item_discard_step = 0
		_render_content()


func _on_item_discard_cancelled() -> void:
	_reset_item_discard_after_close()


func _on_item_discard_quantity_changed(quantity: int) -> void:
	item_discard_count = quantity


func _on_item_discard_selection_changed(next_step: int, next_selection: int) -> void:
	item_discard_step = next_step
	selected_item_discard = next_selection


func _on_item_discard_transition_finished(opened: bool) -> void:
	if opened or not _item_discard_decision_pending:
		return
	_item_discard_decision_pending = false
	_reset_item_discard_after_close()


func _reset_item_discard_after_close() -> void:
	item_discard_open = false
	item_discard_step = 0
	selected_item_discard = 1
	_render_content()


## 与道具操作一样交宿主重放、提交；只改菜单副本会让 NPC 仍认为任务正在进行。
func discard_quest(quest_id: int) -> bool:
	var result := Menu.discard_quest(story_progress, quest_id)
	if not result.ok:
		notice = result.error
		_render_content()
		return false
	last_progress_operation = {"kind": "quest-discard", "quest_id": quest_id}
	_progress_change_rejected = false
	progress_changed.emit(story_progress.duplicate(true))
	return not _progress_change_rejected


## NET 商店购买（原生 `Menu_NET_*`）：付款阶段尚未接通；入手效果由物品规则决定，不扣金币。
func buy_network_offer(offer: Dictionary) -> Error:
	var result: Dictionary = Menu.buy_network_offer(story_progress, offer)
	if result.is_empty():
		return ERR_BUG
	if not result.get("ok", false):
		notice = str(result.get("error", "NET 购买失败"))
		_render_content()
		return ERR_UNAVAILABLE
	notice = ""
	last_progress_operation = {"kind": "network-buy", "item_id": int(offer.id),
		"count": int(offer.quantity)}
	_progress_change_rejected = false
	progress_changed.emit(story_progress.duplicate(true))
	if _progress_change_rejected:
		return ERR_SKIP
	_render_content()
	return OK


func _selected_inventory_item() -> Dictionary:
	var rows := Menu.native_inventory_rows(story_progress, gameplay_catalog,
		selected_bag_category)
	if selected_item_index < 0 or selected_item_index >= rows.size():
		return {}
	return rows[selected_item_index]


## 二级选择的确认入口：使用走 `Ball_stdUseEx`，合成走 `MenuModel.mix_item`。
func confirm_item_target() -> bool:
	if not item_target_open:
		return false
	# 与 PARTY 页一致：光标停在没有记录的格位时 OK 什么也不做（原生 `n2 > ::n2` 直接返回）。
	var monsters: Variant = SaveData.monsters(story_progress)
	if not monsters is Array or selected_party_member_index < 0 or \
			selected_party_member_index >= monsters.size():
		return false
	var item := item_target_item
	if item.is_empty():
		return false
	if not Menu.item_actions(item).has(Menu.ITEM_ACTION_MIX):
		return use_selected_item_on_target()
	return _confirm_item_mix()


## quest_layer 10：先扣费再合成，技能书耗尽时提示无法使用，二级窗保持打开。
func _confirm_item_mix() -> bool:
	var item := item_target_item
	if item.is_empty():
		notice = "道具已不可用。"
		_render_content()
		return false
	var result := Menu.mix_item(story_progress, item, selected_party_member_index, gameplay_catalog)
	if not result.get("ok", false):
		if result.has("message_id"):
			notice = _menu_text(int(result["message_id"]))
		else:
			notice = str(result.get("error", "道具合成失败"))
		_render_content()
		return false
	last_progress_operation = {"kind": "mix", "item_id": int(item.id),
		"member": selected_party_member_index, "category": selected_bag_category}
	_progress_change_rejected = false
	progress_changed.emit(story_progress.duplicate(true))
	if _progress_change_rejected:
		_render_content()
		return false
	notice = ""
	if int(result["code"]) == ItemEffect.Code.MIX_DONE:
		MessageStack.push_item_mix(int(item.id))
	else:
		notice = _menu_text(int(result["message_id"]))
	_render_content()
	return int(result["code"]) != ItemEffect.Code.FAILED


func cancel_item_target() -> void:
	item_target_open = false
	party_navigation_open = false
	item_target_item = {}
	notice = ""
	_render_content()


## 二级选择的移动与 PARTY 页完全相同：走 `party.gd` 的 `_move_selection()`→`_select_party_slot()`，
## 格位数由队伍页的 `slot_count()` 决定，所以空位也能停、能点。
## （已删除旧的 `_select_item_target()`：它按持有数取模，把空位排除在外。）


## 二级选择的当前持有量（原生 `Item_fndCount`）：道具行消失后仍能用快照里的 id 查。
func _item_target_quantity(item: Dictionary) -> int:
	var inventory: Variant = story_progress.get("inventory")
	if not inventory is Dictionary or not item.has("id"):
		return 0
	for key: Variant in inventory:
		if key is String and key.is_valid_int() and int(key) == int(item["id"]):
			var count: Variant = inventory[key]
			if count is int:
				return int(count)
			return 0
	return 0


func use_selected_item_on_target() -> bool:
	if not item_target_open:
		return false
	var item := item_target_item
	var monsters: Variant = SaveData.monsters(story_progress)
	if item.is_empty() or _item_target_quantity(item) <= 0:
		# 原生 `Ball_stdUseEx` 的 default 分支：道具已用完／不可用只提示 510，不关窗。
		notice = _menu_text(Msg.Id.ITEM_UNUSABLE)
		_render_content()
		return false
	if not monsters is Array or selected_party_member_index < 0 or \
			selected_party_member_index >= monsters.size():
		return false
	var member_index := selected_party_member_index
	var random_seed := randi()
	var result := Menu.use_item(story_progress, gameplay_catalog, int(item.id), member_index,
		random_seed)
	if result.get("status") == RewardGrant.ItemStatus.ERROR:
		return false
	if not result.get("ok", false):
		notice = str(result.get("error", "道具使用失败"))
		_render_content()
		return false
	# 原生 `Ball_stdUseEx` 用返回码选 `common/msg.fxt`；成功提示要等宿主确认提交。
	var code := int(result.get("code", 0))
	# 原生无提示的返回码（随机球／书、经验窗口、换流派等）保持静默，不再补占位文案。
	if not bool(result.get("consumed", false)):
		# 原生这几支返回码不扣道具（HP 已满／没有可治疗的异常状态……），停在选目标。
		notice = ItemEffect.describe(code, item.get("detail_slots", []),
			func(id: int) -> String: return _menu_text(id))
		_render_content()
		return false
	last_progress_operation = {"kind": "use", "item_id": int(item.id),
		"member": member_index, "seed": random_seed}
	_progress_change_rejected = false
	progress_changed.emit(story_progress.duplicate(true))
	if _progress_change_rejected:
		_render_content()
		return false
	notice = ItemEffect.describe(code, item.get("detail_slots", []),
		func(id: int) -> String: return _menu_text(id))
	# 原生 `Menu_Item_mKeyPressed` 的 quest_layer 9 按 OK 只调 `Ball_stdUseEx`，不改 layer：
	# 二级窗保持打开，可连续对同一／其他精灵使用；只有 CLR 才走关窗回背包。
	_render_content()
	if code == ItemEffect.Code.MASTERY_SELECT:
		# 该分支由宿主关菜单并切流派页，不属于可连续使用的情形。
		item_target_open = false
		party_navigation_open = false
		item_target_item = {}
		_render_content()
		mastery_change_requested.emit()
	return true


## 宿主取走本轮的菜单操作令牌；取过即清，避免下一轮按钮刷新时被重放。
func take_progress_operation() -> Dictionary:
	var operation := last_progress_operation
	last_progress_operation = {}
	return operation


func reject_progress_change() -> void:
	_progress_change_rejected = true


func _native_item_explanation(item: Dictionary) -> String:
	return Menu.native_item_explanation(item, _menu_text)


## 书本详情页的材料状态行。判定本身只在 `MenuModel.material_recipe_possible` 一处
## （`Menu_Item_Mix_IsPossible`），这里只按配方槽是否存在分三档文案。
func _native_item_mix_status(item: Dictionary) -> String:
	var slots: Variant = item.get("detail_slots")
	if not slots is Array or slots.size() <= Menu.MIX_RECIPE_SLOTS.back():
		return "合成配方不可用"
	if Menu.material_recipe_possible(story_progress, item):
		return "合成材料齐全"
	return "合成材料不足"


func _native_catalog_item_name(item_type: int, index: int) -> String:
	var entry: ItemDefinition = null
	if gameplay_catalog != null:
		entry = gameplay_catalog.item(ItemKind.id_of(item_type, index))
	if entry != null and entry.type == item_type and entry.index == index:
		return _native_item_name(Menu.item_row(entry))
	return "原材料 %d" % index


func _open_quest_detail() -> void:
	if selected_tab != MenuModel.Tab.QUEST or not quest_navigation_open or selected_quest_index != 0 \
			or quest_detail_open:
		return
	quest_detail_open = true
	notice = ""
	_render_content()


## 任务详情里的「世界地图」：原生是同一张 228x208 窗口盖在菜单上（`Menu_world_Draw`），
## 由 `Menu_Quest_mKeyPressed` 把按键转给 `Map_worldKEY`。`focus_map_id` 是任务的第一个
## 关联地域（同一处 `Map_worldINIT(JC_fxtQINDEX(res, 3, 0), 1)`），`-1` 表示用角色所在地图；
## `quest_pages` 是这份任务文本资源的分页，交给 `Map_worldDRAW` 画 mark 1／2。
func _open_world_map(focus_map_id := -1, quest_pages: Variant = null) -> void:
	if selected_tab != MenuModel.Tab.QUEST or not quest_detail_open or world_map_open:
		return
	var data: Variant = null
	if _assets != null and _assets.has_method("load_world_map"):
		data = _assets.call("load_world_map")
	if data == null:
		notice = "世界地图节点表缺失；未打开世界地图。"
		_render_content()
		return
	var progress: Dictionary = {}
	if story_progress is Dictionary:
		progress = story_progress
	var player_map := int(progress.get("mapId", 0))
	var map_focus := player_map
	if focus_map_id > 0:
		map_focus = focus_map_id
	if not _pages.world_map.open(_assets, data, player_map, progress.get("warpEnabled", {}),
			progress.get("warpPassed", {}), quest_pages, map_focus):
		return
	world_map_open = true
	notice = ""
	_render_content()


func _close_world_map() -> void:
	if not world_map_open:
		return
	world_map_open = false
	# 关窗动画播完再刷新回详情页，避免动画被 hide() 截断。
	_pages.world_map.closed.connect(_finish_world_map_close, CONNECT_ONE_SHOT)
	_pages.world_map.close()


func _finish_world_map_close() -> void:
	_render_content()


func _menu_text(message_id: int) -> String:
	return _assets.text_message(Msg.SOURCE, message_id)


func _activate_option(index: int) -> void:
	match index:
		0:
			_begin_option_save()
		1:
			_settings = PrimeSettingsStore.load_settings(settings_path)
			selected_setting_index = 0
			settings_open = true
			notice = ""
		2:
			help_open = true
			help_page_index = 0
			help_scroll_line = 0
			notice = ""
		3:
			option_return_open = true
			selected_option_return = 1
			option_return_accepted = false
			notice = ""
			_pages.options.open_return()
	_render_content()
	if index in [1, 2]:
		if index == 1:
			shared_page_requested.emit(12)
		else:
			shared_page_requested.emit(13)


func finish_shared_page(values: Dictionary) -> void:
	_settings = values.duplicate(true)
	settings_open = false
	help_open = false
	notice = ""
	_render_content()


## 开窗结束后由共享页面发出 save_requested；宿主通过 finish_save 回填实际错误码。
func _begin_option_save() -> void:
	if option_save_blocked:
		MessageStack.say_record(Msg.Id.OPTION_SAVE_UNAVAILABLE)
		return
	option_save_view.open(_assets.text_messages(Msg.SOURCE))
	_render_content()


func _recorded(source: Dictionary, key: String) -> String:
	if source.has(key) and source[key] != null:
		return str(source[key])
	return "未记录"


func _rounded_outline_style(color: Color, radius: int) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color.TRANSPARENT
	style.draw_center = false
	style.set_border_width_all(1)
	style.border_color = color
	style.set_corner_radius_all(radius)
	style.anti_aliasing = false
	return style


## 页签是否发光：选中且没有停在子层（原生进入内层导航时页签不再高亮）。
func _tab_focused(index: int) -> bool:
	if index != selected_tab:
		return false
	return not ((selected_tab == MenuModel.Tab.STATUS and status_navigation_open)
		or (selected_tab == MenuModel.Tab.ITEMS and item_navigation_open)
		or (selected_tab == MenuModel.Tab.PARTY and party_navigation_open)
		or (selected_tab == MenuModel.Tab.QUEST and quest_navigation_open)
		or (selected_tab == MenuModel.Tab.OPTIONS and option_navigation_open)
		or (selected_tab == MenuModel.Tab.NETWORK and network_navigation_open))


func _item_visible_rows() -> int:
	if selected_bag_category == ITEM_SINGLE_ROW_BAG:
		return 1
	return 2


func _party_display_members() -> Array[int]:
	var monsters: Variant = SaveData.monsters(story_progress)
	var members: Array[int] = []
	if monsters is Array:
		for index in range(monsters.size()):
			members.append(index)
	return members


func _party_icon(member: Variant) -> Texture2D:
	return PartyPresentation.icon(gameplay_catalog, _assets, member)


func _party_grade_color(member: Variant) -> Variant:
	return PartyPresentation.grade(gameplay_catalog, member)


func _party_species_record(species_id: int) -> MonsterDefinition:
	return PartyPresentation.species(gameplay_catalog, species_id)


func _native_grade_color(grade_index: int, party_member: bool) -> Variant:
	return SlotGrade.of(grade_index, party_member)


func _status_page_count() -> int:
	return Menu.status_page_count(story_progress)


func _member_attribute_group(member: Variant) -> int:
	return PartyPresentation.attribute(gameplay_catalog, member)


## 图标帧号随物品记录登记，按物品 id 查询。
func _item_icon_id(item_id: int) -> int:
	return PartyPresentation.item_icon(gameplay_catalog, item_id)


## 立绘偏移是原生菜单按物种登记的位移，缺省为 `Vector2.ZERO`；
## `variant` 为 0 普通形态、1 变异形态。
func portrait_offset(species_id: int, variant: int) -> Vector2:
	return PartyPresentation.portrait_offset(gameplay_catalog, species_id, variant)


func _select_status_page(index: int) -> void:
	if status_allocation_open or status_confirmation_open:
		return
	if index < 0 or index >= _status_page_count():
		return
	selected_status_page = index
	status_navigation_open = true
	status_skill_open = false
	selected_status_skill = 0
	notice = ""
	_render_content()


func _select_status_attribute(index: int) -> void:
	if index < 0 or index >= 3 or status_confirmation_open:
		return
	selected_status_attribute = index
	if status_navigation_open and not status_allocation_open:
		if selected_status_page != 0:
			notice = "成员状态为只读"
		else:
			status_allocation_open = true
			pending_status_allocation = [0, 0, 0]
			notice = ""
	_render_content()


## 鼠标/触控点卡：还没进分配时只选卡（进分配），已在分配时点别的卡只移光标，
## 点当前卡才加一点。与确认框的「先移光标、再确认」一致。
func _stage_status_attribute(index: int) -> void:
	if status_confirmation_open:
		return
	if not status_allocation_open:
		_select_status_attribute(index)
		return
	if index != selected_status_attribute:
		selected_status_attribute = index
		notice = ""
		_render_content()
		return
	_stage_status_allocation()


func _stage_status_allocation() -> void:
	var result := Menu.status_allocation_preview(story_progress,
		pending_status_allocation, selected_status_attribute)
	if not result.get("ok", false):
		notice = str(result.get("error", "能力点暂不可分配"))
	else:
		pending_status_allocation = result["pending"]
		notice = ""
	_render_content()


## 原生 `Menu_Status_mKeyPressed` 层 5：CLR 在有待分配点时开确认窗
## （`Menu_win_Box2_DrawSelect`，fxt 170，光标初值 1 = 「否」）。
func _open_status_confirmation() -> void:
	if status_confirmation_open or pending_status_allocation.all(func(value: int) -> bool: return value == 0):
		return
	status_confirmation_open = true
	_pages.status_confirmation.present_confirmation(_menu_text(170))
	_pages.status_confirmation.show()
	_pages.status_confirmation.open_window()
	_render_content()


## 确认窗的「否」/CLR：只把待分配点退回去（原生 `Param_abilInit()`），关窗后仍停在能力分配页。
func _cancel_status_confirmation() -> void:
	if not status_confirmation_open or _pages.status_confirmation.is_transitioning():
		return
	_close_status_confirmation()


## 关确认窗并清掉待分配点；`status_allocation_open` / `status_navigation_open` 不动，
## 所以无论是／否都回到能力分配页继续加点，不会自动退回 Status 顶层。
func _close_status_confirmation() -> void:
	status_confirmation_open = false
	pending_status_allocation = [0, 0, 0]
	notice = ""
	_pages.status_confirmation.close_window()
	_render_content()


## 确认窗回「是」：`Param_abilApply()` 把待分配点写进能力值与可用点数；关窗后仍留在分配页。
func _resolve_status_confirmation(accepted: bool) -> void:
	if not status_confirmation_open:
		return
	if not accepted:
		_close_status_confirmation()
		return
	var result := Menu.apply_status_allocation(story_progress,
		pending_status_allocation)
	if not result.get("ok", false):
		_close_status_confirmation()
		notice = str(result.get("error", "能力点应用失败"))
		return
	story_progress = result["progress"]
	_close_status_confirmation()
	progress_changed.emit(story_progress.duplicate(true))


## 菜单收起／重绑时把确认窗直接落回稳态，不留半开动画。
func _reset_status_confirmation() -> void:
	var confirmation: Variant = _pages.get("status_confirmation")
	if not is_instance_valid(confirmation):
		return
	if confirmation.has_method("stop_transition"):
		confirmation.stop_transition()
	confirmation.hide()


func _select_party_slot(index: int) -> void:
	if party_actions_open or party_equip_open or party_details_open or party_discard_open \
			or index < 0 or index >= _pages.party.slot_count():
		return
	party_navigation_open = true
	selected_party_member_index = index
	notice = ""
	_render_content()


func _select_party_equipment(index: int) -> void:
	if not party_equip_open or _pages.party_equipment.window.is_transitioning() \
			or index < 0 or index >= _pages.party_equipment.slot_count():
		return
	selected_equipment_index = index
	notice = ""
	_render_content()
