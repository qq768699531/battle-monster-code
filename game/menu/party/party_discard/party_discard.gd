extends "res://game/menu/item/item_select/item_select.gd"
## PARTY 丢弃确认：直接复用通用物品数量／确认框，不再自己画一套窗口。
## 业务状态由 MenuView 订阅 ItemSelect 信号处理；本页面只呈现目标成员。

var host: Control
var _was_open := false


func _ready() -> void:
	# 正文由共用的丢弃框组件提供，先挂进窗口再初始化数量／确认交互。
	$Window.set_content($Body)
	host = get_parent()
	super._ready()
	visible = false


func render() -> void:
	var opening: bool = host.party_discard_open
	if opening and not _was_open:
		var member: Dictionary = host.party_discard_target
		present_entity(host._assets, host.gameplay_catalog, Content.MONSTER,
			int(member.nativeArguments[0]), host._menu_text(82), host._menu_text(85),
			host._menu_text(86), 1, 1, 1)
		# 精灵丢弃不选数量，默认落在「否」。
		selected = 1
		_render()
	_was_open = opening
	visible = opening


func confirm() -> void:
	_confirm()
