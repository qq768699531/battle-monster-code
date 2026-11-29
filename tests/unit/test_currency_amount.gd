extends "res://tests/unit/gut_case.gd"

## 金币数量通用控件：三位分组、缺档占位，以及 `present()`／`present_balance()` 的显隐切换。

const AmountScene = preload("res://engine/ui/currency_amount/currency_amount.tscn")


func test_grouped_uses_dot_every_three_digits() -> void:
	assert_eq([CurrencyAmount.grouped(0), CurrencyAmount.grouped(999),
		CurrencyAmount.grouped(1234567)], ["0", "999", "1.234.567"], "原生三位分组")


func test_present_balance_swaps_the_number_and_the_placeholder() -> void:
	var amount: CurrencyAmount = AmountScene.instantiate()
	add_child_autofree(amount)
	amount.present_balance(null)
	assert_true(amount.get_node("Unknown").visible, "缺档画 -- 占位")
	assert_false(amount.get_node("Number").visible, "缺档不画数字")
	assert_eq(amount.tooltip_text, CurrencyAmount.UNKNOWN_TOOLTIP, "缺档给提示")
	amount.present_balance(1234)
	assert_false(amount.get_node("Unknown").visible, "有余额收起占位")
	assert_true(amount.get_node("Number").visible, "有余额画数字")
	assert_eq(amount.tooltip_text, "")
	var shown := 0
	for glyph: Node in amount.get_node("Number/Glyphs").get_children():
		if glyph.visible:
			shown += 1
	assert_eq(shown, 5, "1.234 是 5 个字形")
