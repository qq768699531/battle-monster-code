extends Node2D
## 设置页内容投影：文案全用 `Msg.Id` 取，宿主不传整张翻译表。
##
## 行内文字顶边：标题 5、取值 4——取值比标题高 1px，这是原版两条落位通道的差：标题按
## `Menu_win_Box2_DrawItem` 的垂直居中落位，取值是 `JC_fntDrawChars(x + 82, y + 5, …)` 的顶对齐。
## 改一处要连另一处一起看，别把两条对齐成同一行。

const Msg = preload("res://engine/ui/msg/msg.gd")

## 五行标题（原生 `JC_fxt2Return(202 + 行号)`）。
const ROW_TITLES: Array[int] = [Msg.Id.SETTINGS_SPEED, Msg.Id.SETTINGS_SOUND,
	Msg.Id.SETTINGS_VOLUME, Msg.Id.SETTINGS_VIBRATION, Msg.Id.SETTINGS_DISPLAY]
## 「声音」三种取值。
const SOUND_LABELS: Array[int] = [Msg.Id.SETTINGS_SOUND_ALL, Msg.Id.SETTINGS_SOUND_EFFECTS,
	Msg.Id.SETTINGS_SOUND_MUSIC]
## 「画面」两种取值。
const DISPLAY_LABELS: Array[int] = [Msg.Id.SETTINGS_DISPLAY_VIVID, Msg.Id.SETTINGS_DISPLAY_SOFT]

var _catalog: Object


func configure(catalog: Object) -> void:
	_catalog = catalog


func present(next_index: int, next_values: Dictionary, selected: bool,
		active_arrows: Array[Texture2D], inactive_arrows: Array[Texture2D]) -> void:
	var narrow := next_index in [0, 2, 3]
	$Caption.text = _text(ROW_TITLES[next_index])
	$NarrowArrows.visible = narrow
	$WideArrows.visible = not narrow
	var arrow_nodes := $NarrowArrows.get_children() if narrow else $WideArrows.get_children()
	for i in range(2):
		arrow_nodes[i].texture = active_arrows[i] if selected else inactive_arrows[i]
	$Value.visible = not narrow
	$FiveSegments.visible = next_index in [0, 2]
	$ThreeSegments.visible = next_index == 3
	if not narrow:
		var id: int = SOUND_LABELS[int(next_values.sound_mode)] if next_index == 1 else \
			DISPLAY_LABELS[int(next_values.display)]
		$Value.text = _text(id)
		return
	var value: int = int(next_values.speed) + 1 if next_index == 0 else (
		int(next_values.volume) if next_index == 2 else int(next_values.vibration))
	var segments := $ThreeSegments.get_children() if next_index == 3 else $FiveSegments.get_children()
	for i in range(segments.size()):
		segments[i].color = Color.WHITE if selected and i < value else (
			Color("#196485") if i < value else Color("#0E1B2F"))
		segments[i].get_node("Highlight").visible = selected and i < value


func _text(id: int) -> String:
	return _catalog.text_message(Msg.SOURCE, id)
