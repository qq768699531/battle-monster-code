extends "res://tests/unit/gut_case.gd"

const Transaction = preload("res://game/save/island_box_transaction/island_box_transaction.gd")
const Runtime = preload("res://game/prime/network/island_box_transaction_runtime/island_box_transaction_runtime.gd")
const Story = preload("res://game/field/runtime/story_runtime/story.gd")
const SaveStore = preload("res://engine/data/save_store/save_store.gd")
const StoryBattle = preload("res://game/field/runtime/story_battle/story_battle.gd")
const WorldResources = preload("res://game/field/world_resources/world_resources.gd")
const MessageStack = preload("res://engine/ui/message_stack/message_stack.gd")
const SETTLED: TransactionSettlement.Status = TransactionSettlement.Status.SETTLED
const TECHNICAL: TransactionSettlement.Status = TransactionSettlement.Status.TECHNICAL_ERROR


class NoticeStack extends Control:
	var messages: Array[String] = []

	func push(_icon: int, text: String) -> void:
		messages.append(text)


class InterruptedStore extends "res://engine/data/save_store/save_store.gd":
	func _commit_save(_pending: String, path: String) -> int:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
		return ERR_FILE_CANT_WRITE


func test_deferred_box_grants_through_story_only_after_receipt() -> void:
	var previous: Node = MessageStack.active
	var stack: NoticeStack = NoticeStack.new()
	MessageStack.active = stack
	var resources: WorldResources = WorldResources.new()
	assert_true(resources.initialize(AssetCatalog))
	var base: Dictionary = Story.initial_progress(0, 2)
	var story: Story = Story.new(resources, base.duplicate(true), StoryBattle)
	story.notice_sink = Callable(story, "_emit")
	var item: Dictionary = {"id": 1003, "count": 5}
	var preview: Dictionary = story.apply_box_drop(97, item)
	base.openedBoxes = [97, 98]
	var rewarded: Dictionary = Story.with_saved_location(story.progress, base, true)
	story.dispose()
	var details: Dictionary = {"id": "a".repeat(32), "service_id": "b".repeat(32), "username": "player",
		"island_id": "01123456789", "map": 97, "day": 10,
		"item": item, "added": preview.added, "deferred_grant": true}
	var prepared: TransactionPreparation = Runtime.prepare(base, rewarded, details)
	assert_eq(prepared.status, TransactionPreparation.Status.PREPARED)
	assert_false(prepared.progress.inventory.has("1003"))
	var receipt: Dictionary = {"transaction_id": details.id, "service_id": details.service_id,
		"result": {"island_id": details.island_id, "map": 97, "day": 10, "boxes": 1}}
	var settled: TransactionSettlement = Runtime.settle(prepared.progress, 200, receipt, resources)
	assert_eq(settled.status, SETTLED)
	assert_eq(settled.progress, rewarded)
	assert_eq(settled.gain_effects.size(), 1)
	assert_eq(settled.gain_effects[0].itemId, 1003)
	assert_true(stack.messages.is_empty(), "预演和回执结算不能在存档提交前推送")
	MessageStack.active = previous
	stack.free()


func test_pending_box_round_trip_and_receipt_settlement() -> void:
	var base: Dictionary = Story.initial_progress(0, 2)
	var rewarded: Dictionary = base.duplicate(true)
	rewarded.inventory["1003"] = 5
	var details: Dictionary = {"id": "a".repeat(32), "service_id": "b".repeat(32), "username": "player",
		"island_id": "01123456789", "map": 97, "day": 10,
		"item": {"id": 1003, "count": 5}, "added": true}
	var prepared: TransactionPreparation = Runtime.prepare(base, rewarded, details)
	assert_eq(prepared.status, TransactionPreparation.Status.PREPARED)
	var folder: String = "user://island-box-%d-%d" % [OS.get_process_id(), Time.get_ticks_usec()]
	assert_eq(DirAccess.make_dir_recursive_absolute(folder), OK)
	var store: SaveStore = SaveStore.new(folder, Callable(Story, "initial_progress"),
		Callable(Story, "validate_progress"), Callable(Story, "save_summary"))
	assert_eq(store.save(0, prepared.progress), OK)
	var loaded: Dictionary = store.load_slot(0)
	assert_eq(loaded.status, "ready")
	assert_false(loaded.progress.inventory.has("1003"), "回执前奖励不可见")
	var receipt: Dictionary = {"transaction_id": details.id, "service_id": details.service_id,
		"result": {"island_id": details.island_id, "map": 97, "day": 10, "boxes": 1}}
	var settled: TransactionSettlement = Runtime.settle(loaded.progress, 200, receipt)
	assert_eq(settled.status, SETTLED)
	assert_eq(settled.progress, rewarded)
	assert_eq(store.save(0, settled.progress), OK)
	assert_eq(int(store.load_slot(0).progress.inventory["1003"]), 5)
	assert_eq(Runtime.settle(settled.progress, 200, receipt).status, TECHNICAL, "回执不能重复结算")
	assert_push_error("未知岛宝箱事务存档无效")
	assert_eq(store.delete_slot(0), OK)
	assert_eq(DirAccess.remove_absolute(folder), OK)


func test_box_receipt_must_match_and_rejection_preserves_base() -> void:
	var base: Dictionary = Story.initial_progress(0, 2)
	var rewarded: Dictionary = base.duplicate(true)
	rewarded.inventory["1003"] = 5
	var details: Dictionary = {"id": "a".repeat(32), "service_id": "b".repeat(32), "username": "player",
		"island_id": "01123456789", "map": 97, "day": 10,
		"item": {"id": 1003, "count": 5}, "added": true}
	var prepared: TransactionPreparation = Runtime.prepare(base, rewarded, details)
	assert_eq(prepared.status, TransactionPreparation.Status.PREPARED)
	var receipt: Dictionary = {"transaction_id": details.id, "service_id": details.service_id,
		"result": {"island_id": details.island_id, "map": 97, "day": 10, "boxes": 0}}
	assert_eq(Runtime.settle(prepared.progress, 200, receipt).status, TECHNICAL, "位图未确认宝箱")
	receipt.service_id = "c".repeat(32)
	assert_eq(Runtime.settle(prepared.progress, 200, receipt).status, TECHNICAL, "服务身份不符")
	assert_push_error_count(2, "两次回执不符都原生报错")
	receipt.service_id = details.service_id
	receipt.result = {"error": "stale_island_day", "message": "day changed"}
	var rejected: TransactionSettlement = Runtime.settle(prepared.progress, 409, receipt)
	assert_eq(rejected.status, SETTLED)
	assert_eq(rejected.progress, base)
	rewarded.mapId = 97
	var moved: TransactionPreparation = Runtime.prepare(base, rewarded, details)
	assert_eq(moved.status, TransactionPreparation.Status.TECHNICAL_ERROR, "奖励快照不能改变原存档位置")
	assert_push_error("未知岛宝箱事务参数无效")


func test_interrupted_box_settlement_preserves_pending_receipt() -> void:
	var base: Dictionary = Story.initial_progress(0, 2)
	var rewarded: Dictionary = base.duplicate(true)
	rewarded.inventory["1003"] = 5
	var details: Dictionary = {"id": "a".repeat(32), "service_id": "b".repeat(32), "username": "player",
		"island_id": "01123456789", "map": 97, "day": 10,
		"item": {"id": 1003, "count": 5}, "added": true}
	var prepared: TransactionPreparation = Runtime.prepare(base, rewarded, details)
	var receipt: Dictionary = {"transaction_id": details.id, "service_id": details.service_id,
		"result": {"island_id": details.island_id, "map": 97, "day": 10, "boxes": 1}}
	var folder: String = "user://island-box-recovery-%d-%d" % [OS.get_process_id(), Time.get_ticks_usec()]
	assert_eq(DirAccess.make_dir_recursive_absolute(folder), OK)
	var store: SaveStore = SaveStore.new(folder, Callable(Story, "initial_progress"),
		Callable(Story, "validate_progress"), Callable(Story, "save_summary"))
	assert_eq(store.save(0, prepared.progress), OK)
	var interrupted: InterruptedStore = InterruptedStore.new(folder, Callable(Story, "initial_progress"),
		Callable(Story, "validate_progress"), Callable(Story, "save_summary"))
	var settled: TransactionSettlement = Runtime.settle(prepared.progress, 200, receipt)
	assert_eq(interrupted.save(0, settled.progress), ERR_FILE_CANT_WRITE)
	var recovered: Dictionary = store.load_slot(0)
	assert_true(recovered.recovered_from_backup)
	assert_eq(recovered.progress[Transaction.KEY].id, details.id)
	assert_eq(Runtime.settle(recovered.progress, 200, receipt).progress, rewarded)
	assert_eq(store.delete_slot(0), OK)
	assert_eq(DirAccess.remove_absolute(folder), OK)
