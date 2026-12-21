extends "res://game/prime/title/prime_title_runtime/prime_title_runtime.gd"
## UI-dependent runtime tests advance the actual pages, not a replacement phase clock.

const ViewScene = preload("res://game/prime/startup/prime_view/prime_view.tscn")
var view: Node2D
var _owns_view := true


func _init() -> void:
	_notices[NETWORK] = []
	view = ViewScene.instantiate()
	(Engine.get_main_loop() as SceneTree).root.add_child(view)
	if not view.configure(AssetCatalog):
		push_error(view.last_error)
	_use_manual_players()


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and _owns_view and is_instance_valid(view):
		view.free()


func use_view(value: Node2D) -> void:
	if _owns_view:
		view.free()
	view = value
	_owns_view = false
	_use_manual_players()


func _use_manual_players() -> void:
	view.bind_runtime(self)
	for player: AnimationPlayer in view.find_children("*", "AnimationPlayer", true, false):
		player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL


func present_view() -> void:
	var paint := _paint(0.0)
	paint["modal_state"] = modal_state
	paint["modal_selection"] = modal_selection
	if warning_kind != 0:
		paint["warning_kind"] = warning_kind
		paint["warning_state"] = warning_state
		paint["warning_text"] = warning_text
	view.apply_dialog_requests(take_dialog_requests(paint), paint)
	view.present(paint)


func advance_phases(delta: float) -> void:
	present_view()
	view.advance_presentations(delta)
	apply_presentation(view.presentation_state())
	present_view()


func tick(delta: float) -> Dictionary:
	present_view()
	view.advance_welcome(delta)
	var state: Dictionary = view.presentation_state()
	if state.has("startup_progress"):
		apply_presentation({"startup_progress": state.startup_progress,
			"startup_ready": state.startup_ready})
	var result := super.tick(delta)
	view.apply_dialog_requests(take_dialog_requests(result.paint), result.paint)
	view.present(result.paint)
	var window: Control = view._presented_window()
	if window != null:
		window.advance_transition(delta)
	view._dialogs.advance_presentations(delta)
	apply_presentation(view.presentation_state())
	present_view()
	var paint := _paint(delta)
	if warning_kind != 0:
		paint["warning_kind"] = warning_kind
		paint["warning_state"] = warning_state
		paint["warning_text"] = warning_text
	result["paint"] = paint
	return result
