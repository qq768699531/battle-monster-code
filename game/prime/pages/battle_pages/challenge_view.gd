extends Control
## Online_Basic_DrawChallenge：仅描边的说明框、带色正文和独立的今日状态框。
## 今日状态来自挑战存档及校正后的时钟；未绑定存档时显示 --，不从累计胜场猜测。

const UI = preload("res://game/prime/ui/layout/layout.gd")

var _catalog: Object
@onready var status_label: Control = $Status
@onready var description: VBoxContainer = $Description
@onready var description_frame: Control = $DescriptionFrame
@onready var status_frame: Control = $StatusFrame


func configure(catalog: Object) -> void:
	_catalog = catalog
	description.present(UI.wrap_text(catalog.text_message(Msg.SOURCE, 241),
		description.size.x, UI.UI_FONT))


func present(completed: Variant) -> void:
	var status := "--"
	if completed is bool:
		var answer := "NO"
		if completed:
			answer = "YES"
		status = "[color=#90D060]%s[/color]" % answer
	status_label.text = _catalog.text_message(Msg.SOURCE, 242) + status
