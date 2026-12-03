extends RefCounted

## 地图角色动作状态与朝向位，供剧情事件和野外运行时共享。
enum Action {
	IDLE = 0,
	WALK = 1,
	RUN = 2,
	SCRIPT_WALK = 6,
}

enum Facing {
	LEFT = 1,
	RIGHT = 2,
	UP = 16,
	DOWN = 32,
}

const VERTICAL_MASK := Facing.UP | Facing.DOWN
