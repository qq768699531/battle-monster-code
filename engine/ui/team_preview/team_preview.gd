extends Control
## Online_Basic_DrawTargetKind 的 212×76 信息面板；不解析账号、物种和服务回包。
## USER／ENEMY 仅切换场景中的标签，三个缩略槽不足时由调用方清空。

@onready var members: Array[Control] = [$Member1, $Member2, $Member3]
@onready var rank_label: Control = $Rank
@onready var identity_label: Control = $Identity
@onready var left_stat: Control = $LeftStat
@onready var right_stat: Control = $RightStat


func configure(catalog: Object, icons: Array[Texture2D], level_icon: Texture2D) -> bool:
	if icons.size() != 2 or icons[0] == null or icons[1] == null:
		return false
	$UserTab/Icon.texture = icons[0]
	$EnemyTab/Icon.texture = icons[1]
	for member in members:
		if not member.configure(catalog, level_icon):
			return false
	return true


func present(rank: String, identity: String, left: String, right: String, enemy: bool) -> void:
	$UserTab.visible = not enemy
	$EnemyTab.visible = enemy
	rank_label.text = rank
	identity_label.text = identity
	left_stat.text = left
	right_stat.text = right
