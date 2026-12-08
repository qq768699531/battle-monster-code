extends Button
class_name MenuTab
## 菜单顶部页签：图标（35×35）+ 标题贴图（35×5）+ 亮度呼吸动画，六格共用这一份组合。
##
## `tab` 枚举的顺序就是原生图集 `ui_window` 第 0 帧的格序（状态、道具、队伍、任务、网络、选项），
## 页面只把切好的图标／标题帧交进来，组件按枚举取自己那一格，不再让页面按节点名去改 `Icon`／`Caption`。

enum Tab { STATUS, ITEMS, PARTY, QUEST, NETWORK, OPTIONS }

@export var tab := Tab.STATUS

@onready var _icon: TextureRect = $Icon
@onready var _caption: TextureRect = $Caption


## 图标与标题帧都是 `[未选中, 选中]` 两帧；`focused` 控制亮度材质（进入子层时页签不再发光）。
func present(icons: Array, captions: Array, selected: bool, focused: bool) -> void:
	var index := int(tab)
	var frame := 1
	if selected:
		frame = 0
	_icon.texture = icons[index][frame]
	_caption.texture = captions[index][frame]
	(_icon.material as ShaderMaterial).set_shader_parameter("focused", focused)
