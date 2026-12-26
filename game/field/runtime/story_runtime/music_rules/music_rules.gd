extends Resource

## 本作地图与战斗选曲使用的配置资源及字段校验。
@export var town_map_ids: Array[int] = []
@export var town_track := 0
@export var tracks_by_map_group: Dictionary[int, int] = {}
@export var airship_map_group := -1
@export var airship_track := 0
@export var interaction_track := 0
@export var battle_track := 0
@export var guild_battle_track := 0


func validation_error() -> String:
	if town_map_ids.is_empty() or town_track <= 0 or airship_map_group < 0 or \
			airship_track <= 0 or interaction_track <= 0 or \
			battle_track <= 0 or guild_battle_track <= 0:
		return "地图音乐配置不完整"
	for map_id: int in town_map_ids:
		if map_id < 0:
			return "城镇地图音乐配置无效"
	for map_group: int in tracks_by_map_group:
		if map_group < 0 or tracks_by_map_group[map_group] <= 0:
			return "地图组音乐配置无效"
	return ""
