extends SceneTree
const Fixture = preload("res://tests/legacy_fixture.gd")
const Store = preload("res://core/world_store.gd")
const Schema = preload("res://core/world_schema.gd")
const Anonymous = preload("res://core/anonymous_population.gd")
const Pop = preload("res://core/population.gd")
const Life = preload("res://core/lifecycle.gd")
const Economy = preload("res://core/economy.gd")
const Regions = preload("res://core/region_economy.gd")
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
	check(s["schema_version"] == 19, "schema")
	var old := Fixture.as_v18(s)
	old["schema_version"] = 12
	for key in ["population_groups", "next_population_group_id", "anonymous_births", "anonymous_deaths", "anonymous_immigration"]:
		old.erase(key)
	check(Schema.validate(Schema.migrate(old)), "v12 migration")
	Anonymous.add(s, 4, -20 * 360, "女", 100)
	var g: Dictionary = s["population_groups"][0]
	check(Pop.clan_summary(s, 1)["living"] == 124, "count")
	check(Regions.summary(s, 4)["population"] == 124, "regional count")
	check(Anonymous.demand([g], 0) == 10000, "ration")
	var before := Pop.clan_summary(s, 1)["living"]
	var p := Life.materialize(s, g, 0, true)
	check(not p.is_empty() and g["count"] == 99, "promotion consumes one")
	check(Pop.clan_summary(s, 1)["living"] == before, "promotion conserved")
	check(Schema.validate(s), "promotion validity")
	var named: int = Pop.active(s).size()
	var groups_before := Anonymous.count_house(s, 4)
	var counter_birth := int(s["anonymous_births"])
	var counter_death := int(s["anonymous_deaths"])
	var counter_immigration := int(s["anonymous_immigration"])
	s["day"] = 30
	Anonymous.settle(s, 30)
	check(Pop.active(s).size() == named, "group settlement no named births")
	check(Anonymous.count_house(s, 4) == groups_before + s["anonymous_births"] - counter_birth - s["anonymous_deaths"] + counter_death + s["anonymous_immigration"] - counter_immigration, "group demographic conservation")
	check(Schema.validate(s), "group lifecycle validity")
	var bad := s.duplicate(true)
	bad["population_groups"][0]["count"] = -1
	check(not Schema.validate(bad), "negative group rejected")
	var stress := Store.read(Store.SCENARIO)
	Anonymous.add(stress, 4, -20 * 360, "女", 5000)
	Anonymous.add(stress, 4, -20 * 360, "男", 5000)
	check(Pop.clan_summary(stress, 1)["living"] == 10024, "ten thousand group count")
	stress["day"] = 30
	Economy.settle_month(stress, 30)
	Anonymous.settle(stress, 30)
	check(Schema.validate(stress), "ten thousand one month")
	print("Anonymous population failures: ", failures)
	quit(0 if failures == 0 else 1)
