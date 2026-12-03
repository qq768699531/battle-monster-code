extends RefCounted
## 图鉴获得记录及物种编号规则，不依赖图鉴页面或战斗表现。
##
## `Ball_stdAdd` 与 `Item_stdAdd` 记录获得过的怪物和技能书；存档按升序保存编号。
## 怪物按 6 类、每类 22 条编号，技能书共有 168 条。

const SaveData = preload("res://engine/data/save_data/save_data.gd")

const MONSTER_CATEGORIES := 6
const MONSTER_SLOTS := 22
const SKILL_SLOTS := 168
const BOOK_MONSTERS := "monsters"
const BOOK_SKILLS := "skills"
const MONSTER_TOTAL := MONSTER_CATEGORIES * MONSTER_SLOTS
const SKILL_TOTAL := SKILL_SLOTS


static func monster_id(category: int, cursor: int) -> int:
	return category * MONSTER_SLOTS + cursor


static func validate_mastery_species(species_ids: Array[int]) -> String:
	if species_ids.size() != MONSTER_CATEGORIES:
		return "Mastery species list must contain one species per monster category"
	for category: int in range(MONSTER_CATEGORIES):
		var species_id: int = species_ids[category]
		var first_id: int = category * MONSTER_SLOTS
		if species_id < first_id or species_id >= first_id + MONSTER_SLOTS:
			return "Invalid mastery species for category %d: %d" % [category, species_id]
	return ""


static func is_discovered(progress: Dictionary, key: String, value: int) -> bool:
	return contains(records(progress), key, value)


## 给图鉴页的知识表：`{monsters: [升序 id], skills: [升序 id]}`，越界项丢掉。
static func records(progress: Dictionary) -> Dictionary:
	var record: Variant = progress.get("book")
	if not record is Dictionary:
		return {BOOK_MONSTERS: [], BOOK_SKILLS: []}
	return {BOOK_MONSTERS: _clean(record.get(BOOK_MONSTERS), MONSTER_TOTAL),
		BOOK_SKILLS: _clean(record.get(BOOK_SKILLS), SKILL_TOTAL)}


## 有越界／非整数项时整份拒绝，不写半张表。
static func set_records(progress: Dictionary, knowledge: Dictionary) -> bool:
	var monsters: Variant = knowledge.get(BOOK_MONSTERS)
	var skills: Variant = knowledge.get(BOOK_SKILLS)
	if not monsters is Array or not skills is Array:
		return false
	if not _is_record(monsters, MONSTER_TOTAL) or not _is_record(skills, SKILL_TOTAL):
		return false
	progress["book"] = {BOOK_MONSTERS: _clean(monsters, MONSTER_TOTAL),
		BOOK_SKILLS: _clean(skills, SKILL_TOTAL)}
	return true


## 初始精灵确认前清空两张图鉴，再按确认的物种重新登记。
## 依据：`Game_Book_Monster_mKeyPressed:42-69`。
static func reset_records(progress: Dictionary) -> void:
	set_records(progress, {BOOK_MONSTERS: [], BOOK_SKILLS: []})


## 老存档没有图鉴字段，或持有物未经过获得指令时，幂等地补齐记录。
static func record_owned(progress: Dictionary) -> int:
	var added := 0
	var monsters: Variant = SaveData.monsters(progress)
	if monsters is Array:
		for member: Variant in monsters:
			if member is Dictionary and member.get("species") is int and \
					discover_monster(progress, member["species"]):
				added += 1
	var inventory: Variant = progress.get("inventory")
	if inventory is Dictionary:
		for key: Variant in inventory:
			var text := str(key)
			if not text.is_valid_int() or not inventory[key] is int or int(inventory[key]) <= 0:
				continue
			if discover_item(progress, text.to_int()):
				added += 1
	return added


static func contains(knowledge: Dictionary, key: String, value: int) -> bool:
	var list: Array = knowledge.get(key, [])
	var position := list.bsearch(value)
	return position < list.size() and int(list[position]) == value


static func count(knowledge: Dictionary, key: String) -> int:
	var list: Variant = knowledge.get(key)
	return list.size() if list is Array else 0


static func _is_record(value: Array, limit: int) -> bool:
	for entry: Variant in value:
		if not entry is int or entry < 0 or entry >= limit:
			return false
	return true


static func _clean(value: Variant, limit: int) -> Array:
	var result: Array = []
	if not value is Array:
		return result
	for entry: Variant in value:
		if entry is int and entry >= 0 and entry < limit and not result.has(entry):
			result.append(entry)
	result.sort()
	return result


static func discover(progress: Dictionary, key: String, value: int) -> bool:
	var record: Variant = progress.get("book")
	if not record is Dictionary:
		record = {BOOK_MONSTERS: [], BOOK_SKILLS: []}
		progress["book"] = record
	if not record.get(key) is Array:
		record[key] = []
	var list: Array = record[key]
	var position := list.bsearch(value)
	if position < list.size() and int(list[position]) == value:
		return false
	list.insert(position, value)
	return true


## `Ball_stdAdd`：物种号取 `definition_id % 1000`（1000 以上是变异形态）。
static func discover_monster(progress: Dictionary, species: int) -> bool:
	var value := species % 1000
	if value < 0 or value >= MONSTER_TOTAL:
		return false
	return discover(progress, BOOK_MONSTERS, value)


## `Item_stdAdd`：只有 type 4（技能书）才记入技能图鉴，索引就是技能号。
static func discover_item(progress: Dictionary, item_id: int) -> bool:
	if ItemKind.kind_of(item_id) != ItemKind.Kind.SKILL_BOOK:
		return false
	var index := ItemKind.index_of(item_id)
	if index < 0 or index >= SKILL_SLOTS:
		return false
	return discover(progress, BOOK_SKILLS, index)
