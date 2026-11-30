extends "res://tests/unit/gut_case.gd"

## 图鉴总装：三个页面各有一个 `Window` 实例，开合信号在页面自己的 `window` 上；
## 总装 `_ready` 连的是 `page.window.transition_finished`，不是页面根（页面根不转发窗口信号）。

const BookScene = preload("res://game/menu/book/book.tscn")

const PAGES := ["BookList", "BookMonster", "BookSkill"]


func test_pages_expose_window_transition() -> void:
	var book: Control = BookScene.instantiate()
	add_child_autofree(book)
	await get_tree().process_frame
	var windows: Array = []
	for page_name: String in PAGES:
		var page: Control = book.get_node(page_name)
		windows.append([page.window != null,
			page.window.has_signal("transition_finished")])
	assert_eq(windows, [[true, true], [true, true], [true, true]],
		"三个页面都通过 `window` 暴露开合信号")
	assert_eq(book._pages.size(), PAGES.size(), "总装在 `_ready` 里收好了页面根节点")
