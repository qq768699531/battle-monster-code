extends Node2D
## 单条存档记录的展示和触控；槽位编号与选择由宿主决定。
## 存档物种号是基础形态，觉醒标志来自 nativeArguments，头像动画由共用组件裁剪。

const MenuModel = preload("res://game/menu/screen/menu_model/menu_model.gd")
const MonsterAnimation = preload("res://engine/anim/monster_animation/monster_animation.gd")
const Battle = preload("res://game/battle/combat/battle.gd")
const MonsterAttribute = preload("res://game/monsters/monster_attribute/monster_attribute.gd")
const Story = preload("res://game/field/runtime/story_runtime/story.gd")
const PORTRAIT_COUNT := 3

signal activated
signal released

var _portrait_positions: Dictionary = {}
var _catalog: Object
var _npc_records: Array = []
@onready var _backings: Array[Control] = [$Bounce/Backing0, $Bounce/Backing1, $Bounce/Backing2]
@onready var _portraits: Array[Control] = [$Bounce/Clip0, $Bounce/Clip1, $Bounce/Clip2]


func set_interactive(value: bool) -> void:
	$Hit.disabled = not value


func set_label(label: Node2D) -> void:
	label.reparent($Bounce, false)


func play_bounce() -> void:
	$AnimationPlayer.play(&"bounce")


func _on_hit_button_down() -> void:
	activated.emit()


func _on_hit_button_up() -> void:
	released.emit()


func configure(catalog: Object, npc_records: Array) -> bool:
	_catalog = catalog
	_npc_records = npc_records
	$Bounce/Empty.texture.atlas = catalog.load_sprite("common/ui_name/frame-003")
	var icons: Texture2D = catalog.load_window_frame(7)
	for icon in [$Bounce/Occupied/LevelCaption, $Bounce/Occupied/TimeCaption, $Bounce/Occupied/TimeUnit]:
		icon.texture.atlas = icons
	$Bounce/Occupied/Trait.texture.atlas = catalog.load_sprite("common/ui_battle/frame-000")
	var success: bool = $Bounce/Empty.texture.atlas != null and icons != null and $Bounce/Occupied/Trait.texture.atlas != null
	for number in [$Bounce/Occupied/Level, $Bounce/Occupied/Party0, $Bounce/Occupied/Party1, $Bounce/Occupied/Party2, $Bounce/Occupied/Time]:
		if not number.configure(catalog):
			success = false
	var gameplay: GameplayData = catalog.load_gameplay_catalog()
	if gameplay == null:
		push_error("Prime slot portraits need the gameplay catalog.")
		return false
	for monster: MonsterDefinition in gameplay.monsters:
		_portrait_positions[monster.id] = monster.prime_portrait_position
	return success


func set_appearance(active: bool) -> void:
	material.set_shader_parameter("grayscale", not active)


func present(progress: Dictionary) -> void:
	var active := not bool(material.get_shader_parameter("grayscale"))
	var occupied := not progress.is_empty()
	var card := {}
	if occupied:
		card = _card_data(progress)
	$Bounce/Panel.call("present", "", active)
	$Bounce/Selection.visible = true
	var row := 1
	if active:
		row = 0
	_present_selection(row)
	$Bounce/Empty.visible = not occupied
	$Bounce/Occupied.visible = occupied and not card.is_empty()
	for index in range(PORTRAIT_COUNT):
		_backings[index].visible = occupied
		_portraits[index].visible = false
	if not $Bounce/Occupied.visible:
		return
	$Bounce/Occupied/Heading.text = card.heading
	var heading_color := Color("#B3B3B3")
	if active:
		heading_color = Color.WHITE
	$Bounce/Occupied/Heading.color = heading_color
	# 原生 `Prime_Game_DrawData`：`Menu_battleDrawIcon0(x + 135, y + 22, preferred_mastery_index, …)`
	# 从 `ui_battle/frame-000`（六枚 13×13 的流派图标条）按下标横向取一帧。下标由
	# `Story.preferred_mastery()` 给出，与状态页／战斗读的是同一个值；两个键都缺的档不画这一格。
	var mastery_icon: TextureRect = $Bounce/Occupied/Trait
	var mastery := int(card.mastery)
	mastery_icon.visible = mastery >= 0 and mastery < MonsterAttribute.COUNT
	if mastery_icon.visible:
		mastery_icon.texture.region.position.x = mastery_icon.texture.region.size.x * mastery
	$Bounce/Occupied/Level.present("%02d" % card.level, row)
	var members := MenuModel.native_party_order(progress)
	for member in range(PORTRAIT_COUNT):
		var level := 0
		if member < members.size() and int(members[member]) >= 0:
			var monster: Dictionary = progress.monsters[int(members[member])]
			level = int(monster.level)
			_present_portrait(member, monster, active)
		get_node("Bounce/Occupied/Party%d" % member).present("%02d" % level, row)
	$Bounce/Occupied/Time.visible = progress.has("playedTimeMs")
	if $Bounce/Occupied/Time.visible:
		var seconds := int(progress.playedTimeMs / 1000)
		$Bounce/Occupied/Time.present("%02d.%02d.%02d" % [int(seconds / 3600), int(seconds / 60) % 60, seconds % 60],
			row)


func _card_data(progress: Dictionary) -> Dictionary:
	var parameter: Dictionary = progress.parameter
	var identity := int(parameter.identity)
	if identity >= _npc_records.size() or not _npc_records[identity].name_text is String:
		push_error("Prime slot identity has no exported NPC name: %d" % identity)
		return {}
	var title_id := MenuModel.guild_title_record(progress)
	return {"heading": "%s %s" % [_catalog.text_message(Msg.SOURCE, title_id),
		_npc_records[identity].name_text], "level": int(parameter.level),
		"mastery": Story.preferred_mastery(progress)}


func release_portraits() -> void:
	for portrait in _portraits:
		portrait.clear()
		portrait.visible = false


func _present_selection(action: int) -> void:
	var player: AnimationPlayer = $Bounce/Selection.get_node("AnimationPlayer")
	var name := AniAction.clip_name(player, action)
	if player.current_animation != name:
		player.play(name)


func _present_portrait(member: int, monster: Dictionary, active: bool) -> void:
	var species := int(monster.species)
	var identity := MonsterAnimation.battle_identity_for(species, Battle.record_awakened(monster))
	var portrait: Control = _portraits[member]
	if not _portrait_positions.has(species):
		push_error("Prime slot portrait has no native origin: %d" % species)
		return
	var position: int = _portrait_positions[species]
	if not portrait.present(identity, Vector2(22 - int(position / 100), absi(position) % 100),
			active, not active):
		return
	portrait.visible = true
