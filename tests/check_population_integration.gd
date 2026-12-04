extends SceneTree
const Store = preload("res://core/world_store.gd")
const Schema = preload("res://core/world_schema.gd")
const Anonymous = preload("res://core/anonymous_population.gd")
const Life = preload("res://core/lifecycle.gd")
const Lineage = preload("res://core/lineage.gd")
const Pop = preload("res://core/population.gd")
const Marriage = preload("res://core/marriage.gd")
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
	Anonymous.add(s, 4, -25 * 360, "男", 2, -1, -1, "unknown", true)
	Anonymous.add(s, 4, -23 * 360, "女", 2, -1, -1, "married_in", true)
	var total := Pop.clan_summary(s, 1)["living"]
	var p := Life.materialize(s, s["population_groups"][0], 0, true)
	check(not p.is_empty(), "married talent promoted")
	check(Marriage.active_for(s, int(p["id"])).size() == 1, "named marriage restored")
	check(Anonymous.count_house(s, 4) == 2, "two cohort members consumed")
	check(Pop.clan_summary(s, 1)["living"] == total, "pair population conserved")
	check(Schema.validate(s), "pair validity")
	var core := Store.read(Store.SCENARIO)
	Anonymous.add(core, 1, -25 * 360, "男", 1, -1, -1, "unknown", true)
	Anonymous.add(core, 1, -23 * 360, "女", 1, -1, -1, "married_in", true)
	var core_total := Pop.clan_summary(core, 1)["living"]
	Life.materialize_protected(core, 0)
	check(Anonymous.count_house(core, 1) == 0, "core fully promoted")
	check(Pop.clan_summary(core, 1)["living"] == core_total, "core population conserved")
	check(Schema.validate(core), "core validity")
	var split_state := Store.read(Store.SCENARIO)
	split_state["day"] = 7 * 360
	var son := Lineage.person(split_state, 3)
	Life.marry(split_state, son, int(split_state["day"]))
	Anonymous.add(split_state, 1, int(split_state["day"]) - 360, "女", 1, 3, int(son["spouse_id"]), "wife")
	Anonymous.add(split_state, 1, -20 * 360, "女", 2)
	var split_total := Pop.clan_summary(split_state, 1)["living"]
	check(Life.split(split_state, son), "mixed household split")
	check(Anonymous.count_house(split_state, int(son["household_id"])) == 1, "dependent group moved")
	check(Anonymous.count_house(split_state, 1) == 2, "unrelated group retained")
	check(Pop.clan_summary(split_state, 1)["living"] == split_total, "split population conserved")
	check(Economy.summary(split_state, "households", 1)["land"] + Economy.summary(split_state, "households", int(son["household_id"]))["land"] == 0 and Economy.summary(split_state, "clans", 1)["land"] == 320, "split land conserved")
	check(Schema.validate(split_state), "split validity")
	var fallback := Store.read(Store.SCENARIO)
	Anonymous.add(fallback, 4, -25 * 360, "男", 1)
	for q in fallback["characters"].duplicate():
		Life.die(fallback, q, 0)
	Life.repair_heads(fallback)
	check(fallback["clans"][0]["lineage_holder_id"] != -1, "cohort fallback succession")
	check(Anonymous.count_house(fallback, 4) == 0, "office promotion consumed person")
	Life.close_extinct(fallback)
	Life.repair_heads(fallback)
	check(Schema.validate(fallback), "fallback validity")
	print("Population integration failures: ", failures)
	quit(0 if failures == 0 else 1)
