extends "res://tests/unit/gut_case.gd"

const Runtime = preload("res://game/prime/network/mail_transaction_runtime/mail_transaction_runtime.gd")
const Transaction = preload("res://game/save/mail_transaction/mail_transaction.gd")
const Story = preload("res://game/field/runtime/story_runtime/story.gd")
const WorldResources = preload("res://game/field/world_resources/world_resources.gd")
const SaveStore = preload("res://engine/data/save_store/save_store.gd")
const SERVICE: String = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
const ID: String = "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"
const MAIL_ID: String = "cccccccccccccccc"
const SENDER: String = "01112345678"
const RECIPIENT: String = "01212345678"
const SETTLED: TransactionSettlement.Status = TransactionSettlement.Status.SETTLED
const REJECTED: TransactionSettlement.Status = TransactionSettlement.Status.REJECTED
const PREPARED: TransactionPreparation.Status = TransactionPreparation.Status.PREPARED
const PREPARATION_REJECTED: TransactionPreparation.Status = \
	TransactionPreparation.Status.REJECTED
const TECHNICAL: TransactionSettlement.Status = TransactionSettlement.Status.TECHNICAL_ERROR


func _receipt(result: Dictionary) -> Dictionary:
	return {"transaction_id": ID, "service_id": SERVICE, "result": result}


func test_prepare_reports_missing_item_resources_without_business_result() -> void:
	var original: Dictionary = Story.initial_progress(0, 2)
	var result: TransactionPreparation = Runtime.prepare(original, "mail-claim",
		{"mail_id": MAIL_ID, "gift": {"kind": "item", "id": 1003, "quantity": 1}},
		SERVICE, RECIPIENT, ID)
	assert_push_error("无法读取领取附件所需的游戏资源")
	assert_eq(result.status, TransactionPreparation.Status.TECHNICAL_ERROR)
	assert_true(result.progress.is_empty())
	assert_false(original.has(Transaction.KEY))


func test_money_send_reserves_only_after_verified_receipt() -> void:
	var original: Dictionary = Story.initial_progress(0, 2)
	original.parameter.moneyBalance = 100
	var gift: Dictionary = {"kind": "money", "amount": 30}
	var prepared: TransactionPreparation = Runtime.prepare(original, "mail-send",
		{"recipient_id": RECIPIENT, "gift": gift}, SERVICE, "sender", ID)
	assert_eq(prepared.status, PREPARED)
	assert_eq(prepared.progress.parameter.moneyBalance, 100)
	var message: Dictionary = {"id": MAIL_ID, "from": SENDER, "gift": gift}
	var result: Dictionary = {"message": message, "recipient_id": RECIPIENT}
	var wrong: Dictionary = _receipt(result)
	wrong.service_id = "dddddddddddddddddddddddddddddddd"
	assert_eq(Runtime.settle(prepared.progress, 201, wrong).status, TECHNICAL)
	assert_push_error("邮箱事务回执无法确认")
	var settled: TransactionSettlement = Runtime.settle(prepared.progress, 201, _receipt(result))
	assert_eq(settled.status, SETTLED)
	assert_eq(settled.progress.parameter.moneyBalance, 70)
	assert_false(settled.progress.has(Transaction.KEY))
	assert_eq(Runtime.settle(settled.progress, 201, _receipt(result)).status, TECHNICAL)
	assert_push_error("邮箱事务存档无效")
	var rejected: TransactionSettlement = Runtime.settle(prepared.progress, 404,
		_receipt({"error": "recipient_missing", "message": "missing"}))
	assert_eq(rejected.progress.parameter.moneyBalance, 100)


func test_daily_gift_does_not_spend_player_inventory_or_money() -> void:
	var original: Dictionary = Story.initial_progress(0, 2)
	original.parameter.moneyBalance = 5
	original.inventory["1003"] = 2
	for gift: Dictionary in [{"kind": "item", "id": 1003, "quantity": 10},
			{"kind": "money", "amount": 2000}]:
		var prepared: TransactionPreparation = Runtime.prepare(original, "mail-send",
			{"recipient_id": RECIPIENT, "gift": gift, "present_day": "2026-203"},
			SERVICE, "sender", ID)
		assert_eq(prepared.status, PREPARED)
		if prepared.status == PREPARED:
			var pending: Dictionary = prepared.progress[Transaction.KEY]
			assert_eq(JSON.parse_string(pending.body_json).present_day, "2026-203")
			assert_eq(pending.success_progress.parameter.moneyBalance, 5)
			assert_eq(pending.success_progress.inventory["1003"], 2)


func test_claim_checks_gift_and_keeps_original_until_confirmed() -> void:
	var original: Dictionary = Story.initial_progress(0, 2)
	var gift: Dictionary = {"kind": "money", "amount": 42}
	var prepared: TransactionPreparation = Runtime.prepare(original, "mail-claim",
		{"mail_id": MAIL_ID, "gift": gift}, SERVICE, "recipient", ID)
	assert_eq(prepared.status, PREPARED)
	var message: Dictionary = {"id": MAIL_ID, "from": SENDER, "gift": {"kind": "money", "amount": 43}}
	assert_eq(Runtime.settle(prepared.progress, 200, _receipt({"message": message})).status, TECHNICAL)
	assert_push_error("邮箱事务回执无法确认")
	message.gift = gift
	var settled: TransactionSettlement = Runtime.settle(prepared.progress, 200,
		_receipt({"message": message}))
	assert_eq(settled.status, SETTLED)
	assert_eq(settled.progress.parameter.moneyBalance, 42)
	assert_eq(original.parameter.moneyBalance, 0)


func test_claim_does_not_consume_money_that_would_exceed_capacity() -> void:
	var original: Dictionary = Story.initial_progress(0, 2)
	original.parameter.moneyBalance = Story.MONEY_MAX - 1
	var prepared: TransactionPreparation = Runtime.prepare(original, "mail-claim",
		{"mail_id": MAIL_ID, "gift": {"kind": "money", "amount": 2}},
		SERVICE, "recipient", ID)
	assert_eq(prepared.status, PREPARATION_REJECTED)
	assert_eq(original.parameter.moneyBalance, Story.MONEY_MAX - 1)


func test_native_rejected_monster_mail_preserves_each_grade() -> void:
	var folder := "user://mail-grade-%d-%d" % [OS.get_process_id(), Time.get_ticks_usec()]
	assert_eq(DirAccess.make_dir_recursive_absolute(folder), OK)
	var store := SaveStore.new(folder, Callable(Story, "initial_progress"),
		Callable(Story, "validate_progress"), Callable(Story, "save_summary"))
	var resources := WorldResources.new()
	assert_true(resources.initialize(AssetCatalog))
	var catalog: GameplayData = AssetCatalog.load_gameplay_catalog()
	for grade in [3, 4]:
		var species := -1
		for definition: MonsterDefinition in catalog.monsters:
			if definition.attribute_entry == grade:
				species = definition.id
				break
		assert_gte(species, 0)
		var original: Dictionary = Story.initial_progress(0, 2)
		var monster := {"species": species, "level": 5, "nativeArguments": [species, 5, 0, 0, 0]}
		original.monsters = [monster]
		original.inventory["7022"] = 2
		var before := original.duplicate(true)
		var prepared := Runtime.prepare(original, "mail-send", {"recipient_id": RECIPIENT,
			"gift": {"kind": "monster", "monster": monster}, "index": 0}, SERVICE, "sender", ID, resources)
		assert_eq(prepared.status, PREPARED)
		if prepared.status != PREPARED:
			continue
		var committed: Dictionary = prepared.progress[Transaction.KEY].success_progress
		assert_true(committed.monsters.is_empty())
		assert_eq(committed.inventory["7022"], 1 if grade == 4 else 2)
		assert_eq(store.save(0, prepared.progress), OK)
		var rejected := Runtime.settle(store.load_slot(0).progress, 404,
			_receipt({"error": "recipient_missing", "message": "missing"}))
		assert_eq(rejected.status, SETTLED)
		assert_eq(rejected.http_status, 404)
		assert_eq(store.save(0, rejected.progress), OK)
		var restored: Dictionary = store.load_slot(0).progress
		assert_eq(restored.monsters, before.monsters)
		assert_eq(restored.inventory, before.inventory)
		assert_false(restored.has(Transaction.KEY))
		assert_eq(store.delete_slot(0), OK)
	assert_eq(DirAccess.remove_absolute(folder), OK)


func test_high_grade_monster_gift_requires_and_consumes_item() -> void:
	var resources: WorldResources = WorldResources.new()
	assert_true(resources.initialize(AssetCatalog))
	var catalog: GameplayData = AssetCatalog.load_gameplay_catalog()
	var species: int = -1
	for definition: MonsterDefinition in catalog.monsters:
		if definition.attribute_entry > 3:
			species = definition.id
			break
	assert_gte(species, 0)
	if species < 0:
		return
	var original: Dictionary = Story.initial_progress(0, 2)
	var monster: Dictionary = {"species": species, "level": 5, "nativeArguments": [species, 5, 0, 0, 0]}
	original.monsters = [monster]
	var parameters: Dictionary = {"recipient_id": RECIPIENT, "gift": {"kind": "monster", "monster": monster},
		"index": 0}
	var rejected_preparation: TransactionPreparation = Runtime.prepare(original, "mail-send", parameters, SERVICE, "sender", ID, resources)
	assert_eq(rejected_preparation.status, PREPARATION_REJECTED)
	original.inventory["7022"] = 2
	var prepared: TransactionPreparation = Runtime.prepare(original, "mail-send", parameters, SERVICE, "sender", ID, resources)
	assert_eq(prepared.status, PREPARED)
	if prepared.status == PREPARED:
		var committed: Dictionary = prepared.progress[Transaction.KEY].success_progress
		assert_eq(committed.inventory["7022"], 1)
		assert_true(committed.monsters.is_empty())
		assert_eq(original.inventory["7022"], 2)


func test_item_claim_respects_capacity_before_removing_mail() -> void:
	var resources: WorldResources = WorldResources.new()
	assert_true(resources.initialize(AssetCatalog))
	var original: Dictionary = Story.initial_progress(0, 2)
	var parameters: Dictionary = {"mail_id": MAIL_ID, "gift": {"kind": "item", "id": 1003, "quantity": 10}}
	var prepared: TransactionPreparation = Runtime.prepare(original, "mail-claim", parameters, SERVICE, "recipient", ID, resources)
	assert_eq(prepared.status, PREPARED)
	if prepared.status == PREPARED:
		assert_false(prepared.progress[Transaction.KEY].success_progress.inventory.has("1003"))
		var message: Dictionary = {"id": MAIL_ID, "from": SENDER, "gift": parameters.gift}
		var settled: TransactionSettlement = Runtime.settle(prepared.progress, 200,
			_receipt({"message": message}), resources)
		assert_eq(settled.status, SETTLED)
		assert_eq(settled.progress.inventory["1003"], 10)
		assert_false(original.inventory.has("1003"))
	original.inventory["1003"] = 65530
	var rejected_preparation: TransactionPreparation = Runtime.prepare(original, "mail-claim", parameters, SERVICE, "recipient", ID, resources)
	assert_eq(rejected_preparation.status, PREPARATION_REJECTED)


func test_monster_claim_respects_bag_capacity() -> void:
	var resources: WorldResources = WorldResources.new()
	assert_true(resources.initialize(AssetCatalog))
	var original: Dictionary = Story.initial_progress(0, 2)
	var monster: Dictionary = {"species": 1, "level": 5, "nativeArguments": [1, 5, 0, 0, 0]}
	var parameters: Dictionary = {"mail_id": MAIL_ID, "gift": {"kind": "monster", "monster": monster}}
	var prepared: TransactionPreparation = Runtime.prepare(original, "mail-claim", parameters, SERVICE, "recipient", ID, resources)
	assert_eq(prepared.status, PREPARED)
	if prepared.status == PREPARED:
		assert_true(prepared.progress[Transaction.KEY].success_progress.monsters.is_empty())
		var message: Dictionary = {"id": MAIL_ID, "from": SENDER, "gift": parameters.gift}
		var settled: TransactionSettlement = Runtime.settle(prepared.progress, 200,
			_receipt({"message": message}), resources)
		assert_eq(settled.status, SETTLED)
		assert_eq(settled.progress.monsters.size(), 1)
		assert_true(original.monsters.is_empty())
	original.monsterCapacity = 1
	original.monsters = [monster]
	var rejected_preparation: TransactionPreparation = Runtime.prepare(original, "mail-claim", parameters, SERVICE, "recipient", ID, resources)
	assert_eq(rejected_preparation.status, PREPARATION_REJECTED)


func test_paid_monster_claim_verifies_price_and_deducts_once() -> void:
	var resources: WorldResources = WorldResources.new()
	assert_true(resources.initialize(AssetCatalog))
	var original: Dictionary = Story.initial_progress(0, 2)
	original.parameter.moneyBalance = 50
	var monster: Dictionary = {"species": 1, "level": 5, "nativeArguments": [1, 5, 0, 0, 0]}
	var gift: Dictionary = {"kind": "monster", "monster": monster}
	var parameters: Dictionary = {"mail_id": MAIL_ID, "gift": gift, "price": 51}
	var rejected_preparation: TransactionPreparation = Runtime.prepare(original, "mail-claim", parameters, SERVICE, "recipient", ID, resources)
	assert_eq(rejected_preparation.status, PREPARATION_REJECTED)
	parameters.price = 50
	var prepared: TransactionPreparation = Runtime.prepare(original, "mail-claim", parameters, SERVICE, "recipient", ID, resources)
	assert_eq(prepared.status, PREPARED)
	if prepared.status != PREPARED:
		return
	assert_eq(original.parameter.moneyBalance, 50)
	var message: Dictionary = {"id": MAIL_ID, "from": SENDER, "gift": gift, "price": 49}
	assert_eq(Runtime.settle(prepared.progress, 200, _receipt({"message": message})).status, TECHNICAL)
	assert_push_error("邮箱事务回执无法确认")
	message.price = 50
	var settled: TransactionSettlement = Runtime.settle(prepared.progress, 200,
		_receipt({"message": message}), resources)
	assert_eq(settled.status, SETTLED)
	assert_eq(settled.progress.parameter.moneyBalance, 0)
	assert_eq(settled.progress.monsters.size(), 1)


func test_legacy_claim_snapshot_recovers_reward_message() -> void:
	var resources: WorldResources = WorldResources.new()
	assert_true(resources.initialize(AssetCatalog))
	var original: Dictionary = Story.initial_progress(0, 2)
	var gifts: Array = [{"kind": "money", "amount": 30},
		{"kind": "item", "id": 1003, "quantity": 5},
		{"kind": "monster", "monster": {"species": 1, "level": 5,
			"nativeArguments": [1, 5, 0, 0, 0]}}]
	for gift: Dictionary in gifts:
		var prepared: TransactionPreparation = Runtime.prepare(original, "mail-claim", {"mail_id": MAIL_ID, "gift": gift},
			SERVICE, "recipient", ID, resources)
		assert_eq(prepared.status, PREPARED)
		var preview: TransactionSettlement = Runtime._claim(original, gift, 0, resources)
		var pending: Dictionary = prepared.progress[Transaction.KEY]
		pending.erase("deferred_claim")
		pending.success_progress = preview.progress
		var message: Dictionary = {"id": MAIL_ID, "from": SENDER, "gift": gift}
		var settled: TransactionSettlement = Runtime.settle(prepared.progress, 200,
			_receipt({"message": message}))
		assert_eq(settled.status, SETTLED)
		assert_eq(settled.progress, preview.progress)
		assert_eq(settled.gain_effects.size(), 1)


func test_pending_mail_and_settlement_survive_disk_reload() -> void:
	var folder: String = "user://mail-transaction-%d-%d" % [OS.get_process_id(), Time.get_ticks_usec()]
	assert_eq(DirAccess.make_dir_recursive_absolute(folder), OK)
	var store: SaveStore = SaveStore.new(folder, Callable(Story, "initial_progress"),
		Callable(Story, "validate_progress"), Callable(Story, "save_summary"))
	var original: Dictionary = Story.initial_progress(0, 2)
	original.parameter.moneyBalance = 100
	var gift: Dictionary = {"kind": "money", "amount": 30}
	var prepared: TransactionPreparation = Runtime.prepare(original, "mail-send",
		{"recipient_id": RECIPIENT, "gift": gift}, SERVICE, "sender", ID)
	assert_eq(prepared.status, PREPARED)
	assert_eq(store.save(0, prepared.progress), OK)
	var restarted: SaveStore = SaveStore.new(folder, Callable(Story, "initial_progress"),
		Callable(Story, "validate_progress"), Callable(Story, "save_summary"))
	var loaded: Dictionary = restarted.load_slot(0)
	assert_eq(loaded.status, "ready")
	assert_eq(loaded.progress[Transaction.KEY].id, ID)
	var receipt: Dictionary = _receipt({"message": {"id": MAIL_ID, "from": SENDER, "gift": gift},
		"recipient_id": RECIPIENT})
	var settled: TransactionSettlement = Runtime.settle(loaded.progress, 201, receipt)
	assert_eq(settled.status, SETTLED)
	assert_eq(restarted.save(0, settled.progress), OK)
	assert_eq(restarted.load_slot(0).progress.parameter.moneyBalance, 70)
	assert_eq(restarted.delete_slot(0), OK)
	assert_eq(DirAccess.remove_absolute(folder), OK)

func test_deferred_claim_full_bag_is_business_rejection_and_keeps_pending() -> void:
	var resources: WorldResources = WorldResources.new()
	assert_true(resources.initialize(AssetCatalog))
	var original: Dictionary = Story.initial_progress(0, 2)
	var monster: Dictionary = {"species": 1, "level": 5, "nativeArguments": [1, 5, 0, 0, 0]}
	var gift: Dictionary = {"kind": "monster", "monster": monster}
	var prepared: TransactionPreparation = Runtime.prepare(original, "mail-claim",
		{"mail_id": MAIL_ID, "gift": gift}, SERVICE, "recipient", ID, resources)
	assert_eq(prepared.status, PREPARED)
	var held: Dictionary = monster.duplicate(true)
	prepared.progress.monsters = [held]
	prepared.progress.monsterCapacity = 1
	var before: Dictionary = prepared.progress.duplicate(true)
	var message: Dictionary = {"id": MAIL_ID, "from": SENDER, "gift": gift}
	var settled: TransactionSettlement = Runtime.settle(prepared.progress, 200,
		_receipt({"message": message}), resources)
	assert_eq(settled.status, REJECTED)
	assert_eq(settled.rejection, "怪物背包已满，无法领取此邮件。")
	assert_eq(prepared.progress, before, "业务拒绝不改存档、不清除待确认事务")
