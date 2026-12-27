extends "res://tests/unit/gut_case.gd"

## 野外传送场景：离开与落地时的输入隔离、接触传送格的选择与去重、受阻时提示和移动。

const Story = preload("res://game/field/runtime/story_runtime/story.gd")
const StoryBattle = preload("res://game/field/runtime/story_battle/story_battle.gd")
const FieldRuntime = preload("res://game/field/runtime/field_runtime/field_runtime.gd")
const BLOCKED_MOTION: int = -2

class WarpField:
	extends "res://game/field/runtime/field_runtime/field_runtime.gd"

	var hero := {"id": 0, "action": FieldAction.Hero.IDLE}
	var interactions := 0

	func _actor(_id: int) -> Dictionary:
		return hero

	func _sync_actors() -> void:
		pass

	func _refresh() -> void:
		pass

	func _facing_npc(_hero: Dictionary) -> Dictionary:
		return {"id": 1}

	func _talk_to_npc(_hero: Dictionary, _actor_data: Dictionary) -> bool:
		interactions += 1
		return true


class CoveredField extends FieldRuntime:
	func _sync_quest_icons() -> void:
		pass


class ActorList extends Node2D:
	var counts: Array[int] = []

	func sync(actors: Array, _bindings: Array) -> void:
		counts.append(actors.size())

	func set_story_presentation_active(_active: bool) -> void:
		pass


func test_covered_rebuild_waits_for_event_end() -> void:
	var field: CoveredField = CoveredField.new()
	autofree(field)
	var actors: ActorList = ActorList.new()
	field.add_child(actors)
	field._actors = actors
	field.story = Story.new(null, Story.initial_progress(0, 2), StoryBattle)
	field.story.map = {"info": {}}
	var progress: Dictionary = field.story.progress
	progress.actors = [{"id": 0, "x": 1.0, "y": 2.0}]
	progress.monsters = [{"species": 1}]
	progress.partyOrder = [0]
	field._sync_actors()
	progress.cursor = 1
	field._mark_event_screen_black()
	field._mark_event_screen_black()
	field.story._emit("summons-removed")
	field.story._emit("summons-rebuilt")
	assert_true(field._drain_effects())
	field._finish_event_cover()
	assert_eq(actors.counts, [2, 1, 1, 1], "黑屏中销毁与重建均不露出跟随者")
	progress.cursor = 0
	field._finish_event_cover()
	field._finish_event_cover()
	assert_eq(actors.counts, [2, 1, 1, 1, 2], "事件结束只恢复一次")


class ContactField extends WarpField:
	var entered: Dictionary = {}
	var cancelled: Array[int] = []

	func _enter_warp(warp: Dictionary) -> bool:
		entered = warp
		return true

	func _cancel_field_motion(effect_id: int, _commit_position: bool = true) -> void:
		cancelled.append(effect_id)


class MessageAssets extends Node:
	func text_message(_source: String, _message_id: int) -> String:
		return "temporarily unavailable"


class BlockedBar extends Control:
	var presentations: int = 0

	func present(_text: String, _source: int) -> void:
		presentations += 1


class BlockedWarpField extends FieldRuntime:
	var hero: Dictionary = {"id": 0, "x": 2.2, "y": 1.1}

	func _actor(_id: int) -> Dictionary:
		return hero


func test_warp_blocks_keyboard_and_touch_until_arrival_finishes() -> void:
	var field := WarpField.new()
	field.story = Story.new(null, Story.initial_progress(0, 2), StoryBattle)
	field.story.map = {"info": {"map_group": 0}}
	field._begin_pending_warp(1, 2, 3)
	field.press(KEY_ENTER)
	field._press_field_key(TouchCode.Key.OK)
	assert_eq(field.interactions, 0, "离开动画期间不响应交互")
	assert_eq(field._field_touch_style(), 0, "离开动画期间隐藏野外按键")

	field._pending_warp = {}
	field.hero.action = FieldAction.Hero.ARRIVE
	field.press(KEY_ENTER)
	field._press_field_key(TouchCode.Key.OK)
	assert_eq(field.interactions, 0, "换图后落地动画期间不响应交互")
	assert_eq(field._field_touch_style(), 0, "落地动画期间隐藏野外按键")

	field._on_actor_animation_finished(0)
	field.press(KEY_ENTER)
	field._press_field_key(TouchCode.Key.OK)
	assert_eq(field.interactions, 2, "落地动画结束后恢复交互")
	assert_ne(field._field_touch_style(), 0, "落地动画结束后恢复野外按键")
	field.story.dispose()
	field.free()


func test_blocked_warp_warns_on_entry_without_stopping_or_repeating_inside() -> void:
	var field: BlockedWarpField = BlockedWarpField.new()
	field.story = Story.new(null, Story.initial_progress(0, 2), StoryBattle)
	field.story.map = {"id": 41, "info": {"warps": [
		{"tile_x": 3, "tile_y": 1, "destination_map_id": 42,
			"destination_tile_x": 4, "destination_tile_y": 5},
	]}}
	field.story.progress.warpEnabled["42"] = false
	var assets: MessageAssets = MessageAssets.new()
	var bar: BlockedBar = BlockedBar.new()
	field._assets = assets
	field._warp_blocked_bar = bar
	field._walk_tile = Vector2i(2, 1)
	field._motions[BLOCKED_MOTION] = {"actor": field.hero, "kind": "manual"}

	field._follow_walk_tile(field.hero, BLOCKED_MOTION)
	await wait_process_frames(2)
	assert_true(field._motions.has(BLOCKED_MOTION), "A blocked transition must not cancel field movement")
	assert_eq(bar.presentations, 1, "Entering a blocked warp warns once")
	field.hero.x = 2.4
	field._follow_walk_tile(field.hero, BLOCKED_MOTION)
	await wait_process_frames(2)
	assert_true(field._motions.has(BLOCKED_MOTION), "Remaining inside a blocked warp must not stop movement")
	assert_eq(bar.presentations, 1, "Remaining inside does not repeat the warning")
	field.hero.x = 1.0
	field._walk_tile = Vector2i(1, 1)
	field._follow_walk_tile(field.hero, BLOCKED_MOTION)
	await wait_process_frames(2)
	assert_eq(bar.presentations, 1, "Leaving the warp does not warn")
	field.hero.x = 2.2
	field._walk_tile = Vector2i(2, 1)
	field._follow_walk_tile(field.hero, BLOCKED_MOTION)
	await wait_process_frames(2)
	assert_true(field._motions.has(BLOCKED_MOTION))
	assert_eq(bar.presentations, 2, "Re-entering the warp evaluates and warns again")
	field.story.dispose()
	assets.free()
	bar.free()
	field.free()


func test_warp_contact_picks_nearest_overlap_once_per_contact() -> void:
	var field: ContactField = ContactField.new()
	field.story = Story.new(null, Story.initial_progress(0, 2), StoryBattle)
	field.story.map = {"id": 0, "info": {"warps": [
		{"tile_x": 3, "tile_y": 1},
		{"tile_x": 2, "tile_y": 2},
	]}}
	const MOTION: int = 7
	field._motions[MOTION] = {"actor": field.hero, "kind": "manual"}
	field.hero.x = 2.2
	field.hero.y = 1.1
	field._walk_tile = Vector2i(2, 1)
	field._follow_walk_tile(field.hero, MOTION)
	assert_true(field.entered.is_empty(), "物理位置回调内不直接传送")
	await wait_process_frames(2)
	assert_eq(field.entered, {"tile_x": 3, "tile_y": 1}, "相交多个传送格时选择距离最近者")
	assert_eq(field.cancelled, [MOTION], "传送成功后才结束这次移动")
	field.entered = {}
	field._follow_walk_tile(field.hero, MOTION)
	await wait_process_frames(2)
	assert_true(field.entered.is_empty(), "同一次接触不重复触发")
	field.hero.x = 1.0
	field.hero.y = 1.0
	field._walk_tile = Vector2i(1, 1)
	field._follow_walk_tile(field.hero, MOTION)
	await wait_process_frames(2)
	assert_true(field.entered.is_empty(), "没有相交时不能触发传送")
	field.hero.x = 2.2
	field._walk_tile = Vector2i(2, 1)
	field._follow_walk_tile(field.hero, MOTION)
	await wait_process_frames(2)
	assert_eq(field.entered, {"tile_x": 3, "tile_y": 1},
		"被挡住但仍接触传送格时仍检查传送")
	field.story.dispose()
	field.free()


## W065–067，Map_warpProc。相交距离相同时保留首条。
func test_world_overlapping_warp_choice() -> void:
	for px in [32, 33]:
		var field := ContactField.new()
		field.story = Story.new(null, Story.initial_progress(0, 2), StoryBattle)
		field.story.map = {"id": 0, "info": {}}
		field.hero.x = (px - 8) / 16.0
		field.hero.y = 1.0
		field._walk_tile = Vector2i(1, 1)
		field._motions[7] = {"actor": field.hero, "kind": "manual"}
		assert_false(field._follow_walk_tile(field.hero, 7))
		field.story.map.info.warps = []
		assert_false(field._follow_walk_tile(field.hero, 7))
		field.story.map.info.warps = [{"tile_x": 1, "tile_y": 1}, {"tile_x": 2, "tile_y": 1}]
		assert_true(field._follow_walk_tile(field.hero, 7))
		await wait_process_frames(2)
		assert_eq(field.entered, {"tile_x": 1 if px == 32 else 2, "tile_y": 1})
		field.story.dispose()
		field.free()


## W077、W080，Field_Hero_mKeyPressed:18–21、Field_Basic_mKeyPressed:14–37。
class InputField extends WarpField:
	var objects := 0
	var menus := 0
	var books := 0
	var maps := 0

	func _open_world_map() -> void:
		maps += 1

	func _interact_map_object(_hero: Dictionary) -> bool:
		objects += 1
		return true

	func _open_menu() -> void:
		menus += 1

	func _open_book(_knowledge: Dictionary = {}) -> bool:
		books += 1
		return true


func test_world_only_idle_confirmation_prefers_actor() -> void:
	var field := InputField.new()
	field.story = Story.new(null, Story.initial_progress(0, 2), StoryBattle)
	field.story.map = {"info": {"map_group": 0}}
	for action in [0, 1, 2, 3, 4]:
		field.hero.action = action
		field.press(KEY_ENTER)
		field._press_field_key(TouchCode.Key.OK)
		assert_eq([field.interactions, field.objects], [2, 0], str(action))
	field.hero.action = 0
	field._press_field_key(TouchCode.Key.BACK)
	field._press_field_key(FieldRuntime.FieldKey.BOOK)
	assert_eq([field.menus, field.books], [1, 1])
	for group in [5, 6]:
		field.story.map.info.map_group = group
		field._press_field_key(FieldRuntime.FieldKey.MAP)
		assert_eq(field.maps, 1)
	field.story.dispose()
	field.free()


## W086–087。状态25、26对应进岛请求，终章同图但无访问请求。
func test_warp_prompt_routes_board_and_back_once() -> void:
	var prompt := preload("res://game/field/map/warp_confirm/warp_confirm.tscn").instantiate()
	add_child_autofree(prompt)
	watch_signals(prompt)
	assert_false(prompt.visible)
	for key in ["Enter", "Escape"]:
		assert_true(prompt.open(AssetCatalog))
		assert_false(prompt.open(AssetCatalog))
		prompt.window.advance_transition(0.3)
		assert_true(prompt.handle_key(key))
		assert_true(prompt.closing())
		prompt.handle_key(key)
		prompt.window.advance_transition(0.3)
		assert_false(prompt.visible)
	assert_signal_emit_count(prompt, "board_requested", 1)
	assert_signal_emit_count(prompt, "close_requested", 1)
	assert_signal_emit_count(prompt, "closed", 2)


## 地图页脚仍可点到时，按当前子状态处理确认和取消。
func test_warp_world_footer_routes_to_map_and_confirmation() -> void:
	var viewport := SubViewport.new()
	viewport.size = Vector2i(400, 240)
	add_child_autofree(viewport)
	var page := preload("res://game/field/map/warp_world/warp_world.tscn").instantiate()
	viewport.add_child(page)
	watch_signals(page)
	assert_true(page.open(AssetCatalog, AssetCatalog.load_world_map(), 6, 15, 15, {}, {"6": true}))
	var window: Control = page.window
	var ok: int = window.FooterSlot.LEFT
	var back: int = window.FooterSlot.RIGHT
	window.advance_transition(0.5)
	assert_true(window.footer_available(ok))
	assert_true(window.footer_available(back))
	_tap_footer(window, ok)
	assert_eq(page.page, page.Page.CONFIRM)
	var dialog := UiWindows.top(UiWindows.Kind.DIALOG)
	assert_not_null(dialog)
	if dialog == null:
		return
	dialog.advance_transition(0.5)
	assert_true(window.footer_available(ok))
	assert_true(window.footer_available(back))
	_tap_footer(window, back)
	dialog.advance_transition(0.5)
	assert_signal_not_emitted(page, "move_requested")
	assert_eq(page.page, page.Page.MAP)
	assert_signal_not_emitted(page, "close_requested")
	_tap_footer(window, back)
	assert_signal_emit_count(page, "close_requested", 1)
	_tap_footer(window, ok)
	dialog.advance_transition(0.5)
	_tap_footer(window, ok, true)
	assert_signal_emitted_with_parameters(page, "move_requested", [6, 15, 15])
	assert_false(window.footer_available(ok))
	assert_false(window.footer_available(back))


func test_world_airship_entry_modes() -> void:
	for sample in [[0, false], [1, false], [3, false], [5, false], [6, false], [0, true]]:
		var field := WarpField.new()
		field.story = Story.new(null, Story.initial_progress(0, 2), StoryBattle)
		field.story.map = {"id": 97, "info": {"map_group": sample[0]}}
		field._assets = AssetCatalog
		field._windows = Node2D.new()
		add_child(field._windows)
		field._visiting_island = sample[1]
		assert_eq(field._open_warp_confirm(), sample[0] < 6 and not sample[1], str(sample))
		# 每个样本独立拥有弹窗，不能把前一个样本的确认框留在全局窗口队列。
		field._windows.free()
		field.story.dispose()
		field.free()
