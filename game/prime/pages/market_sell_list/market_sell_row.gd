extends Control
## 精灵市场 - 我的出售列表的一行（原生 `Online_Auction_Sell_List_DrawItem`，189×23）。
##
## 原生一行：等级块＋两位等级、BRAIN 当前/上限、状态块（67 宽，未售出画 297「出售中」、
## 已售出画买家名）、价格右对齐到 `x+176` 加「G」。行底色与边框同购买列表
## （`#0E1B2F`／`#196485`／选中 `#06CAE9`）。

const Common = preload("res://game/prime/pages/market_common/market_common.gd")

const SELECTED_COLOR := Color("#06CAE9")
const NORMAL_COLOR := Color("#196485")

var _on_sale := "出售中"


## 297 的正文由页面在 `configure()` 里灌进来（本行不持有目录）；BRAIN 用原生数字图集
## （`Menu_numDrawNumber` 的 5px 小号字），普通字体在两个数字位里放不下 “24/99”。
func configure(catalog: Object) -> void:
	if catalog != null:
		_on_sale = catalog.text_message(Msg.SOURCE, Msg.Id.MARKET_ON_SALE)
	$Brain.configure(catalog)


func present(row: Dictionary, selected: bool) -> void:
	$Frame.border_color = SELECTED_COLOR if selected else NORMAL_COLOR
	$Selection.visible = selected
	$Level.text = Common.level_text(int(row.get("level", 0)))
	$Brain.present("%d/%d" % [maxi(int(row.get("brain_current", -1)), 0),
		maxi(int(row.get("brain_limit", -1)), 0)])
	var on_sale := bool(row.get("on_sale", str(row.get("status", "")) != "sold"))
	$Status.text = _on_sale if on_sale else str(row.get("buyer", ""))
	$Price.text = "%dG" % int(row.get("price", 0))
