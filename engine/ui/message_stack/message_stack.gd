extends Control
## 原生消息提示栈（`Game_infoInit` / `Game_infoDraw`，见 `wiki\ui\message-stack.md`）。
##
## 8 槽环形缓冲：`push()` 先把**所有**槽的 `target_y` 减 15（旧消息整体上移一行），
## 再占用 `head` 槽（`current_y = 15` 从下方一行升上来、`target_y = 0`、`remaining = 80`）。
## 每条消息的场景 life 动画是唯一时钟：年龄轨道在 4 秒内从 0 到 80，
## 整数年龄派生原生位置与 remaining，分数年龄插值；结束信号清槽。
## `advance_frames()` 与 `advance()` 只手动推进同一播放器。
##
## 锚点：`v14 = viewport.width / 2 - 110`、`v13` 按画面状态三档（400×240 下 220／189／180，见 `State`）；
## 底板 `FillRECT(x - 2, y - 2, 字宽 + 图标缩进 + 4, 14)` 用黑；`slot_alphas()` 保留原生档位，
## 每条消息的位置在其场景动画的原生步进之间插值；
## 图标 `fbmDrawSPRITE(x + 10, y + 5)`（fbm 帧的 offset 就是半宽半高 ⇒ 以该点为中心），帧号走
## `ItemRes.item_ui_resource` 即 `common/ui_item`；正文每帧 `JC_fntSetRGB(0, 0xFFFFFF)` 固定白，
## 行内 `#C<十六进制>` 换色由 `text_segments()` 处理（`JC_fntDrawText:265-274`），
## 记录正文开头的 `#P<3 位十六进制>` 调色板定义也走同一处（`JC_fntSetPALETTE@0x20CC0`）。
## 翻译资源里的换色改写成内联 `[color=#RRGGBB]…[/color]` 标记（`script\export_text_colors.py`
## 把原生 `#C`／`#P` 的调色板语义展开成 `JC_fntGetRGB` 的 `0xRRGGBB`），`text_segments()` 同一遍扫描里也认它。

const FRAME_SECONDS := FramePacing.NATIVE_FRAME_SECONDS
const EntryScene = preload("res://engine/ui/message_stack/message_stack_entry.tscn")
const Entry = preload("res://engine/ui/message_stack/message_stack_entry.gd")
const SLOT_COUNT := 8
## 一条消息的存活帧数（`v3[2] = 80`）。
const SLOT_LIFETIME := 80
## 新消息的起始 y 偏移与每次 push 的整列步长。
const NEW_OFFSET := 15
const SHIFT_STEP := 15
## `x` 基准 = `PixelData.viewport.width / 2 - 110`；`y` 基准的默认档 `height - 20`（400×240 下 220）。
const BASE_X := 90
const BASE_Y := 220

## 默认位置用于野外等页面；宿主可限定入场消息的底边以避开自己的信息栏。
var base_y := BASE_Y
var _boundary_owner: Node

## 提示种类：原生每条 `Game_infoInit(icon, fxtN)` 的形态是固定的（图标 + 固定格式 + 固定高亮色），
## 所以调用方只给「类型 + 数据」，文本、颜色、图标都在这里拼——页面不再自己写 `#C5` 这类颜色码。
enum Kind { ITEM, PSEUDO_ITEM, MONSTER, QUEST_ACCEPTED, QUEST_PROGRESS, QUEST_COMPLETED }
## 原生 `Evt_msgSET`／`Qst_stdSET` 的标题高亮段。
const HIGHLIGHT := "#C5"
## 任务提示的图标帧（`Qst_stdSET`／`Qst_stdComplete` 的 `Game_infoInit(0x94, …)`）。
const QUEST_ICON := 148


## 道具品级的颜色码：`Item_datBasic` 的 `grade_index` 0..3 → `#C6..#C9`。
const ITEM_GRADE_COLORS := ["#C6", "#C7", "#C8", "#C9"]
## 获得道具（`Item_stdAddEx`）：调用方只给编号与数量，名称、图标、品级从资源目录解析。
static func push_item(item_id: int, count: int = 1) -> bool:
	var record := _item_record(item_id)
	if record == null:
		return false
	var item_name := ""
	if not record.name_record.is_empty():
		var source := "common/item_basic.dat"
		if record.name_record.begins_with("item_skill."):
			source = "common/item_skill.dat"
		item_name = str(AssetCatalog.text_message(source, record.name_record))
	if item_name.is_empty():
		push_error("消息提示栈：道具 %d 没有名称" % item_id)
		return false
	var color: Variant = _item_grade_color(record)
	if color == null:
		return false
	return say_record_icon(record.icon, Msg.Id.ITEM_OBTAINED, [color, item_name, count])


## `Ball_stdUseEx` 返回 31：技能结果名按书的品级着色，不显示道具图标。
static func push_item_mix(item_id: int) -> bool:
	var record := _item_record(item_id)
	if record == null:
		return false
	var key := record.result_name_record
	if key.is_empty():
		push_error("消息提示栈：技能书 %d 没有结果名称" % item_id)
		return false
	var source := "common/item_basic.dat"
	if key.begins_with("item_skill."):
		source = "common/item_skill.dat"
	var item_name := str(AssetCatalog.text_message(source, key))
	if item_name.is_empty():
		push_error("消息提示栈：技能书 %d 没有结果名称" % item_id)
		return false
	var color: Variant = _item_grade_color(record)
	if color == null:
		return false
	return say_record(Msg.Id.ITEM_MIX_DONE, [color, item_name, "#C0"])


static func _item_record(item_id: int) -> ItemDefinition:
	var catalog: GameplayData = AssetCatalog.load_gameplay_catalog()
	if catalog == null:
		push_error("消息提示栈：玩法目录不可用，无法解析道具 %d" % item_id)
		return null
	var record: ItemDefinition = catalog.item(item_id)
	if record == null:
		push_error("消息提示栈：道具 %d 不存在" % item_id)
	return record


static func _item_grade_color(record: ItemDefinition) -> Variant:
	if record.grade_index >= 0 and record.grade_index < ITEM_GRADE_COLORS.size():
		return ITEM_GRADE_COLORS[record.grade_index]
	push_error("消息提示栈：道具 %d 的品级无效" % record.id)
	return null


## 获得伪道具（经验／金币）：无图标、无品级色。
static func push_pseudo_item(label_text: String, count: int) -> bool:
	return say_record(Msg.Id.PSEUDO_ITEM_OBTAINED, [label_text, count])


## 品级（稀有度）颜色码：原生 `Ball_stdGradeINDEX@0x8133C` 的六档字符串，
## 同一品级号也喂 `Ball_stdParty`（点数）与 `Ball_stdGradeRGB`（颜色）。
const GRADE_COLORS := ["#CB", "#CA", "#CC", "#CD", "#CE", "#CF"]


## 获得精灵（原生 `Ball_stdAddEx@0x85310`）：品级色码 + 性格名（`Ball_stdNickText`，有才加）
## + fxt 478「%s获得」；图标是球记录的属性帧（`kind_specific_85_bits`），按属性查资源目录映射。
static func push_monster(name_text: String, grade: int, nickname_code: int,
		attribute_group: int) -> bool:
	var prefix := ""
	if grade >= 0 and grade < GRADE_COLORS.size():
		prefix = GRADE_COLORS[grade]
	if nickname_code > 0:
		var nickname := _resolve(Msg.SOURCE, Msg.Id.NICKNAME_PREFIX + nickname_code, [])
		if not nickname.is_empty():
			prefix += nickname + " "
	var icon := -1
	var ball_icon_frames: Array[int] = AssetCatalog.ball_icon_frames()
	if attribute_group >= 0 and attribute_group < ball_icon_frames.size():
		icon = ball_icon_frames[attribute_group]
	return notify(icon, prefix + _resolve(Msg.SOURCE, Msg.Id.MONSTER_OBTAINED, [name_text]))


## 任务接取／完成：标题高亮 + 后缀记录（fxt 409「(接受)」／410「(完成)」）。
static func push_quest(title: String, suffix_record: int, source: String = Msg.SOURCE) -> bool:
	if title.is_empty():
		return say_record_icon(QUEST_ICON, suffix_record)
	return notify(QUEST_ICON, HIGHLIGHT + title + _resolve(source, suffix_record, []))


## 任务进度：标题一行（带图标），目标「[当前/目标]」一行（无图标）。
static func push_quest_progress(title: String, goal_text: String) -> bool:
	var pushed := notify(QUEST_ICON, HIGHLIGHT + title)
	notify(-1, "%s[%s]" % [HIGHLIGHT, goal_text])
	return pushed


## 原生 `JC_fxt2Return` 的默认来源就是 `Msg.SOURCE`；绝大多数提示文本都是这个表里的记录号。

## 全局唯一实例。原生 `Game_infoInit` 是**全局函数**，任何系统都能直接推一条；
## 本工程用静态实例指针复刻这一点：持有者 `_enter_tree()` 登记，`_exit_tree()` 注销。
static var active: Control
## 栈还没挂上时（标题层、启动期）先缓存，挂上后按顺序补推；超过 8 条丢最旧的，与环形缓冲同规则。
static var _deferred: Array = []


## 通用入口（原生 `Game_infoInit`）：**图标帧 + 已格式化文本**。
## 图标帧 < 0 表示无图标。任何脚本 `preload` 本脚本后直接调用，不需要知道栈挂在哪里。
static func notify(icon_frame: int, text: String) -> bool:
	if text.is_empty():
		return false
	if active == null or not is_instance_valid(active):
		_deferred.append([icon_frame, text])
		while _deferred.size() > SLOT_COUNT:
			_deferred.pop_front()
		return true
	active.call("push", icon_frame, text)
	return true


## 无图标的一条提示。
static func say(text: String) -> bool:
	return notify(-1, text)


## `JC_fxt2Return(记录号)` 风格的提示：文本取自 `common/msg.fxt`，`args` 走 GDScript 的 `%` 格式化。
static func say_record(record_id: int, args: Array = []) -> bool:
	return say_source(Msg.SOURCE, record_id, args)


## 任意文本源的记录（`qst/qstlist.fxt`、`npc/...` 等同理）。
static func say_source(source: String, record_id: int, args: Array = []) -> bool:
	return notify(-1, _resolve(source, record_id, args))


## 带图标的记录式提示（原生 `Game_infoInit(icon, fxtN)` 的直接对应）。
static func say_record_icon(icon_frame: int, record_id: int, args: Array = []) -> bool:
	return notify(icon_frame, _resolve(Msg.SOURCE, record_id, args))


## 文本解析：从 `/root/AssetCatalog` 取正文（与 `text_message()` 同一条路径），缺记录时响亮报错。
static func _resolve(source: String, record_id: int, args: Array) -> String:
	var catalog := _catalog_node()
	if catalog == null or not catalog.has_method("text_message"):
		push_error("消息提示栈：AssetCatalog 不可用，无法解析 %s:%d" % [source, record_id])
		return ""
	var text: String = catalog.text_message(source, record_id)
	if text.is_empty():
		push_error("消息提示栈：%s:%d 没有正文" % [source, record_id])
		return ""
	if not args.is_empty():
		return text % args
	return text


static func _catalog_node() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null or tree.root == null:
		return null
	return tree.root.get_node_or_null("AssetCatalog")
## 有图标时文字右移的宽度（`Game_infoDraw:75` 的 `(~icon >> 31) & 0x15`：有图标 21、没有 0）。
const ICON_INDENT := 21
## 图标锚点相对 (x, y)（`JC_fbmDrawSPRITE(slot_x + 10, slot_y + 5, …)`，`0x416D0:85`）。
const BOX_HEIGHT := 14

## 正文控制码（`#C`／`#P`／`[color=…]`）的唯一解析处；消息栈只按段绘制。
const TextMarkup = preload("res://engine/ui/native_text_markup/native_text_markup.gd")
var _slots: Array[Dictionary] = []
var _entries: Array[Entry] = []
var _head := 0
var _serial := 0
var _icons: Dictionary = {}
@onready var _clip: Control = $Clip


func _init() -> void:
	for _index in SLOT_COUNT:
		_slots.append(_empty_slot())


func _ready() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	for _index in SLOT_COUNT:
		var entry: Entry = EntryScene.instantiate()
		_clip.add_child(entry)
		_entries.append(entry)
		entry.life_finished.connect(_on_entry_finished.bind(_index))
	var deferred: Array = _deferred
	_deferred = []
	for item: Array in deferred:
		push(int(item[0]), str(item[1]))


func _enter_tree() -> void:
	active = self


func _exit_tree() -> void:
	if active != self:
		return
	# 全局浮层是 autoload `Messages`：临时实例（用例、独立预览）退出后把发送权还回去。
	var tree := get_tree()
	var autoload: Variant = null
	if tree != null:
		autoload = tree.root.get_node_or_null("Messages")
	if autoload is Control and autoload != self:
		active = autoload
	else:
		active = null


## 坐标来自宿主的画布空间；裁剪入场内容以免覆盖下方信息栏。
func limit_bottom(owner: Node, canvas_point: Vector2) -> void:
	_boundary_owner = owner
	var point := get_global_transform_with_canvas().affine_inverse() * canvas_point
	base_y = floori(point.y - BOX_HEIGHT + 2.0)
	_clip.anchor_bottom = 0.0
	_clip.offset_bottom = point.y
	_update_positions()


func release_bottom(owner: Node) -> void:
	if _boundary_owner != owner:
		return
	_boundary_owner = null
	base_y = BASE_Y
	_clip.anchor_bottom = 1.0
	_clip.offset_bottom = 0.0
	_update_positions()




func push(icon_frame: int, text: String) -> void:
	_update_positions()
	for index in SLOT_COUNT:
		var existing: Dictionary = _slots[index]
		if int(existing.remaining) > 0:
			var age := _entries[index].age_frame
			var visual_y := _visual_y(existing, age)
			existing.target_y = int(existing.target_y) - SHIFT_STEP
			_start_visual_motion(existing, visual_y, age)
		else:
			existing.target_y = int(existing.target_y) - SHIFT_STEP
	var slot: Dictionary = _slots[_head]
	slot.current_y = NEW_OFFSET
	slot.target_y = 0
	slot.remaining = SLOT_LIFETIME
	# 底板必须从屏幕内开始淡入，否则下缘裁切会让文字看起来逐帧跳出。
	var visible_offset := get_viewport_rect().size.y - float(base_y + BOX_HEIGHT - 2)
	slot.step = 0
	_start_visual_motion(slot, minf(float(NEW_OFFSET), visible_offset), 0.0)
	slot.icon = icon_frame
	slot.text = text
	_serial += 1
	slot.serial = _serial
	var icon: Texture2D = null
	if icon_frame >= 0:
		icon = _icon_texture(icon_frame)
	_entries[_head].present(text, icon, icon_frame >= 0)
	_head = (_head + 1) % SLOT_COUNT
	_update_positions()


func clear_all() -> void:
	for index in SLOT_COUNT:
		_slots[index] = _empty_slot()
		_entries[index].dismiss()


## 当前显示条数。
func count() -> int:
	_update_positions()
	var total := 0
	for slot: Dictionary in _slots:
		if int(slot.remaining) > 0:
			total += 1
	return total


## 按消息先后（最旧在前）取槽，测试与宿主核对用。
func slot_at(index: int) -> Dictionary:
	_update_positions()
	var ordered := _ordered()
	if index < 0 or index >= ordered.size():
		return {}
	var slot: Dictionary = _slots[ordered[index]]
	return {"current_y": int(slot.current_y), "target_y": int(slot.target_y),
		"remaining": int(slot.remaining), "icon": int(slot.icon), "text": String(slot.text)}


## 手动推进场景播放器；不另设逻辑时钟。
func advance_frames(frames: int) -> void:
	advance(float(frames) * FRAME_SECONDS)


func advance(seconds: float) -> void:
	for index in SLOT_COUNT:
		if int(_slots[index].remaining) > 0:
			_entries[index].advance(seconds)
	_update_positions()


func _process(_delta: float) -> void:
	_update_positions()


func _on_entry_finished(index: int) -> void:
	_slots[index] = _empty_slot()
	_entries[index].dismiss()


func _update_positions() -> void:
	for index in SLOT_COUNT:
		var slot: Dictionary = _slots[index]
		if int(slot.remaining) > 0:
			var age := _entries[index].age_frame
			var step := mini(floori(age + 0.00001), SLOT_LIFETIME)
			while int(slot.step) < step:
				slot.step = int(slot.step) + 1
				slot.current_y = _next_y(int(slot.current_y), int(slot.target_y))
				slot.remaining = SLOT_LIFETIME - int(slot.step)
				_start_visual_motion(slot, float(slot.current_y), float(slot.step))
			_entries[index].position = Vector2(BASE_X, float(base_y) + _visual_y(slot, age))


static func _next_y(current: int, target: int) -> int:
	if absi(target - current) == 1:
		return target
	# 原生 `((n >> 31) + n) << 15 >> 16` 是向负无穷取整。
	return floori((target + current) / 2.0)


func _start_visual_motion(slot: Dictionary, from_y: float, start_age: float) -> void:
	slot.visual_start_y = from_y
	slot.visual_target_y = float(_next_y(int(slot.current_y), int(slot.target_y)))
	slot.visual_start_age = start_age
	slot.visual_end_age = float(int(slot.step) + 1)


static func _visual_y(slot: Dictionary, age: float) -> float:
	var duration := float(slot.visual_end_age) - float(slot.visual_start_age)
	if duration <= 0.0:
		return float(slot.visual_target_y)
	var progress := clampf((age - float(slot.visual_start_age)) / duration, 0.0, 1.0)
	return lerpf(float(slot.visual_start_y), float(slot.visual_target_y), progress)


## 文字缩进（`Game_infoDraw:75` 的 `(~icon >> 31) & 0x15`：有图标 21、没有 0）。
static func text_indent(icon_frame: int) -> int:
	if icon_frame >= 0:
		return ICON_INDENT
	return 0


## `Game_infoDraw` 的 alpha 分档：(底板, 内容) / 255，分档只看 `remaining` 的原值。
static func slot_alphas(remaining: int) -> Vector2i:
	match remaining:
		1, SLOT_LIFETIME:
			return Vector2i(44, 88)
		2, SLOT_LIFETIME - 1:
			return Vector2i(88, 176)
		3, SLOT_LIFETIME - 2:
			return Vector2i(132, 255)
		4, SLOT_LIFETIME - 3:
			return Vector2i(176, 255)
		_:
			return Vector2i(220, 255)


## `0xRRGGBB` → Color。
static func rgb_color(rgb: int) -> Color:
	return TextMarkup.rgb_color(rgb)


## 调色板下标 → 颜色。
static func palette_color(index: int) -> Color:
	return TextMarkup.palette_color(index)


## 把「控制码／段色标记」切成「颜色 + 可见文本」段，解析在 `NativeTextMarkup.segments()`。
static func text_segments(text: String) -> Array[Dictionary]:
	return TextMarkup.segments(text)


## 去掉控制码与段色标记后的可见文本。
static func visible_text(text: String) -> String:
	return TextMarkup.visible_text(text)


func _ordered() -> Array[int]:
	var result: Array[int] = []
	for index in SLOT_COUNT:
		if int(_slots[index].remaining) > 0:
			result.append(index)
	result.sort_custom(func(a: int, b: int) -> bool:
		return int(_slots[a].serial) < int(_slots[b].serial))
	return result


func _icon_texture(frame: int) -> Texture2D:
	if _icons.has(frame):
		return _icons[frame]
	var texture: Texture2D = AssetCatalog.item_icon(frame)
	_icons[frame] = texture
	return texture


func _empty_slot() -> Dictionary:
	return {"current_y": 0, "target_y": 0, "remaining": 0, "icon": -1, "text": "", "serial": 0}
