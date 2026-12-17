extends RefCounted

const MessageStack = preload("res://engine/ui/message_stack/message_stack.gd")
const QuestSet = preload("res://game/field/quests/quest_set/quest_set.gd")
const EVENT_SOURCE := "evt/evtlist.fxt"
## `Evt_msgSET`／`Qst_stdSET` 的标题高亮和 `Game_infoInit(0x94, …)` 的图标帧。
const HIGHLIGHT := "#C5"
const QUEST_ICON := 148


## 任务接取／完成：标题高亮 + 后缀记录（fxt 409「(接受)」／410「(完成)」）。
static func push_quest(title: String, suffix_record: int, source: String = Msg.SOURCE) -> bool:
	if title.is_empty():
		return MessageStack.say_record_icon(QUEST_ICON, suffix_record)
	return MessageStack.notify(QUEST_ICON, HIGHLIGHT + title + MessageStack.resolve(source, suffix_record))


static func progress(quest_id: int, count: int, from_event: bool,
		sink: Callable = Callable()) -> void:
	var effect := {"kind": "quest-progress", "questId": quest_id,
		"count": count, "fromEvent": from_event}
	if sink.is_valid():
		sink.call("quest-progress", effect)
	else:
		present_progress(effect)


static func present_progress(effect: Dictionary) -> void:
	var source := QuestSet.QUEST_SOURCE
	if bool(effect.fromEvent):
		source = EVENT_SOURCE
	var payload: String = AssetCatalog.text_message(source, int(effect.questId))
	var pages := payload.split("\t")
	var title := pages[0].strip_edges()
	var goal := ""
	if pages.size() > 2:
		goal = pages[2]
	var marker := goal.find("0/")
	if marker >= 0:
		var prefix := goal.substr(0, marker)
		if not prefix.is_empty() and not prefix.ends_with(" "):
			prefix += " "
		goal = "%s%d/%s" % [prefix, int(effect.count), goal.substr(marker + 2)]
	push_progress(title, goal)


## 标题带图标，目标单独一行且不带图标。
static func push_progress(title: String, goal_text: String) -> void:
	MessageStack.notify(QUEST_ICON, HIGHLIGHT + title)
	MessageStack.say("%s[%s]" % [HIGHLIGHT, goal_text])
