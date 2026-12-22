extends "res://tests/unit/gut_case.gd"

## 存档场景：空槽、保存与读取、异常写入恢复、备份及游戏进度的持久化边界。

const Store = preload("res://engine/data/save_store/save_store.gd")
const ExperienceProgress = preload("res://game/growth/experience_progress/experience_progress.gd")
const RewardGrant = preload("res://game/rewards/reward_grant/reward_grant.gd")
const Story = preload("res://game/field/runtime/story_runtime/story.gd")
const StoryBattle = preload("res://game/field/runtime/story_battle/story_battle.gd")
const MenuModel = preload("res://game/menu/screen/menu_model/menu_model.gd")


class InterruptedStore extends "res://engine/data/save_store/save_store.gd":
	func _commit_save(_pending: String, path: String) -> int:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
		return ERR_FILE_CANT_WRITE


class FailingProbeStore extends "res://engine/data/save_store/save_store.gd":
	var calls: int = 0

	func _check_directory(_target: String) -> int:
		calls += 1
		return ERR_FILE_CANT_WRITE


## 启动页的「(空间不足) 无法启动游戏」(原生 `Prime_NotSpace`) 就看这一句：写完探测块要返回 OK。
## 目录不存在时要先建出来（不能把「还没建目录」当成空间不足）。
func test_native_slot_isolation_and_empty_reset() -> void:
	var directory := "user://slots-%d-%d" % [OS.get_process_id(), Time.get_ticks_usec()]
	var store := Store.new(directory, Callable(Story, "initial_progress"),
		Callable(Story, "validate_progress"), Callable(Story, "save_summary"))
	assert_eq(store.check_storage(), OK)
	var expected := []
	for slot in [0, 1]:
		var state := Story.initial_progress(slot, 5)
		assert_eq(Story.preferred_mastery(state), 5)
		var parameter: Dictionary = state.parameter
		var dev: Dictionary = parameter.development
		assert_eq([parameter.level, dev.experience, parameter.standardProgressPoints], [1, 0, 0])
		assert_eq(dev.growth, [1, 1, 1, 1, 1, 1])
		assert_eq(dev.masteryExperience, [0, 0, 0, 0, 0, 0])
		Story.place_hero(state, 38 + slot, Vector2i(7 + slot, 9))
		parameter.moneyBalance = 100 + slot
		state.monsters = [{"species": 49, "level": 10, "nativeArguments": [49, 10, 0, -1, 0],
			"nickname": 0, "experience": 0, "hp": 1 + slot, "sp": 0}]
		assert_eq(store.save(slot, state), OK)
		expected.append(state)
	for slot in [1, 0, 1]:
		var loaded := store.load_slot(slot)
		assert_eq(loaded.progress, expected[slot])
		loaded.progress.monsters.clear()
	assert_eq(store.delete_slot(0), OK)
	var empty := store.load_slot(0)
	assert_false(empty.occupied)
	assert_eq([empty.progress.monsters, empty.progress.parameter.moneyBalance], [[], 0])
	assert_eq(store.load_slot(1).progress, expected[1])
	assert_eq(DirAccess.make_dir_absolute(ProjectSettings.globalize_path(store.slot_path(0))), OK)
	var unreadable := store.load_slot(0)
	assert_eq(unreadable.status, "error")
	assert_true(unreadable.summary.is_empty() and unreadable.progress.is_empty())
	assert_true(unreadable.occupied, "损坏槽保留写保护，不能当成新建角色覆盖")
	_cleanup(directory)


func test_network_visit_keeps_home_context_with_live_rewards() -> void:
	var directory := "user://visit-%d-%d" % [OS.get_process_id(), Time.get_ticks_usec()]
	var store := Store.new(directory, Callable(Story, "initial_progress"),
		Callable(Story, "validate_progress"), Callable(Story, "save_summary"))
	assert_eq(store.check_storage(), OK)
	var home := Story.initial_progress(0, 0)
	Story.place_hero(home, 38, Vector2i(7, 9))
	home.parameter.moneyBalance = 100
	home.openedBoxes = [38, 121]
	home.warpEnabled = {"38": true}
	home.warpPassed = {"38": true}
	home.islandStock = {"equipment": [2001], "books": [4001]}
	var items := [{"id": 2000, "type": 2}, {"id": 4000, "type": 4}]
	for owner in ["01123456789", "01987654321"]:
		assert_eq(store.save(0, home), OK)
		var live: Dictionary = store.load_slot(0).progress
		Story.apply_island_visit(live, {"island_id": owner, "boxes": 1,
			"stock": {"equipment": [2000.0], "books": [4000.0]}}, items)
		Story.place_hero(live, 97, Vector2i(15, 13))
		assert_true(live.openedBoxes.has(97))
		assert_false(live.openedBoxes.has(121))
		assert_true(live.warpEnabled["97"])
		assert_eq(live.islandStock, {"equipment": [2000], "books": [4000]})
		live.warpPassed["97"] = true
		live.questProgress = 9
		for slot in [0, 1, 10]:
			live.quests.slots[slot] = {"marker": 2 if slot == 0 else 3, "npc": 1, "quest": slot,
				"goal_kind": 0, "goal_target": 1, "goal_count": 10, "progress": 5}
		RewardGrant.money(live, 60)
		var snapshot := Story.with_saved_location(live, home, true)
		assert_eq(snapshot.quests.slots, home.quests.slots)
		assert_eq(live.quests.slots[10].progress, 5)
		assert_eq(store.save(0, snapshot), OK)
		var expected := home.duplicate(true)
		expected.parameter.moneyBalance = 160
		assert_eq(store.load_slot(0).progress, expected)
		assert_eq(live.mapId, 97)
		assert_eq(Story.with_saved_location(live, home).questProgress, 9, "终章保留剧情进度")
	_cleanup(directory)


func test_storage_check_creates_the_directory_and_writes_a_save_sized_block() -> void:
	var directory := "user://storage-check-test-%d-%d" % [OS.get_process_id(), Time.get_ticks_usec()]
	var store := Store.new(directory, Callable(Story, "initial_progress"),
		Callable(Story, "validate_progress"), Callable(Story, "save_summary"))
	assert_eq(store.check_storage(), OK, "目录不存在时也能完成写入探测")
	# 原先这里把 check_storage() 再 assert 一遍，只是重跑一次同样的探测；改成检查它真的收了尾。
	var leftovers: PackedStringArray = DirAccess.get_files_at(directory)
	assert_eq(leftovers.size(), 0, "探测完不留临时文件")
	_cleanup(directory)


## 存档只写 `user://`：目录不可写时如实报错（启动页的「(空间不足) 无法启动游戏」就是它），
## 不改写成其它目录——玩家删游戏不该连档一起没。
func test_storage_check_reports_an_unwritable_directory() -> void:
	var blocker := "user://storage-blocker-%d" % OS.get_process_id()
	var file := FileAccess.open(blocker, FileAccess.WRITE)
	file.store_string("x")
	file.close()
	var store := Store.new(blocker, Callable(Story, "initial_progress"),
		Callable(Story, "validate_progress"), Callable(Story, "save_summary"))
	assert_ne(store.check_storage(), OK, "目录不可写时返回错误")
	assert_eq(store.directory, blocker, "报错时也不换存档目录")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(blocker))


func test_storage_check_does_not_retry_failure() -> void:
	var store: FailingProbeStore = FailingProbeStore.new("user://unused", Callable(Story, "initial_progress"),
		Callable(Story, "validate_progress"), Callable(Story, "save_summary"))
	assert_eq(store.check_storage(), ERR_FILE_CANT_WRITE)
	assert_eq(store.calls, 1)


## P029 · Param_saveGET:47 / Param_saveSET:21 保存并还原玩家状态。
## Param_expINIT:15–18 一级首选流派需要 120 点，其他流派需要 130 点。
func test_saved_mastery_resumes_at_each_attributes_own_threshold() -> void:
	var directory := "user://mastery-save-%d-%d" % [OS.get_process_id(), Time.get_ticks_usec()]
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(directory))
	var store := Store.new(directory, Callable(Story, "initial_progress"),
		Callable(Story, "validate_progress"), Callable(Story, "save_summary"))
	var state := Story.initial_progress(0, 0)
	state.parameter.preferredMastery = 1
	ExperienceProgress.add_mastery_experience(state.parameter.development, [129, 119, 0, 0, 0, 0], 1)
	assert_eq(store.save(0, state), OK)
	var loaded := store.load_slot(0)
	_cleanup(directory)
	var development: Dictionary = loaded.progress.parameter.development
	assert_eq(development.masteryExperience, [129, 119, 0, 0, 0, 0])
	ExperienceProgress.add_mastery_experience(development, [1, 1, 0, 0, 0, 0],
		ExperienceProgress.preferred_mastery(loaded.progress))
	assert_eq(development.growth, [2, 2, 1, 1, 1, 1])
	assert_eq(development.masteryExperience, [0, 0, 0, 0, 0, 0])


## P002 · Game_New_mRun:11 与 Param_stdInit:3–11。初始公会码与所选流派无关。
func test_new_player_has_no_money_or_allocations_and_starts_at_guild_rank_99() -> void:
	for slot in [0, 1]:
		var progress := Story.initial_progress(slot)
		var development: Dictionary = progress.parameter.development
		assert_eq([progress.parameter.moneyBalance, Story.guild_code(progress), development.points],
			[0, 99, 0])
		assert_eq(development.allocated, [0, 0, 0])


## P023、P024 · Param_moneySET:5–19。扣款和奖励入账使用各自的公开入口。
func test_saved_money_bounds_on_spending_and_rewards() -> void:
	for sample in [[9, 1], [10, 0], [11, 0]]:
		var progress := Story.initial_progress(0, 0)
		progress.parameter.moneyBalance = 10
		Story.add_money_to(progress, -sample[0])
		assert_eq(Story.money_of(progress), sample[1])
	for sample in [[0, 999999998], [1, 999999999], [2, 999999999]]:
		var progress := Story.initial_progress(0, 0)
		progress.parameter.moneyBalance = 999999998
		RewardGrant.money(progress, sample[0])
		assert_eq(Story.money_of(progress), sample[1])


## P030 · Param_saveGET:47、Param_saveSET:21，读取磁盘中的余额和点数分配。
func test_saved_money_and_abilities_are_independent_of_live_changes() -> void:
	var directory := "user://ability-save-%d-%d" % [OS.get_process_id(), Time.get_ticks_usec()]
	var store := Store.new(directory, Callable(Story, "initial_progress"),
		Callable(Story, "validate_progress"), Callable(Story, "save_summary"))
	assert_eq(store.check_storage(), OK)
	var state := Story.initial_progress(0, 1)
	state.parameter.moneyBalance = 123
	state.parameter.development.allocated = [1, 2, 3]
	state.parameter.development.points = 7
	assert_eq(store.save(0, state), OK)
	state.parameter.moneyBalance = 0
	state.parameter.development.allocated.fill(0)
	state.parameter.development.points = 0
	var loaded := store.load_slot(0)
	_cleanup(directory)
	var parameter: Dictionary = loaded.progress.parameter
	assert_eq([parameter.moneyBalance, parameter.development.allocated, parameter.development.points],
		[123, [1, 2, 3], 7])


func test_empty_slot_save_round_trip_and_wrong_slot_rejection() -> void:
	var directory := "user://native-save-store-test-%d-%d" % [OS.get_process_id(), Time.get_ticks_usec()]
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(directory))
	var store := Store.new(directory, Callable(Story, "initial_progress"),
		Callable(Story, "validate_progress"), Callable(Story, "save_summary"))
	var state: Dictionary = Story.initial_progress(0, 0)
	state["quest"] = 100
	state["actors"][0]["x"] = 8.5
	assert_true(store.load_slot(0)["status"] == "empty" and not store.load_slot(0)["occupied"],
		"empty slot reports a new game")
	var saved: bool = store.save(0, state) == OK
	var loaded: Dictionary = store.load_slot(0)
	assert_true(saved and loaded["occupied"] and loaded["status"] == "ready" and
		loaded["progress"] == state, "native save round trip")
	assert_eq(loaded["summary"], Story.save_summary(0, state), "game save summary is injected")
	assert_true(store.save(0, Story.initial_progress(1, 0)) == ERR_INVALID_DATA and
		store.load_slot(0)["progress"] == state, "wrong slot write rejected")
	_cleanup(directory)


func test_quest_counts_follow_live_progress_not_the_saved_file() -> void:
	var directory := "user://quest-save-test-%d-%d" % [OS.get_process_id(), Time.get_ticks_usec()]
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(directory))
	var store := Store.new(directory, Callable(Story, "initial_progress"),
		Callable(Story, "validate_progress"), Callable(Story, "save_summary"))
	var table: QuestTable = AssetCatalog.load_quest_table()
	var progress: Dictionary = Story.initial_progress(0, 0)
	var log := QuestLog.new(progress["quests"])
	assert_true(log.accept(table, 42))
	assert_eq(store.save(0, progress), OK)
	var story := Story.new(null, store.load_slot(0).progress, StoryBattle)
	story.progress.inventory["3004"] = 5
	var live_log: QuestLog = story.quest_log()
	var disk: Dictionary = store.load_slot(0).progress
	assert_eq(live_log.status(table, 29, {}, story.progress), 4, "活存档显示收集达标")
	assert_eq(QuestLog.new(disk.quests).status(table, 29, {}, disk), 3, "磁盘存档尚未改变")
	assert_eq(store.save(0, story.stable_state()), OK)
	disk = store.load_slot(0).progress
	assert_eq(QuestLog.new(disk.quests).status(table, 29, {}, disk), 4, "保存后磁盘记录达标")
	story.dispose()
	_cleanup(directory)


func test_live_menu_changes_reach_disk_only_after_save() -> void:
	var directory := "user://menu-save-test-%d-%d" % [OS.get_process_id(), Time.get_ticks_usec()]
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(directory))
	var store := Store.new(directory, Callable(Story, "initial_progress"),
		Callable(Story, "validate_progress"), Callable(Story, "save_summary"))
	var live: Dictionary = Story.initial_progress(0, 0)
	assert_eq(store.save(0, live), OK)
	assert_true(MenuModel.buy_network_offer(live, {"id": 7000, "quantity": 1}).ok)
	assert_eq(live.inventory["7000"], 1)
	assert_false(store.load_slot(0).progress.inventory.has("7000"), "菜单操作不直接写入磁盘")
	assert_eq(store.save(0, live), OK)
	assert_eq(store.load_slot(0).progress.inventory["7000"], 1, "明确保存后才写入磁盘")
	_cleanup(directory)


func test_inventory_keys_are_unambiguous_and_representable_in_saved_progress() -> void:
	var directory := "user://inventory-key-test-%d-%d" % [OS.get_process_id(), Time.get_ticks_usec()]
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(directory))
	var store := Store.new(directory, Callable(Story, "initial_progress"),
		Callable(Story, "validate_progress"), Callable(Story, "save_summary"))
	var progress: Dictionary = Story.initial_progress(0, 0)
	progress.inventory = {"0003004": 2, "9223372036854775807": 1}
	assert_eq(store.save(0, progress), OK, "合法前导零和整数上限可往返")
	assert_eq(store.load_slot(0).progress.inventory, progress.inventory)
	progress.inventory = {"3004": 2, "0003004": 3}
	assert_eq(store.save(0, progress), ERR_INVALID_DATA, "同一物品不能以不同键重复计数")
	progress.inventory = {"9223372036854775808": 1}
	assert_eq(store.save(0, progress), ERR_INVALID_DATA, "超过整数上限的键不能转换成其他物品")
	var config := ConfigFile.new()
	assert_eq(config.load(store.slot_path(0)), OK)
	config.set_value("save", "progress", progress)
	assert_eq(config.save(store.slot_path(0)), OK)
	assert_eq(store.load_slot(0).status, "error", "损坏文件不可视为有效存档")
	_cleanup(directory)


func test_interrupted_replacement_recovers_previous_save_and_delete_removes_backup() -> void:
	var directory := "user://native-save-interrupt-%d-%d" % [OS.get_process_id(), Time.get_ticks_usec()]
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(directory))
	var store := Store.new(directory, Callable(Story, "initial_progress"),
		Callable(Story, "validate_progress"), Callable(Story, "save_summary"))
	var original: Dictionary = Story.initial_progress(0, 0)
	original.quest = 100
	assert_eq(store.save(0, original), OK)
	var interrupted := InterruptedStore.new(directory, Callable(Story, "initial_progress"),
		Callable(Story, "validate_progress"), Callable(Story, "save_summary"))
	var changed := original.duplicate(true)
	changed.quest = 101
	assert_eq(interrupted.save(0, changed), ERR_FILE_CANT_WRITE)
	assert_false(FileAccess.file_exists(store.slot_path(0)))
	var recovered: Dictionary = store.load_slot(0)
	assert_eq(recovered.status, "ready")
	assert_true(recovered.recovered_from_backup)
	assert_eq(recovered.progress, original)
	assert_eq(store.save(0, changed), OK)
	assert_eq(store.load_slot(0).progress, changed)
	assert_eq(store.delete_slot(0), OK)
	assert_eq(store.load_slot(0).status, "empty", "删除后备份不能让存档复活")
	_cleanup(directory)


func test_backup_failure_does_not_replace_primary() -> void:
	var directory := "user://native-save-backup-%d-%d" % [OS.get_process_id(), Time.get_ticks_usec()]
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(directory))
	var store := Store.new(directory, Callable(Story, "initial_progress"),
		Callable(Story, "validate_progress"), Callable(Story, "save_summary"))
	var original: Dictionary = Story.initial_progress(0, 0)
	assert_eq(store.save(0, original), OK)
	DirAccess.make_dir_recursive_absolute(store.slot_path(0) + ".backup.pending")
	var changed := original.duplicate(true)
	changed.quest = 101
	assert_ne(store.save(0, changed), OK)
	assert_eq(store.load_slot(0).progress, original)
	_cleanup(directory)


func test_stopped_story_walk_saves_immediately_and_failed_write_keeps_it() -> void:
	var directory := "user://story-stop-save-%d-%d" % [OS.get_process_id(), Time.get_ticks_usec()]
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(directory))
	var store := Store.new(directory, Callable(Story, "initial_progress"),
		Callable(Story, "validate_progress"), Callable(Story, "save_summary"))
	var progress := Story.initial_progress(0, 0)
	progress.eventId = 10
	var story := Story.new(null, progress, StoryBattle)
	story.progress.actors[0].x = 16.0
	story.progress.actors[0].y = 6.99999761581421
	story._instructions._op_place_actor([0, 0, 1, 0, 0])
	var snapshot: Dictionary = story.stable_state()
	assert_eq(store.save(0, snapshot), OK, "剧情刚交还控制权时即可写入")
	assert_eq(store.load_slot(0).progress, snapshot, "首次保存可完整读回")
	story._instructions._op_place_actor([0, 1809, 1, 0, 0])
	assert_eq(store.save(0, story.stable_state()), OK, "后续正常保存仍可写入")
	var committed: Dictionary = store.load_slot(0).progress
	DirAccess.make_dir_recursive_absolute(store.slot_path(0) + ".pending")
	story.progress.quest += 1
	assert_ne(store.save(0, story.stable_state()), OK, "写入失败必须报错")
	assert_eq(store.load_slot(0).progress, committed, "失败不覆盖上一次有效进度")
	story.dispose()
	_cleanup(directory)
