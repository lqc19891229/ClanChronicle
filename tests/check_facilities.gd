extends SceneTree
const Fixture = preload("res://tests/legacy_fixture.gd")
const Store = preload("res://core/world_store.gd")
const Schema = preload("res://core/world_schema.gd")
const Facilities = preload("res://core/facility_construction.gd")
const Rules = preload("res://core/facility_rules.gd")
const Land = preload("res://core/land_market.gd")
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
	check(s["schema_version"] == 19, "schema")
	var legacy := Fixture.as_v18(s)
	legacy["schema_version"] = 16
	for key in ["facility_projects", "next_facility_project_id", "last_facility_day"]:
		legacy.erase(key)
	var migrated := Schema.migrate(legacy)
	check(Schema.validate(migrated), "v16 migration")
	check(migrated["assets"] == legacy["assets"] and migrated["accounts"] == legacy["accounts"], "migration wealth")
	var e: Dictionary = s["enterprises"][0]
	var id := int(e["id"])
	var account := Economy.account(s, "clans", 1)
	var cash := int(account["cash"])
	check(Facilities.start(s, 1, id, "irrigation"), "start irrigation")
	check(account["cash"] == cash - 30 and Rules.level(e, "irrigation") == 0, "cost before completion")
	check(not Land.start_project(s, 1, 1, 1), "shared construction labor")
	check(not Land.offer(s, int(e["asset_id"]), 1, "clans", 1), "construction title locked")
	check(Schema.validate(s), "pending validity")
	for month in range(1, 13):
		s["day"] = month * 30
		Facilities.settle(s, int(s["day"]))
		if s["facility_projects"].is_empty():
			break
	check(Rules.level(e, "irrigation") == 1, "completed irrigation")
	check(is_equal_approx(Rules.yield_multiplier(e, 40.0), 1.2), "covered yield")
	check(is_equal_approx(Rules.yield_multiplier(e, 80.0), 1.1), "bounded coverage")
	check(not Land.offer(s, int(e["asset_id"]), 1, "clans", 1), "no partial facility transfer")
	check(Facilities.start(s, 1, id, "granary"), "start granary")
	check(Facilities.cancel(s, 1, id), "cancel")
	check(Rules.level(e, "granary") == 0 and account["cash"] == cash - 50, "no refund")
	check(Facilities.start(s, 1, id, "granary"), "restart granary")
	for month in range(1, 13):
		s["day"] += 30
		Facilities.settle(s, int(s["day"]))
		if s["facility_projects"].is_empty():
			break
	check(Rules.storage_units(e) == 20000, "granary capacity")
	var without := s.duplicate(true)
	without["enterprises"][0]["facilities"] = []
	account["grain"] = 40000
	Economy.account(without, "clans", 1)["grain"] = 40000
	Economy.settle_storage(s, int(s["day"]))
	Economy.settle_storage(without, int(s["day"]))
	check(account["grain"] == 39940 and Economy.account(without, "clans", 1)["grain"] == 39840, "spoilage protection")
	check(Schema.validate(s), "completed validity")
	print("Facility failures: ", failures)
	quit(0 if failures == 0 else 1)
