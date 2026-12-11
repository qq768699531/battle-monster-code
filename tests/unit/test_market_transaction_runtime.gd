extends "res://tests/unit/gut_case.gd"

const Runtime = preload("res://game/prime/network/market_transaction_runtime/market_transaction_runtime.gd")
const Transaction = preload("res://game/save/market_transaction/market_transaction.gd")
const Story = preload("res://game/field/runtime/story_runtime/story.gd")
const SERVICE: String = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
const ID: String = "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"
const LISTING: String = "cccccccccccccccc"
const USER: String = "player_test"
const SETTLED: TransactionSettlement.Status = TransactionSettlement.Status.SETTLED
const REJECTED: TransactionSettlement.Status = TransactionSettlement.Status.REJECTED
const TECHNICAL: TransactionSettlement.Status = TransactionSettlement.Status.TECHNICAL_ERROR


func _monster(species: int) -> Dictionary:
	return {"species": species, "level": 5, "nativeArguments": [species, 5, 0, 0, 0]}


func _progress() -> Dictionary:
	var progress: Dictionary = Story.initial_progress(0, 2)
	progress.monsters = [_monster(1), _monster(2), _monster(3)]
	progress.partyOrder = [0, 2]
	progress.parameter.moneyBalance = 100
	return progress


func _receipt(result: Dictionary) -> Dictionary:
	return {"transaction_id": ID, "service_id": SERVICE, "result": result}


func test_prepare_reports_invalid_transaction_without_business_result() -> void:
	var original: Dictionary = _progress()
	var result: TransactionPreparation = Runtime.prepare(original, "market-buy",
		{"id": LISTING, "price": 25}, "invalid", USER, ID)
	assert_push_error("市场交易参数无效")
	assert_eq(result.status, TransactionPreparation.Status.TECHNICAL_ERROR)
	assert_true(result.progress.is_empty())
	assert_false(original.has(Transaction.KEY))


func test_business_rejections_match_service_operation() -> void:
	var closed: Dictionary = {"error": "listing_closed", "message": "Listing is closed."}
	var changed: Dictionary = {"error": "price_changed", "message": "Price changed."}
	assert_true(Runtime.is_business_rejection("market-cancel", 409, closed))
	assert_false(Runtime.is_business_rejection("market-create", 409, closed))
	assert_true(Runtime.is_business_rejection("market-buy", 409, changed))
	assert_false(Runtime.is_business_rejection("market-collect", 409, changed))


func test_listing_technical_rejection_keeps_pending_and_does_not_mutate_source() -> void:
	var original: Dictionary = _progress()
	var prepared: TransactionPreparation = Runtime.prepare(original, "market-create", {"index": 1, "price": 25},
		SERVICE, USER, ID)
	assert_eq(prepared.status, TransactionPreparation.Status.PREPARED)
	assert_eq(original.monsters.size(), 3)
	assert_eq(prepared.progress.monsters.size(), 2)
	assert_eq(prepared.progress.partyOrder, [0, 1])
	var rejected: TransactionSettlement = Runtime.settle(prepared.progress, 400,
		_receipt({"error": "invalid_listing", "message": "invalid monster"}))
	assert_push_error("市场事务技术错误")
	assert_eq(rejected.status, TECHNICAL)
	assert_eq(prepared.progress.monsters.size(), 2)
	assert_eq(prepared.progress.partyOrder, [0, 1])
	assert_true(prepared.progress.has(Transaction.KEY), "结算前的存档不能被原地修改")
	var listed: Dictionary = {"id": LISTING, "status": "active", "seller": USER,
		"price": 25, "monster": _monster(2)}
	var success: TransactionSettlement = Runtime.settle(prepared.progress, 201,
		_receipt({"listing": listed}))
	assert_eq(success.status, SETTLED)
	assert_false(success.progress.has(Transaction.KEY))
	listed.monster = _monster(3)
	assert_eq(Runtime.settle(prepared.progress, 201, _receipt({"listing": listed})).status, TECHNICAL)
	assert_push_error("市场事务结果无效")


func test_technical_rejection_keeps_the_pending_transaction() -> void:
	var original: Dictionary = _progress()
	var prepared: TransactionPreparation = Runtime.prepare(original, "market-create", {"index": 1, "price": 25},
		SERVICE, USER, ID)
	var pending_progress: Dictionary = prepared.progress.duplicate(true)
	var result: TransactionSettlement = Runtime.settle(prepared.progress, 400,
		_receipt({"error": "invalid_listing", "message": "invalid monster"}))
	assert_push_error("市场事务技术错误")
	assert_eq(result.status, TECHNICAL)
	assert_eq(prepared.progress, pending_progress)
	assert_true(prepared.progress.has(Transaction.KEY))


func test_missing_bought_species_reports_error_and_keeps_transaction() -> void:
	var original: Dictionary = _progress()
	var prepared: TransactionPreparation = Runtime.prepare(original, "market-buy",
		{"id": LISTING, "price": 25}, SERVICE, USER, ID)
	var listing: Dictionary = {"id": LISTING, "status": "sold", "buyer": USER,
		"seller": "other", "price": 25, "monster": _monster(999999)}
	var settled: TransactionSettlement = Runtime.settle(prepared.progress, 200,
		_receipt({"listing": listing}))
	assert_push_error("入包精灵缺少物种定义")
	assert_eq(settled.status, TECHNICAL)
	assert_true(prepared.progress.has(Transaction.KEY))
	assert_eq(prepared.progress.monsters, original.monsters)


func test_full_monster_bag_remains_a_business_rejection() -> void:
	var original: Dictionary = _progress()
	original.monsterCapacity = original.monsters.size() + 1
	var prepared: TransactionPreparation = Runtime.prepare(original, "market-buy",
		{"id": LISTING, "price": 25}, SERVICE, USER, ID)
	prepared.progress.monsterCapacity = prepared.progress.monsters.size()
	var listing: Dictionary = {"id": LISTING, "status": "sold", "buyer": USER,
		"seller": "other", "price": 25, "monster": _monster(4)}
	var settled: TransactionSettlement = Runtime.settle(prepared.progress, 200,
		_receipt({"listing": listing}))
	assert_eq(settled.status, REJECTED)
	assert_eq(settled.rejection, "精灵球袋已满，市场交易尚未结算。")
	assert_true(prepared.progress.has(Transaction.KEY))


func test_verified_buy_applies_once_and_unverified_result_is_held() -> void:
	var original: Dictionary = _progress()
	original.quests.slots[QuestLog.SLOT_FIRST_NORMAL] = {
		"marker": QuestLog.CONTEXT_NPC, "npc": 1, "quest": 46,
		"goal_kind": QuestTable.GOAL_MONSTER, "goal_target": 4,
		"goal_count": 3, "progress": 0}
	var prepared: TransactionPreparation = Runtime.prepare(original, "market-buy",
		{"id": LISTING, "price": 25}, SERVICE, USER, ID)
	assert_eq(prepared.status, TransactionPreparation.Status.PREPARED)
	var listing: Dictionary = {"id": LISTING, "status": "sold", "buyer": USER,
		"seller": "other", "price": 25.0, "monster": _monster(4)}
	var wrong: Dictionary = _receipt({"listing": listing})
	wrong.service_id = "d".repeat(32)
	assert_eq(Runtime.settle(prepared.progress, 200, wrong).status, TECHNICAL)
	assert_eq(Runtime.settle(prepared.progress, 200, {"listing": listing}).status, TECHNICAL)
	assert_push_error_count(2, "回执身份不符为技术错误")
	var settled: TransactionSettlement = Runtime.settle(prepared.progress, 200,
		_receipt({"listing": listing}))
	assert_eq(settled.status, SETTLED)
	assert_eq(settled.progress.monsters.size(), 4)
	assert_eq(settled.gain_effects.map(func(effect: Dictionary) -> String: return effect.kind),
		["monster-obtained", "quest-progress"], "市场购买复用获得与任务清点并暂存提示")
	assert_eq(Story.money_of(settled.progress), 75)
	assert_false(settled.progress.has(Transaction.KEY))
	assert_eq(Runtime.settle(settled.progress, 200, _receipt({"listing": listing})).status, TECHNICAL)
	assert_push_error("待确认市场交易无效")
	listing.price = 101
	assert_eq(Runtime.settle(prepared.progress, 200, _receipt({"listing": listing})).status, TECHNICAL)
	assert_push_error("市场事务结果无效")
	var unaffordable: TransactionPreparation = Runtime.prepare(original, "market-buy",
		{"id": LISTING, "price": 101}, SERVICE, USER, ID)
	assert_eq(unaffordable.status, TransactionPreparation.Status.REJECTED)
	assert_eq(unaffordable.rejection, "金币不足或精灵球袋已满。")


func test_cancel_collect_and_invalid_success() -> void:
	var original: Dictionary = _progress()
	var cancelled: TransactionPreparation = Runtime.prepare(original, "market-cancel",
		{"id": LISTING}, SERVICE, USER, ID)
	var listing: Dictionary = {"id": LISTING, "status": "cancelled", "seller": USER,
		"price": 25, "monster": _monster(4)}
	assert_eq(Runtime.settle(cancelled.progress, 200, _receipt({"listing": listing})).status, SETTLED)
	listing.seller = "other"
	assert_eq(Runtime.settle(cancelled.progress, 200, _receipt({"listing": listing})).status, TECHNICAL)
	assert_push_error("市场事务结果无效")
	var collected: TransactionPreparation = Runtime.prepare(original, "market-collect",
		{"id": LISTING}, SERVICE, USER, ID)
	listing.seller = USER
	listing.status = "sold"
	listing.collected = true
	var settled: TransactionSettlement = Runtime.settle(collected.progress, 200,
		_receipt({"listing": listing}))
	assert_eq(settled.status, SETTLED)
	assert_eq(Story.money_of(settled.progress), 125)
	assert_eq(Runtime.settle(collected.progress, 500, _receipt({"listing": listing})).status, TECHNICAL)
	assert_push_error("市场事务状态无法确认")
