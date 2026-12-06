extends Node2D
## 存档槽卡片：原生面板、选中框、三只队伍精灵与文字。
## 存档物种号是基础形态，觉醒标志来自 nativeArguments，头像动画由共用组件裁剪。

const MenuModel = preload("res://game/menu/screen/menu_model/menu_model.gd")
const MonsterAnimation = preload("res://engine/anim/monster_animation/monster_animation.gd")
const Battle = preload("res://game/battle/combat/battle.gd")
const BattleSpecies = preload("res://game/battle/combat/battle_species/battle_species.gd")
const MonsterAttribute = preload("res://game/monsters/monster_attribute/monster_attribute.gd")
const PORTRAIT_COUNT := 3

var _portrait_positions: Dictionary = {}
@onready var _backings: Array[Control] = [$Bounce/Backing0, $Bounce/Backing1, $Bounce/Backing2]
@onready var _portraits: Array[Control] = [$Bounce/Clip0, $Bounce/Clip1, $Bounce/Clip2]


func configure(catalog: Object, index: int) -> bool:
	var names_ready: bool = $Bounce/Names.configure(catalog, index)
	$Bounce/Empty.texture.atlas = catalog.load_sprite("common/ui_name/frame-003")
	var icons: Texture2D = catalog.load_window_frame(7)
	for icon in [$Bounce/Occupied/LevelCaption, $Bounce/Occupied/TimeCaption, $Bounce/Occupied/TimeUnit]:
		icon.texture.atlas = icons
	$Bounce/Occupied/Trait.texture.atlas = catalog.load_sprite("common/ui_battle/frame-000")
	var success: bool = names_ready and $Bounce/Empty.texture.atlas != null and icons != null and $Bounce/Occupied/Trait.texture.atlas != null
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


func present(occupied: bool, active: bool, card: Dictionary, progress: Dictionary) -> void:
	$Bounce/Panel.call("present", "", active)
	$Bounce/Names.present(active)
	material.set_shader_parameter("grayscale", not active)
	$Bounce/Selection.visible = true
	_present_selection(0 if active else 1)
	$Bounce/Empty.visible = not occupied
	$Bounce/Occupied.visible = occupied and not card.is_empty()
	for index in range(PORTRAIT_COUNT):
		_backings[index].visible = occupied
		_portraits[index].visible = false
	if not $Bounce/Occupied.visible:
		return
	$Bounce/Occupied/Heading.text = card.heading
	$Bounce/Occupied/Heading.color = Color.WHITE if active else Color("#B3B3B3")
	# 原生 `Prime_Game_DrawData`：`Menu_battleDrawIcon0(x + 135, y + 22, preferred_mastery_index, …)`
	# 从 `ui_battle/frame-000`（六枚 13×13 的流派图标条）按下标横向取一帧。下标由
	# `Story.preferred_mastery()` 给出，与状态页／战斗读的是同一个值；两个键都缺的档不画这一格。
	var mastery_icon: TextureRect = $Bounce/Occupied/Trait
	var mastery := int(card.mastery)
	mastery_icon.visible = mastery >= 0 and mastery < MonsterAttribute.COUNT
	if mastery_icon.visible:
		mastery_icon.texture.region.position.x = mastery_icon.texture.region.size.x * mastery
	$Bounce/Occupied/Level.present("%02d" % card.level, 0 if active else 1)
	var members := MenuModel.native_party_order(progress)
	for member in range(PORTRAIT_COUNT):
		var level := 0
		if member < members.size() and int(members[member]) >= 0:
			var monster: Dictionary = progress.monsters[int(members[member])]
			level = int(monster.level)
			_present_portrait(member, monster, active)
		get_node("Bounce/Occupied/Party%d" % member).present("%02d" % level, 0 if active else 1)
	$Bounce/Occupied/Time.visible = progress.has("playedTimeMs")
	if $Bounce/Occupied/Time.visible:
		var seconds := int(progress.playedTimeMs / 1000)
		$Bounce/Occupied/Time.present("%02d.%02d.%02d" % [int(seconds / 3600), int(seconds / 60) % 60, seconds % 60],
			0 if active else 1)


## 换选中栏位时播一次弹跳：时间轴、帧步长、位移量都在 tscn 的 `bounce` 里。
func play_bounce() -> void:
	$AnimationPlayer.play(&"bounce")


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
	var basic_species := species % 1000
	var identity := MonsterAnimation.battle_identity(basic_species + (BattleSpecies.VARIANT_OFFSET if Battle.record_awakened(monster) else 0))
	var portrait: Control = _portraits[member]
	if not _portrait_positions.has(basic_species):
		push_error("Prime slot portrait has no native origin: %d" % basic_species)
		return
	var position: int = _portrait_positions[basic_species]
	if not portrait.present(identity, Vector2(22 - int(position / 100), absi(position) % 100),
			active, not active):
		return
	portrait.visible = true
