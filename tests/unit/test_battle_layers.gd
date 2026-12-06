extends "res://tests/unit/gut_case.gd"

## 战斗一次性表现层的绘制次序：`field.tscn` 的兄弟顺序就是绘制序。
## - `Effects`／`Hits`（分身、命中迸发）排在 `Actors` 之后：特效要压在精灵之上；
## - `Popups`（伤害数字）还要排在背景 `Foreground`／`Top` 之后：原版数字和战斗对象一同走
##   `Battle_objDraw()`，会被前景／顶层层盖住，这里上提到这两层之上，任何贴图都吃不掉数字。
##
## 文件名的 `zz_probe_blend` 是旧探针留下的（沙箱不允许删除／改名），内容已换成这些次序断言。

const FIELD_SCENE := "res://game/battle/field/field.tscn"
const MonsterScene = preload("res://engine/anim/monster_animation/monster_animation.tscn")
const Battle = preload("res://game/battle/combat/battle.gd")
const PartyCardScene = preload("res://game/battle/combat/party_card/party_card.tscn")


func _sibling_order() -> Dictionary:
	var state: SceneState = (load(FIELD_SCENE) as PackedScene).get_state()
	var order: Dictionary = { }
	for index in range(state.get_node_count()):
		order[String(state.get_node_name(index))] = index
	return order


func test_hit_effects_draw_after_actors() -> void:
	var order := _sibling_order()
	assert_gt(int(order["Effects"]), int(order["Actors"]), "分身排在 Actors 之后")
	assert_gt(int(order["Hits"]), int(order["Actors"]), "命中迸发排在 Actors 之后")


func test_hit_effect_uses_native_layer_offset() -> void:
	var field: Control = (load(FIELD_SCENE) as PackedScene).instantiate()
	add_child_autofree(field)
	var catalog: GameplayData = AssetCatalog.load_gameplay_catalog()
	var ball: Dictionary = Battle.make_ball(catalog, [13, 41, -1, 0, 0, 0, 0, 0, -1, -1], 0)
	field._actors[0].present(ball, {"action": 0})
	field._actors[0].position = Vector2(100, 100)
	field._show_popups([{"target": 0, "damage": 10}], [ball])
	var effect: Node2D = field.get_node("Hits").get_child(0)
	assert_almost_eq(effect.position.y, field.actor_render_position(0).y + 20.0, 0.01)


func test_party_portrait_only_animates_for_active_actor() -> void:
	var catalog: GameplayData = AssetCatalog.load_gameplay_catalog()
	var ball: Dictionary = Battle.make_ball(catalog, [13, 41, -1, 0, 0, 1, 0, 0, -1, -1], 1)
	var card: Control = PartyCardScene.instantiate()
	add_child_autofree(card)
	var portrait: Node2D = card.portrait.animation
	card.present(ball, catalog.monsters[13], false)
	assert_false(card.get_node("Gradient").visible)
	assert_false(portrait._running)
	assert_eq(portrait._identity, "mon2/m_b_013_2", "战斗物种已带进化形态")
	card.present(ball, catalog.monsters[13], true)
	assert_true(card.get_node("Gradient").visible)
	assert_true(portrait._running)


func test_damage_numbers_draw_above_the_backdrop_layers() -> void:
	var order := _sibling_order()
	assert_gt(int(order["Popups"]), int(order["BackdropFront"]), "伤害数字排在背景前景层之后")
	assert_gt(int(order["Popups"]), int(order["Top"]), "伤害数字排在背景顶层层之后")


func test_damage_number_uses_victim_object_x_in_both_directions() -> void:
	var field: Control = (load(FIELD_SCENE) as PackedScene).instantiate()
	add_child_autofree(field)
	var catalog: GameplayData = AssetCatalog.load_gameplay_catalog()
	var ball: Dictionary = Battle.make_ball(catalog, [13, 41, -1, 0, 0, 0, 0, 0, -1, -1], 0)
	var number: Control = field._next_popup()
	for direction: int in [BattleSide.Code.PLAYER, BattleSide.Code.ENEMY]:
		ball.direction = direction
		field._actors[0].present(ball, {"action": 0})
		field._actors[0].position = Vector2(100, 100)
		assert_gt(absf(field.actor_bounds(0).get_center().x -
			field.actor_render_position(0).x), 0.01, "非对称贴图能区分包围盒中心和对象坐标")
		for damage: int in [10, 0, -10]:
			field._popup_cursor = 0
			field._show_popups([{"target": 0, "damage": damage}], [ball])
			assert_almost_eq(number.position.x, field.actor_render_position(0).x, 0.01,
				"伤害、MISS 和治疗都沿用受击对象横坐标，不随朝向偏移")


func test_hud_exit_interpolates_and_finishes_at_scene_end() -> void:
	var field: Control = (load(FIELD_SCENE) as PackedScene).instantiate()
	add_child_autofree(field)
	watch_signals(field)
	field.start_hud_exit()
	var player: AnimationPlayer = field._hud_exit_player
	player.advance(0.075)
	assert_false(field.hud_exited())
	var animation := player.get_animation(&"exit")
	assert_almost_eq(float(animation.value_track_interpolate(0, 0.075)), 2.5, 0.001)
	player.advance(0.326)
	assert_true(field.hud_exited())
	assert_signal_emit_count(field, "hud_exit_finished", 1)
	field.reset_hud()
	assert_true(field.hud_exited(), "复位不能残留正在退场的状态")


func test_capture_hero_does_not_fade_again_before_throw() -> void:
	var field: Control = (load(FIELD_SCENE) as PackedScene).instantiate()
	get_tree().root.add_child(field)
	field.capture_begin(0)
	for frame in range(6):
		field.capture_frame(Battle.CaptureStage.WAIT, frame)
	var hero: Node2D = field.capture_hero
	assert_eq(hero.modulate.a, 1.0, "主角入场后保持不透明")
	field.capture_frame(Battle.CaptureStage.THROW, 0)
	for frame in range(2):
		hero.seek_frame(frame)
		var faded := 0
		for sprite: Sprite2D in hero.visible_sprites():
			if sprite.material is ShaderMaterial and \
					int(sprite.material.get_shader_parameter("native_mode")) == 14:
				faded += 1
		assert_eq(faded, 0, "投球前第 %d 帧不能再次按图层淡入" % frame)
	assert_eq(hero.modulate.a, 1.0, "投球时对象透明度保持不变")
	hero.seek_frame(6)
	var additive := 0
	for sprite: Sprite2D in hero.visible_sprites():
		if sprite.material is ShaderMaterial and \
				int(sprite.material.get_shader_parameter("native_mode")) == 22:
			additive += 1
	assert_gt(additive, 0, "锁定透明度不移除精灵球的加色效果")
	var ordinary: Node2D = MonsterScene.instantiate()
	get_tree().root.add_child(ordinary)
	ordinary.present("hero/h_b_01", 1, 0, false)
	var ordinary_fades := 0
	for sprite: Sprite2D in ordinary.visible_sprites():
		if sprite.material is ShaderMaterial and \
				int(sprite.material.get_shader_parameter("native_mode")) == 14:
			ordinary_fades += 1
	assert_gt(ordinary_fades, 0, "不影响未锁定的原始动画库")
	ordinary.free()
	field.free()
