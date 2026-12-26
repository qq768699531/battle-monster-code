extends RefCounted
## 第 7 组的捕获球编号；战斗捕获和背包分类共用。
## `Battle_Capture_Action_IsCapture` 对原生两种球应用不同倍率，调试专用的究极球固定成功。

enum Index {
	NORMAL = 6,
	STRONG = 7,
	ULTIMATE = 30,
}


static func is_special(kind: int, index: int) -> bool:
	return kind == ItemKind.Kind.CASH_ITEM and index in [Index.NORMAL, Index.STRONG, Index.ULTIMATE]
