extends "res://tests/unit/gut_case.gd"

const Layout = preload("res://engine/ui/native_text_layout/native_text_layout.gd")
const PrimeLayout = preload("res://game/prime/ui/layout/layout.gd")


func test_legacy_suite() -> void:
	var font: Font = PrimeLayout.UI_FONT
	var white := Color8(240, 240, 240)
	var accent := Color8(240, 176, 144)
	var width := 2.0 * Layout.DOUBLE_BYTE_WIDTH + Layout.SPACE_WIDTH + 5.0
	var styled := Layout.layout(
		"[color=#F0B090]精 [/color][color=#F0F0F0]灵状态[/color]\n[color=#F0B090]帮助[/color]",
		font, PrimeLayout.FONT_SIZE, width, true)
	assert_true(styled.error.is_empty() and styled.lines.size() == 3 and
		styled.lines[0].text == "精 灵" and styled.lines[1].text == "状态" and
		styled.lines[0].glyphs[0].color == accent and styled.lines[0].glyphs[2].color == white,
		"inline colors and native cells survive soft wrapping")
	var invalid := Layout.layout("[color=#F0B090]帮助", font, PrimeLayout.FONT_SIZE)
	assert_true(not invalid.error.is_empty(), "unterminated color spans are rejected")


func test_single_line_anchor_positions() -> void:
	var font: Font = PrimeLayout.UI_FONT
	var size: int = PrimeLayout.FONT_SIZE
	var cell := Layout.TEXT_CELL_HEIGHT
	var line := TextLine.new()
	line.add_string("标题", font, size)
	var origin := Layout.single_line_position(font, "标题", Vector2.ZERO, 0, size, cell)
	var centered := Layout.single_line_position(font, "标题", Vector2.ZERO, 17, size, cell)
	var lower_right := Layout.single_line_position(font, "标题", Vector2.ZERO, 34, size, cell)
	assert_eq(centered - origin, Vector2(-floorf(line.get_size().x / 2.0), -cell / 2),
		"中心标题的横纵锚点保持不变")
	assert_eq(lower_right - origin, Vector2(-line.get_size().x, -cell),
		"右下锚点保持不变")


func test_wrapping_preserves_color_across_lines() -> void:
	var lines := Layout.wrap_text("[color=#FF0000]AB[/color]", 1.0,
		PrimeLayout.UI_FONT, PrimeLayout.FONT_SIZE)
	assert_eq(lines, ["[color=#FF0000]A[/color]", "[color=#FF0000]B[/color]"],
		"折行时颜色跨度在每行闭合并重开")
	assert_eq(PrimeLayout.wrap_text("[color=#FF0000]AB[/color]", 1.0, PrimeLayout.UI_FONT),
		lines, "页面继续使用同一份折行规则")
