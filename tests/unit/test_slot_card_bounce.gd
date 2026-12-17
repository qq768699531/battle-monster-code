extends "res://tests/unit/gut_case.gd"

## 存档槽选中弹跳由卡片时间轴驱动，页面只负责「现在播」。
## 这条用例守住三件事：没有跑回脚本计时、位移落在 `Bounce` 包装节点上、末帧回原位。
## 另守一格：卡片画的主角流派图标取自存档数据（原生 `Prime_Game_DrawData` 的
## `Menu_battleDrawIcon0(…, preferred_mastery_index, …)`），不是另存的旧键。

const CardScene = preload("res://game/prime/slots/slot_card/slot_card.tscn")
const SlotScene = preload("res://game/prime/slots/slot_view/slot_view.tscn")
const WindowTransition = preload("res://engine/ui/window_transition/window_transition.gd")
const C = preload("res://game/prime/data/runtime_constants/runtime_constants.gd")
const Story = preload("res://game/field/runtime/story_runtime/story.gd")


func test_card_owns_the_bounce_timeline() -> void:
	var card: Node = CardScene.instantiate()
	var player: AnimationPlayer = card.get_node("AnimationPlayer")
	assert_true(player.has_animation(&"bounce"), "时间轴名字是 bounce")
	assert_true(card.get_node("Bounce") is Node2D, "位移有独立的包装节点")
	card.free()


func test_bounce_keys_hop_and_return_to_rest() -> void:
	var card: Node = CardScene.instantiate()
	var animation: Animation = card.get_node("AnimationPlayer").get_animation(&"bounce")
	assert_almost_eq(animation.length, 0.2, 0.0001, "四个 50 ms 的步长")
	assert_eq(animation.get_track_count(), 1, "只动一个属性")
	assert_eq(String(animation.track_get_path(0)), "Bounce:position", "位移作用在包装节点上")
	assert_eq(animation.track_get_key_count(0), 4, "四帧：+1、−1、+1、回原位")
	assert_eq(animation.track_get_key_value(0, 0), Vector2(0, 1))
	assert_eq(animation.track_get_key_value(0, 1), Vector2(0, -1))
	assert_eq(animation.track_get_key_value(0, 2), Vector2(0, 1))
	assert_eq(animation.track_get_key_value(0, 3), Vector2.ZERO, "末帧回到原位")
	card.free()


func test_slot_window_centers_once() -> void:
	var page: Node2D = SlotScene.instantiate()
	add_child_autofree(page)
	assert_eq(page.presentation_window().get_global_rect(), Rect2(86, 14, 228, 212))


func test_present_draws_the_saved_mastery_icon() -> void:
	var page: Node2D = SlotScene.instantiate()
	add_child_autofree(page)
	assert_true(page.configure(AssetCatalog))
	var card: Node = page._slot_details[0]
	var progress: Dictionary = Story.initial_progress(0, 2)
	progress.parameter.preferredMastery = 4
	card.set_appearance(true)
	card.present(progress)
	var mastery_icon: TextureRect = card.get_node("Bounce/Occupied/Trait")
	assert_true(mastery_icon.visible, "有流派下标时画图标")
	assert_eq(mastery_icon.texture.region.position.x, 4 * mastery_icon.texture.region.size.x,
		"图标条按下标横向取帧（六枚 13×13 的 ui_battle/frame-000）")
	progress.parameter.erase("preferredMastery")
	progress.parameter.erase("trait")
	card.set_appearance(true)
	card.present(progress)
	assert_false(mastery_icon.visible, "流派键缺失时不画图标")


func test_slot_portrait_uses_saved_evolution_and_selection() -> void:
	var page: Node2D = SlotScene.instantiate()
	add_child_autofree(page)
	assert_true(page.configure(AssetCatalog))
	var card: Node = page._slot_details[0]
	var monster := {"species": 13, "level": 5, "nativeArguments": [13, 5, 1, -1, 0]}
	var progress: Dictionary = Story.initial_progress(0, 2)
	progress.monsters = [monster]
	progress.partyOrder = [0]
	card.set_appearance(true)
	card.present(progress)
	var portrait: Control = card._portraits[0]
	assert_eq(portrait.animation._identity, "mon2/m_b_013_2")
	assert_true(portrait.animation._running)
	card.set_appearance(false)
	card.present(progress)
	assert_false(portrait.animation._running)
	assert_true(portrait.animation._grayscale)
	monster.nativeArguments[2] = 0
	card.set_appearance(true)
	card.present(progress)
	assert_eq(portrait.animation._identity, "mon2/m_b_013_1")
	assert_false(portrait.animation._grayscale)
	monster.species = 49
	monster.nativeArguments = [49, 5, 1, -1, 0]
	card.set_appearance(true)
	card.present(progress)
	assert_eq(portrait.animation._identity, "mon2/m_b_049_2", "已登记的觉醒形态应使用觉醒动作")


func test_slot_window_owns_title_and_footers() -> void:
	var page: Node2D = SlotScene.instantiate()
	add_child_autofree(page)
	assert_true(page.configure(AssetCatalog))
	var paint := {
		"scene": C.NETWORK, "network_slot_page": true, "window_state": 4,
		"slot_positions": [Vector2(95, 37), Vector2(95, 124)],
		"save_slots": [false, false], "save_slot_selected": 0,
	}
	page.present(paint)
	var window: Control = page.presentation_window()
	assert_eq(window.get_node("Bounds/Title").text, AssetCatalog.text_message(Msg.SOURCE, Msg.Id.TITLE_MENU_NETWORK))
	assert_eq(page.footer_rect(TouchCode.Key.OK), window.footer_rect(WindowTransition.FooterSlot.LEFT))
	assert_eq(page.footer_rect(TouchCode.Key.BACK), window.footer_rect(WindowTransition.FooterSlot.RIGHT))
	assert_eq(page.geometry().footers, [page.footer_rect(TouchCode.Key.OK), page.footer_rect(TouchCode.Key.BACK)])


func test_slot_instances_keep_data_and_selection_independent() -> void:
	var page: Node2D = SlotScene.instantiate()
	add_child_autofree(page)
	assert_true(page.configure(AssetCatalog))
	var first: Dictionary = Story.initial_progress(0, 2)
	var second: Dictionary = Story.initial_progress(1, 2)
	first.parameter.preferredMastery = 1
	second.parameter.preferredMastery = 4
	var progress: Array[Dictionary] = [first, second]
	page.slot_progress = progress
	var paint := {
		"scene": C.SAVE_SELECT, "window_state": 4,
		"slot_positions": [Vector2(95, 37), Vector2(95, 124)],
		"save_slots": [true, true], "save_slot_selected": 0,
	}
	page.present(paint)
	var first_card: Node2D = page._slot_details[0]
	var second_card: Node2D = page._slot_details[1]
	var first_icon: TextureRect = first_card.get_node("Bounce/Occupied/Trait")
	var second_icon: TextureRect = second_card.get_node("Bounce/Occupied/Trait")
	assert_eq(first_icon.texture.region.position.x, 13.0)
	assert_eq(second_icon.texture.region.position.x, 52.0)
	assert_false(first_card.material.get_shader_parameter("grayscale"))
	assert_true(second_card.material.get_shader_parameter("grayscale"))
	paint.save_slots = [false, true]
	paint.save_slot_selected = 1
	page.present(paint)
	assert_true(first_card.get_node("Bounce/Empty").visible)
	assert_false(first_card.get_node("Bounce/Occupied").visible)
	assert_true(second_card.get_node("Bounce/Occupied").visible)
	assert_eq(second_icon.texture.region.position.x, 52.0, "改变另一槽不能污染数据")
	assert_true(first_card.material.get_shader_parameter("grayscale"))
	assert_false(second_card.material.get_shader_parameter("grayscale"))


func test_slot_labels_follow_their_cards_bounce() -> void:
	var page: Node2D = SlotScene.instantiate()
	add_child_autofree(page)
	assert_true(page.configure(AssetCatalog))
	var paint := {
		"scene": C.SAVE_SELECT, "window_state": 4,
		"slot_positions": [Vector2(95, 37), Vector2(95, 124)],
		"save_slots": [false, false], "save_slot_selected": 0,
	}
	for index in range(2):
		paint.save_slot_selected = index
		page.present(paint)
		var card: Node2D = page._slot_details[index]
		var names: Node2D = page._slot_names[index]
		var other_names: Node2D = page._slot_names[1 - index]
		var panel: Control = card.get_node("Bounce/Panel")
		var player: AnimationPlayer = card.get_node("AnimationPlayer")
		player.seek(0.15, true)
		var names_rest := names.global_position
		var panel_rest := panel.global_position
		var other_rest := other_names.global_position
		player.seek(0.05, true)
		assert_eq(names.global_position - names_rest, panel.global_position - panel_rest,
			"槽位文字和卡片一起移动")
		assert_eq(names.global_position - names_rest, Vector2(0, -1))
		assert_eq(other_names.global_position, other_rest, "另一槽位不随之移动")
		assert_true(names.get_node("Number%d" % index).visible, "显示对应槽位编号")
		assert_false(names.get_node("Number%d" % (1 - index)).visible, "隐藏另一槽位编号")
		assert_eq(names.modulate.a, 1.0)
		assert_eq(other_names.modulate.a, 0.5)
