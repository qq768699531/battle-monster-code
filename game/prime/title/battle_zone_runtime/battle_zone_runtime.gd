extends RefCounted
## 战斗区域页面的状态机；排名战结算后返回对手列表时刷新排名窗口。
## 挑战胜利后只请求下一位对手的情报；准备页 OK 才创建对局，BACK 可以离开。

const C = preload("res://game/prime/data/runtime_constants/runtime_constants.gd")
const View = preload("res://game/prime/title/battle_zone_scene/battle_zone_scene.gd")
const Story = preload("res://game/field/runtime/story_runtime/story.gd")
const UI = preload("res://game/prime/ui/layout/layout.gd")
const Challenge = preload("res://game/save/battle_challenge/battle_challenge.gd")
const IdInput = preload("res://game/prime/pages/id_input/id_input.gd")
const IslandId = preload("res://game/prime/network/island_id/island_id.gd")
const FRIEND_INPUT_KEY := 150

enum Page { HOME, RANKED, FRIENDLY, RANKING, LOG, TARGET, CHALLENGE }

var network_battle_zone := false
var network_battle_selected := 0
var network_battle_stats := {}
var page := Page.HOME
var entries: Array = []
var selected := 0
var target := {}
var target_source := Page.HOME
var target_candidate := {}
var own_username := ""
var modal_id := 0
var modal_action := ""
var modal_subject := ""
var _modal_confirmed := false
var pending_friend := ""
var friend_editor := IdInput.NumericInput.new()
var friend_input: bool:
	get: return friend_editor.state != IdInput.State.INACTIVE or friend_submit_selected
	set(value):
		friend_editor.focus(value)
		if not value:
			friend_submit_selected = false
var friend_editing: bool:
	get: return friend_editor.state == IdInput.State.EDITING
var friend_name := ""
var friend_input_cursor: int:
	get: return friend_editor.cursor
	set(value): friend_editor.cursor = value
var friend_submit_selected := false
var _returning := false
var challenge_completed: Variant = null
var _challenge_completed_at: Variant = null
var _challenge_time_delta := 0
var ranking_own := {}
var _ranked_entries_stale := false


func open(context: RefCounted, payload: Dictionary) -> void:
	network_battle_zone = true
	network_battle_selected = 0
	refresh_records(context, payload)
	_ranked_entries_stale = false
	challenge_completed = null
	_challenge_completed_at = null
	page = Page.HOME
	entries.clear()
	target.clear()
	ranking_own.clear()
	modal_id = 0
	modal_action = ""
	modal_subject = ""
	_modal_confirmed = false
	pending_friend = ""
	friend_input = false
	friend_name = ""
	friend_input_cursor = 0
	_returning = false


## 战后只更新战绩并重开当前窗口，保留准备页、来源列表与选中位置。
func refresh_records(context: RefCounted, payload: Dictionary) -> void:
	network_battle_stats = _battle_zone_stats(payload)
	own_username = str(payload.get("username", ""))
	if page == Page.TARGET and target_source == Page.RANKED:
		_ranked_entries_stale = true
	context.window_state = 1


func prepare_next_challenge(context: RefCounted) -> void:
	context.network_runtime.switch_after_close(context, _request.bind(context, "battle-challenge"))


## 与挑战开战校验共用存档完成时间和校正后的时钟；跨过每日刷新点不继续显示昨日 YES。
func configure_challenge(progress: Dictionary, now: int) -> bool:
	var state: Variant = progress.get(Challenge.KEY)
	challenge_completed = null
	_challenge_completed_at = null
	if now <= 0 or (state != null and not Challenge.valid(state)):
		return false
	_challenge_completed_at = 0
	if state is Dictionary:
		_challenge_completed_at = int(state.completed_at)
	_challenge_time_delta = now - int(Time.get_unix_time_from_system())
	_update_challenge_status()
	return true


func _update_challenge_status() -> void:
	if _challenge_completed_at != null:
		var now := int(Time.get_unix_time_from_system()) + _challenge_time_delta
		challenge_completed = _challenge_completed_at > 0 and \
			Story.island_day(_challenge_completed_at) == Story.island_day(now)


func run(context: RefCounted) -> void:
	if context.modal_state == -4:
		if _modal_confirmed:
			_modal_confirmed = false
			pending_friend = modal_subject
			_request(context, modal_action, {"username": modal_subject})
		modal_id = 0
		modal_action = ""
		modal_subject = ""
	if network_battle_zone and _returning and context.window_state == UI.WINDOW_PHASE.CLOSED:
		var destination := Page.HOME
		if page == Page.TARGET:
			destination = target_source
		page = destination
		_returning = false
		context.window_state = UI.WINDOW_PHASE.BAR_FADED
		if page == Page.RANKED and _ranked_entries_stale:
			_request(context, "battle-ranked")


func _change_page(context: RefCounted, next: Page) -> void:
	if page != next:
		context.network_runtime.switch_after_close(context, _commit_page.bind(context, next))


func _commit_page(context: RefCounted, next: Page) -> void:
	page = next
	context.window_state = UI.WINDOW_PHASE.BAR_FADED
	context._clear_input()


func _leave_zone(context: RefCounted) -> void:
	network_battle_zone = false
	context.window_state = UI.WINDOW_PHASE.BAR_FADED
	context._clear_input()


func dispatch_modal(context: RefCounted, key: int) -> void:
	if context.modal_state != 4:
		return
	if key in [TouchCode.Pad.LEFT, TouchCode.Pad.RIGHT]:
		context.modal_selection = 1 - int(context.modal_selection)
	elif key in [TouchCode.Key.OK, TouchCode.Key.BACK]:
		context.modal_state = -1
		# 与邮箱相同，只记录答案；run 消费通用 Box2 播放器的关闭完成相位再请求。
		_modal_confirmed = key == TouchCode.Key.OK and context.modal_selection == 0
	context._clear_input()


func _ask_friend(context: RefCounted, action: String, username: String) -> void:
	if username.is_empty():
		context.set_warning(1, "该记录没有可用的玩家账号。")
		return
	if username == own_username:
		context.set_warning(1, "不能添加自己的账号。")
		return
	var deleting := action == "battle-friend-delete"
	modal_id = 271
	var modal_selection := 0
	if deleting:
		modal_id = 278
		modal_selection = 1
	modal_action = action
	modal_subject = username
	_modal_confirmed = false
	context.modal_selection = modal_selection
	context.modal_state = 1
	context._clear_input()


func submit_friend_name(context: RefCounted) -> void:
	if not IslandId.is_valid(friend_name):
		context.set_warning(1, "请输入有效的好友编号。")
		context._clear_input()
		return
	if friend_name == own_username:
		context.set_warning(1, "不能添加自己的编号。")
		context._clear_input()
		return
	friend_input = false
	_ask_friend(context, "battle-friend-add", friend_name)


func dispatch(context: RefCounted, key: int) -> void:
	if _returning:
		return
	if page != Page.HOME:
		_dispatch_page(context, key)
		return
	if key == TouchCode.Key.BACK:
		context.network_runtime.switch_after_close(context, _leave_zone.bind(context))
	elif key in [TouchCode.Pad.UP, TouchCode.Pad.DOWN]:
		network_battle_selected = posmod(network_battle_selected + _list_step(key),
			View.BUTTON_COUNT)
	elif key == TouchCode.Key.OK:
		if network_battle_selected == 3:
			_change_page(context, Page.CHALLENGE)
			return
		var action: String = ["battle-quick", "battle-ranked", "battle-friendly",
			"battle-challenge", "battle-ranking", "battle-log"][network_battle_selected]
		context.network_runtime.switch_after_close(context, _request.bind(context, action))


## EFC_mainTouchSTYLE:245–279。排行榜仅可返回，挑战需 Online_Challenge_init
## 判定跨过每日刷新点。其他列表即便为空也画 OK，空行不发起请求。
static func accept_available(current_page: int, completed: Variant) -> bool:
	if current_page == Page.CHALLENGE:
		return completed == false
	return current_page != Page.RANKING


func _dispatch_page(context: RefCounted, key: int) -> void:
	if page == Page.FRIENDLY and friend_input:
		if friend_submit_selected:
			if key == TouchCode.Key.OK:
				submit_friend_name(context)
			elif key in [FRIEND_INPUT_KEY, TouchCode.Key.BACK, TouchCode.Pad.UP, TouchCode.Pad.DOWN]:
				friend_submit_selected = false
				friend_editor.focus(true)
			context._clear_input()
			return
		var edit_key := key
		if key == FRIEND_INPUT_KEY:
			edit_key = TouchCode.Key.OK
		var action := IdInput.edit(friend_editor, friend_name, edit_key)
		friend_name = friend_editor.value
		if action == IdInput.Action.SUBMIT:
			friend_submit_selected = true
			friend_editor.focus(false)
		elif action == IdInput.Action.EXIT:
			friend_input = false
		elif action in [IdInput.Action.EXIT_UP, IdInput.Action.EXIT_DOWN]:
			friend_input = false
			selected = 0
			if action == IdInput.Action.EXIT_UP:
				selected = maxi(entries.size() - 1, 0)
		context._clear_input()
		return
	if key == TouchCode.Key.BACK:
		_returning = true
		context.window_state = UI.WINDOW_PHASE.CLOSING_BODY
		context._clear_input()
	elif page == Page.FRIENDLY and key == FRIEND_INPUT_KEY:
		friend_input = true
		friend_submit_selected = false
		friend_name = ""
		friend_input_cursor = 0
		context._clear_input()
	elif page == Page.FRIENDLY and entries.is_empty() and key in [TouchCode.Pad.UP, TouchCode.Pad.DOWN]:
		friend_input = true
		friend_submit_selected = false
		friend_name = ""
		friend_input_cursor = 0
		context._clear_input()
	elif key == UI.PanelKey.MIDDLE and page == Page.TARGET and \
			target_source in [Page.HOME, Page.RANKED, Page.CHALLENGE, Page.LOG]:
		_ask_friend(context, "battle-friend-add", str(target.get("username", "")))
	elif key == UI.PanelKey.MIDDLE and page in [Page.RANKED, Page.FRIENDLY, Page.RANKING,
			Page.LOG] and not entries.is_empty():
		var action := "battle-friend-add"
		var username_key := "username"
		if page == Page.FRIENDLY:
			action = "battle-friend-delete"
		if page == Page.LOG:
			username_key = "opponent"
		_ask_friend(context, action, str(entries[selected].get(username_key, "")))
	elif page == Page.CHALLENGE and key == TouchCode.Key.OK:
		_update_challenge_status()
		if accept_available(page, challenge_completed):
			prepare_next_challenge(context)
	elif page == Page.TARGET and key == TouchCode.Key.OK:
		var mode: String = {Page.HOME: "quick", Page.RANKED: "ranked", Page.FRIENDLY: "friendly",
			Page.CHALLENGE: "challenge", Page.LOG: "rematch"}.get(target_source, "")
		if mode.is_empty() or not target.get("username") is String or target.username.is_empty():
			context.set_warning(1, "对局来源或对手无效。")
			context._clear_input()
			return
		context.network_runtime.switch_after_close(context,
			_request.bind(context, "battle-start", {"mode": mode, "opponent": target.username}))
	elif page in [Page.RANKED, Page.FRIENDLY, Page.RANKING, Page.LOG] and not entries.is_empty():
		if key in [TouchCode.Pad.UP, TouchCode.Pad.DOWN]:
			if page == Page.FRIENDLY and ((key == TouchCode.Pad.DOWN and selected == entries.size() - 1) or \
					(key == TouchCode.Pad.UP and selected == 0)):
				friend_input = true
				friend_name = ""
				friend_input_cursor = 0
			else:
				selected = posmod(selected + _list_step(key), entries.size())
		elif key == TouchCode.Key.OK and page != Page.RANKING:
			var entry: Variant = entries[selected]
			var username: Variant
			if page == Page.LOG:
				username = entry.get("opponent")
			else:
				username = entry.get("username")
			if not username is String or username.is_empty():
				context.set_warning(1, "该记录没有可用的对手资料。")
			else:
				target_candidate = entry.duplicate(true)
				target_candidate["username"] = username
				target_source = page
				context.network_runtime.switch_after_close(context,
					_request.bind(context, "battle-target", {"username": username}))
			context._clear_input()


static func _list_step(key: int) -> int:
	if key == TouchCode.Pad.UP:
		return -1
	return 1


func _request(context: RefCounted, action: String, extra: Dictionary = {}) -> void:
	context.network_request_pending = true
	var effect := {"kind": "service-request", "action": action,
		"slot": context.save_slot_selected}
	effect.merge(extra)
	context._pending_effects.append(effect)
	context._clear_input()


## 回包只接受完整的列表／队伍形状：形状无效时返回 false 且不改任何状态（含待发请求标记），
## 由网络页原生报错；校验全部通过后才结束待发请求，再应用结果或发起后续请求。
func complete(context: RefCounted, operation: String, payload: Dictionary) -> bool:
	if operation in ["battle-friend-add", "battle-friend-delete"]:
		var friends: Variant = payload.get("friends")
		if not friends is Array or not friends.all(func(value: Variant) -> bool: return value is String):
			return false
		if operation == "battle-friend-delete":
			if pending_friend.is_empty() or friends.has(pending_friend):
				return false
			context.network_request_pending = false
			pending_friend = ""
			_request(context, "battle-friendly")
		else:
			var friend: Variant = payload.get("friend", pending_friend)
			var friend_id: Variant = payload.get("id", pending_friend)
			if pending_friend.is_empty() or not friend is String or not friend_id is String or \
					not friends.has(friend) or pending_friend not in [friend, friend_id]:
				return false
			context.network_request_pending = false
			pending_friend = ""
			context.set_warning(1, "已添加好友。")
			if page == Page.FRIENDLY:
				_request(context, "battle-friendly")
		return true
	if operation == "battle-target":
		if payload.get("username") != target_candidate.get("username") or \
				not payload.get("team") is Array or not _valid_summary(payload.get("own")) or \
				not _valid_summary(payload.get("opponent")) or \
				payload.opponent.username != payload.username or payload.opponent.team != payload.team:
			return false
		context.network_request_pending = false
		target = target_candidate.duplicate(true)
		target.merge(payload, true)
		_change_page(context, Page.TARGET)
		return true
	if operation == "battle-log":
		if not payload.get("log") is Array:
			return false
		for record: Variant in payload.log:
			if not record is Dictionary or not record.get("opponent", "") is String or \
					record.get("result") not in ["win", "loss", "draw"]:
				return false
		context.network_request_pending = false
		entries = payload.log.duplicate(true)
		entries.reverse()
		_change_page(context, Page.LOG)
	elif operation in ["battle-ranked", "battle-friendly", "battle-ranking",
			"battle-quick", "battle-challenge"]:
		if not payload.get("entries") is Array:
			return false
		var own: Dictionary = {}
		if operation == "battle-ranking":
			if not payload.get("own", {}) is Dictionary:
				return false
			own = payload.get("own", {})
			if not _valid_nonnegative_fields(own, ["rank", "rating"]):
				return false
		for entry: Variant in payload.entries:
			if not entry is Dictionary or not entry.get("username") is String or \
					entry.username.is_empty() or not entry.get("display_name", "") is String:
				return false
			if not _valid_nonnegative_fields(entry, ["rank", "wins", "losses", "score", "rating"]):
				return false
		context.network_request_pending = false
		if operation == "battle-ranking":
			ranking_own = own.duplicate(true)
		entries = payload.entries.duplicate(true)
		if operation == "battle-ranked":
			_ranked_entries_stale = false
		if operation in ["battle-quick", "battle-challenge"]:
			if entries.is_empty():
				context.set_warning(1, "没有可用的对手队伍。")
				return true
			target_source = Page.CHALLENGE
			if operation == "battle-quick":
				target_source = Page.HOME
			target_candidate = entries[randi() % entries.size()].duplicate(true)
			_request(context, "battle-target", {"username": target_candidate.username})
			return true
		_change_page(context, {"battle-ranked": Page.RANKED, "battle-friendly": Page.FRIENDLY,
			"battle-ranking": Page.RANKING}[operation])
	else:
		return false
	selected = 0
	if context.window_state != UI.WINDOW_PHASE.CLOSING_BODY:
		context.window_state = 1
	return true


static func _valid_nonnegative_fields(value: Dictionary, fields: Array) -> bool:
	for field in fields:
		if value.has(field) and (_battle_integer(value[field]) == null or value[field] < 0):
			return false
	return true


static func _valid_summary(value: Variant) -> bool:
	if not value is Dictionary or not value.get("username") is String or value.username.is_empty() or \
			not value.get("display_name") is String or not value.get("team") is Array or \
			value.team.size() > 3:
		return false
	for field in ["rank", "wins", "losses"]:
		var count: Variant = _battle_integer(value.get(field))
		var minimum := 0
		if field == "rank":
			minimum = 1
		if count == null or count < minimum:
			return false
	for member: Variant in value.team:
		var normalized: Variant = Story.normalize_integer_types(member)
		if not Story.valid_monster(normalized) or int(normalized.level) == 0:
			return false
	return true


func paint_page(paint: Dictionary) -> void:
	_update_challenge_status()
	paint.merge({"network_battle_zone": network_battle_zone,
		"network_battle_selected": network_battle_selected,
		"network_battle_stats": network_battle_stats.duplicate(true),
		"network_battle_page": page, "network_battle_entries": entries.duplicate(true),
		"network_battle_list_selected": selected, "network_battle_target": target.duplicate(true),
		"network_battle_target_source": target_source, "network_battle_modal": modal_id,
		"network_battle_challenge_completed": challenge_completed,
		"network_battle_ranking_own": ranking_own.duplicate(true),
		"network_battle_friend_input": friend_input, "network_battle_friend_name": friend_name,
		"network_battle_friend_editing": friend_editing,
		"network_battle_friend_submit_selected": friend_submit_selected,
		"network_battle_friend_cursor": friend_input_cursor})


static func _battle_integer(value: Variant) -> Variant:
	if (value is int or value is float) and is_finite(value) and \
			value >= -2147483647 and value <= 2147483647 and value == int(value):
		return int(value)
	return null


static func _battle_zone_stats(payload: Dictionary) -> Dictionary:
	var stats := {"rank": _battle_integer(payload.get("rank")),
		"rank_change": _battle_integer(payload.get("rank_delta", payload.get("rank_change")))}
	for mode in ["ranked", "friendly", "offline"]:
		for result in ["wins", "losses"]:
			stats[mode + "_" + result] = null
	var counts: Variant = payload.get("mode_counts")
	if counts is Dictionary:
		if not _valid_mode_counts(counts):
			return stats
		for mode in ["ranked", "friendly", "offline"]:
			for result in ["wins", "losses"]:
				stats[mode + "_" + result] = _battle_integer(counts[mode][result])
		return stats
	var log: Variant = payload.get("log")
	if not log is Array:
		return stats
	# The service retains only 100 log entries; incomplete history is not a lifetime total.
	var total := 0
	for key in ["wins", "losses", "draws"]:
		var count: Variant = _battle_integer(payload.get(key))
		if count == null or count < 0:
			return stats
		total += int(count)
	if total != log.size():
		return stats
	for key in stats:
		if key not in ["rank", "rank_change"]:
			stats[key] = 0
	for record: Variant in log:
		if not record is Dictionary:
			_clear_mode_stats(stats)
			return stats
		var mode := str(record.get("mode", ""))
		if mode in ["quick", "ranked", "challenge", "rematch"]:
			mode = "ranked"
		elif mode in ["local", "offline"]:
			mode = "offline"
		if mode not in ["ranked", "friendly", "offline"]:
			continue
		var result := str(record.get("result", ""))
		if result in ["win", "loss"]:
			var result_key := "_losses"
			if result == "win":
				result_key = "_wins"
			stats[mode + result_key] += 1
	return stats


static func _valid_mode_counts(counts: Dictionary) -> bool:
	for mode in ["ranked", "friendly", "offline"]:
		if not counts.get(mode) is Dictionary:
			return false
		for result in ["wins", "losses"]:
			var value: Variant = _battle_integer(counts[mode].get(result))
			if value == null or value < 0:
				return false
	return true


static func _clear_mode_stats(stats: Dictionary) -> void:
	for key in stats:
		if key not in ["rank", "rank_change"]:
			stats[key] = null
