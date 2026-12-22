extends "res://game/menu/party/party_presentation_host.gd"
## 挂单等外部精灵记录的只读宿主；完整情报直接复用 party_detail，不复制布局或计算公式。
## 开合和输入锁均由详细情报窗口负责，收窗完成后才通知宿主返回原列表。

signal closed

const Footer = preload("res://engine/ui/window_footer/window_footer.gd")
const TouchControls = preload("res://game/field/runtime/touch_controls/touch_controls.gd")
const WindowTransition = preload("res://engine/ui/window_transition/window_transition.gd")
const Story = preload("res://game/field/runtime/story_runtime/story.gd")
const TOGGLE_KEY := 48

## EFC_mainTouchSTYLE:302–322。买入详情 131／259 使用窗外方向盘与 CLR，
## 卖出详情 4226／4354 在窗口内画 BACK，切换装备不改变返回键位置。
@export var external_arrows_back := false
var last_error := ""
@onready var detail: Control = $Detail
@onready var _back_hit: Button = $BackHit


func configure(catalog: Object) -> bool:
	if not configure_presentation(catalog) or not detail.window.configure_footer(
			catalog, WindowTransition.FooterSlot.RIGHT, Footer.Glyph.BACK):
		last_error = "Monster detail resources are unavailable."
		push_error(last_error)
		return false
	return true


func open_member(source: Dictionary) -> void:
	if is_active():
		return
	var member := source.duplicate(true)
	Story.migrate_legacy_monster(member)
	story_progress = {"monsters": [member], "monsterCapacity": 1, "partyOrder": []}
	selected_party_member_index = 0
	selected_party_detail_skill = 0
	party_equipment_display_open = false
	party_details_open = true
	show()
	detail.show()
	_render_content()
	detail.window.open_window()


func is_active() -> bool:
	return party_details_open or detail.window.is_transitioning()


func handle_key(key: int) -> void:
	match key:
		TouchCode.Key.BACK:
			detail.handle_key("Escape")
		TouchCode.Pad.LEFT:
			detail.handle_key("ArrowLeft")
		TouchCode.Pad.RIGHT:
			detail.handle_key("ArrowRight")
		TOGGLE_KEY:
			detail.handle_key("0")


func _render_content() -> void:
	if party_details_open:
		detail._render_party_detail()


func _request_close() -> void:
	detail.handle_key("Escape")


func _on_phase_changed(phase: int) -> void:
	if not is_node_ready():
		return
	var stable := phase == WindowTransition.BoxPhase.STABLE
	_back_hit.visible = stable and not external_arrows_back
	detail.window.set_footer_visible(WindowTransition.FooterSlot.RIGHT, _back_hit.visible)
	$TouchKeys.present(TouchControls.Style.ARROWS_BACK if stable and external_arrows_back else
		TouchControls.Style.NONE, 0)


func _on_closed() -> void:
	hide()
	closed.emit()
