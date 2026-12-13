extends Control
## 剧情选择使用 228×240 通用窗口；两侧肖像复用对话的立绘播放器，未选一侧停在首帧并灰化。
## 原版在事件选择指令处打开窗口，确认后返回事件分支并存档；这里仅提交选择结果。

signal chosen(index: int)

const PortraitAnimation = preload("res://engine/anim/portrait_animation/portrait_animation.gd")
const GradientButton = preload("res://engine/ui/gradient_button/gradient_button.gd")
const SpriteDirection = preload("res://engine/anim/sprite_direction/sprite_direction.gd")
const PORTRAIT_SCENES: Array[PackedScene] = [
	preload("res://content/actors/portrait/fc02/fc02.tscn"),
	preload("res://content/actors/portrait/fc03/fc03.tscn"),
]
const PORTRAIT_DIRECTIONS: Array[int] = [SpriteDirection.MIRRORED, SpriteDirection.FORWARD]

@onready var _window: Control = $Window
@onready var _body: Control = $Body
@onready var _cards: Array[Control] = [$Body/First, $Body/Second]
@onready var _outlines: Array[Control] = [$Body/First/PortraitOutline, $Body/Second/PortraitOutline]
@onready var _names: Array[Control] = [$Body/First/Name, $Body/Second/Name]
@onready var _backgrounds: Array[Control] = [$Body/First/PortraitClip/Background, $Body/Second/PortraitClip/Background]
@onready var _portraits: Array[PortraitAnimation] = [$Body/First/PortraitClip/Portrait, $Body/Second/PortraitClip/Portrait]
@onready var _buttons: Array[GradientButton] = [$Body/First/Button, $Body/Second/Button]

var _selected: int = 0
var _closing: bool = false


func _ready() -> void:
	_window.set_content(_body)
	_window.set_body_content(_body)
	_window.transition_finished.connect(_on_transition_finished)
	for index: int in range(_cards.size()):
		_cards[index].gui_input.connect(_on_card_input.bind(index))
		if not _portraits[index].present(PORTRAIT_SCENES[index], 0, PORTRAIT_DIRECTIONS[index]):
			push_error("剧情选择肖像加载失败：%s" % PORTRAIT_SCENES[index].resource_path)


func present() -> void:
	_selected = 0
	_closing = false
	_window.set_title(AssetCatalog.text_message(Msg.SOURCE, Msg.Id.STORY_CHOICE_TITLE))
	_names[0].set("text", AssetCatalog.text_message(Msg.SOURCE, Msg.Id.STORY_CHOICE_FIRST))
	_names[1].set("text", AssetCatalog.text_message(Msg.SOURCE, Msg.Id.STORY_CHOICE_SECOND))
	_update_selection()
	show()
	_window.open_window()


func handle_key(key: int) -> void:
	if _closing or _window.is_transitioning():
		return
	if key in [KEY_LEFT, KEY_RIGHT, KEY_UP, KEY_DOWN]:
		_selected = 1 - _selected
		_update_selection()
	elif key in [KEY_ENTER, KEY_KP_ENTER, KEY_SPACE]:
		_submit()


func selected() -> int:
	return _selected


func choice_rects() -> Array[Rect2]:
	var result: Array[Rect2] = []
	for card: Control in _cards:
		result.append(card.get_global_rect())
	return result


func _on_card_input(event: InputEvent, index: int) -> void:
	if _closing or _window.is_transitioning():
		return
	if not (event is InputEventMouseButton or event is InputEventScreenTouch) or not event.pressed:
		return
	if index == _selected:
		_submit()
	else:
		_selected = index
		_update_selection()


func _update_selection() -> void:
	for index: int in range(_outlines.size()):
		var focused: bool = index == _selected
		_outlines[index].visible = focused
		_backgrounds[index].visible = focused
		_portraits[index].set_running(focused, not focused)
		_portraits[index].set_grayscale(not focused)
		_buttons[index].set_selected(focused)


func _submit() -> void:
	_closing = true
	_window.close_window()


func _on_transition_finished(opened: bool) -> void:
	if opened or not _closing:
		return
	_closing = false
	hide()
	chosen.emit(_selected)
