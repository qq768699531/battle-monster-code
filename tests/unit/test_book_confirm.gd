extends "res://tests/unit/gut_case.gd"

## 图鉴总装进两页子图鉴：页面的确认框本身就是窗口（`confirm_box.gd` 继承 `window_transition.gd`），
## 开合要直接调它自己；对它再写 `.window` 会在 `present()` 的复位里崩。

const BookScene = preload("res://game/menu/book/book.tscn")
const Story = preload("res://engine/data/story/story.gd")


func test_open_monster_and_skill_pages() -> void:
	var assets := get_node("/root/AssetCatalog")
	var catalog: Variant = assets.load_gameplay_catalog()
	var book: Control = BookScene.instantiate()
	add_child_autofree(book)
	await get_tree().process_frame
	var progress: Dictionary = Story.initial_progress(0, 2)
	assert_true(book.open(assets, catalog, progress), "图鉴总装打开目录页")
	await wait_seconds(0.6)
	book._open(0)
	await wait_seconds(0.9)
	var monster: Control = book.get_node("BookMonster")
	assert_eq([book._page, monster.visible], [1, true], "进精灵图鉴页（确认框复位不崩）")
	book._back_to_list()
	await wait_seconds(0.9)
	book._open(1)
	await wait_seconds(0.9)
	var skill: Control = book.get_node("BookSkill")
	assert_eq([book._page, skill.visible], [2, true], "进技能书页（确认框复位不崩）")
