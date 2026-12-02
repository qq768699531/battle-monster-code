extends "res://engine/data/story/story_rules.gd"

## BGM 选择：事件曲（`EvtData+0x4C`）、地图默认曲、战斗曲三处口径。
## 链路：事件机换记录 → `_set_event_music_track()` → `_refresh_music()` → `current_music_id()`；
## 野外每帧读 `current_music_id()`，同一首由音频层去重，曲号没变就不重播。
## 判定材料：`GameCanvas_mdaPlay` 的 switch（地图组／事件曲／战斗态）。

var _story

func _init(story: Object) -> void:
	_story = story


## 断开对宿主的反向引用：宿主与模块互相持有，RefCounted 的环不会被回收，
## 宿主 `dispose()` 时逐个调它。
func release() -> void:
	_story = null


## 原生事件曲只有这一个出口：`GameCanvas_mdaPlay:118` 的 `EFC_mdaPlayBACK(轨道 + 100)`；
## 没有事件曲（≤0）时回到默认曲，对应 `:110` 的 `<= 0` 分支（见 `current_music_id`）。
func _music(id: int) -> void:
	_story._emit("music", {"track": id})


## 当前该播的 BGM 资源号（`GameCanvas_mdaPlay:110/118`）。原生按 `EvtData.step_index` 分派：
## 事件正在执行记录（> 0）才看事件曲，否则一律本图默认曲——停在触发器上（0）与链结束（−1）
## 都回默认曲，事件曲字段只是继续留在存档里。
func current_music_id() -> int:
	if not _story._step_index_idle and int(_story.progress.get("cursor", 0)) > 0:
		var track: int = int(_story.progress[MUSIC_TRACK_KEY])
		if track > 0:
			return MUSIC_CHANNEL_OFFSET + track
	return default_music_id()


## 本图的默认曲（`GameCanvas_mdaPlay:46-81` 的 `switch (MapData.map_file_number)`）。
## 组 6（只有飞艇内部 148）原生播 110，同一分支在「对话框有文字或野外状态 > 2」时改播 111
## （`:71-76`）；本工程没有原生那份数值状态，先只按 110。
func default_music_id() -> int:
	if int(_story.progress.get("mapId", -1)) in MAP_MUSIC_TOWN_MAP_IDS:
		return MAP_MUSIC_TOWN
	var info: Variant = _story.map.get("info") if _story.map is Dictionary else null
	if not info is Dictionary:
		return 0
	var group := int(info.get("map_group", -1))
	if group == MAP_MUSIC_AIRSHIP_GROUP:
		return MAP_MUSIC_AIRSHIP
	return int(MAP_MUSIC_BY_GROUP.get(group, 0))


## 按当前地图与事件曲重算一次 BGM。同一首由音频层去重（曲号没变化就不重播）。
func _refresh_music() -> void:
	var id := current_music_id()
	if id > 0:
		_music(id)


## 原生 `EvtData+0x4C`（`event_music_track`）的写点集中在这里：
## `Evt_stdPROC:473-476`（case 0x18）与 `Evt_stdINIT:42`。清掉事件曲（写 −1）不是停曲：
## `GameCanvas_mdaPlay:110` 的 `<= 0` 分支随即回本图默认曲，所以这里也走同一条重算。
func _set_event_music_track(track: int) -> void:
	_story.progress[MUSIC_TRACK_KEY] = track
	_refresh_music()
