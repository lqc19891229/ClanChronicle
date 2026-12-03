extends SceneTree
const Store = preload("res://core/world_store.gd")
const Schema = preload("res://core/world_schema.gd")
const Archive = preload("res://core/person_archive.gd")
const Life = preload("res://core/lifecycle.gd")
const Lineage = preload("res://core/lineage.gd")
const Inheritance = preload("res://core/inheritance.gd")
const Marriage = preload("res://core/marriage.gd")
const Registry = preload("res://core/entity_registry.gd")
const Tiers = preload("res://core/person_tiers.gd")
const Economy = preload("res://core/economy.gd")
const Pop = preload("res://core/population.gd")
const Anonymous = preload("res://core/anonymous_population.gd")
const Clock = preload("res://core/simulation_clock.gd")
var failures := 0
func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		push_error(label)
func _initialize() -> void:
	var s := Store.read(Store.SCENARIO)
	if s.is_empty():
		quit(1)
		return
	check(s["schema_version"] == 16, "schema")
	var father := Lineage.person(s, 1)
	Life.die(s, Lineage.person(s, 5), 0)
	Life.repair_heads(s)
	var original := Inheritance.shares(s, father, 101)
	var old := s.duplicate(true)
	old["schema_version"] = 13
	old.erase("character_archive")
	var migrated := Schema.migrate(old)
	check(Schema.validate(migrated), "v13 migration")
	Archive.compact(s)
	check(s["characters"].size() == 23 and s["character_archive"].size() == 1, "disjoint storage")
	check(Inheritance.shares(s, father, 101) == original, "representation unchanged")
	check(Lineage.person(s, 5)["death_day"] == 0, "historical lookup")
	check(Tiers.build(s)[5] == "H", "historical tier")
	check(Pop.clan_summary(s, 1)["historical"] == 1, "archive statistics")
	var registry := Registry.new()
	check(registry.rebuild(s) and registry.find("characters", 5)["id"] == 5, "shared registry")
	check(Marriage.validate(s), "marriage history")
	check(Schema.validate(s), "archive validity")
	var before := Archive.all(s).size()
	Archive.compact(s)
	check(Archive.all(s).size() == before, "idempotent")
	var bad := s.duplicate(true)
	bad["characters"].append(bad["character_archive"][0].duplicate(true))
	check(not Schema.validate(bad), "duplicate rejected")
	var invalid := s.duplicate(true)
	invalid["character_archive"][0]["death_day"] = -1
	check(not Schema.validate(invalid), "living archive rejected")
	var path := "user://archive_test.json"
	check(Store.write(s, path) == OK, "save")
	var loaded := Store.read(path)
	check(not loaded.is_empty() and loaded["character_archive"].size() == 1, "load")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	var stress := Store.read(Store.SCENARIO)
	Anonymous.add(stress, 4, -20 * 360, "女", 5000)
	Anonymous.add(stress, 4, -20 * 360, "男", 5000)
	var clock := Clock.new()
	clock.month_started.connect(func(day):
		Economy.settle_month(stress, day)
		Life.settle(stress, day))
	var start := Time.get_ticks_msec()
	for year in range(10):
		clock.advance(stress, 360)
		check(Schema.validate(stress), "stress year %d" % year)
		check(stress["characters"].all(func(p): return p["death_day"] == -1), "active collection")
		var land := 0
		for asset in stress["assets"]:
			land += int(asset["area"])
		check(land == 320, "land conserved")
		if failures > 0:
			break
	print("Ten-year synthetic stress elapsed ms: ", Time.get_ticks_msec() - start)
	print("Archive failures: ", failures)
	quit(0 if failures == 0 else 1)
