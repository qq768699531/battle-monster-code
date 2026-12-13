extends Node
## Web-only benchmark fixture: the production field is rendered in a fixed position.
## Measurements are full frame intervals including browser scheduling and VSync.

const FieldScene = preload("res://game/field/runtime/field_runtime/field_runtime.tscn")
const FieldRuntime = preload("res://game/field/runtime/field_runtime/field_runtime.gd")
const Story = preload("res://game/field/runtime/story_runtime/story.gd")
const WorldResources = preload("res://game/field/world_resources/world_resources.gd")
const SAMPLE_FRAMES: int = 240
const WARMUP_FRAMES: int = 60

class Slot extends RefCounted:
	var progress: Dictionary

	func load_slot(_slot: int) -> Dictionary:
		return {"status": "ready", "progress": progress.duplicate(true)}


var _field: FieldRuntime
var _phase: int = 0
var _frame: int = 0
var _previous_us: int = 0
var _intervals: Array[float] = []
var _results: Dictionary = {}


func _ready() -> void:
	var resources: WorldResources = WorldResources.new()
	if not resources.initialize(AssetCatalog):
		push_error("Web 热浪测试资源初始化失败。")
		return
	var slot: Slot = Slot.new()
	slot.progress = Story.initial_progress(0, 2)
	Story.place_hero(slot.progress, 30, Vector2i(12, 12))
	slot.progress.eventId = 65535
	_field = FieldScene.instantiate() as FieldRuntime
	add_child(_field)
	if not _field.start_slot(slot, 0, resources, AssetCatalog):
		push_error("Web 热浪测试地图初始化失败。")
		return
	_field.set_process(false)
	_field._set_heat_haze(false)
	_previous_us = Time.get_ticks_usec()
	JavaScriptBridge.eval("window.heatHazePhase = 'off'")


func _process(_delta: float) -> void:
	if _field == null or _phase >= 2:
		return
	var now_us: int = Time.get_ticks_usec()
	_frame += 1
	if _frame > WARMUP_FRAMES:
		_intervals.append(float(now_us - _previous_us) / 1000.0)
	_previous_us = now_us
	if _frame < WARMUP_FRAMES + SAMPLE_FRAMES:
		return
	var key: String = "off"
	if _phase == 1:
		key = "on"
	_results[key] = {"frame_ms": _intervals}
	_intervals = []
	_frame = 0
	_phase += 1
	if _phase == 1:
		_field._set_heat_haze(true)
		JavaScriptBridge.eval("window.heatHazePhase = 'on'")
	else:
		JavaScriptBridge.eval("window.heatHazeResult = " + JSON.stringify(_results))
		JavaScriptBridge.eval("window.heatHazePhase = 'done'")
