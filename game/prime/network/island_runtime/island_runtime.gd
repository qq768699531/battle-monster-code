extends RefCounted
## 未知岛功能模块的状态机：原生 `Online_Unknown_List`／`Target`／`Favorite`／`Log` 四页共用一份。
##
## 链路：`network_runtime._dispatch_network_key` → 本模块 `dispatch()`；要发的请求追加进宿主的
## `_pending_effects`（`service-request`／`service-detail-action`），回包经
## `network_runtime.complete_network_request` → 本模块 `complete()` 落位。每帧 `paint_page()`
## 把页面状态并进 paint，四个页面脚本只读 paint、不自己决定去哪。
##
## 确认框走 Prime 的统一模态（`modal_state`／`modal_selection`，绘制在 `dialog_view` 的 `$Modal`），
## 本模块只给消息 id 与「接受后做什么」；结果提示走 Prime 的警告框（宿主 `set_warning`，单键确定）。
## 这两处都不新增场景，也不自己数时间。
##
## **口径（兼容服务，不是原生协议）**：服务为账户分配未知岛编号，按编号查询并添加喜欢。
## 其余行为按原生：`Online_Unknown_List_mKeyPressed`（四入口）、`Online_Unknown_Target_mKeyPressed`
## （324 进岛确认／317 加喜欢确认）、`Online_Unknown_Favorite_mKeyPressed`（OK 进目标、48 删除确认 318）、
## `Online_Unknown_Log_mKeyPressed`（48 加喜欢确认 317）。

const Layout = preload("res://game/prime/ui/layout/layout.gd")
const IslandId = preload("res://game/prime/network/island_id/island_id.gd")
const IdInput = preload("res://game/prime/pages/id_input/id_input.gd")

## 喜欢列表上限由服务强制（原生消息 314）；客户端只认服务端的 `favorite_limit` 错误码。
## 未知岛的目的地图与落点：原生 `Online_Unknown_Target_mRun` 的进岛分支写
## `MapData.map_id = 97`、`hero_tile = (15, 13)`；与 `warp_world.gd` 的「未知岛1」同一张图。
const ISLAND_MAP_ID := 97
const ISLAND_TILE := Vector2i(15, 13)

enum Page {
	LIST,
	TARGET,
	FAVORITE,
	LOG,
}
## 目标资料页的三种来源（原生 ONLINE_STATE_TARGET_USER_PROFILE_22／23／24），只影响标题与 BACK 去向。
enum Origin {
	SELF,
	RANDOM,
	FAVORITE,
}
## 确认框接受后执行的动作。
enum Action {
	NONE,
	VISIT,
	FAVORITE_ADD,
	FAVORITE_DELETE,
}

## 数字键盘的键码。原生用 ASCII `'0'..'9'`（48..57），本工程的 `normalize_key` 已把 50／52／53／54／56
## 重新映射成 Prime 面板键，所以数字键改到 100…109。「添加」按钮原生发 -1，只有光标在 0 时才能进输入态；
## 这里给添加行一个专用键，点击行内任意位置都能打开输入。
const KEY_DIGIT_0 := Layout.NUMBER_PAD_DIGIT_0
const KEY_DIGIT_9 := KEY_DIGIT_0 + 9
const KEY_ADD := 110
## 编号长度（存档生成 11 位，见 `game/prime/network/island_id/island_id.gd`）。
const ISLAND_ID_LENGTH := IslandId.LENGTH

var open := false
var page := Page.LIST
## 主页四入口光标（0 My未知岛／1 随机访问／2 喜欢／3 访问记录）。
var selected := 0
## 自己的未知岛资料：username／display_name／level／experience／visits／my_visits／likes。
var my: Dictionary = {}
var target: Dictionary = {}
var target_origin := Origin.SELF
## 发资料请求前记下来源：回包里只有资料，来源由这里补回。
var target_origin_pending := Origin.RANDOM
var favorites: Array = []
var favorite_selected := 0
## 喜欢页的「按编号添加」输入态（原生子状态 1）：输入缓冲最多 11 位数字。
var input_editor := IdInput.NumericInput.new()
var input_open: bool:
	get: return input_editor.state != IdInput.State.INACTIVE or input_submit_selected
	set(value):
		input_editor.focus(value)
		if not value:
			input_submit_selected = false
var input_editing: bool:
	get: return input_editor.state == IdInput.State.EDITING
var input_text := ""
var input_cursor: int:
	get: return input_editor.cursor
	set(value): input_editor.cursor = value
var input_submit_selected := false
var log_entries: Array = []
var log_selected := 0
## 确认框正文的消息 id（0 = 没有确认框）与接受后的动作。
var modal_id := 0
var modal_action := Action.NONE
var modal_subject := ""
var _modal_confirmed := false
## 待宿主处理的结果提示（消息 id 队列）、进岛请求与失败回包的正文。
var notices: Array[int] = []
var enter_request: Dictionary = {}
## 服务端给了错误时交给宿主的通用详情窗（和市场上架失败同一条路）。
var pending_error: Dictionary = {}
var error_return_to_list := false


## Game_out:31–53 回到未知岛列表，光标停在本人、随机或收藏入口。
func resume_visit(context: RefCounted, profile: Dictionary, origin: int) -> void:
	reset()
	my = profile.duplicate(true)
	open = true
	selected = origin
	context.scene = context.NETWORK
	context.network_menu_open = true
	context.network_request_pending = false
	context.window_state = 1


func reset() -> void:
	open = false
	page = Page.LIST
	selected = 0
	my = {}
	target = {}
	target_origin = Origin.SELF
	target_origin_pending = Origin.RANDOM
	favorites = []
	favorite_selected = 0
	input_open = false
	input_text = ""
	input_cursor = 0
	log_entries = []
	log_selected = 0
	modal_id = 0
	modal_action = Action.NONE
	modal_subject = ""
	_modal_confirmed = false
	notices.clear()
	enter_request = {}
	pending_error = {}
	error_return_to_list = false


## 本模块接不接这条回包：只认自己发出去的那些 operation。
static func handles(operation: String) -> bool:
	return operation in ["island-entry", "island-target", "island-random-list", "island-visit",
		"island-favorite-add", "island-favorite-delete", "island-favorites", "island-logs"]


## 未知岛菜单（四个入口）是否开着：宿主据此把键交给本模块而不是网络菜单。
func is_open() -> bool:
	return open


## 每帧收尾：确认框的收起动画放到 −4 时清本模块的子状态；`modal_state` 本身由
## `runtime_state.close_modal_phase` 统一归零（同一帧内各页都会先看到 −4）。
func run(context: RefCounted) -> void:
	if context.modal_state == -4:
		if _modal_confirmed:
			_modal_confirmed = false
			_execute_modal(context)
		modal_id = 0
		modal_action = Action.NONE
		modal_subject = ""


func take_notices() -> Array[int]:
	var result := notices.duplicate()
	notices.clear()
	return result


func dispatch(context: RefCounted, key: int) -> void:
	match page:
		Page.LIST:
			_dispatch_list(context, key)
		Page.TARGET:
			_dispatch_target(context, key)
		Page.FAVORITE:
			_dispatch_favorite(context, key)
		Page.LOG:
			_dispatch_log(context, key)


func _change_page(context: RefCounted, next: Page) -> void:
	if page != next:
		context.network_runtime.switch_after_close(context, _commit_page.bind(context, next))


func _commit_page(context: RefCounted, next: Page) -> void:
	page = next
	context.window_state = Layout.WINDOW_PHASE.BAR_FADED
	context._clear_input()


func _leave_island(context: RefCounted) -> void:
	open = false
	context.network_selected = 2
	context.window_state = Layout.WINDOW_PHASE.BAR_FADED
	context._clear_input()


## 确认框收键（`dialog_view` 的 `$Modal` 已按原生把 是／否 摆好）。
func dispatch_modal(context: RefCounted, key: int) -> void:
	if context.modal_state != 4:
		return
	if key in [TouchCode.Pad.LEFT, TouchCode.Pad.RIGHT]:
		context.modal_selection = 1 - int(context.modal_selection)
		context._clear_input()
	elif key == TouchCode.Key.OK:
		if int(context.modal_selection) == 0:
			_accept_modal(context)
		else:
			_close_modal(context)
		context._clear_input()
	elif key == TouchCode.Key.BACK:
		_close_modal(context)
		context._clear_input()


## 主页：四个入口 + BACK（原生 `Online_Unknown_List_mKeyPressed`）。
func _dispatch_list(context: RefCounted, key: int) -> void:
	if key == TouchCode.Key.BACK:
		selected = 2
		context.network_runtime.switch_after_close(context, _leave_island.bind(context))
		return
	if key in [TouchCode.Pad.UP, TouchCode.Pad.DOWN]:
		selected = posmod(selected + _list_step(key), 4)
		return
	if key != TouchCode.Key.OK:
		return
	match selected:
		0:
			# My未知岛：本人的资料在进模块时已经拿到（`island-entry`），不再发一次请求。
			target = my.duplicate(true)
			target_origin = Origin.SELF
			_change_page(context, Page.TARGET)
		1:
			# 随机访问：先取候选列表，回包里随机挑一个再请求它的资料（原生发
			# `Net_unknown_3REQUEST("0000", 0, 0)`，由服务器挑）。
			context.network_runtime.switch_after_close(context, _send.bind(context, "island-random"))
		2:
			context.network_runtime.switch_after_close(context, _send.bind(context, "island-favorites"))
		3:
			context.network_runtime.switch_after_close(context, _send.bind(context, "island-logs"))


## 目标资料页：OK 开进岛确认（324），48 在随机访问来的目标上开加喜欢确认（317）。
func _dispatch_target(context: RefCounted, key: int) -> void:
	if key == TouchCode.Key.BACK:
		var destination := Page.LIST
		if target_origin == Origin.FAVORITE:
			destination = Page.FAVORITE
		_change_page(context, destination)
	elif key == TouchCode.Key.OK:
		_ask(context, Msg.Id.ISLAND_ENTER_CONFIRM, Action.VISIT, str(target.get("id", "")))
	elif key == Layout.PanelKey.MIDDLE:
		# 原生只在「随机访问」的目标上给加喜欢入口（state 23 才处理 48）。
		if target_origin == Origin.RANDOM and not _is_self():
			_ask(context, Msg.Id.ISLAND_FAVORITE_CONFIRM, Action.FAVORITE_ADD,
				str(target.get("id", "")))


## 喜欢列表：上下选、OK 进目标资料、48 删除确认、BACK 回主页；光标到两端再往下就进「按编号添加」
## 输入态（原生用 -1／-2 到达两端时进子状态 1）。
func _dispatch_favorite(context: RefCounted, key: int) -> void:
	if input_open:
		_dispatch_favorite_input(context, key)
		return
	if key == TouchCode.Key.BACK:
		_change_page(context, Page.LIST)
		return
	if key == KEY_ADD:
		_open_input(context)
		return
	if favorites.is_empty():
		if key in [TouchCode.Pad.UP, TouchCode.Pad.DOWN]:
			_open_input(context)
		return
	if key in [TouchCode.Pad.UP, TouchCode.Pad.DOWN]:
		if key == TouchCode.Pad.UP and favorite_selected == 0:
			_open_input(context)
			return
		if key == TouchCode.Pad.DOWN and favorite_selected == favorites.size() - 1:
			_open_input(context)
			return
		favorite_selected = posmod(favorite_selected + _list_step(key),
			favorites.size())
		context._clear_input()
	elif key == TouchCode.Key.OK:
		context.network_runtime.switch_after_close(context,
			_open_target.bind(context, favorites[favorite_selected], Origin.FAVORITE))
	elif key == Layout.PanelKey.MIDDLE:
		_ask(context, Msg.Id.ISLAND_FAVORITE_REMOVE_CONFIRM, Action.FAVORITE_DELETE,
			str(favorites[favorite_selected].get("id", "")))


## 编号行的选中／编辑交接见 IdInput；只在满 11 位后的 OK 执行原有添加校验。
func _dispatch_favorite_input(context: RefCounted, key: int) -> void:
	if input_submit_selected:
		if key == TouchCode.Key.OK:
			_submit_favorite_input(context)
		elif key in [KEY_ADD, TouchCode.Key.BACK, TouchCode.Pad.UP, TouchCode.Pad.DOWN]:
			input_submit_selected = false
			input_editor.focus(true)
		context._clear_input()
		return
	var edit_key := key
	if key == KEY_ADD:
		edit_key = TouchCode.Key.OK
	var action := IdInput.edit(input_editor, input_text, edit_key)
	input_text = input_editor.value
	if action == IdInput.Action.SUBMIT:
		input_submit_selected = true
		input_editor.focus(false)
	elif action == IdInput.Action.EXIT:
		input_open = false
	elif action in [IdInput.Action.EXIT_UP, IdInput.Action.EXIT_DOWN]:
		input_open = false
		if action == IdInput.Action.EXIT_UP:
			favorite_selected = maxi(favorites.size() - 1, 0)
		else:
			favorite_selected = 0
	context._clear_input()


func _submit_favorite_input(context: RefCounted) -> void:
	if input_text.is_empty():
		notices.append(Msg.Id.ISLAND_INPUT_EMPTY)
	elif not IslandId.is_valid(input_text):
		notices.append(Msg.Id.ISLAND_INPUT_INVALID)
	elif input_text == str(my.get("id", "")):
		notices.append(Msg.Id.ISLAND_FAVORITE_SELF)
	else:
		_request(context, "island-favorite-add", input_text)


func _open_input(context: RefCounted) -> void:
	input_open = true
	input_submit_selected = false
	input_text = ""
	input_cursor = 0
	context._clear_input()


## 访问记录：上下选、48 对选中的岛加喜欢（原生本页 OK 不生效）。
func _dispatch_log(context: RefCounted, key: int) -> void:
	if key == TouchCode.Key.BACK:
		_change_page(context, Page.LIST)
		return
	if log_entries.is_empty():
		return
	if key in [TouchCode.Pad.UP, TouchCode.Pad.DOWN]:
		log_selected = posmod(log_selected + _list_step(key),
			log_entries.size())
		context._clear_input()
	elif key == Layout.PanelKey.MIDDLE:
		_ask(context, Msg.Id.ISLAND_FAVORITE_CONFIRM, Action.FAVORITE_ADD,
			str(log_entries[log_selected].get("id", "")))


## 开确认框：正文 id + 接受后的动作；光标默认停在「是」（原生 324／317／318 都是 0 起）。
static func _list_step(key: int) -> int:
	if key == TouchCode.Pad.UP:
		return -1
	return 1


func _ask(context: RefCounted, message_id: int, action: Action, subject: String) -> void:
	if subject.is_empty():
		return
	modal_id = message_id
	modal_action = action
	modal_subject = subject
	_modal_confirmed = false
	context.modal_selection = 0
	context.modal_state = 1
	context._clear_input()


func _accept_modal(context: RefCounted) -> void:
	_modal_confirmed = true
	_close_modal(context)


## 请求可能立刻切页；必须等通用 Box2 播放器收完，不能在落键时拆掉确认框。
func _execute_modal(context: RefCounted) -> void:
	var action := modal_action
	var subject := modal_subject
	match action:
		Action.VISIT:
			_request(context, "island-visit", subject)
		Action.FAVORITE_ADD:
			if subject == str(my.get("id", "")):
				notices.append(Msg.Id.ISLAND_FAVORITE_SELF)
			else:
				_request(context, "island-favorite-add", subject)
		Action.FAVORITE_DELETE:
			_request(context, "island-favorite-delete", subject)


func _close_modal(context: RefCounted) -> void:
	context.modal_state = -1


func _send(context: RefCounted, action: String) -> void:
	context.network_request_pending = true
	context._pending_effects.append({"kind": "service-request", "action": action,
		"slot": context.save_slot_selected})
	context._clear_input()


func _request(context: RefCounted, kind: String, island_id: String) -> void:
	context.network_request_pending = true
	context._pending_effects.append({"kind": "service-detail-action",
		"action": {"kind": kind, "id": island_id}})
	context._clear_input()


func _open_target(context: RefCounted, entry: Dictionary, origin: Origin) -> void:
	var island_id := str(entry.get("id", ""))
	if island_id.is_empty():
		return
	target_origin_pending = origin
	_request(context, "island-target", island_id)


func _is_self() -> bool:
	var mine := str(my.get("id", ""))
	return not mine.is_empty() and str(target.get("id", "")) == mine


## 协议错误保留请求现场；能对上原生消息的业务拒绝使用页内提示。
func complete(context: RefCounted, operation: String, status: int, payload: Dictionary) -> Error:
	var ok: bool = status >= 200 and status < 300
	if status >= 400 and status < 500 and status != 401 and not _business_rejection(operation, status, payload):
		push_error("未知岛响应无效：%s HTTP %d %s" % [operation, status, payload])
		return ERR_INVALID_DATA
	if not ok and (status < 400 or status == 401 or status >= 500 or \
			operation in ["island-entry", "island-random-list", "island-favorites", "island-logs"]):
		push_error("未知岛请求失败：%s HTTP %d %s" % [operation, status, payload])
		return ERR_CANT_CONNECT
	if ok and operation == "island-entry":
		if not payload.get("id") is String or not IslandId.is_valid(payload.id):
			push_error("未知岛身份响应无效。")
			return ERR_INVALID_DATA
	if ok and operation in ["island-target", "island-visit"]:
		if not payload.get("island") is Dictionary:
			push_error("未知岛目标资料无效。")
			return ERR_INVALID_DATA
		var profile: Dictionary = payload.island
		if not profile.get("id") is String or not IslandId.is_valid(profile.id):
			push_error("未知岛目标身份无效。")
			return ERR_INVALID_DATA
	var list_key: String = ""
	if operation == "island-random-list":
		list_key = "islands"
	elif operation == "island-logs":
		list_key = "logs"
	elif operation in ["island-favorites", "island-favorite-add", "island-favorite-delete"]:
		list_key = "favorites"
	if ok and not list_key.is_empty() and _entries(payload.get(list_key)) == null:
		push_error("未知岛列表响应格式无效。")
		return ERR_INVALID_DATA
	context.network_request_pending = false
	match operation:
		"island-entry":
			_apply_my(payload)
			open = true
			page = Page.LIST
			selected = 0
		"island-random-list":
			var candidates: Array = _entries(payload.get("islands"))
			if candidates.is_empty():
				notices.append(Msg.Id.ISLAND_NOT_REGISTERED)
			else:
				_open_target(context, candidates[randi() % candidates.size()], Origin.RANDOM)
				return OK
		"island-target":
			if ok:
				target = _profile_from(payload)
				target_origin = target_origin_pending
				_change_page(context, Page.TARGET)
			else:
				selected = 1
				error_return_to_list = true
				pending_error = _error_payload(payload)
		"island-visit":
			if ok:
				target = _profile_from(payload)
				# 回包里带的是「对方的岛」，只能拿 `my_visits` 这一项刷新自己；
				# 拿整份回包去过 `_apply_my` 会把自己的等级／次数冲成对方的。
				if payload.has("my_visits"):
					my["my_visits"] = _integer(payload["my_visits"])
				enter_request = {"map_id": ISLAND_MAP_ID, "tile_x": ISLAND_TILE.x,
					"tile_y": ISLAND_TILE.y,
					"boxes": int(payload.get("boxes", -1)),
					"island_id": str(target.get("id", my.get("id", ""))),
					"service_id": str(payload.get("service_id", ""))}
				var day: int = _integer(_snapshot(payload).get("day"))
				if not _is_self() and target.level >= 1 and target.level <= 99 and \
						target.experience.size() == 2 and target.experience[1] == 20 * target.level and \
						target.experience[0] <= target.experience[1]:
					enter_request["host_progress"] = {"level": target.level,
						"point_remainder": target.experience[0], "next_level_threshold": target.experience[1]}
				if _snapshot(payload).has("stock"):
					enter_request["stock"] = _snapshot(payload).stock
				if day >= 0:
					enter_request["island_day"] = day
			else:
				pending_error = _error_payload(payload)
		"island-favorite-add":
			_favorite_added(status, payload)
		"island-favorite-delete":
			if ok:
				var entries: Array = _entries(payload.get("favorites"))
				favorites = entries
				favorite_selected = clampi(favorite_selected, 0, maxi(favorites.size() - 1, 0))
				notices.append(Msg.Id.ISLAND_FAVORITE_REMOVED)
			else:
				pending_error = _error_payload(payload)
		"island-favorites":
			var entries: Array = _entries(payload.get("favorites"))
			favorites = entries
			favorite_selected = 0
			_change_page(context, Page.FAVORITE)
		"island-logs":
			var entries: Array = _entries(payload.get("logs"))
			log_entries = entries
			log_selected = 0
			_change_page(context, Page.LOG)
	if context.window_state != Layout.WINDOW_PHASE.CLOSING_BODY and \
			(context.window_state != Layout.WINDOW_PHASE.CLOSED or pending_error.is_empty()):
		context.window_state = 1
	return OK


static func _business_rejection(operation: String, status: int, payload: Dictionary) -> bool:
	if not payload.get("error") is String or not payload.get("message") is String or \
			payload.message.is_empty():
		return false
	if status == 404:
		if operation in ["island-target", "island-visit", "island-favorite-add"]:
			return payload.error == "island_missing"
		return operation == "island-favorite-delete" and payload.error == "favorite_missing"
	if operation == "island-favorite-add":
		if status == 400:
			return payload.error == "self_favorite"
		if status == 409:
			return payload.error in ["already_favorite", "favorite_limit"]
	return false


func _favorite_added(status: int, payload: Dictionary) -> void:
	var entries: Array = []
	if status in [200, 201]:
		entries = _entries(payload.get("favorites"))
	# 原生加完就清空输入缓冲；成功时回包里带新列表，不用再取一次。
	input_open = false
	input_text = ""
	match status:
		200, 201:
			favorites = entries
			notices.append(Msg.Id.ISLAND_FAVORITE_ADDED)
		409:
			# 已经在列表里按「已添加」处理；超出 10 人是单独的错误码。
			var notice := Msg.Id.ISLAND_FAVORITE_ADDED
			if str(payload.get("error", "")) == "favorite_limit":
				notice = Msg.Id.ISLAND_FAVORITE_LIMIT
			notices.append(notice)
		400:
			notices.append(Msg.Id.ISLAND_FAVORITE_SELF)
		404:
			notices.append(Msg.Id.ISLAND_NOT_REGISTERED)
		_:
			pending_error = _error_payload(payload)


## 失败回包交宿主：原生 `Online_netDrawMessage` 按错误码选通用网络错误文案；
## 兼容服务直接用服务端给的 `message`，没有就给一句固定的。
static func _error_payload(payload: Dictionary) -> Dictionary:
	var message := str(payload.get("message", ""))
	if message.is_empty():
		message = "服务没有返回结果。"
	return {"message": message}


## `GET/PUT /island` 的回包（`PUT` 回执同形）：自己的资料卡。缺字段时保留旧值
## （进岛回包只带对方资料，不能拿它把自己的计数冲成未知）。
func _apply_my(payload: Dictionary) -> void:
	var snapshot := _snapshot(payload)
	my = {
		"id": str(payload.get("id", my.get("id", ""))),
		"username": str(payload.get("username", my.get("username", ""))),
		"display_name": str(payload.get("display_name", my.get("display_name", ""))),
		"level": _integer(payload.get("level", snapshot.get("level", my.get("level", -1)))),
		"experience": _experience(payload.get("experience",
			snapshot.get("experience", my.get("experience", [])))),
		"visits": _integer(payload.get("visits", my.get("visits", -1))),
		"my_visits": _integer(payload.get("my_visits", my.get("my_visits", -1))),
		"likes": _integer(payload.get("likes", my.get("likes", -1))),
	}


func _profile_from(payload: Dictionary) -> Dictionary:
	var island: Variant = payload.get("island", {})
	var snapshot: Dictionary = _snapshot(payload)
	var source: Dictionary = {}
	if island is Dictionary:
		source = island
	return {
		"id": str(source.get("id", "")),
		"username": str(source.get("username", "")),
		"display_name": str(source.get("display_name", "")),
		"level": _integer(snapshot.get("level", source.get("level"))),
		"experience": _experience(snapshot.get("experience", source.get("experience"))),
		"visits": _integer(source.get("visits")),
		"my_visits": _integer(source.get("my_visits")),
		"likes": _integer(source.get("likes")),
	}


static func _snapshot(payload: Dictionary) -> Dictionary:
	var snapshot: Variant = payload.get("snapshot")
	if snapshot is Dictionary:
		return snapshot
	return {}


static func _entries(value: Variant) -> Variant:
	if not value is Array:
		return null
	for entry: Variant in value:
		if not entry is Dictionary or not entry.get("id") is String or \
				not IslandId.is_valid(entry["id"]):
			return null
	return value.duplicate(true)


static func _integer(value: Variant) -> int:
	if (value is int or value is float) and is_finite(value) and value == int(value) and \
			value >= -2147483647 and value <= 2147483647:
		return int(value)
	return -1


static func _experience(value: Variant) -> Array:
	if value is Array and value.size() == 2:
		var current := _integer(value[0])
		var threshold := _integer(value[1])
		if current >= 0 and threshold > 0:
			return [current, threshold]
	return []


## 把本帧的未知岛状态并进 paint；四个页面脚本只读这些键。
func paint_page(paint: Dictionary) -> void:
	paint.merge({
		"network_island_open": open,
		"network_island_selected": selected,
		"network_island_page": page,
		"network_island_my": my.duplicate(true),
		"network_island_target": target.duplicate(true),
		"network_island_target_origin": target_origin,
		"network_island_favorites": favorites.duplicate(true),
		"network_island_favorite_selected": favorite_selected,
		"network_island_input": input_open,
		"network_island_submit_selected": input_submit_selected,
		"network_island_editing": input_editing,
		"network_island_input_text": input_text,
		"network_island_input_cursor": input_cursor,
		"network_island_logs": log_entries.duplicate(true),
		"network_island_log_selected": log_selected,
		"network_island_modal": modal_id,
	})
