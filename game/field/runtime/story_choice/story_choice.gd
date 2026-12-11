extends Control

signal chosen(index: int)

@onready var _window: Control = $Window
@onready var _body: Control = $Body
@onready var _cards: Array[Control] = [$Body/First, $Body/Second]
@onready var _outlines: Array[Control] = [$Body/First/Outline, $Body/Second/Outline]
@onready var _names: Array[Control] = [$Body/First/Name, $Body/Second/Name]

var _selected: int = 0
var _closing: bool = false


func _ready() -> void:
	_window.set_content(_body)
	_window.set_body_content(_body)
	_window.transition_finished.connect(_on_transition_finished)
	for index: int in range(_cards.size()):
		_cards[index].gui_input.connect(_on_card_input.bind(index))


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
		_outlines[index].visible = index == _selected


func _submit() -> void:
	_closing = true
	_window.close_window()


func _on_transition_finished(opened: bool) -> void:
	if opened or not _closing:
		return
	_closing = false
	hide()
	chosen.emit(_selected)
