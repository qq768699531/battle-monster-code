extends RefCounted

## 地图角色动作状态与朝向位，供剧情事件和野外运行时共享。
enum Action {
	IDLE = 0,
	WALK = 1,
	RUN = 2,
	WANDER = 5,
	SCRIPT_WALK = 6,
}

enum Facing {
	LEFT = 1,
	RIGHT = 2,
	UP = 16,
	DOWN = 32,
}

const VERTICAL_MASK := Facing.UP | Facing.DOWN


static func begin_script_motion(actor: Dictionary, start: Vector2,
		destination: Vector2) -> void:
	begin_motion(actor, start, destination, Action.SCRIPT_WALK)


static func begin_motion(actor: Dictionary, start: Vector2,
		destination: Vector2, action: int) -> void:
	var dx := destination.x - start.x
	var dy := destination.y - start.y
	var flags := int(actor.get("direction", 0))
	if dx != 0.0:
		var horizontal := Facing.LEFT
		if dx > 0.0:
			horizontal = Facing.RIGHT
		flags = with_facing(flags, horizontal)[0]
	if dy != 0.0:
		var vertical := Facing.UP
		if dy > 0.0:
			vertical = Facing.DOWN
		flags = with_facing(flags, vertical)[0]
	var axis := flags & VERTICAL_MASK
	if absf(dx) > absf(dy):
		axis = flags & (Facing.LEFT | Facing.RIGHT)
	var dominant := with_facing(flags, axis)
	actor["direction"] = dominant[0]
	actor["lastDirection"] = dominant[1]
	actor["action"] = action
	actor.erase("animationEndMode")


static func with_facing(flags: int, facing: int) -> Array[int]:
	if facing == Facing.UP or facing == Facing.DOWN:
		var horizontal := flags & (Facing.LEFT | Facing.RIGHT)
		if horizontal == 0:
			horizontal = Facing.LEFT
		return [horizontal | facing, facing]
	if facing == Facing.LEFT or facing == Facing.RIGHT:
		var vertical := flags & VERTICAL_MASK
		if vertical == 0:
			vertical = Facing.DOWN
		return [vertical | facing, facing]
	return [facing, facing]
