extends "res://game/field/runtime/story_runtime/story_defs.gd"

const MusicRules = preload("res://game/field/runtime/story_runtime/music_rules/music_rules.gd")
enum Context { MAP, INTERACTION, MONSTER_OFFICE }

## BGM 选择的纯规则：根据事件进度、地图和事件是否结束返回资源号，不修改状态或发出效果。
## 宿主负责写事件曲、发出 music 效果；野外切回时读曲号，同一首由音频层去重。
## 判定材料：`GameCanvas_mdaPlay` 的 switch（地图组／事件曲／战斗态）。

## GameCanvas_mdaPlay:110–118 在画布分派前检查事件曲。等待触发或链结束时忽略存档残留曲号。
static func event_music_id(progress: Dictionary, step_idle: bool) -> int:
	if not step_idle and int(progress["cursor"]) > 0:
		var track: int = int(progress[MUSIC_TRACK_KEY])
		if track > 0:
			return MUSIC_CHANNEL_OFFSET + track
	return 0


static func current_music_id(progress: Dictionary, map: Dictionary, step_idle: bool,
		rules: MusicRules, context := Context.MAP) -> int:
	var event_track := event_music_id(progress, step_idle)
	if event_track > 0:
		return event_track
	return default_music_id(progress, map, rules, context)


## 本图的默认曲（`GameCanvas_mdaPlay:46-81` 的 `switch (MapData.map_file_number)`）。
## 组 6 的自由行动与存档页播 110，有对话正文或进入服务页时播 111（:71–76）。
static func default_music_id(progress: Dictionary, map: Dictionary, rules: MusicRules,
		context := Context.MAP) -> int:
	var error := _validation_error(rules)
	if not error.is_empty():
		push_error(error)
		return 0
	# GameCanvas_mdaPlay:94–99 的状态 21–23 直接选 111，不受地图组限制。
	if context == Context.MONSTER_OFFICE:
		return rules.interaction_track
	if int(progress["mapId"]) in rules.town_map_ids:
		return rules.town_track
	var info: Variant = map.get("info")
	if not info is Dictionary:
		return 0
	var group := int(info.get("map_group", -1))
	if group == rules.airship_map_group:
		return rules.interaction_track if context == Context.INTERACTION else rules.airship_track
	return int(rules.tracks_by_map_group.get(group, 0))


## GameCanvas_mdaPlay:84–92 仅类型 2、10 使用野外战曲，剧情公会战与联网对局也用排名曲。
static func battle_music_id(kind: BattleModel.Kind, rules: MusicRules) -> int:
	var error := _validation_error(rules)
	if not error.is_empty():
		push_error(error)
		return 0
	if kind in [BattleModel.Kind.WILD, BattleModel.Kind.ISLAND]:
		return rules.battle_track
	return rules.guild_battle_track


static func _validation_error(rules: MusicRules) -> String:
	if rules == null:
		return "地图音乐配置未配置或类型无效"
	return rules.validation_error()
