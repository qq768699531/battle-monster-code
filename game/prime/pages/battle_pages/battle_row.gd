extends Control
## 排行／战斗记录行：原版窗口每行 24 像素，选中时加亮边框。


func present(entry: Dictionary, selected: bool, log: bool) -> void:
	$Frame.selected = selected
	if int(entry.get("rank", 0)) > 0:
		$Rank.text = str(int(entry.get("rank", 0)))
	else:
		$Rank.text = "----"
	if log:
		$Name.text = str(entry.get("opponent", ""))
	else:
		$Name.text = str(entry.get("display_name", entry.get("username", "")))
	if log:
		$Value.text = {"win": "胜", "loss": "负", "draw": "平"}.get(str(entry.get("result", "")), "--")
	else:
		if entry.has("wins"):
			$Value.text = str(int(entry.get("wins", 0)))
		else:
			$Value.text = ""
