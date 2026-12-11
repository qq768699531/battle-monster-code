extends Control
## 调试入口只组合现有窗口、图鉴、队伍选择和数量框；数据变更留在本页。

signal closed
signal changed
signal direction_pad_enabled_changed(enabled: bool)

const Book = preload("res://game/collection/book_records/book_records.gd")
const MonsterTraits = preload("res://game/monsters/monster_traits/monster_traits.gd")
const MonsterState = preload("res://game/monsters/monster_state/monster_state.gd")
const RewardGrant = preload("res://game/rewards/reward_grant/reward_grant.gd")
const MessageStack = preload("res://engine/ui/message_stack/message_stack.gd")
const WindowTransition = preload("res://engine/ui/window_transition/window_transition.gd")
const ItemSelect = preload("res://game/menu/item/item_select/item_select.gd")
const MonsterAcquisition = preload("res://game/monsters/monster_acquisition/monster_acquisition.gd")

enum Page { MENU, MONSTER, ITEMS, SKILL, MONEY, PARTY }
const LABELS := ["获得精灵", "获得物品", "获得技能书", "获得金币", "修改精灵"]
const OPTION_PAGES := [Page.MONSTER, Page.ITEMS, Page.SKILL, Page.MONEY, Page.PARTY]

@onready var _window: Control = $Window
@onready var _body: Control = $Body
@onready var _rows: Array[Button] = [$Body/Option0, $Body/Option1, $Body/Option2,
	$Body/Option3, $Body/Option4]
@onready var _monster: Control = $Monster
@onready var _items: Control = $Items
@onready var _skill: Control = $Skill
@onready var _party: Control = $Party
@onready var _amount: Control = $Amount
@onready var _money: Control = $Money

var _story: StoryRuntime
var _assets: Node
var _catalog: GameplayData
var _page := Page.MENU
var _pending := Page.MENU
var _cursor := 0
var _party_cursor := 0
var _item_id := -1
var _closing := false


func _ready() -> void:
	_window.set_content(_body)
	_window.set_body_content(_body)
	_window.transition_finished.connect(_menu_transition_finished)
	for index in _rows.size():
		_rows[index].pressed.connect(_row_pressed.bind(index))
	_monster.selected.connect(_grant_monster)
	_skill.selected.connect(_grant_skill)
	_items.selected.connect(_select_item)
	_monster.back_requested.connect(_return_to_menu)
	_skill.back_requested.connect(_return_to_menu)
	_items.back_requested.connect(_return_to_menu)
	_monster.window.transition_finished.connect(_child_transition_finished)
	_skill.window.transition_finished.connect(_child_transition_finished)
	_items.window.transition_finished.connect(_child_transition_finished)
	_party.presentation_window().transition_finished.connect(_child_transition_finished)
	_party.presentation_window().footer_input.connect(_party_footer_input)
	_party.presentation_window().set_footer_interactive(WindowTransition.FooterSlot.LEFT, true)
	_party.presentation_window().set_footer_interactive(WindowTransition.FooterSlot.RIGHT, true)
	_party.focused.connect(_party_focused)
	_party.selected.connect(_party_selected)
	_amount.decided.connect(_amount_decided)
	_amount.cancelled.connect(_amount_cancelled)
	_money.decided.connect(_money_decided)
	_money.cancelled.connect(_amount_cancelled)
	_money.editing_changed.connect(_money_editing_changed)


func present(story: StoryRuntime, assets: Node) -> void:
	_story = story
	_assets = assets
	_catalog = assets.load_gameplay_catalog()
	if _catalog == null or not _party.configure(assets):
		push_error("调试菜单无法加载玩法目录或队伍页面")
		closed.emit()
		return
	_page = Page.MENU
	_pending = Page.MENU
	_cursor = 0
	_closing = false
	_window.set_title("调试")
	_render_menu()
	show()
	_window.open_window()


func presentation_window() -> Control:
	return _window


func handle_key(key: String) -> bool:
	if _money.visible:
		return _money.handle_key(key)
	if _amount.visible:
		return _amount.handle_key(key)
	if _closing:
		return true
	match _page:
		Page.MENU:
			if _window.is_transitioning():
				return true
			match key:
				"ArrowUp", "ArrowDown":
					var direction := 1
					if key == "ArrowUp":
						direction = -1
					_cursor = posmod(_cursor + direction, LABELS.size())
					_render_menu()
				"Enter", "Space":
					_choose()
				"Escape", "Backspace":
					_closing = true
					_window.close_window()
				_:
					return false
		Page.MONSTER:
			return _monster.handle_key(key)
		Page.ITEMS:
			return _items.handle_key(key)
		Page.SKILL:
			return _skill.handle_key(key)
		Page.PARTY:
			if _party.presentation_window().is_transitioning():
				return true
			match key:
				"ArrowLeft", "ArrowRight", "ArrowUp", "ArrowDown":
					var step: int = {"ArrowLeft": -1, "ArrowRight": 1, "ArrowUp": -6, "ArrowDown": 6}[key]
					var capacity := maxi(1, int(_story.progress.monsterCapacity))
					_party_cursor = posmod(_party_cursor + step, ((capacity + 5) / 6) * 6)
					_render_party()
				"Enter", "Space":
					_party_selected(_party_cursor)
				"Escape", "Backspace":
					_return_to_menu()
				_:
					return false
	return true


func _render_menu() -> void:
	for index in _rows.size():
		_rows[index].present(LABELS[index], index == _cursor)


func _row_pressed(index: int) -> void:
	if _page != Page.MENU or _window.is_transitioning() or _amount.visible or _money.visible:
		return
	if _cursor == index:
		_choose()
	else:
		_cursor = index
		_render_menu()


func _choose() -> void:
	_pending = OPTION_PAGES[_cursor]
	if _pending == Page.MONEY:
		var remaining: int = RewardGrant.MONEY_MAX - _story.progress.parameter.moneyBalance
		if remaining <= 0:
			MessageStack.notify(-1, "金币已达到上限")
			return
		_page = Page.MONEY
		_money.open_dialog(_assets, remaining)
		return
	_window.close_window()


func _menu_transition_finished(opened: bool) -> void:
	if opened:
		return
	if _closing:
		hide()
		closed.emit()
		return
	_page = _pending
	var knowledge := {Book.BOOK_MONSTERS: range(Book.MONSTER_TOTAL),
		Book.BOOK_SKILLS: range(Book.SKILL_TOTAL)}
	match _page:
		Page.MONSTER:
			_monster.present(_assets, _catalog, knowledge)
		Page.ITEMS:
			_items.present(_assets, _catalog)
		Page.SKILL:
			_skill.present(_assets, _catalog, knowledge)
		Page.PARTY:
			_party_cursor = 0
			_party.show()
			_render_party(WindowTransition.BoxPhase.BAR_FADED)


func _return_to_menu() -> void:
	if _closing:
		return
	_closing = true
	match _page:
		Page.MONSTER:
			_monster.window.close_window()
		Page.ITEMS:
			_items.window.close_window()
		Page.SKILL:
			_skill.window.close_window()
		Page.PARTY:
			_party.presentation_window().close_window()


func _child_transition_finished(opened: bool) -> void:
	if opened or not _closing:
		return
	match _page:
		Page.MONSTER: _monster.hide()
		Page.ITEMS: _items.hide()
		Page.SKILL: _skill.hide()
		Page.PARTY: _party.hide()
	_closing = false
	_page = Page.MENU
	_pending = Page.MENU
	_window.open_window()


func _grant_monster(species: int) -> void:
	var record := {"species": species, "level": 1, "nativeArguments": [species, 1, 0, -1, 0],
		"nickname": 0, "experience": 0, "feel": 0, "food": MonsterState.FOOD_MAX,
		"brainCurrent": MonsterTraits.BRAIN_CURRENT_INITIAL, "brainLimit": MonsterTraits.BRAIN_LIMIT}
	var outcome: MonsterAcquisition.Outcome = MonsterAcquisition.check(_story.progress, record,
		_catalog)
	if outcome == MonsterAcquisition.Outcome.INVALID_DATA:
		return
	if outcome == MonsterAcquisition.Outcome.BAG_FULL:
		MessageStack.notify(-1, "怪物背包已满，精灵没有入包")
		return
	var obtained: MonsterAcquisition.Outcome = _story.capture_monster(record)
	if obtained != MonsterAcquisition.Outcome.OBTAINED:
		push_error("精灵入包检查通过后仍未入包：%d" % obtained)
		return
	changed.emit()


func _grant_skill(item_id: int) -> void:
	if not _story._add_inventory_item(item_id, 1):
		MessageStack.notify(-1, "技能书无法放入背包")
		return
	changed.emit()


func _select_item(item_id: int) -> void:
	if _page != Page.ITEMS or _amount.visible or _closing or _items.window.is_transitioning():
		return
	_item_id = item_id
	_amount.present_entity(_assets, _catalog, ItemSelect.Content.ITEM, item_id,
		"获得物品", _assets.text_message(Msg.SOURCE, Msg.Id.ANSWER_YES),
		_assets.text_message(Msg.SOURCE, Msg.Id.ANSWER_NO),
		ItemSelect.MAX_ITEM_QUANTITY)


func _amount_cancelled() -> void:
	if _page == Page.MONEY:
		_page = Page.MENU


func _money_editing_changed(editing: bool) -> void:
	direction_pad_enabled_changed.emit(not editing)


func _amount_decided(quantity: int) -> void:
	if not _story._add_inventory_item(_item_id, quantity):
		MessageStack.notify(-1, "物品无法放入背包")
		return
	changed.emit()


func _money_decided(quantity: int) -> void:
	RewardGrant.money(_story.progress, quantity)
	_page = Page.MENU
	changed.emit()


func _render_party(state := WindowTransition.BoxPhase.STABLE) -> void:
	var slots: Array = []
	for index in _story.progress.monsters.size():
		slots.append({"index": index})
	_party.present_player(_story.progress, slots, _party_cursor, false, state, "修改精灵")


func _party_focused(index: int) -> void:
	if _page != Page.PARTY or _closing or _party.presentation_window().is_transitioning():
		return
	_party_cursor = index
	_render_party()


func _party_footer_input(slot: int, event: InputEvent) -> void:
	if _page != Page.PARTY or _closing or _party.presentation_window().is_transitioning():
		return
	var mouse_press: bool = event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT \
		and event.device != InputEvent.DEVICE_ID_EMULATION and event.pressed
	var touch_press: bool = event is InputEventScreenTouch and event.pressed and not event.canceled
	if not mouse_press and not touch_press:
		return
	if slot == WindowTransition.FooterSlot.LEFT:
		_party_selected(_party_cursor)
	elif slot == WindowTransition.FooterSlot.RIGHT:
		_return_to_menu()


func _party_selected(index: int) -> void:
	if index < 0 or index >= _story.progress.monsters.size():
		return
	var member: Dictionary = _story.progress.monsters[index]
	if not member.get("nickname") is int or int(member.nickname) not in range(MonsterTraits.NICKNAMES.size()):
		push_error("精灵词条编号无效：%s" % member.get("nickname"))
		return
	member.nickname = (member.nickname + 1) % MonsterTraits.NICKNAMES.size()
	_render_party()
	changed.emit()
