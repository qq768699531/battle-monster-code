extends "res://tests/unit/gut_case.gd"

## 属性槽：外部只给物种号，属性下标／图标／颜色在里面算。

const MasterySlot = preload("res://game/field/monsters/mastery_view/mastery_slot/mastery_slot.gd")
const SlotScene = preload("res://game/field/monsters/mastery_view/mastery_slot/mastery_slot.tscn")
const MasteryScene = preload("res://game/field/monsters/mastery_view/mastery_view.tscn")
const GameKeys = preload("res://engine/input/game_keys.gd")
const PixelBorderScript = preload("res://engine/ui/pixel_border/pixel_border.gd")


func test_attribute_resolution_follows_the_species_group() -> void:
	var catalog: GameplayData = AssetCatalog.load_gameplay_catalog()
	assert_eq([MasterySlot.attribute_index(catalog, 21), MasterySlot.attribute_index(catalog, 43),
		MasterySlot.attribute_index(catalog, 131)], [0, 1, 5], "物种 21/43/131 的组号 1/2/6")
	assert_eq(MasterySlot.attribute_label("[color=#E06040][火[/color]"), "[火",
		"从 msg 154–159 的形状里取正文")
	assert_eq(MasterySlot.attribute_color(1).to_html(false), "e06040", "火属性颜色取 fxt 155")


func test_slot_presents_the_attribute_icon_frame() -> void:
	var slot: Control = SlotScene.instantiate()
	add_child_autofree(slot)
	assert_true(slot.present(43, true), "物种 43（火）能显示")
	var icon := slot.get_node("Icon") as TextureRect
	assert_true(icon.texture != null and icon.texture.get_size() == Vector2(33, 30),
		"图标取 frame-014 的 33×30 一格")
	assert_true(slot.get_node("Selected").visible and slot.get_node("Outline").visible,
		"选中态的渐变与白框可见")
	var outline: Control = slot.find_child("Outline", false, false)
	assert_eq(outline.get_script(), PixelBorderScript)
	assert_eq(outline.get("border_color"), Color.WHITE)


func test_gamepad_mastery_confirmation_requires_yes() -> void:
	var view: Control = MasteryScene.instantiate()
	add_child_autofree(view)
	var names: Array[String] = ["水", "火", "木", "风", "光", "暗"]
	assert_true(view.present(names))
	var accept := InputEventJoypadButton.new()
	accept.button_index = JOY_BUTTON_A
	accept.pressed = true
	var left := InputEventJoypadButton.new()
	left.button_index = JOY_BUTTON_DPAD_LEFT
	left.pressed = true
	assert_true(view.handle_key(GameKeys.keycode_of(accept)), "首次确认打开确认框")
	await wait_seconds(0.5)
	assert_true(view.handle_key(GameKeys.keycode_of(left)), "方向键选择是")
	assert_false(view.handle_key(GameKeys.keycode_of(accept)), "选择是后交由宿主提交")
	view.clear()
	assert_true(view.present(names))
	assert_true(view.handle_key(GameKeys.keycode_of(accept)))
	assert_true(view.handle_key(GameKeys.keycode_of(accept)), "默认否不会提交")
	assert_true(view.confirm_closing())
