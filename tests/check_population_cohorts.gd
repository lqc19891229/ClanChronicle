extends SceneTree
const Fixture = preload("res://tests/legacy_fixture.gd")
const Store = preload("res://core/world_store.gd")
const Schema = preload("res://core/world_schema.gd")
const Pop = preload("res://core/population.gd")
const Household = preload("res://core/household.gd")
const Health = preload("res://core/health.gd")
const Lineage = preload("res://core/lineage.gd")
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
	check(s["schema_version"] == 19, "schema 19")
	var old := Fixture.as_v18(s)
	old["schema_version"] = 11
	for p in old["characters"]:
		p.erase("potential_assessed")
	check(Schema.validate(Schema.migrate(old)), "v11 migration")
	var people: Array = []
	for i in range(10000):
		var p: Dictionary = s["characters"][i % 24].duplicate(true)
		p["id"] = i + 1
		people.append(p)
	var cohorts := Pop.cohorts(people, 0)
	check(cohorts.size() < people.size(), "cohort aggregation")
	check(Pop.cohort_demand(cohorts, 0) == Household.demand(people, 0), "10000 ration equivalence")
	check(is_equal_approx(Pop.cohort_labor(cohorts, 0), Household.labor(people, 0)), "10000 labor equivalence")
	var expected: Array = people.duplicate(true)
	for p in expected:
		Health.feed(p, 0.5)
	Pop.feed(cohorts, 0.5)
	check(expected == people, "cohort feed equivalence")
	var summary := Pop.clan_summary(s, 1)
	check(summary["living"] == 24 and summary["core"] + summary["ordinary"] + summary["talents"] == 24, "no population duplication")
	var child := Lineage.person(s, 7)
	var skills: Dictionary = child["abilities"].duplicate()
	Lineage.assess_potential(child, 0)
	check(not child["potential_assessed"] and child["abilities"] == skills, "no early assessment")
	s["day"] = 13 * 360
	Lineage.assess_potential(child, int(s["day"]))
	check(child["potential_assessed"], "adult assessment")
	var assessed: Dictionary = child["abilities"].duplicate()
	Lineage.assess_potential(child, int(s["day"]) + 360)
	check(child["abilities"] == assessed, "no reroll")
	print("Population cohort failures: ", failures)
	quit(0 if failures == 0 else 1)
