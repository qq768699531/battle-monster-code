extends RefCounted
## Prime 场景常量（各页编号）。

const LOGO := 9
const INIT := 0
const NOT_MEM := 2
const NOT_SPACE := 3
const NET_DSP := 4
const TITLE := 10
const SAVE_SELECT := 11
const SETTINGS := 12
const METHOD := 13
const INFO := 14
const NETWORK := 15
const PRESENT := 16
const ZONE := 17
## 项目扩展页，保留原版场景编号。
const CLOUD_SAVE := 18
const TITLE_TARGETS := [SAVE_SELECT, SETTINGS, METHOD, INFO, NETWORK, CLOUD_SAVE]
const TITLE_TEXT_IDS := [Msg.Id.TITLE_MENU_START, Msg.Id.TITLE_MENU_SETTINGS,
	Msg.Id.TITLE_MENU_HELP, Msg.Id.TITLE_MENU_SUPPORT, Msg.Id.TITLE_MENU_NETWORK,
	Msg.Id.TITLE_MENU_CLOUD_SAVE]
const SPEED_INTERVALS_MS := [120, 100, 80, 60, 50]
const LOGICAL_SIZE := Vector2i(400, 240)
