extends Control
## 目标页的单方队伍。


func present(team: Dictionary, names: Dictionary) -> void:
	$Identity.text = "%s  #%s" % [str(team.get("display_name", team.get("username", ""))),
		str(team.get("rank", "--"))]
	$Record.text = "%s / %s" % [str(team.get("wins", "--")), str(team.get("losses", "--"))]
	var members: Variant = team.get("team", [])
	var labels := [$Member1, $Member2, $Member3]
	for index in labels.size():
		labels[index].text = ""
		if members is Array and index < members.size() and members[index] is Dictionary:
			var member: Dictionary = members[index]
			var species := int(member.get("species", -1)) % 1000
			labels[index].text = "%s Lv.%d" % [str(names.get("item_mon.group.%d.name" % species, "?")),
				int(member.get("level", 0))]
