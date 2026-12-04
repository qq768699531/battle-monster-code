extends Control
## 带可替换内容和右侧图标／数字的列表行；业务数据由调用方准备。

@export var sender_icon: Texture2D
@onready var _background: Control = $Background
@onready var _content: Control = $Content
@onready var _icon: TextureRect = $SenderIcon
@onready var _number: Control = $SenderNumber
var _mounted_content: Control


func _ready() -> void:
	_icon.texture = sender_icon


func set_content(content: Control) -> void:
	if content == _mounted_content:
		return
	if is_instance_valid(_mounted_content):
		_content.remove_child(_mounted_content)
	_mounted_content = content
	if content != null:
		if content.get_parent() == null:
			_content.add_child(content)
		else:
			content.reparent(_content, false)
		content.position = Vector2.ZERO


func present(number: String, selected: bool) -> void:
	_background.present("", selected)
	_number.present(number)
