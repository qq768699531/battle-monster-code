extends "res://tests/unit/gut_case.gd"

const FieldScene = preload("res://game/field/runtime/field_runtime/field_runtime.tscn")
const FieldRuntime = preload("res://game/field/runtime/field_runtime/field_runtime.gd")
const Story = preload("res://game/field/runtime/story_runtime/story.gd")
const WorldResources = preload("res://game/field/world_resources/world_resources.gd")


class Slot extends RefCounted:
	var progress: Dictionary

	func load_slot(_slot: int) -> Dictionary:
		return {"status": "ready", "progress": progress.duplicate(true)}


func test_reopen_resets_selection_and_reads_live_progress() -> void:
	var resources := WorldResources.new()
	assert_true(resources.initialize(AssetCatalog))
	var slot := Slot.new()
	slot.progress = Story.initial_progress(0, 2)
	Story.place_hero(slot.progress, 41, Vector2i(3, 2))
	slot.progress.eventId = 65535
	slot.progress.monsters = [{"species": 49, "level": 80,
		"nativeArguments": [49, 80, 0, -1, 0], "nickname": 0, "experience": 0}]
	slot.progress.partyOrder = [0]
	var field: FieldRuntime = FieldScene.instantiate()
	add_child(field)
	assert_true(field.start_slot(slot, 0, resources, AssetCatalog))
	field._open_menu()
	var menu: Control = field.menu_view
	menu.select_tab(MenuModel.Tab.ITEMS)
	menu.selected_bag_category = 2
	menu.close_menu()
	assert_false(field.menu_open)
	field.story.progress.parameter.moneyBalance = 123
	field._open_menu()
	assert_same(field.menu_view, menu, "正常关闭后复用场景")
	assert_eq(menu.selected_tab, MenuModel.Tab.STATUS, "重开回到默认页签")
	assert_eq(menu.selected_bag_category, 0, "重开回到默认背包")
	assert_eq(menu.story_progress.parameter.moneyBalance, 123, "重开读取实时进度")
	field._close_menu()
	field._open_menu()
	assert_ne(field.menu_view, menu, "宿主强制关闭时不复用可能未完成的子窗口")
	field.queue_free()
	await get_tree().process_frame
