extends SceneTree
const Store = preload("res://core/world_store.gd")
const Schema = preload("res://core/world_schema.gd")
const Life = preload("res://core/lifecycle.gd")
const Lineage = preload("res://core/lineage.gd")
const Inheritance = preload("res://core/inheritance.gd")
const Economy = preload("res://core/economy.gd")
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
	var old := s.duplicate(true)
	old["schema_version"] = 10
	for p in old["characters"]:
		p.erase("adoptive_father_id")
	check(Schema.validate(Schema.migrate(old)), "v10 migration")
	var father := Lineage.person(s, 1)
	Life.die(s, Lineage.person(s, 5), 0)
	Life.repair_heads(s)
	var distribution := Inheritance.shares(s, father, 101)
	check(distribution.get(2, 0) == 51 and distribution.get(1, 0) == 50, "grandson representation")
	Life.die(s, Lineage.person(s, 7), 0)
	Life.die(s, Lineage.person(s, 3), 0)
	Life.repair_heads(s)
	var child := Lineage.person(s, 15)
	check(Lineage.can_adopt(s, father, child), "eligible collateral adoption")
	check(Lineage.adopt(s, father, child), "adoption recorded")
	check(child["father_id"] == 13 and child["adoptive_father_id"] == 1, "natal links retained")
	check(not Lineage.adopt(s, father, child), "repeat adoption refused")
	Life.die(s, father, 0)
	Life.repair_heads(s)
	check(s["clans"][0]["lineage_holder_id"] == 15, "adopted ritual successor")
	check(Schema.validate(s), "adoption validity")
	var split_state := Store.read(Store.SCENARIO)
	split_state["day"] = 7 * 360
	var son := Lineage.person(split_state, 3)
	Life.marry(split_state, son, int(split_state["day"]))
	check(Life.split(split_state, son), "co-resident son partition")
	check(Economy.summary(split_state, "households", 1)["land"] == 0, "no private land")
	check(Economy.summary(split_state, "households", int(son["household_id"]))["land"] == 0 and Economy.summary(split_state, "clans", 1)["land"] == 320, "clan land retained")
	check(Schema.validate(split_state), "partition validity")
	print("Estate adoption failures: ", failures)
	quit(0 if failures == 0 else 1)
