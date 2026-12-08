extends Control
## 精灵球、名称、等级与脑力的共享展示，调用方提供图标和品级。

const Story = preload("res://game/field/runtime/story_runtime/story.gd")
const FRAME = preload("res://engine/ui/window_frame/slot_filled.tres")
const Battle = preload("res://game/battle/combat/battle.gd")
const PartyPresentation = preload("res://game/menu/party/party_presentation.gd")

var _assets: Object
@onready var _icon: Control = $Icon
@onready var _nickname: Control = $Nickname
@onready var _name: Control = $Name
@onready var _stats: Control = $Stats
@onready var _level: Control = $Stats/Level
@onready var _brain: Control = $Stats/Brain


func configure(assets: Object, _names: Dictionary) -> void:
	_assets = assets


func present(source: Dictionary, icon: Texture2D, grade: Variant, equipped := false) -> void:
	var monster := source.duplicate(true)
	if not monster.is_empty():
		Story.migrate_legacy_monster(monster)
	_icon.present_cell(icon, FRAME, false, grade, 0, false, equipped)
	var nickname := int(monster.get("nickname", 0))
	if nickname in range(1, 7):
		_nickname.text = _assets.text_message(Msg.SOURCE, 471 + nickname)
	else:
		_nickname.text = ""
	var species: MonsterDefinition = null
	if not monster.is_empty():
		species = _assets.load_gameplay_catalog().monster(int(monster["species"]))
	if species != null:
		_name.text = species.name_text(_assets)
	else:
		_name.text = ""
	var name_color := Color.WHITE
	if Battle.record_awakened(monster):
		name_color = PartyPresentation.AWAKENED_NAME_COLOR
	_nickname.color = name_color
	_name.color = name_color
	_stats.visible = not monster.is_empty()
	if not monster.is_empty():
		_level.present("%02d" % clampi(int(monster.get("level", 0)), 0, 99))
		_brain.present("%d/%d" % [maxi(int(monster.get("brainCurrent", 0)), 0),
			maxi(int(monster.get("brainLimit", 0)), 0)])
