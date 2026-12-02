extends Control
## 精灵市场 - 购买列表的一行（原生 `Online_Auction_Buy_List_DrawItem`，179×23）。
##
## 原生一行从左到右：18×19 的等级块＋两位等级、BRAIN 当前/上限、67 宽的出售者块、
## 价格右对齐到 `x+176` 再加一个「G」。行底色 `#0E1B2F`，未选中边框 `#196485`、
## 选中 `#06CAE9`（原生 `0xE1B2F`／`0x196485`／`0x6CAE9`）。列表行不画立绘与种族名。

const Common = preload("res://game/prime/pages/market_common/market_common.gd")

const SELECTED_COLOR := Color("#06CAE9")
const NORMAL_COLOR := Color("#196485")


## 行里的 BRAIN 用原生数字图集（`Menu_numDrawNumber` 的 5px 小号字），普通字体在两个
## 数字位里放不下 “24/99”，会顶到右边的出售者列。
func configure(catalog: Object) -> bool:
	return bool($Brain.configure(catalog))


func present(row: Dictionary, selected: bool) -> void:
	$Frame.border_color = SELECTED_COLOR if selected else NORMAL_COLOR
	$Selection.visible = selected
	$Level.text = Common.level_text(int(row.get("level", 0)))
	$Brain.present("%d/%d" % [maxi(int(row.get("brain_current", -1)), 0),
		maxi(int(row.get("brain_limit", -1)), 0)])
	$Seller.text = str(row.get("seller", ""))
	$Price.text = "%dG" % int(row.get("price", 0))
