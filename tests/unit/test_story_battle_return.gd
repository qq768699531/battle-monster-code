extends "res://tests/unit/gut_case.gd"

const Story = preload("res://game/field/runtime/story_runtime/story.gd")
const WorldResources = preload("res://game/field/world_resources/world_resources.gd")
const FieldScene = preload("res://game/field/runtime/field_runtime/field_runtime.tscn")

class Slot extends RefCounted:
	var progress: Dictionary

	func load_slot(_slot: int) -> Dictionary:
		return {"status": "ready", "progress": progress.duplicate(true)}


func test_story_battle_return() -> void:
	Engine.time_scale = 8.0
	var resources := WorldResources.new()
	assert_true(resources.initialize(AssetCatalog))
	var store := Slot.new()
	store.progress = Story.initial_progress(0, 2)
	Story.place_hero(store.progress, 5, Vector2i(9, 24))
	store.progress.eventId = 7
	store.progress.monsters = []
	for _index in range(3):
		store.progress.monsters.append({"species": 49, "level": 80,
			"nativeArguments": [49, 80, 0, -1, 0], "nickname": 0, "experience": 0})
	store.progress.partyOrder = [0, 1, 2]
	var field = FieldScene.instantiate()
	add_child_autofree(field)
	assert_true(field.start_slot(store, 0, resources, AssetCatalog))
	var deadline := Time.get_ticks_msec() + 75000
	var reached_battle := false
	var won := false
	var moved := false
	var removed := false
	var samples: Array = []
	var returned := false
	for _frame in range(12000):
		if Time.get_ticks_msec() >= deadline:
			break
		if not field.dialogue.is_empty():
			field.confirm_dialogue()
		field.advance(0.05)
		if field.battle_view != null:
			reached_battle = true
			var view = field.battle_view
			if not view.auto_mode and view.phase in ["command", "target"]:
				view.press("Book")
			if view.battle.result == "won":
				won = true
			if view.phase == "result":
				view.press("Enter")
		if field.story.progress.eventId == 8 and int(field.story.progress.cursor) == 17:
			returned = field.battle_view == null and field.story._pending.get("kind") != "battle"
			var member: Dictionary = field.story._actor(13)
			if not member.is_empty():
				samples.append([float(member.x), float(member.y)])
				if float(member.y) > 26.0:
					moved = true
		if moved and field.story.progress.eventId == 8 and field.story._actor(13).is_empty():
			removed = true
			break
		await get_tree().process_frame
	assert_true(reached_battle, "事件7须实际进入战斗")
	assert_true(won, "须通过真实战斗获胜")
	assert_true(returned, "战斗视图和剧情战斗等待必须在事件8走位前结束")
	assert_true(moved, "事件8演员13须实际走位")
	assert_true(removed, "事件8演员13须在原版指令处移除")
	assert_eq(samples, [[12.0, 26.25], [12.0, 26.5], [12.0, 26.75], [12.0, 27.0],
		[12.0, 27.25], [12.0, 27.5], [12.0, 27.75]],
		"事件8等待8帧，每帧走4像素，最后一帧执行原版删除指令")
