extends VBoxContainer
## 分页正文的单行。
##
## 行文本可以带原生控制码（`#C`／`#P`）或 `[color=#RRGGBB]` 段色：本组件自己把它们交给
## `NativeTextMarkup` 解析，再走 `NativeTextLayout` 得到逐字带色的 `native_label` 行，
## 调用方只给原始文本，不需要各自扫控制码。显式传入 `rich` 时以 `rich` 为准。

const TextMarkup = preload("res://engine/ui/native_text_markup/native_text_markup.gd")
const TextLayout = preload("res://engine/ui/native_text_layout/native_text_layout.gd")
const UI_THEME = preload("res://engine/ui/native_label/ui_theme.tres")


func present(text: String, rich: Dictionary, color: Color = Color.WHITE,
		indented: bool = false, gap: bool = false) -> void:
	$Gap.visible = gap
	$Line/Normal.visible = not indented
	$Line/Indented.visible = indented
	var group := $Line/Indented if indented else $Line/Normal
	var styled := rich
	var plain := text
	if styled.is_empty() and TextMarkup.has_codes(text):
		var layout := TextLayout.layout(TextMarkup.to_markup(text), UI_THEME.default_font,
			UI_THEME.default_font_size, 0.0, false)
		if layout.has("lines") and not layout.lines.is_empty():
			styled = layout.lines[0]
			plain = TextMarkup.visible_text(text)
	group.get_node("Plain").visible = styled.is_empty()
	group.get_node("Rich").visible = not styled.is_empty()
	if styled.is_empty():
		group.get_node("Plain").text = plain
		group.get_node("Plain").color = color
	else:
		group.get_node("Rich").set_line(styled)
	notification(Container.NOTIFICATION_SORT_CHILDREN)
