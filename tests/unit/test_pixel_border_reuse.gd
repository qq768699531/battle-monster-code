extends "res://tests/unit/gut_case.gd"

const PixelBorderScript = preload("res://engine/ui/pixel_border/pixel_border.gd")
const StatusMonsterScene = preload("res://game/menu/status/status_monster/status_monster.tscn")
const PartyMonsterScene = preload("res://game/menu/party/party_monster.tscn")
const PartyDetailMonsterScene = preload("res://game/menu/party/party_detail/party_detail_monster.tscn")
const CompactSkillScene = preload("res://game/menu/status/status_skill/status_skill_compact.tscn")
const BookMonsterScene = preload("res://game/menu/book/book_monster/book_monster.tscn")
const StoryChoiceScene = preload("res://game/field/runtime/story_choice/story_choice.tscn")
const OptionCardScene = preload("res://game/menu/options/option_card/option_card.tscn")
const MenuOutlineScene = preload("res://engine/ui/menu_outline/menu_outline.tscn")
const MenuScene = preload("res://game/menu/screen/menu/menu.tscn")


func _find_pixel_border(root: Node, node_name: StringName, size: Vector2) -> Control:
	for node: Node in root.find_children("*", "Control", true, false):
		if node.name == node_name and node.get_script() == PixelBorderScript:
			var control := node as Control
			if control.size == size and control.get("border_color") == Color.BLACK:
				return control
	return null


func test_monster_attribute_frames_reuse_pixel_border() -> void:
	for scene: PackedScene in [
		StatusMonsterScene, PartyMonsterScene, PartyDetailMonsterScene, BookMonsterScene,
	]:
		var root: Control = scene.instantiate()
		var border := _find_pixel_border(root, &"Border", Vector2(15, 15))
		assert_not_null(border, scene.resource_path)
		var attribute: Control = border.get_parent().find_child("Attribute", false, false)
		assert_lt(attribute.get_index(), border.get_index(), scene.resource_path)
		root.free()


## Menu_Monster_DrawSkill 的紧凑格是 22×22 的纯色填充，四角各空一个像素。
func test_compact_passive_skill_pixel_corners_and_colors() -> void:
	var viewport := SubViewport.new()
	viewport.size = Vector2i(44, 22)
	viewport.transparent_bg = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child_autofree(viewport)
	for index in 2:
		var slot := CompactSkillScene.instantiate()
		viewport.add_child(slot)
		slot.position = Vector2(index * 22, 0)
		slot.present(slot.State.EMPTY, index == 0, true)
	await get_tree().process_frame
	RenderingServer.force_draw(false)
	var pixels := viewport.get_texture().get_image()
	for left in [0, 22]:
		var color := Color("#ffb618") if left == 0 else Color("#070f1b")
		assert_eq([pixels.get_pixel(left, 0).a, pixels.get_pixel(left + 21, 0).a,
			pixels.get_pixel(left, 21).a, pixels.get_pixel(left + 21, 21).a],
			[0.0, 0.0, 0.0, 0.0], "四角透明")
		assert_eq([pixels.get_pixel(left + 1, 0), pixels.get_pixel(left, 1),
			pixels.get_pixel(left + 1, 1)], [color, color, color], "切角相邻像素保持原版填色")


func test_story_and_option_frames_reuse_pixel_border() -> void:
	var story: Control = StoryChoiceScene.instantiate()
	var portrait_outlines := story.find_children("PortraitOutline", "Control", true, false)
	assert_eq(portrait_outlines.size(), 2)
	for outline: Node in portrait_outlines:
		assert_eq(outline.get_script(), PixelBorderScript)
	story.free()

	var option: Control = OptionCardScene.instantiate()
	for node_name: String in ["Inner", "Outer"]:
		var outline: Control = option.find_child(node_name, false, false)
		assert_eq(outline.get_script(), PixelBorderScript)
		assert_eq(outline.get("border_color"), Color.WHITE)
	option.free()


func test_menu_outline_uses_default_pixel_border_without_expanding() -> void:
	var root: Control = MenuOutlineScene.instantiate()
	add_child_autofree(root)
	var outline: Control = root.find_child("Outer", false, false)
	assert_eq(outline.get_script(), PixelBorderScript)
	assert_eq(outline.size, root.size, "菜单窗框不能继承额外的固定尺寸")
	assert_eq(outline.get("border_width"), 1)
	assert_eq(outline.get("border_color"), Color.BLACK)
	assert_eq(outline.get("border_colors"), PackedColorArray([
		Color.BLACK, Color.BLACK, Color(0.72549, 0.72549, 0.72549, 1),
	]))
	assert_true(outline.get("inset_corners"))
	assert_eq(outline.get("bg_color"), Color.TRANSPARENT)


func test_menu_content_frame_uses_square_pixel_border() -> void:
	var menu: Control = MenuScene.instantiate()
	add_child_autofree(menu)
	# 非整数缩放下分开光栅化会露出背景，正文内框与底栏必须在同一逻辑画布合成。
	var viewport: SubViewport = menu.get_node("Frame/Viewport")
	var frame: Control = viewport.get_node("Body/Edge")
	var footer: Control = viewport.get_node("Footer")
	assert_eq(viewport.size, Vector2i(400, 240))
	assert_eq(frame.get_global_rect().end.y, footer.position.y)
	assert_eq(frame.get_script(), PixelBorderScript)
	assert_false(frame.get("inset_corners"))


func test_grid_backgrounds_draw_before_their_shared_border() -> void:
	var list := preload("res://game/field/runtime/item_grid_window/item_grid_frame.tscn").instantiate()
	assert_lt(list.get_node("InfoStrip").get_index(), list.get_node("InsetPixelBorder").get_index())
	list.free()
	for test_case: Array in [
		["res://game/menu/network/network.tscn", "InfoBackground", "GridFrame"],
		["res://game/menu/item/items/items.tscn", "GridMaskOne", "GridFrameOne"],
		["res://game/menu/item/items/items.tscn", "GridMaskTwo", "GridFrameTwo"],
		["res://game/field/monsters/monster_enchant/monster_enchant.tscn", "Body/ListStrip", "Body/ListFrame"],
		["res://game/field/monsters/monster_mix/monster_mix.tscn", "Body/ListStrip", "Body/ListFrame"],
		["res://game/field/guild/guild_challenge/guild_challenge.tscn", "Body/Fill", "Body/Panel"],
	]:
		var page := (load(test_case[0]) as PackedScene).instantiate()
		var background: Control = page.get_node(test_case[1])
		var frame: Control = page.get_node(test_case[2])
		var border: Control = frame.get_node("InsetPixelBorder")
		assert_eq(border.get_script(), PixelBorderScript, test_case[0])
		assert_lt(background.get_index(), frame.get_index(), test_case[0])
		assert_eq(background.show_behind_parent, frame.show_behind_parent, test_case[0])
		page.free()


func test_status_card_value_background_does_not_cover_border() -> void:
	var card := (load("res://game/menu/status/status_card/status_card.tscn") as PackedScene).instantiate()
	var background: Control = card.get_node("Background")
	var value_background: Control = card.get_node("ValueBackground")
	var border: Control = card.get_node("InsetPixelBorder")
	assert_lt(background.get_index(), value_background.get_index())
	assert_lt(value_background.get_index(), border.get_index())
	assert_eq(border.get_script(), PixelBorderScript)
	assert_eq(border.get("bg_color"), Color.TRANSPARENT)
	card.free()
