extends "res://tests/unit/gut_case.gd"

const Runtime = preload("res://game/prime/network/market_transaction_runtime/market_transaction_runtime.gd")
const Transaction = preload("res://game/save/market_transaction/market_transaction.gd")
const Story = preload("res://game/field/runtime/story_runtime/story.gd")
const SERVICE := "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
const ID := "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"
const LISTING := "cccccccccccccccc"
const USER := "player_test"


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


func test_listing_rejection_restores_order_and_does_not_mutate_source() -> void:
	var original := _progress()
	var prepared := Runtime.prepare(original, "market-create", {"index": 1, "price": 25},
		SERVICE, USER, ID)
	assert_true(prepared.ok)
	assert_eq(original.monsters.size(), 3)
	assert_eq(prepared.progress.monsters.size(), 2)
	assert_eq(prepared.progress.partyOrder, [0, 1])
	var rejected := Runtime.settle(prepared.progress, 409,
		_receipt({"error": "listing_closed", "message": "rejected"}))
	assert_true(rejected.ok)
	assert_eq(rejected.progress.monsters, original.monsters)
	assert_eq(rejected.progress.partyOrder, original.partyOrder)
	assert_true(prepared.progress.has(Transaction.KEY), "结算前的存档不能被原地修改")
	var listed := {"id": LISTING, "status": "active", "seller": USER,
		"price": 25, "monster": _monster(2)}
	var success := Runtime.settle(prepared.progress, 201, _receipt({"listing": listed}))
	assert_true(success.ok)
	assert_false(success.progress.has(Transaction.KEY))
	listed.monster = _monster(3)
	assert_false(Runtime.settle(prepared.progress, 201, _receipt({"listing": listed})).ok)


func test_verified_buy_applies_once_and_unverified_result_is_held() -> void:
	var original := _progress()
	original.quests.slots[QuestLog.SLOT_FIRST_NORMAL] = {
		"marker": QuestLog.CONTEXT_NPC, "npc": 1, "quest": 46,
		"goal_kind": QuestTable.GOAL_MONSTER, "goal_target": 4,
		"goal_count": 3, "progress": 0}
	var prepared := Runtime.prepare(original, "market-buy", {"id": LISTING, "price": 25}, SERVICE, USER, ID)
	assert_true(prepared.ok)
	var listing := {"id": LISTING, "status": "sold", "buyer": USER,
		"seller": "other", "price": 25.0, "monster": _monster(4)}
	var wrong := _receipt({"listing": listing})
	wrong.service_id = "d".repeat(32)
	assert_false(Runtime.settle(prepared.progress, 200, wrong).ok)
	assert_false(Runtime.settle(prepared.progress, 200, {"listing": listing}).ok)
	var settled := Runtime.settle(prepared.progress, 200, _receipt({"listing": listing}))
	assert_true(settled.ok)
	assert_eq(settled.progress.monsters.size(), 4)
	assert_eq(settled.gain_effects.map(func(effect: Dictionary) -> String: return effect.kind),
		["monster-obtained", "quest-progress"], "市场购买复用获得与任务清点并暂存提示")
	assert_eq(Story.money_of(settled.progress), 75)
	assert_false(settled.progress.has(Transaction.KEY))
	assert_false(Runtime.settle(settled.progress, 200, _receipt({"listing": listing})).ok)
	listing.price = 101
	assert_false(Runtime.settle(prepared.progress, 200, _receipt({"listing": listing})).ok)
	assert_false(Runtime.prepare(original, "market-buy", {"id": LISTING, "price": 101},
		SERVICE, USER, ID).ok)


func test_cancel_collect_and_invalid_success() -> void:
	var original := _progress()
	var cancelled := Runtime.prepare(original, "market-cancel", {"id": LISTING}, SERVICE, USER, ID)
	var listing := {"id": LISTING, "status": "cancelled", "seller": USER,
		"price": 25, "monster": _monster(4)}
	assert_true(Runtime.settle(cancelled.progress, 200, _receipt({"listing": listing})).ok)
	listing.seller = "other"
	assert_false(Runtime.settle(cancelled.progress, 200, _receipt({"listing": listing})).ok)
	var collected := Runtime.prepare(original, "market-collect", {"id": LISTING}, SERVICE, USER, ID)
	listing.seller = USER
	listing.status = "sold"
	listing.collected = true
	var settled := Runtime.settle(collected.progress, 200, _receipt({"listing": listing}))
	assert_true(settled.ok)
	assert_eq(Story.money_of(settled.progress), 125)
	assert_false(Runtime.settle(collected.progress, 500, _receipt({"listing": listing})).ok)
