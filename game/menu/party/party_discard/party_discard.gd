extends "res://engine/ui/item_select/item_select.gd"
## PARTY 丢弃确认：直接复用通用物品数量／确认框，不再自己画一套窗口。

const SlotFrame = preload("res://game/menu/party/slot_frame/slot_frame.gd")

var host: Control
var _was_open := false


func _ready() -> void:
	# 场景复用的是 `item_discard.tscn`：`Body` 是对话框根的直接子节点，
	# 要像 `item_discard.gd` 一样挂进 `Window/Content`，否则继承来的
	# `_render()`／`_render_item()` 找 `Window/Content/Body/...` 全是 null。
	$Window.set_content($Body)
	host = get_parent()
	super._ready()
	visible = false


func render() -> void:
	var opening: bool = host.party_discard_open
	if opening and not _was_open:
		var member: Dictionary = host.party_discard_target
		var frames: Array[Texture2D] = host._party_frames
		var frame: Texture2D = SlotFrame.frame_of(frames, true, false) if not frames.is_empty() else null
		present_item(host._menu_text(82), host._menu_text(85), host._menu_text(86),
			host._party_icon(member), 1, 1, 1, ConfirmLayout.ItemSelect.DISCARD, 0,
			frame, host._party_grade_color(member))
		# 精灵丢弃不选数量，默认落在「否」。
		selected = 1
		_render()
	_was_open = opening
	visible = opening


func confirm() -> void:
	_confirm()


func _step_changed() -> void:
	host.selected_party_discard = selected


func _accept(_count: int) -> void:
	var members: Array = host.story_progress.monsters
	var index: int = host.party_discard_index
	if index < 0 or index >= members.size() or members[index] != host.party_discard_target:
		host.notice = "所选成员已变化，未丢弃；请取消后重新选择。"
	else:
		var result: Dictionary = host.Menu.discard_party_member(host.story_progress, index)
		if not result.ok:
			host.notice = str(result.error)
		else:
			host.notice = ""
			host.progress_changed.emit(host.story_progress.duplicate(true))
	host.party_discard_open = false
	host.party_discard_index = -1
	host.party_discard_target = {}
	host.selected_party_discard = 1
	_was_open = false
	host._render_content()


func _cancel() -> void:
	host.party_discard_open = false
	host.party_discard_index = -1
	host.party_discard_target = {}
	host.selected_party_discard = 1
	host.notice = ""
	_was_open = false
	host._render_content()
