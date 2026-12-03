extends "res://game/field/runtime/story_runtime/story_defs.gd"

const MusicRules = preload("res://game/field/runtime/story_runtime/music_rules/music_rules.gd")

## BGM 选择的纯规则：根据事件进度、地图和事件是否结束返回资源号，不修改状态或发出效果。
## 宿主负责写事件曲、发出 music 效果；野外切回时读曲号，同一首由音频层去重。
## 判定材料：`GameCanvas_mdaPlay` 的 switch（地图组／事件曲／战斗态）。

## 当前该播的 BGM 资源号（`GameCanvas_mdaPlay:110/118`）。原生按 `EvtData.step_index` 分派：
## 事件正在执行记录（> 0）才看事件曲，否则一律本图默认曲——停在触发器上（0）与链结束（−1）
## 都回默认曲，事件曲字段只是继续留在存档里。
static func current_music_id(progress: Dictionary, map: Dictionary, step_idle: bool,
		rules: MusicRules) -> int:
	if not step_idle and int(progress.get("cursor", 0)) > 0:
		var track: int = int(progress[MUSIC_TRACK_KEY])
		if track > 0:
			return MUSIC_CHANNEL_OFFSET + track
	return default_music_id(progress, map, rules)


## 本图的默认曲（`GameCanvas_mdaPlay:46-81` 的 `switch (MapData.map_file_number)`）。
## 组 6（只有飞艇内部 148）原生播 110，同一分支在「对话框有文字或野外状态 > 2」时改播 111
## （`:71-76`）；本工程没有原生那份数值状态，先只按 110。
static func default_music_id(progress: Dictionary, map: Dictionary, rules: MusicRules) -> int:
	var error := _validation_error(rules)
	if not error.is_empty():
		push_error(error)
		return 0
	if int(progress.get("mapId", -1)) in rules.town_map_ids:
		return rules.town_track
	var info: Variant = map.get("info")
	if not info is Dictionary:
		return 0
	var group := int(info.get("map_group", -1))
	if group == rules.airship_map_group:
		return rules.airship_track
	return int(rules.tracks_by_map_group.get(group, 0))


static func battle_music_id(guild_battle: bool, rules: MusicRules) -> int:
	var error := _validation_error(rules)
	if not error.is_empty():
		push_error(error)
		return 0
	return rules.guild_battle_track if guild_battle else rules.battle_track


static func _validation_error(rules: MusicRules) -> String:
	if rules == null:
		return "地图音乐配置未配置或类型无效"
	return rules.validation_error()
