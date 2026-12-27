extends "res://tests/unit/gut_case.gd"

const BagFullIndicator = preload(
	"res://game/inventory/bag_full_indicator/bag_full_indicator.gd")
const BagFullIndicatorScene = preload(
	"res://game/inventory/bag_full_indicator/bag_full_indicator.tscn")
const ItemKind = preload("res://engine/data/item_kind/item_kind.gd")
const RewardGrant = preload("res://game/rewards/reward_grant/reward_grant.gd")
const Story = preload("res://game/field/runtime/story_runtime/story.gd")
const StoryInventory = preload("res://game/field/runtime/story_runtime/story_inventory.gd")
const FieldRuntime = preload("res://game/field/runtime/field_runtime/field_runtime.gd")
const FieldScene = preload("res://game/field/runtime/field_runtime/field_runtime.tscn")
const WorldResources = preload("res://game/field/world_resources/world_resources.gd")
const ItemInventoryRules = preload("res://game/inventory/item_inventory_rules/item_inventory_rules.gd")
const Battle = preload("res://game/battle/combat/battle.gd")

class MemorySlot extends RefCounted:
	var progress: Dictionary

	func load_slot(_slot: int) -> Dictionary:
		return {"status": "ready", "progress": progress.duplicate(true)}

class Drops extends RefCounted:
	var applied := false

	func apply(_progress: Dictionary, add_item: Callable, _emit: Callable) -> Dictionary:
		applied = true
		add_item.call(1003, 1)
		return {"items": [1003], "full": []}


func _field() -> FieldRuntime:
	var resources: WorldResources = WorldResources.new()
	assert_true(resources.initialize(AssetCatalog))
	var slot: MemorySlot = MemorySlot.new()
	slot.progress = Story.initial_progress(0, 2)
	Story.place_hero(slot.progress, 41, Vector2i(3, 2))
	slot.progress.eventId = 65535
	slot.progress.monsters = [{"species": 49, "level": 80,
		"nativeArguments": [49, 80, 0, -1, 0], "nickname": 0, "experience": 0}]
	slot.progress.partyOrder = [0]
	var capacities: Array[int] = [1, 10, 10, 10, 10, 10]
	slot.progress.itemCapacity = capacities
	slot.progress.inventory.clear()
	var field: FieldRuntime = FieldScene.instantiate()
	add_child_autofree(field)
	assert_true(field.start_slot(slot, 0, resources, AssetCatalog))
	field.story.notice_sink = Callable(field.story, "_emit")
	return field


func test_item_bag_warning_tracks_animation_visibility() -> void:
	var indicator: BagFullIndicator = BagFullIndicatorScene.instantiate()
	add_child_autofree(indicator)
	indicator.position = Vector2(55, 39)
	assert_false(indicator.visible, "初始时不显示背包满格警示")
	assert_true(indicator.player.is_playing(), "警示动画由场景自动播放")
	indicator.present(true)
	assert_true(indicator.visible, "任一物品袋满格时显示警示")
	indicator.player.seek(0.0, true)
	assert_eq(indicator.position + indicator.offset, Vector2(54, 25), "普通帧按原始锚点定位")
	assert_eq(indicator.texture.get_size(), Vector2(11, 14))
	indicator.player.seek(0.2, true)
	assert_eq(indicator.position + indicator.offset, Vector2(49, 24), "闪光帧按原始锚点定位")
	assert_eq(indicator.texture.get_size(), Vector2(17, 15))
	assert_almost_eq(indicator.player.current_animation_length, 0.4, 0.001, "默认每帧四个 50ms 基准间隔")
	indicator.present(false)
	assert_false(indicator.visible, "所有物品袋都有空位时隐藏警示")


func test_item_bag_warning_uses_each_bag_capacity() -> void:
	var progress: Dictionary = Story.initial_progress(0, 0)
	var capacities: Array[int] = [2, 2, 2, 2, 2, 2]
	progress["itemCapacity"] = capacities
	var inventory: Dictionary = progress["inventory"]
	var item_id: int = ItemKind.id_of(ItemKind.Kind.CONSUMABLE, 0)
	inventory[str(item_id)] = 1
	assert_false(RewardGrant.any_item_bag_full(progress), "尚有空格时不显示警示")
	capacities[0] = 1
	progress["itemCapacity"] = capacities
	assert_true(RewardGrant.any_item_bag_full(progress), "普通道具袋达到上限时显示警示")
	inventory.erase(str(item_id))
	assert_false(RewardGrant.any_item_bag_full(progress), "物品移除后重新出现空格并隐藏警示")

	var last_bag_progress: Dictionary = Story.initial_progress(0, 0)
	var last_bag_capacities: Array[int] = [2, 2, 2, 2, 2, 1]
	last_bag_progress["itemCapacity"] = last_bag_capacities
	var last_bag_inventory: Dictionary = last_bag_progress["inventory"]
	var last_bag_item: int = ItemKind.id_of(ItemKind.Kind.QUEST_ITEM, 0)
	last_bag_inventory[str(last_bag_item)] = 1
	assert_true(RewardGrant.any_item_bag_full(last_bag_progress), "第六类物品袋满格也显示警示")


func test_zero_capacity_bag_is_full_even_when_empty() -> void:
	var progress: Dictionary = Story.initial_progress(0, 0)
	var capacities: Array[int] = [2, 2, 2, 2, 0, 2]
	progress["itemCapacity"] = capacities
	assert_true(RewardGrant.any_item_bag_full(progress), "零容量袋没有可用空格")


func test_live_inventory_signal_drives_hud_and_capacity_changes() -> void:
	var field: FieldRuntime = _field()
	var changes: Array[bool] = []
	field.story.item_inventory().full_changed.connect(func(full: bool) -> void: changes.append(full))
	assert_false(field._bag_full_indicator.visible)
	assert_true(field.story._add_inventory_item(1003, 1))
	assert_true(field._bag_full_indicator.visible)
	assert_true(field.story._add_inventory_item(1003, 1))
	assert_eq(changes, [true], "满袋状态不变时不重复通知")
	var impossible: Dictionary[int, int] = {1003: 1, 1004: 1}
	assert_false(field.story.consume_items(impossible))
	assert_eq(changes, [true], "失败的多物品事务不改变背包或通知")
	assert_eq(field.story.progress.inventory["1003"], 2)
	field.menu_open = true
	field._refresh()
	assert_false(field._bag_full_hud.visible)
	field.menu_open = false
	field._refresh()
	assert_true(field._bag_full_hud.visible)
	assert_true(field._bag_full_indicator.visible, "满袋状态下恢复 HUD 时警示仍显示")
	field.menu_open = true
	field._refresh()
	assert_true(field.story.consume_item(1003, 2))
	assert_false(field._bag_full_indicator.visible)
	field.menu_open = false
	field._refresh()
	assert_true(field._bag_full_hud.visible)
	var capacities: Array[int] = [0, 10, 10, 10, 10, 10]
	field.story.item_inventory().set_capacities(capacities)
	assert_true(field._bag_full_indicator.visible)
	capacities[0] = 1
	field.story.item_inventory().set_capacities(capacities)
	assert_false(field._bag_full_indicator.visible)
	assert_eq(changes, [true, false, true, false])


func test_battle_drop_and_menu_discard_notify_once() -> void:
	var field: FieldRuntime = _field()
	var changes: Array[bool] = []
	field.story.item_inventory().full_changed.connect(func(full: bool) -> void: changes.append(full))
	var drops: Drops = Drops.new()
	field.story.apply_battle_settlement(drops)
	assert_eq(changes, [true], "战斗掉落通过活背包通知")
	field.story.apply_battle_settlement(drops)
	assert_eq(changes, [true], "重复结算不重复通知")
	field._open_menu()
	field.menu_view.item_discard_item = ItemInventoryRules.item_row(
		field.menu_view.gameplay_catalog.item(1003))
	var count: int = int(field.story.progress.inventory["1003"])
	field.menu_view.item_discard_count = count + 1
	assert_false(field.menu_view.discard_selected_item())
	assert_eq(changes, [true], "丢弃失败不通知活背包")
	assert_true(field._bag_full_indicator.visible)
	field.menu_view.item_discard_count = count
	assert_true(field.menu_view.discard_selected_item())
	assert_eq(changes, [true, false], "菜单操作提交后通知一次")
	assert_false(field._bag_full_indicator.visible)
	field._close_menu()
	await wait_process_frames(2)


func test_read_and_replace_progress_sync_full_status() -> void:
	var field: FieldRuntime = _field()
	var full_progress: Dictionary = field.story.progress.duplicate(true)
	full_progress.inventory["1003"] = 1
	field.story.progress = full_progress
	assert_true(field._bag_full_indicator.visible, "替换活进度后立即同步")
	var slot: MemorySlot = MemorySlot.new()
	slot.progress = full_progress
	var old_inventory: StoryInventory = field.story.item_inventory()
	assert_true(field.start_slot(slot, 0, field._resources, AssetCatalog))
	assert_true(field._bag_full_indicator.visible, "读档时同步当前满袋状态")
	assert_eq(old_inventory.full_changed.get_connections().size(), 0, "读档断开旧背包信号")


func test_cancelled_transition_releases_both_preparation_stages() -> void:
	var field: FieldRuntime = _field()
	for batches: int in [1, 2]:
		field._create_encounter_view()
		field._encounter = {"stage": "transition"}
		for batch: int in range(batches):
			field.advance(0.016)
		var prepared: Control = field._prepared_battle
		assert_eq(prepared.is_inside_tree(), batches == 2)
		assert_false(prepared.visible or prepared.process_mode != Node.PROCESS_MODE_DISABLED or field.battle_view != null)
		field.encounter_view.queue_free()
		await wait_process_frames(2)
		assert_false(is_instance_valid(prepared))


func test_retired_transition_cannot_discard_the_next_prepared_battle() -> void:
	var field: FieldRuntime = _field()
	field._create_encounter_view()
	field._encounter = {"stage": "battle"}
	field._encounter_finished()
	field._create_encounter_view()
	field._prepare_battle_view()
	var prepared: Control = field._prepared_battle
	await wait_process_frames(2)
	assert_true(is_instance_valid(prepared))
	field._discard_prepared_battle()
	assert_false(is_instance_valid(prepared))
	assert_no_new_orphans()


func test_battle_warning_tracks_live_inventory_and_hud_transitions() -> void:
	var field: FieldRuntime = _field()
	assert_true(field.story._add_inventory_item(1003, 1))
	assert_eq(field._bag_full_indicator.position, Vector2(55, 39), "野外锚点保持不变")
	var catalog: GameplayData = AssetCatalog.load_gameplay_catalog()
	var balls: Array[Dictionary] = []
	for index: int in range(6):
		var ball: Dictionary = Battle.make_ball(catalog,
			[49, 10, -1, 0, 0, 0, 0, 0, -1, -1], 0)
		balls.append(ball)
	field.story.combat = Battle.new(balls.slice(0, 3), balls.slice(3, 6),
		func(_limit: int) -> int: return 0)
	field._prepare_battle_view()
	field._prepare_battle_view()
	var prepared: Control = field._prepared_battle
	field._create_battle_view(-2)
	var view: Control = field.battle_view
	assert_true(view == prepared and view.visible and view.can_process())
	var indicator: BagFullIndicator
	for node: Node in get_tree().get_nodes_in_group(BagFullIndicator.GROUP):
		if view.is_ancestor_of(node):
			indicator = node as BagFullIndicator
	assert_not_null(indicator, "战斗使用共享满袋组件")
	if indicator == null:
		return
	assert_true(field.story.item_inventory().full_changed.is_connected(indicator.present),
		"活背包信号直接连接战斗组件")
	assert_eq(field.story.item_inventory().full_changed.get_connections().size(), 2,
		"野外和当前战斗各连接一次")
	view.set_process(false)
	view._action.stop()
	view.phase = "action"
	view._clear_buttons()
	view._refresh_display()
	assert_true(indicator.visible, "战斗开始即显示已满物品袋")
	assert_eq(indicator.position, Vector2(307, 217), "图标位于队伍卡旁的原版锚点")
	indicator.player.pause()
	var paused_at: float = indicator.player.current_animation_position
	await wait_process_frames(2)
	assert_eq(indicator.player.current_animation_position, paused_at, "暂停时动画不前进")
	indicator.player.play()
	assert_true(field.story.consume_item(1003, 1))
	assert_false(indicator.visible, "战斗内消耗物品后立即隐藏")
	assert_true(field.story._add_inventory_item(1003, 1))
	assert_true(indicator.visible, "战斗内重新满袋后立即显示")
	view.battle.actor = 3
	view.phase = "command"
	view._refresh_display()
	await wait_seconds(0.65)
	assert_false(indicator.is_visible_in_tree(), "队伍展开后隐藏满袋图标")
	assert_true(field.story.consume_item(1003, 1))
	assert_false(indicator.visible, "隐藏期间仍接收背包变化")
	assert_true(field.story._add_inventory_item(1003, 1))
	view.phase = "action"
	view._refresh_display()
	await wait_seconds(0.65)
	assert_true(indicator.is_visible_in_tree(), "队伍收起后恢复当前满袋图标")
	# 这里只验证 HUD 退场，当前战斗仍在进行，不能触发胜利结算。
	view._field.start_hud_exit()
	await wait_seconds(0.55)
	assert_false(indicator.is_visible_in_tree(), "结果阶段跟随队伍 HUD 退场")
	field._close_battle()
	await wait_process_frames(2)
	assert_eq(field.story.item_inventory().full_changed.get_connections().size(), 1,
		"战斗结束后不保留战斗信号连接")
