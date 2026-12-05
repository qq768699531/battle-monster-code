extends Control
## 购买挂单复用交易摘要行；卖家编号按原生 Online_phnCONVERT2 掩码显示。

const IslandId = preload("res://game/prime/network/island_id/island_id.gd")

@onready var row: Control = $Row


func present(listing: Dictionary, selected: bool) -> void:
	var seller_id: String = listing["seller_id"]
	row.present_seller(int(listing.get("level", 0)), int(listing.get("brain_current", 0)),
		int(listing.get("brain_limit", 0)), IslandId.masked(seller_id),
		int(listing.get("price", 0)), selected)
