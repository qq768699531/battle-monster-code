extends RefCounted
## 战斗背景的选层规则（原生 `BattleCanvas_load@0x390BC:42-59` + `Battle_Map_resLOAD@0x7B9D8`）。
##
## 世界地图每个节点有一个图标（`Map_worldGET` 返回记录的第 0 字节），图标决定**两套**候选
## 战斗背景；每场战斗随机取其中一套：`n99 = 表[2 * 图标 + rand() % 2]`。战斗类型 5..9（联网）
## 不走图标表，从九套里随机。背景号 `n99` 的十位是 ANI 组（`obj/map<组>.ani` 给图层几何），
## 个位只选 a 层变体；`21／22` 的 a／d 与 b／c 分属两个组。
##
## 四层对应 `obj/map<组>_a_<变体>`／`_b_1`／`_c_1`／`_d_1` 四张图集，绘制顺序是
## a、b → 战斗对象 → c、d（`Battle_mapDraw` 的四次 `Object_drawBASIC`）。
##
## d 层在 `map1` 的 ANI 里是 `mode` 7 = `GRP_MODE_LINEAR_DODGE`（加色的叶隙光／光柱）：场景必须
## 给该精灵挂 `native_touch_blend.gdshader`（`native_mode` 22）。漏了就按普通混合把黑底画成一条
## 黑色斜带（森林背景的绘制错误就是这个）。`mode` 低 4 位是操作号，7 → 22；见
## `docs/formats/ani.md` 的混合模式表。

## `BattleCanvas_load:51-53` 的 12 字节表（`v25`）：图标 0..5 各两套。
const ICON_TABLE: Array[int] = [11, 12, 21, 21, 31, 31, 13, 22, 41, 42, 51, 51]
## `BattleCanvas_load:44-46` 的 9 字节表（`v26`）：战斗类型 5..9 从这些号里随机。
const NETWORK_TABLE: Array[int] = [11, 12, 13, 21, 22, 31, 41, 42, 51]
## 每套背景有场景的层。没有对应 fbm 的层原版也不加载（`map3_d_1` 之类并不存在）。
const SCENES := {
	11: {"back": "backdrops/map11/back.tscn", "ground": "backdrops/map11/ground.tscn",
		"front": "backdrops/map11/front.tscn", "top": "backdrops/map11/top.tscn"},
	12: {"back": "backdrops/map12/back.tscn", "ground": "backdrops/map12/ground.tscn",
		"front": "backdrops/map12/front.tscn", "top": "backdrops/map12/top.tscn"},
	13: {"back": "backdrops/map13/back.tscn", "ground": "backdrops/map13/ground.tscn",
		"front": "backdrops/map13/front.tscn", "top": "backdrops/map13/top.tscn"},
	21: {"back": "backdrops/map21/back.tscn", "ground": "backdrops/map21/ground.tscn",
		"front": "backdrops/map21/front.tscn", "top": "backdrops/map21/top.tscn"},
	22: {"back": "backdrops/map22/back.tscn", "ground": "backdrops/map22/ground.tscn",
		"front": "backdrops/map22/front.tscn", "top": "backdrops/map22/top.tscn"},
	## 31 用迁移时已入库的城堡场景（生成器 `--check` 以它们为基准，内容与重生成一致）。
	31: {"back": "castle_back/castle_back.tscn", "ground": "castle_ground/castle_ground.tscn",
		"front": "castle_front/castle_front.tscn"},
	41: {"back": "backdrops/map41/back.tscn", "ground": "backdrops/map41/ground.tscn",
		"front": "backdrops/map41/front.tscn"},
	42: {"back": "backdrops/map42/back.tscn", "ground": "backdrops/map42/ground.tscn",
		"front": "backdrops/map42/front.tscn"},
	51: {"back": "backdrops/map51/back.tscn", "ground": "backdrops/map51/ground.tscn"},
}
const PRESENTATION := "res://game/battle/presentation/"
## 四层的固定顺序：a、b 在战斗对象后面，c、d 在对象前面。
const ROLES: Array[String] = ["back", "ground", "front", "top"]


## 世界地图节点 → 图标号（`Map_worldGET` 记录第 0 字节）；查不到按 0。
static func icon_for_map(world_map: Variant, map_id: int) -> int:
	if world_map != null and world_map.has_method("node"):
		return int(world_map.node(map_id).get("icon", 0))
	return 0


## 图标 + 变体 → 背景号（`BattleCanvas_load:56` 的 `rand() % 2`）。
static func id_for_icon(icon: int, variant: int) -> int:
	var clamped := clampi(icon, 0, ICON_TABLE.size() / 2 - 1)
	return ICON_TABLE[clamped * 2 + (variant & 1)]


## 战斗类型 5..9（联网）的随机背景号（`BattleCanvas_load:47` 的 `rand() % 9`）。
static func id_for_network(variant: int) -> int:
	return NETWORK_TABLE[posmod(variant, NETWORK_TABLE.size())]


## 这套背景有哪些层（按 `ROLES` 的顺序）。
static func layers(backdrop_id: int) -> Array:
	return SCENES.get(backdrop_id, {}).keys()


static func has_layer(backdrop_id: int, role: String) -> bool:
	return SCENES.get(backdrop_id, {}).has(role)


static func scene_path(backdrop_id: int, role: String) -> String:
	var relative: Variant = SCENES.get(backdrop_id, {}).get(role)
	return PRESENTATION + str(relative) if relative is String else ""
