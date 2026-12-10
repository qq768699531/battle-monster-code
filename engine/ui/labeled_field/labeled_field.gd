extends Control
## 带标题块的原生字段。类型描述页面可执行的操作，业务输入和选择由宿主处理。

const ContentMount = preload("res://engine/ui/content_mount/content_mount.gd")

enum ContentType { DISPLAY, RECIPIENT_ID, MONEY, MONSTER_SELECTION, ITEM_SELECTION }

@export var caption := ""
@export var content_type: ContentType = ContentType.DISPLAY

@onready var _panel: Control = $Panel
@onready var _selection: Control = $Selection
@onready var _caption: Control = $Caption
@onready var _value: Control = $Value
@onready var _content: Control = $Content
var _mounted_content: Control


func present(value: String, selected: bool, editing := false) -> void:
	if editing:
		_panel.border_color = Color("#ff9200")
	elif selected:
		_panel.border_color = Color("#06cae9")
	else:
		_panel.border_color = Color("#196485")
	_selection.visible = selected
	_caption.text = caption
	_value.text = value


func set_content(content: Control) -> void:
	if content == _mounted_content:
		return
	_mounted_content = ContentMount.replace_content(_content, _mounted_content, content)
	_value.visible = content == null
