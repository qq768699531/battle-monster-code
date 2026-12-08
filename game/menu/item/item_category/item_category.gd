extends Button

## 物品类别页签（33×30）：图集 `common/ui_window/frame-014` 的列 = 类别、行 = 选中态。
## 呼吸节拍写在场景里：`Icon/Breath` 把 `brightness` 推到 0→63→0（0.8 s 一轮），
## 本脚本只决定贴哪一帧、以及这一轮要不要提亮（`focused`）——只有「选中且焦点在页签行」才呼吸。
## 出处：`Menu_Item_DrawKind` 只在焦点层为页签行时对选中格 `GRP_MODE_BRIGHT`；
## 离开这一行后仍画选中帧（第 0 行），只是不再提亮。

@onready var _icon: TextureRect = $Icon

## 当前这一帧是否在提亮呼吸；`present()` 每次重画都会重算。
var _breathing := false


## `frames` 是 `[选中帧, 未选中帧]`；`focused` 为真表示焦点正落在页签行上。
func present(frames: Array, selected: bool, focused: bool) -> void:
	if frames.size() < 2:
		return
	var frame := 1
	if selected:
		frame = 0
	_icon.texture = frames[frame]
	_breathing = selected and focused
	(_icon.material as ShaderMaterial).set_shader_parameter("focused", _breathing)


func is_breathing() -> bool:
	return _breathing
