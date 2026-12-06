extends Control
## 准备页数据绑定；排版与缩略槽分别交给 engine 的 team_preview、animated_icon_summary。
## 原版 230／232／233 分别格式化名次、胜场、败场；缺少真实编号时不拿账号名冒充号码。
## 队伍记录物种号是基础形态，觉醒标志来自 nativeArguments。

const MonsterAnimation = preload("res://engine/anim/monster_animation/monster_animation.gd")
const MonsterIconAnchor = preload("res://game/monsters/monster_icon_anchor/monster_icon_anchor.gd")
const Battle = preload("res://game/battle/combat/battle.gd")
const BattleSpecies = preload("res://game/battle/combat/battle_species/battle_species.gd")
const IslandId = preload("res://game/prime/network/island_id/island_id.gd")

@export var enemy := false
var _catalog: Object
var _gameplay: GameplayData
var _badges: Array[Texture2D] = []
@onready var panel: Control = $Panel


func configure(catalog: Object) -> bool:
	_catalog = catalog
	_gameplay = catalog.load_gameplay_catalog()
	var headings: Texture2D = catalog.load_window_frame(21)
	var captions: Texture2D = catalog.load_window_frame(5)
	var badges: Texture2D = catalog.load_window_frame(20)
	if _gameplay == null or headings == null or captions == null or badges == null:
		return false
	_badges.clear()
	for index in range(int(badges.get_width() / 13)):
		_badges.append(_slice(badges, Rect2(13 * index, 0, 13, 10)))
	var icons: Array[Texture2D] = [_slice(headings, Rect2(0, 0, 29, 7)),
		_slice(headings, Rect2(29, 0, 37, 7))]
	return panel.configure(catalog, icons, _slice(captions, Rect2(35, 0, 14, 7)))


func present(team: Dictionary) -> void:
	var phone := str(team.get("id", ""))
	var identity: String = IslandId.masked(phone) if enemy and phone.length() == IslandId.LENGTH and phone.is_valid_int() else \
		("XXX-XXXX-XXXX" if enemy else _catalog.text_message(Msg.SOURCE, 231))
	panel.present(_format_stat(230, team.get("rank")), identity,
		_format_stat(232, team.get("wins")), _format_stat(233, team.get("losses")), enemy)
	var members: Array = team.get("team", [])
	for index in panel.members.size():
		var preview: Control = panel.members[index]
		if index >= members.size():
			preview.clear()
			continue
		var member: Dictionary = members[index]
		var species := int(member.species)
		var definition: MonsterDefinition = _gameplay.monster(species)
		if definition == null or definition.attribute_entry not in range(_badges.size()):
			preview.clear()
			push_error("Battle team preview has no monster definition or rarity: %d" % species)
			continue
		var anchor := MonsterIconAnchor.of(definition)
		var monster_identity := MonsterAnimation.battle_identity(species + (
			BattleSpecies.VARIANT_OFFSET if Battle.record_awakened(member) else 0))
		preview.present(monster_identity, anchor, int(member.level),
			_badges[definition.attribute_entry])


func clear() -> void:
	for member in panel.members:
		member.clear()


func _format_stat(message: int, value: Variant) -> String:
	var text: String = _catalog.text_message(Msg.SOURCE, message)
	return text.replace("%d", str(int(value)) if value is int or value is float else "--")


static func _slice(atlas: Texture2D, region: Rect2) -> AtlasTexture:
	var texture := AtlasTexture.new()
	texture.atlas = atlas
	texture.region = region
	return texture
