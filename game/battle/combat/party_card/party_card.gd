extends Control
## 出战队伍卡片。

const MonsterAnimation = preload("res://engine/anim/monster_animation/monster_animation.gd")


func present(ball: Dictionary, species: MonsterDefinition, active := true) -> void:
	$Vitals.present(ball)
	$Clip/Monster.present(MonsterAnimation.battle_identity(int(ball.species)), 0, 1)
	$Gradient.visible = active
	$Clip/Monster.set_running(active, not active)
	var origin := species.prime_portrait_position
	$Clip/Monster.position = Vector2(31 - origin / 100, absi(origin) % 100)
	$Clip/Monster.set_grayscale(ball.hp != null and int(ball.hp) == 0)


## FOOD 条填充：与原生 `Game_monDrawGage(x+2, y+34, 75, 3, ...)` 同位置。
func set_food_ratio(ratio: float) -> void:
	var track: Control = $Food/Track
	$Food/Track/Fill.offset_right = track.size.x * clampf(ratio, 0.0, 1.0)
