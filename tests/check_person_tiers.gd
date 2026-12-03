extends SceneTree
const Store = preload("res://core/world_store.gd")
const Schema = preload("res://core/world_schema.gd")
const Tiers = preload("res://core/person_tiers.gd")
const Life = preload("res://core/lifecycle.gd")
const Pop = preload("res://core/population.gd")
const Anonymous = preload("res://core/anonymous_population.gd")
var failures := 0
func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)
func _initialize() -> void:
	var s := Store.read(Store.SCENARIO)
	if s.is_empty():
		quit(1)
		return
	var levels := Tiers.build(s)
	check(levels[1] == "S" and levels[3] == "S", "core")
	check(levels[5] == "S", "separate household son protected")
	check(levels[13] == "A", "household head")
	var p := Life.lookup(s, "characters", 15)
	check(levels[15] == "B", "ordinary collateral")
	p["talent_discovered"] = true
	check(Tiers.build(s)[15] == "A", "talent promoted")
	p["talent_discovered"] = false
	check(Tiers.build(s)[15] == "B", "dynamic downgrade")
	Anonymous.add(s, 4, -20 * 360, "女", 10000)
	var counts := Tiers.counts(s, 1, Tiers.build(s))
	check(counts["C"] == 10000, "group count")
	check(counts["S"] + counts["A"] + counts["B"] + counts["C"] == Pop.clan_summary(s, 1)["living"], "exclusive counts")
	Life.die(s, p, 0)
	Life.repair_heads(s)
	check(Tiers.build(s)[15] == "H", "historical tier")
	check(Tiers.archive(s, 1).size() == 1 and Life.lookup(s, "characters", 15)["id"] == 15, "archive identity retained")
	check(not Tiers.behavior_due("B", 30) and Tiers.behavior_due("B", 90), "optional quarterly schedule")
	check(not Tiers.behavior_due("H", 90), "no historical behavior")
	check(Schema.validate(s), "schema validity")
	print("Person tiers failures: ", failures)
	quit(0 if failures == 0 else 1)
