extends SceneTree
const Fixture = preload("res://tests/legacy_fixture.gd")
const Store = preload("res://core/world_store.gd")
const Schema = preload("res://core/world_schema.gd")
const Land = preload("res://core/land_market.gd")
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
	Land.seed_new_game(s)
	var old := Fixture.as_v18(s)
	old["schema_version"] = 15
	old.erase("land_projects")
	old.erase("last_land_day")
	for h in old["local_households"]:
		h.erase("births")
		h.erase("deaths")
	var migrated := Schema.migrate(old)
	check(Schema.validate(migrated), "v15 migration")
	check(migrated["assets"] == old["assets"] and migrated["accounts"] == old["accounts"], "migration wealth")
	var cash := int(Economy.account(s, "clans", 1)["cash"])
	var initial_land := Land.used(s, 1)
	var before := s.duplicate(true)
	check(not Land.start_project(s, 1, 1, 1001) and s == before, "over capacity rejected")
	check(Land.start_project(s, 1, 1, 10), "start project")
	if s["land_projects"].is_empty():
		quit(1)
		return
	check(Land.reserved(s, 1) == 10 and Land.used(s, 1) == initial_land, "reservation not title")
	check(Economy.account(s, "clans", 1)["cash"] == cash - 20, "material cost")
	check(not Land.start_project(s, 1, 1, 1), "one project")
	check(Schema.validate(s), "pending validity")
	var saved := s.duplicate(true)
	s["day"] = 270
	Land.settle_projects(s, 270)
	check(s["land_projects"] == saved["land_projects"], "harvest pause")
	for month in range(10, 23):
		s["day"] = month * 30
		Land.settle(s, int(s["day"]))
		if s["land_projects"].is_empty():
			break
	check(s["land_projects"].is_empty(), "completion")
	check(Land.used(s, 1) == initial_land + 10 and Land.reserved(s, 1) == 0, "completed title")
	check(Schema.validate(s), "completed validity")
	var market := Store.read(Store.SCENARIO)
	Land.seed_new_game(market)
	var asset_id := int(market["assets"][0]["id"])
	check(Land.offer(market, asset_id, 5, "clans", 1), "public listing")
	check(Land.cancel_offer(market, asset_id, "clans", 1), "cancel")
	check(Land.offer(market, asset_id, 5, "clans", 1), "relist")
	var total_cash := 0
	for a in market["accounts"]:
		total_cash += int(a["cash"])
	market["day"] = 90
	Land.settle(market, 90)
	var after_cash := 0
	for a in market["accounts"]:
		after_cash += int(a["cash"])
	check(after_cash == total_cash and Land.used(market, 1) == 440, "market conservation")
	var population := 0
	for h in market["local_households"]:
		population += int(h["population"])
	market["day"] = 360
	Land.settle(market, 360)
	var delta := 0
	var actual := 0
	for h in market["local_households"]:
		delta += int(h["births"]) - int(h["deaths"])
		actual += int(h["population"])
	check(actual == population + delta, "demographic conservation")
	var once := market.duplicate(true)
	Land.settle(market, 360)
	check(market == once, "month idempotent")
	check(Schema.validate(market), "market validity")
	print("Land development failures: ", failures)
	quit(0 if failures == 0 else 1)
