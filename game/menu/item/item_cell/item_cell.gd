extends Button
class_name ItemCell
## 通用物品格（30×30）：格底贴图、选中呼吸与品级描边。
##
## 原生 `Menu_Item_DrawItem@0x55238` 三层：按 `Menu_winDrawIcon16` 的帧号画格底
## （`(容量内 ? 0 : 2) + (选中 ? 1 : 0)`，见 `SlotFrame`）→ 用品级色画 1px、四角各切 1px 的描边
## （`JC_grpDrawRoundRECT(1, x, y, 30, 30)`）→ 画图标与数量。呼吸亮度来自 `GRP_MODE_BRIGHT` 的
## `8 * frames % 128`，由共享内容的 `Frame/Breath` 轨驱动。
##
## 描边与亮度都画在 `shaders/item_cell_frame.gdshader` 里：`StyleBoxFlat` 的 `corner_radius = 1`
## 在 1px 边框上实测不切角，只有按像素画才对得上 style 1。调用方只走下面两个入口，不再直接摸
## `Frame`／画描边的节点。


## 空槽外观由页面在格子根节点声明；页面不写 `Frame`／`Quantity` 内部节点。
@export var frame_texture: Texture2D
@export var show_quantity := true
@export var marker_texture: Texture2D
@export var equipment_marker_texture: Texture2D

@onready var _content: Control = $Content
@onready var frame_view: TextureRect = _content.frame_view
@onready var selection_marker: TextureRect = _content.selection_marker
@onready var equipment_marker: TextureRect = _content.equipment_marker
@onready var icon_view: Control = _content.icon_view


func _ready() -> void:
	_content.configure(frame_texture, show_quantity, marker_texture, equipment_marker_texture)


## 通用单元格状态：格底、图标、品级、数量、状态角标；ITEM／PARTY／商店／数量框共用。
## 页面只准备数据，不再各自摸 `Icon`／`QuantityNumber`／`Marker` 子节点。
func present_cell(icon: Texture2D, frame: Texture2D, focused: bool, grade: Variant = null,
		quantity := 0, marked := false, equipped := false,
		marker_texture: Texture2D = null) -> void:
	_content.present_cell(icon, frame, focused, grade, quantity, marked, equipped, marker_texture)


## 画格底并开关呼吸。贴图由调用方按 `SlotFrame.frame_of()`／`SlotFrame.index()` 取。
func present_frame(texture: Texture2D, focused: bool) -> void:
	_content.present_frame(texture, focused)


## 只换格底贴图，不动呼吸开关：图鉴格停掉了呼吸轨（`book_monster._ready`），不该再写 `focused`。
func set_frame_texture(texture: Texture2D) -> void:
	frame_view.texture = texture


## `color` 是 `Color` 时用品级色画描边；`null` 表示这一格不显示品级（空位或该页不画品级）。
func set_grade(color: Variant) -> void:
	_content.set_grade(color)


func stop_breath() -> void:
	_content.stop_breath()
