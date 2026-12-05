extends "res://tests/unit/gut_case.gd"

const Runtime = preload("res://game/prime/network/mail_transaction_runtime/mail_transaction_runtime.gd")
const Transaction = preload("res://game/save/mail_transaction/mail_transaction.gd")
const Story = preload("res://game/field/runtime/story_runtime/story.gd")
const WorldResources = preload("res://game/field/world_resources/world_resources.gd")
const SaveStore = preload("res://engine/data/save_store/save_store.gd")
const SERVICE := "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
const ID := "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"
const MAIL_ID := "cccccccccccccccc"
const SENDER := "01112345678"
const RECIPIENT := "01212345678"


func _receipt(result: Dictionary) -> Dictionary:
	return {"transaction_id": ID, "service_id": SERVICE, "result": result}


func test_money_send_reserves_only_after_verified_receipt() -> void:
	var original: Dictionary = Story.initial_progress(0, 2)
	original.parameter.moneyBalance = 100
	var gift := {"kind": "money", "amount": 30}
	var prepared := Runtime.prepare(original, "mail-send",
		{"recipient_id": RECIPIENT, "gift": gift}, SERVICE, "sender", ID)
	assert_true(prepared.ok)
	assert_eq(prepared.progress.parameter.moneyBalance, 100)
	var message := {"id": MAIL_ID, "from": SENDER, "gift": gift}
	var result := {"message": message, "recipient_id": RECIPIENT}
	var wrong := _receipt(result)
	wrong.service_id = "dddddddddddddddddddddddddddddddd"
	assert_false(Runtime.settle(prepared.progress, 201, wrong).ok)
	var settled := Runtime.settle(prepared.progress, 201, _receipt(result))
	assert_true(settled.ok)
	assert_eq(settled.progress.parameter.moneyBalance, 70)
	assert_false(settled.progress.has(Transaction.KEY))
	assert_false(Runtime.settle(settled.progress, 201, _receipt(result)).ok)
	var rejected := Runtime.settle(prepared.progress, 404,
		_receipt({"error": "recipient_missing", "message": "missing"}))
	assert_eq(rejected.progress.parameter.moneyBalance, 100)


func test_daily_gift_does_not_spend_player_inventory_or_money() -> void:
	var original: Dictionary = Story.initial_progress(0, 2)
	original.parameter.moneyBalance = 5
	original.inventory["1003"] = 2
	for gift in [{"kind": "item", "id": 1003, "quantity": 10},
			{"kind": "money", "amount": 2000}]:
		var prepared := Runtime.prepare(original, "mail-send",
			{"recipient_id": RECIPIENT, "gift": gift, "present_day": "2026-203"},
			SERVICE, "sender", ID)
		assert_true(prepared.ok, str(prepared.get("error", "")))
		if prepared.ok:
			var pending: Dictionary = prepared.progress[Transaction.KEY]
			assert_eq(JSON.parse_string(pending.body_json).present_day, "2026-203")
			assert_eq(pending.success_progress.parameter.moneyBalance, 5)
			assert_eq(pending.success_progress.inventory["1003"], 2)


func test_claim_checks_gift_and_keeps_original_until_confirmed() -> void:
	var original: Dictionary = Story.initial_progress(0, 2)
	var gift := {"kind": "money", "amount": 42}
	var prepared := Runtime.prepare(original, "mail-claim",
		{"mail_id": MAIL_ID, "gift": gift}, SERVICE, "recipient", ID)
	assert_true(prepared.ok)
	var message := {"id": MAIL_ID, "from": SENDER, "gift": {"kind": "money", "amount": 43}}
	assert_false(Runtime.settle(prepared.progress, 200, _receipt({"message": message})).ok)
	message.gift = gift
	var settled := Runtime.settle(prepared.progress, 200, _receipt({"message": message}))
	assert_true(settled.ok)
	assert_eq(settled.progress.parameter.moneyBalance, 42)
	assert_eq(original.parameter.moneyBalance, 0)


func test_claim_does_not_consume_money_that_would_exceed_capacity() -> void:
	var original: Dictionary = Story.initial_progress(0, 2)
	original.parameter.moneyBalance = Story.MONEY_MAX - 1
	var prepared := Runtime.prepare(original, "mail-claim",
		{"mail_id": MAIL_ID, "gift": {"kind": "money", "amount": 2}},
		SERVICE, "recipient", ID)
	assert_false(prepared.ok)
	assert_eq(original.parameter.moneyBalance, Story.MONEY_MAX - 1)


func test_high_grade_monster_gift_requires_and_consumes_item() -> void:
	var resources := WorldResources.new()
	assert_true(resources.initialize(AssetCatalog))
	var catalog: GameplayData = AssetCatalog.load_gameplay_catalog()
	var species := -1
	for definition: MonsterDefinition in catalog.monsters:
		if definition.attribute_entry > 3:
			species = definition.id
			break
	assert_gte(species, 0)
	if species < 0:
		return
	var original: Dictionary = Story.initial_progress(0, 2)
	var monster := {"species": species, "level": 5, "nativeArguments": [species, 5, 0, 0, 0]}
	original.monsters = [monster]
	var parameters := {"recipient_id": RECIPIENT, "gift": {"kind": "monster", "monster": monster},
		"index": 0}
	assert_false(Runtime.prepare(original, "mail-send", parameters, SERVICE, "sender", ID, resources).ok)
	original.inventory["7022"] = 2
	var prepared := Runtime.prepare(original, "mail-send", parameters, SERVICE, "sender", ID, resources)
	assert_true(prepared.ok, str(prepared.get("error", "")))
	if prepared.ok:
		var committed: Dictionary = prepared.progress[Transaction.KEY].success_progress
		assert_eq(committed.inventory["7022"], 1)
		assert_true(committed.monsters.is_empty())
		assert_eq(original.inventory["7022"], 2)


func test_item_claim_respects_capacity_before_removing_mail() -> void:
	var resources := WorldResources.new()
	assert_true(resources.initialize(AssetCatalog))
	var original: Dictionary = Story.initial_progress(0, 2)
	var parameters := {"mail_id": MAIL_ID, "gift": {"kind": "item", "id": 1003, "quantity": 10}}
	var prepared := Runtime.prepare(original, "mail-claim", parameters, SERVICE, "recipient", ID, resources)
	assert_true(prepared.ok, str(prepared.get("error", "")))
	if prepared.ok:
		assert_false(prepared.progress[Transaction.KEY].success_progress.inventory.has("1003"))
		var message := {"id": MAIL_ID, "from": SENDER, "gift": parameters.gift}
		var settled := Runtime.settle(prepared.progress, 200, _receipt({"message": message}), resources)
		assert_true(settled.ok)
		assert_eq(settled.progress.inventory["1003"], 10)
		assert_false(original.inventory.has("1003"))
	original.inventory["1003"] = 65530
	assert_false(Runtime.prepare(original, "mail-claim", parameters, SERVICE, "recipient", ID, resources).ok)


func test_monster_claim_respects_bag_capacity() -> void:
	var resources := WorldResources.new()
	assert_true(resources.initialize(AssetCatalog))
	var original: Dictionary = Story.initial_progress(0, 2)
	var monster := {"species": 1, "level": 5, "nativeArguments": [1, 5, 0, 0, 0]}
	var parameters := {"mail_id": MAIL_ID, "gift": {"kind": "monster", "monster": monster}}
	var prepared := Runtime.prepare(original, "mail-claim", parameters, SERVICE, "recipient", ID, resources)
	assert_true(prepared.ok, str(prepared.get("error", "")))
	if prepared.ok:
		assert_true(prepared.progress[Transaction.KEY].success_progress.monsters.is_empty())
		var message := {"id": MAIL_ID, "from": SENDER, "gift": parameters.gift}
		var settled := Runtime.settle(prepared.progress, 200, _receipt({"message": message}), resources)
		assert_true(settled.ok)
		assert_eq(settled.progress.monsters.size(), 1)
		assert_true(original.monsters.is_empty())
	original.monsterCapacity = 1
	original.monsters = [monster]
	assert_false(Runtime.prepare(original, "mail-claim", parameters, SERVICE, "recipient", ID, resources).ok)


func test_paid_monster_claim_verifies_price_and_deducts_once() -> void:
	var resources := WorldResources.new()
	assert_true(resources.initialize(AssetCatalog))
	var original: Dictionary = Story.initial_progress(0, 2)
	original.parameter.moneyBalance = 50
	var monster := {"species": 1, "level": 5, "nativeArguments": [1, 5, 0, 0, 0]}
	var gift := {"kind": "monster", "monster": monster}
	var parameters := {"mail_id": MAIL_ID, "gift": gift, "price": 51}
	assert_false(Runtime.prepare(original, "mail-claim", parameters, SERVICE, "recipient", ID, resources).ok)
	parameters.price = 50
	var prepared := Runtime.prepare(original, "mail-claim", parameters, SERVICE, "recipient", ID, resources)
	assert_true(prepared.ok, str(prepared.get("error", "")))
	if not prepared.ok:
		return
	assert_eq(original.parameter.moneyBalance, 50)
	var message := {"id": MAIL_ID, "from": SENDER, "gift": gift, "price": 49}
	assert_false(Runtime.settle(prepared.progress, 200, _receipt({"message": message})).ok)
	message.price = 50
	var settled := Runtime.settle(prepared.progress, 200, _receipt({"message": message}), resources)
	assert_true(settled.ok)
	assert_eq(settled.progress.parameter.moneyBalance, 0)
	assert_eq(settled.progress.monsters.size(), 1)


func test_legacy_claim_snapshot_recovers_reward_message() -> void:
	var resources := WorldResources.new()
	assert_true(resources.initialize(AssetCatalog))
	var original: Dictionary = Story.initial_progress(0, 2)
	var gifts := [{"kind": "money", "amount": 30},
		{"kind": "item", "id": 1003, "quantity": 5},
		{"kind": "monster", "monster": {"species": 1, "level": 5,
			"nativeArguments": [1, 5, 0, 0, 0]}}]
	for gift: Dictionary in gifts:
		var prepared := Runtime.prepare(original, "mail-claim", {"mail_id": MAIL_ID, "gift": gift},
			SERVICE, "recipient", ID, resources)
		assert_true(prepared.ok)
		var preview := Runtime._claim(original, gift, 0, resources)
		var pending: Dictionary = prepared.progress[Transaction.KEY]
		pending.erase("deferred_claim")
		pending.success_progress = preview.progress
		var message := {"id": MAIL_ID, "from": SENDER, "gift": gift}
		var settled := Runtime.settle(prepared.progress, 200, _receipt({"message": message}))
		assert_true(settled.ok)
		assert_eq(settled.progress, preview.progress)
		assert_eq(settled.gain_effects.size(), 1)


func test_pending_mail_and_settlement_survive_disk_reload() -> void:
	var folder := "user://mail-transaction-%d-%d" % [OS.get_process_id(), Time.get_ticks_usec()]
	assert_eq(DirAccess.make_dir_recursive_absolute(folder), OK)
	var store := SaveStore.new(folder, Callable(Story, "initial_progress"),
		Callable(Story, "validate_progress"), Callable(Story, "save_summary"))
	var original: Dictionary = Story.initial_progress(0, 2)
	original.parameter.moneyBalance = 100
	var gift := {"kind": "money", "amount": 30}
	var prepared := Runtime.prepare(original, "mail-send",
		{"recipient_id": RECIPIENT, "gift": gift}, SERVICE, "sender", ID)
	assert_true(prepared.ok)
	assert_eq(store.save(0, prepared.progress), OK)
	var restarted := SaveStore.new(folder, Callable(Story, "initial_progress"),
		Callable(Story, "validate_progress"), Callable(Story, "save_summary"))
	var loaded: Dictionary = restarted.load_slot(0)
	assert_eq(loaded.status, "ready")
	assert_eq(loaded.progress[Transaction.KEY].id, ID)
	var receipt := _receipt({"message": {"id": MAIL_ID, "from": SENDER, "gift": gift},
		"recipient_id": RECIPIENT})
	var settled := Runtime.settle(loaded.progress, 201, receipt)
	assert_true(settled.ok)
	assert_eq(restarted.save(0, settled.progress), OK)
	assert_eq(restarted.load_slot(0).progress.parameter.moneyBalance, 70)
	assert_eq(restarted.delete_slot(0), OK)
	assert_eq(DirAccess.remove_absolute(folder), OK)
