extends "res://tests/unit/gut_case.gd"

var _assets: Node


func before_all() -> void:
	_assets = get_node("/root/AssetCatalog")


func test_translation_resource_is_registered() -> void:
	assert_eq(_assets.text_translation.resource_path,
		"res://content/text_tables/zh_CN.tres", "唯一可编辑的 Translation 资源")


func test_menu_messages_resolve_through_translation() -> void:
	assert_eq(_assets.text_message(Msg.SOURCE, Msg.Id.LOCKED), "[已上锁]")


func test_elemental_absorption_names_match_all_three_ranks() -> void:
	for group in [[118, "水的吸收"], [121, "火的吸收"], [124, "木的吸收"]]:
		var names := []
		for rank in 3:
			var record := "item_skill.group.%d.name" % (group[0] + rank)
			names.append(_assets.text_message("common/item_skill.dat", record))
		assert_eq(names, [group[1], group[1], group[1]])


func test_npc_names_center_without_padding_in_name_plate() -> void:
	var plate: Control = preload("res://engine/ui/name_plate/name_plate.tscn").instantiate()
	add_child_autofree(plate)
	for example: Array in [[34, "克撒林", 40.0], [35, "汤姆福特", 50.0], [51, "传送管理人", 60.0]]:
		var name_text: String = _assets.text_message("npc", example[0])
		assert_eq(name_text, example[1], "NPC 名称不含影响居中的填充空格")
		plate.present(true, name_text, null)
		assert_eq(plate.size.x, example[2], "名字条宽度随三、四、五字名称变化")
		assert_eq(plate.position.x, -example[2] / 2.0, "名字条保持居中")


## 原生 `#C`／`#P` 换色已落成正文内联的 `[color=#RRGGBB]…[/color]`（`script\export_text_colors.py`
## 从 `JC_fntDrawText:265-274`／`JC_fntSetPALETTE` 的调色板语义展开），正文里不再有控制码。
func test_translation_bodies_use_color_markup() -> void:
	assert_eq([_assets.text_message(Msg.SOURCE, Msg.Id.DAMAGE_ADVANTAGE).begins_with(
			"[color=#FFFF00]"),
		_assets.text_message(Msg.SOURCE, Msg.Id.DAMAGE_DISADVANTAGE).begins_with(
			"[color=#F00000]")], [true, true],
		"407 保留原生黄 0xFFFF00、408 保留原生红 0xF00000")
	var keys: Array = _assets.text_translation.get_message_list()
	var coded: Array[String] = []
	for key: String in keys:
		var body := String(_assets.text_translation.get_message(key))
		if body.contains("#C") or body.contains("#P"):
			coded.append(key)
	assert_true(not keys.is_empty() and coded.is_empty(),
		"全表正文里残留的原生 #C／#P 控制码为 0 条")


func test_method_twin_text_preserves_real_line_breaks() -> void:
	var original: String = _assets.text_message("skt/method.fxt", 55)
	assert_true(original.contains("\n"))
	for source in ["ktf/method.fxt", "ktf2/method.fxt", "ktfA/method.fxt",
			"lgt/method.fxt", "lgt2/method.fxt", "lgtA/method.fxt",
			"skt/method_.fxt", "skt2/method.fxt", "sktA/method.fxt"]:
		assert_eq(_assets.text_message(source, 55), original)


func test_startup_reports_no_errors() -> void:
	assert_eq(_assets.get_startup_errors(), [], "启动期没有资源错误")


## 点阵字库补齐「娲」「樨」两字后不再挂系统字体回退：缺字就当场暴露，不靠回退掩盖。
func test_native_label_uses_the_pixel_font_without_fallback() -> void:
	var theme: Theme = load("res://engine/ui/native_label/ui_theme.tres")
	var font: Font = theme.default_font
	assert_not_null(font, "主题挂了字体")
	assert_eq(String(font.resource_path),
		"res://engine/ui/theme/boutique-bitmap-regular-proportional-10px-round.ttf", "回到 10px 点阵字")
	assert_eq(font.fallbacks.size(), 0, "不再有缺字回退")
	# 旧点阵字缺的正是这几个字：新字库必须自带，否则等于把问题从“回退掩盖”换成“画不出来”。
	for text: String in ["女娲", "木樨兽", "狼毛"]:
		for character: String in text:
			assert_true(font.has_char(character.unicode_at(0)), "新字库含「%s」" % character)
	assert_eq(_assets.text_message("common/item_mon.dat", "item_mon.group.59.name"), "木樨兽",
		"No.060 的名字仍有原文，不靠改词规避缺字")
	assert_eq(_assets.text_message("common/item_mon.dat", "item_mon.group.19.name"), "女娲",
		"No.020 的名字仍有原文")
