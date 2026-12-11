extends RefCounted

## NET 商品列表与购买规则；菜单宿主重放同一购买操作，不负责付款。
const Story = preload("res://game/field/runtime/story_runtime/story.gd")
const RewardGrant = preload("res://game/rewards/reward_grant/reward_grant.gd")

const NETWORK_PACKAGES := [
	[0, 1, 0], [0, 6, 1], [1, 3, 1], [1, 7, 2], [2, 2, 1], [2, 5, 2],
	[4, 1, 0], [4, 6, 1], [5, 2, 1], [5, 5, 2], [6, 1, 0], [6, 6, 1],
	[7, 3, 1], [7, 7, 2], [19, 3, 1], [19, 7, 2], [20, 1, 0], [20, 6, 1],
	[23, 7, 1], [9, 1, 0], [10, 2, 1], [11, 2, 2], [12, 1, 2], [13, 3, 1],
	[14, 3, 2], [3, 3, 2], [15, 1, 2], [16, 1, 2], [21, 1, 2], [17, 1, 2],
	[18, 1, 0], [22, 1, 0], [22, 7, 1], [8, 1, 2], [24, 1, 2], [25, 1, 2],
	[26, 1, 2], [27, 1, 2], [28, 1, 2], [29, 1, 2],
]
const NETWORK_PRICES := [100, 500, 1000, 3000, 4000]


static func native_network_offers() -> Array[Dictionary]:
	var offers: Array[Dictionary] = []
	for package: Array in NETWORK_PACKAGES:
		var index: int = package[0]
		offers.append({"id": 7000 + index, "type": 7, "index": index,
			"quantity": package[1], "cash_tag": package[2], "cash_price": NETWORK_PRICES[package[2]],
			"name_record": "item_basic.group.7.entry.%d.name" % index})
	return offers


## NET 商店付款尚未接通；绿色补充剂入手即生效，原版禁止重复购买。
## 业务拒绝返回结果；技术错误记录后终止操作。
static func buy_network_offer(progress: Dictionary, offer: Dictionary) -> Dictionary:
	if not offer.get("id") is int or not offer.get("quantity") is int:
		push_error("NET 商品数据无效：%s" % offer)
		return {}
	var item_id: int = offer.id
	var count: int = offer.quantity
	if item_id <= 0 or count <= 0:
		push_error("NET 商品数据无效：%s" % offer)
		return {}
	if item_id == ItemKind.id_of(ItemKind.Kind.GROUP_7, ItemEffect.AUTO_EXPERIENCE_INDEX) and \
			progress.get("parameter", {}).get(Story.AUTO_EXPERIENCE_BONUS_KEY, false) == true:
		return {"ok": false, "error": "不能再购买了"}
	var catalog: GameplayData = AssetCatalog.load_gameplay_catalog()
	if catalog == null:
		push_error("NET 购买无法读取原道具目录")
		return {}
	var gain_effects: Array[Dictionary] = []
	var item_result: Dictionary = RewardGrant.item_result(progress, item_id, count, catalog.item(item_id),
		func(_kind: String, effect: Dictionary) -> void: gain_effects.append(effect))
	if item_result.status == RewardGrant.ItemStatus.FULL:
		return {"ok": false, "error": "背包放不下这些道具"}
	if item_result.status == RewardGrant.ItemStatus.ERROR:
		push_error(item_result.message)
		return {}
	return {"ok": true, "id": item_id, "count": count, "gain_effects": gain_effects}
