extends Control

@onready var window: Control = $Window
## 道具使用／合成的二级选择窗。
##
## 原生 `Menu_Item_mPaint` 的 quest_layer 9／10（选「使用」的目标、技能书合成）不再调
## `Menu_win_DrawBasic`，而是走 `Menu_Monster_DrawList` 的独立窗。重制里这一层是
## `WindowTransition` 窗口，正文直接放一份 `party.tscn`，渲染、选中、滚动、确认全部由
## `party.gd` 负责，本脚本不复制任何列表／资料逻辑，也不再裁剪界面的任何部件。
##
## 窗口保持原生的 228×214（`Menu_Monster_DrawList`），只容纳队伍页里与精灵相关的中段：
## 立绘、球列表与怪物资料；上下留白按本窗的 `DrawList(rect+8, rect+24)`／
## `Menu_Monster_Draw2(rect+8, rect+73)` 定位，不再沿用 PARTY 页原坐标。
## `Party` 挂在本窗口 `Content` 下并整体上移 13；立绘由 `party.gd` 自己的 `_render_party`
## 驱动（与队伍页共用同一套 `status_portrait` 绘制），窗口不再跨页去驱动别人的立绘。

const Msg = preload("res://engine/ui/msg/msg.gd")

var host: Control
@onready var _party: Control = $Body/Party
@onready var _actions: Control = $Body/Party/ActionAnchor/Actions


## 原生 ItemData.item_action_record：连续使用时锁定道具，背包换行不改变目标。
var item: Dictionary = {}
var selected_index: int:
	get:
		return _party.grid.cursor


func begin_selection(selected: Dictionary) -> void:
	item = selected.duplicate(true)
	_party.begin_selection(0)


func _ready() -> void:
	window.set_content($Body)
	host = get_parent()
	_party.mount_footer(window)
	# 队伍页的 `host` 按父节点取，这里是窗口的 `Content`，改成菜单宿主。
	_party.host = host
	# 动作表按 `get_parent()` 三层取宿主（队伍页 → 菜单），窗内少一层，显式指定。
	_actions.host = host
	window.transition_finished.connect(_transition_finished)


## 菜单确认「使用／合成」后调用。
func open_target() -> void:
	window.set_title(AssetCatalog.text_message(Msg.SOURCE, Msg.Id.ITEM_TARGET_TITLE))
	show()
	window.open_window()


## 取消或结算后调用；关窗动画结束时才隐藏并交还菜单窗框。
func close_target() -> void:
	item = {}
	window.close_window()


func is_active() -> bool:
	return visible


func handle_key(key: String) -> bool:
	if window.is_transitioning():
		return true
	return _party.handle_key(key)


func refresh() -> void:
	_party._render_party()


func _transition_finished(opened: bool) -> void:
	if opened:
		return
	hide()
	host._render_content()
