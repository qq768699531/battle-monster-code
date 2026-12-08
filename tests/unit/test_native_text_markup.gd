extends "res://tests/unit/gut_case.gd"

## 正文控制码的唯一解析处：`#C` 换调色板下标、`#P` 定义调色板、`[color=#RRGGBB]` 段色。
## 消息栈、对话正文与通用 Box2 对话框都走这里。

const TextMarkup = preload("res://engine/ui/native_text_markup/native_text_markup.gd")


func test_segments_switch_palette_colors() -> void:
	var segments := TextMarkup.segments("#C5任务#C0完成")
	assert_eq(segments.map(func(segment: Dictionary) -> Array: return [segment.text, segment.rgb]),
		[["任务", 0xFFFF00], ["完成", 0xFFFFFF]], "调色板 5 是黄、0 是白")


func test_segments_accept_the_exported_color_span() -> void:
	var segments := TextMarkup.segments("[color=#FF0000]失败[/color]")
	assert_eq(segments.size(), 1, "段色标记不产生空段")
	assert_eq([segments[0].text, segments[0].rgb], ["失败", 0xFF0000], "开标记直接给 0xRRGGBB")


## 调色板定义码 `#P1F0` 只作用于本文本：`#C0` 取到的是刚定义的 0x10F000。
func test_palette_definition_applies_to_this_text() -> void:
	var segments := TextMarkup.segments("#P1F0#C0绿")
	assert_eq([segments[0].text, segments[0].rgb], ["绿", 0x10F000],
		"#P 三字节按 (r<<20)|(g<<12)|(16*b) 展开")
	var invalid := TextMarkup.segments("#PzF0#C0绿")
	assert_eq(invalid[0].rgb, 0x00F000, "无效色值沿用零分量")


func test_visible_text_strips_every_form() -> void:
	assert_eq(TextMarkup.visible_text("#C5任务[color=#FF0000]失败[/color]#P1F0#C1结束"),
		"任务失败结束", "两种控制码与段色标记都不进可见文本")


## 通用对话框把原生码改写成 `NativeTextLayout` 认的段色标记，折行与绘制共用一条路径。
func test_to_markup_rewrites_native_codes() -> void:
	assert_eq(TextMarkup.to_markup("#C5任务"), "[color=#FFFF00]任务[/color]")
	assert_eq(TextMarkup.to_markup("普通正文"), "普通正文", "没有控制码时原样返回")
	assert_eq(TextMarkup.to_markup("[color=#00FF00]绿[/color]"), "[color=#00FF00]绿[/color]",
		"已经是段色标记的文本不改写")


## 通用的分页正文行自己就会解析控制码：页面只给原始文本，不用各自扫 `#C`。
func test_text_page_line_styles_native_codes() -> void:
	var line_node: Control = preload("res://engine/ui/text_page_line/text_page_line.tscn").instantiate()
	add_child_autofree(line_node)
	line_node.call("present", "#C5黄", {})
	var rich: Control = line_node.get_node("Line/Normal/Rich")
	assert_true(rich.visible, "带颜色的行走 native_label")
	assert_eq(rich.get("_line").glyphs[0].color, Color8(0xFF, 0xFF, 0x00), "调色板 5 的黄")
