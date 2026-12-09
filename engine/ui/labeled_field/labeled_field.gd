extends Control
## 带标题块的原生字段。类型描述页面可执行的操作，业务输入和选择由宿主处理。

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
	if is_instance_valid(_mounted_content):
		if _mounted_content.get_parent() == _content:
			_content.remove_child(_mounted_content)
		else:
			_mounted_content.hide()
	_mounted_content = content
	_value.visible = content == null
	if content != null:
		if content.get_parent() == null:
			_content.add_child(content)
			content.position = Vector2.ZERO
		else:
			content.global_position = _content.global_position
