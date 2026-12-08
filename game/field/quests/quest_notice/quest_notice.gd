extends RefCounted

const MessageStack = preload("res://engine/ui/message_stack/message_stack.gd")
const QuestSet = preload("res://game/field/quests/quest_set/quest_set.gd")
const EVENT_SOURCE := "evt/evtlist.fxt"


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
	MessageStack.push_quest_progress(title, goal)
