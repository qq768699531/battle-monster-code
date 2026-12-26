extends Node2D
## 设置页单行。
@onready var panel: Control = $Panel
@onready var content = $Content

signal interaction(setting: Setting, action: Interaction)

enum Setting { SPEED, SOUND, VOLUME, VIBRATION, DISPLAY, CHEAT }
enum Interaction { SELECT, DECREASE, INCREASE, RELEASE }

@export var setting: Setting = Setting.SPEED


func configure(catalog: Object) -> void:
	content.configure(catalog)


func present(values: Dictionary, selected: int, arrows: Array[Texture2D],
		inactive: Array[Texture2D], interactive: bool) -> void:
	var active := int(setting) == selected
	var arrow_filter := Control.MOUSE_FILTER_IGNORE
	var select_filter := Control.MOUSE_FILTER_IGNORE
	if interactive and active:
		arrow_filter = Control.MOUSE_FILTER_STOP
	if interactive and not active:
		select_filter = Control.MOUSE_FILTER_STOP
	$Decrease.mouse_filter = arrow_filter
	$Increase.mouse_filter = arrow_filter
	$Select.mouse_filter = select_filter
	panel.call("present", "", active)
	var narrow := setting in [Setting.SPEED, Setting.VOLUME, Setting.VIBRATION]
	$NarrowTrack.visible = narrow
	$WideTrack.visible = not narrow
	content.present(int(setting), values, active, arrows, inactive)


func _on_decrease_input(event: InputEvent) -> void:
	_handle_input(event, Interaction.DECREASE)


func _on_increase_input(event: InputEvent) -> void:
	_handle_input(event, Interaction.INCREASE)


func _on_select_input(event: InputEvent) -> void:
	_handle_input(event, Interaction.SELECT)


func _handle_input(event: InputEvent, action: Interaction) -> void:
	if event is InputEventMouseButton:
		if event.button_index != MOUSE_BUTTON_LEFT or event.device == InputEvent.DEVICE_ID_EMULATION:
			return
	elif not event is InputEventScreenTouch:
		return
	if event is InputEventScreenTouch and event.canceled:
		interaction.emit(setting, Interaction.RELEASE)
	elif event.pressed:
		interaction.emit(setting, action)
	else:
		interaction.emit(setting, Interaction.RELEASE)
