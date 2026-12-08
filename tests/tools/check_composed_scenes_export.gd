extends Node
## 从导出包验证组合页面、共享物品格与窗口的真实节点和交互。

const GuildScene = preload("res://game/field/guild/guild_quest/guild_quest.tscn")
const GuildView = preload("res://game/field/guild/guild_quest/guild_quest.gd")
const QuestScene = preload("res://game/field/quests/quest_complete/quest_complete.tscn")
const QuestView = preload("res://game/field/quests/quest_complete/quest_complete.gd")
const PromptScene = preload("res://game/field/runtime/box2_prompt/box2_prompt.tscn")
const Prompt = preload("res://game/field/runtime/box2_prompt/box2_prompt.gd")
const PartyCell = preload("res://game/menu/party/party_ball/party_ball.tscn")
const BookCell = preload("res://game/menu/book/book_cell/book_cell.tscn")
const MenuScene = preload("res://game/menu/screen/menu/menu.tscn")
const WorldMapScene = preload("res://game/menu/world_map/world_map.tscn")
const WorldMapData = preload("res://content/world_map/world-map.tres")
const Story = preload("res://game/field/runtime/story_runtime/story.gd")
const SlotFrame = preload("res://engine/ui/window_frame/slot_filled.tres")
const WindowTransition = preload("res://engine/ui/window_transition/window_transition.gd")
const Footer = preload("res://engine/ui/window_footer/window_footer.gd")
const MonsterAnimation = preload("res://engine/anim/monster_animation/monster_animation.gd")
const UI_THEME = preload("res://engine/ui/native_label/ui_theme.tres")
const SAMPLE_SPECIES := 9
const WINDOW_CLEANUP_TIMEOUT_SECONDS := 5.0

var _failures := 0


func _ready() -> void:
	call_deferred("_check")


func _expect(condition: bool, message: String) -> void:
	if not condition:
		push_error(message)
		_failures += 1


func _check() -> void:
	if "--exported" in OS.get_cmdline_user_args():
		for path in [
			"res://game/field/guild/guild_quest/guild_quest.tscn",
			"res://game/field/quests/quest_complete/quest_complete.tscn",
			"res://game/field/runtime/box2_prompt/box2_prompt.tscn",
			"res://game/menu/party/party_ball/party_ball.tscn",
			"res://game/menu/book/book_cell/book_cell.tscn",
			"res://game/menu/screen/menu/menu.tscn",
			"res://game/menu/world_map/world_map.tscn",
		]:
			_expect(FileAccess.file_exists(path + ".remap"), "%s 未从二进制导出包加载" % path)

	var guild: Control = GuildScene.instantiate()
	add_child(guild)
	_expect(guild.view is GuildView, "公会任务组件脚本缺失")
	var table: QuestTable = AssetCatalog.load_quest_table()
	var progress: Dictionary = Story.initial_progress(0, 2)
	var log := QuestLog.new()
	_expect(guild.view.present(AssetCatalog, table, log, 0, QuestLog.CONTEXT_GUILD, {}, progress),
		"公会任务组件无法显示")
	_expect(guild.view.guild_quest_type.visible, "公会任务类型图标未显示")
	for footer in [
		[WindowTransition.FooterSlot.LEFT, Footer.Glyph.OK],
		[WindowTransition.FooterSlot.RIGHT, Footer.Glyph.BACK],
		[WindowTransition.FooterSlot.MIDDLE, Footer.Glyph.MIX],
	]:
		var slot: int = footer[0]
		_expect(guild.view.window.configure_footer(AssetCatalog, slot, footer[1]), "页脚图标无法加载")
		_expect(guild.view.window.footer_rect(slot).size != Vector2i.ZERO, "页脚尺寸丢失")
	guild.queue_free()
	await get_tree().process_frame

	var quest: Control = QuestScene.instantiate()
	add_child(quest)
	_expect(quest.view is QuestView, "任务结算组件脚本缺失")
	_expect(log.accept(table, 0), "无法准备在册任务")
	var rewards: Array[int] = []
	quest.view.rewarded.connect(func(id: int, _model: RefCounted) -> void: rewards.append(id))
	_expect(quest.view.present_quest(AssetCatalog, table, log, 0, progress), "任务结算无法打开")
	_expect(rewards == [0] and not log.is_active(0), "任务奖励或完成状态未交接")
	quest.view.window.stop_transition()
	quest.view._transition_finished(true)
	quest.view.progress_player.advance(0.1)
	_expect(quest.view.progress_frame > 0.0, "任务结算动画未推进")
	quest.queue_free()
	await get_tree().process_frame

	var prompt: Control = PromptScene.instantiate()
	prompt.transition_speed = 2.0
	add_child(prompt)
	var confirmed: Array[bool] = []
	var transitions: Array[bool] = []
	prompt.confirmed.connect(func() -> void: confirmed.append(true))
	prompt.transition_finished.connect(func(opened: bool) -> void: transitions.append(opened))
	prompt.present("保存完成", Prompt.Form.OK)
	prompt.open_window()
	prompt._window.stop_transition()
	prompt._transition_finished(true)
	_expect(transitions == [true], "确认框开窗信号丢失")
	_expect(prompt.confirm_visible() and prompt.body_text() == "保存完成", "确认框内容丢失")
	prompt._confirm_pressed()
	_expect(confirmed.size() == 1, "确认框输入未传出")
	prompt.close_window()
	prompt._window.stop_transition()
	prompt._transition_finished(false)
	_expect(transitions == [true, false] and not prompt.is_transitioning(), "确认框开关信号丢失")
	prompt.queue_free()
	await get_tree().process_frame

	var party: ItemCell = PartyCell.instantiate()
	add_child(party)
	party.present_cell(null, SlotFrame, true, null, 2, true, true)
	_expect(party.selection_marker.visible and party.selection_marker.texture != null,
		"队伍格选中标记丢失")
	_expect(party.equipment_marker.visible and party.equipment_marker.texture != null,
		"队伍格装备标记丢失")
	party.queue_free()

	var book = BookCell.instantiate()
	add_child(book)
	book.present_cell(null, SlotFrame, true)
	book.present_monster(MonsterAnimation.battle_identity_for(SAMPLE_SPECIES, false), true, Vector2(15, 15))
	book.hide_monster()
	book.queue_free()

	var map: Control = WorldMapScene.instantiate()
	add_child(map)
	_expect(map.open(AssetCatalog, WorldMapData, 2, {}, {}), "世界地图无法打开")
	map._canvas._camera_player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	map._canvas.recenter()
	var second_map: Control = WorldMapScene.instantiate()
	add_child(second_map)
	_expect(second_map.open(AssetCatalog, WorldMapData, 2, {}, {}), "第二个世界地图无法打开")
	second_map._canvas._camera_player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	_expect(map._canvas._camera_player.get_animation(&"camera_move") ==
		second_map._canvas._camera_player.get_animation(&"camera_move"), "世界地图未共用镜头动画")
	second_map.handle_key("ArrowRight")
	second_map._canvas._camera_player.advance(0.4)
	second_map._canvas._sync_camera()
	_expect(second_map._canvas.camera() == second_map._canvas.centered_camera(4),
		"世界地图切换后镜头位置错误")
	map.queue_free()
	second_map.queue_free()

	var menu: Control = MenuScene.instantiate()
	add_child(menu)
	_expect(menu._pages.party_discard.has_method("confirm"), "队伍丢弃组件脚本缺失")
	menu.queue_free()
	var cleanup_timeout := get_tree().create_timer(WINDOW_CLEANUP_TIMEOUT_SECONDS)
	while (UiWindows._captures_in_flight > 0 or UiWindows._session_open) and \
			cleanup_timeout.time_left > 0.0:
		await get_tree().process_frame
	_expect(UiWindows._captures_in_flight == 0 and not UiWindows._session_open,
		"窗口会话清理超时")
	UiWindows._background = null
	UiWindows._last_background = null
	var shade := UiWindows.shade()
	if shade != null:
		shade.set_snapshot(null)
		shade.hide()
	ScreenShade._blank = null
	await get_tree().process_frame
	await get_tree().process_frame
	_clear_theme_font_textures()
	if _failures == 0:
		print("COMPOSED_SCENES_EXPORT_OK")
		get_tree().quit(0)
	else:
		get_tree().quit(1)


func _clear_theme_font_textures() -> void:
	var font_file := UI_THEME.default_font as FontFile
	if font_file == null:
		return
	for cache_index in range(font_file.get_cache_count()):
		for cache_size: Vector2i in font_file.get_size_cache_list(cache_index):
			font_file.clear_textures(cache_index, cache_size)
			_expect(font_file.get_texture_count(cache_index, cache_size) == 0,
				"UI 字体图集纹理未释放")
