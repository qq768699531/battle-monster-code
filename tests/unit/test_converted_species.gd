extends GutTest

const Catalog = preload("res://engine/data/monster_content/monster_content_catalog.gd")
const MANIFEST = preload("res://content/monsters/monster_manifest.tres")


func test_converted_species_from_explicit_manifest_load() -> void:
	var catalog := Catalog.new()
	catalog.entries = MANIFEST.entries.duplicate()
	assert_false(catalog.entries.is_empty())
	assert_true(catalog.load_manifest())
	assert_eq(catalog.monsters.size(), MANIFEST.entries.size())
