extends "res://game/growth/experience_progress/experience_progress.gd"
## 战斗及任务完成共用的结果行与发奖节奏。
##
## `Battle_Win_Draw` 的升级高亮为 5 帧。原生发奖按阈值或金币总额的 1% 每帧发放，
## 少量奖励可能持续数秒；由于 `Battle_Win_mRun` 的返回值 500 尚无旁证，
## 此处保留项目既有的 20 帧均摊方案（50 ms/帧约 1 秒），快进时一次发完。
## 推进只修改结果行，奖励来源与存档写回由调用方负责。

const FLASH_FRAMES := 5
const GAIN_FRAMES := 20


## `gain_frames` 是已经推进的帧数，调用方先自增。
static func advance_frame(rows: Array[Dictionary], gain_frames: int, money_left: int,
		fast: bool) -> Dictionary:
	var level_ups: Array[int] = []
	var left_frames := maxi(1, GAIN_FRAMES - gain_frames + 1)
	for index in rows.size():
		var row: Dictionary = rows[index]
		var left := int(row.experience_left)
		if left <= 0:
			continue
		var amount := _gain_amount(left, left_frames, fast)
		row.experience_left = left - amount
		if grant(row, amount):
			row.flash = FLASH_FRAMES
			level_ups.append(index)
	if money_left > 0:
		var amount := _gain_amount(money_left, left_frames, fast)
		money_left -= amount
	return {"level_ups": level_ups, "money_left": money_left}


static func _gain_amount(left: int, left_frames: int, fast: bool) -> int:
	if fast:
		return left
	return mini(ceili(float(left) / left_frames), left)


static func make_row(kind: String, member_index: int, species: int, nickname: int, level: int,
		experience: int) -> Dictionary:
	var safe_level := maxi(1, level)
	return {
		"kind": kind, "member_index": member_index, "species": species,
		"nickname": nickname, "level": safe_level, "experience": maxi(0, experience),
		"threshold": hero_threshold(safe_level),
		"start_level": safe_level, "experience_left": 0, "points": 0, "flash": 0,
	}


## `Param_expSET`／`Ball_stdEXP`：逐级扣阈值升级，满级后余额归零。
static func grant(row: Dictionary, amount: int) -> bool:
	var remainder := amount + int(row.experience)
	var outcome: Dictionary = advance_levels(int(row.level), remainder, EXPERIENCE_PER_LEVEL)
	row.level = int(outcome["level"])
	row.threshold = int(outcome["threshold"])
	row.experience = int(outcome["remainder"])
	if remainder < 0:
		row.experience = 0
	var levels := int(outcome["levels"])
	if levels > 0 and row.kind == "hero":
		row.points = int(row.points) + levels * ABILITY_POINTS_PER_LEVEL
	return levels > 0


static func rows_finished(rows: Array[Dictionary], money_left: int) -> bool:
	if money_left > 0:
		return false
	for row: Dictionary in rows:
		if int(row.experience_left) > 0:
			return false
	return true
