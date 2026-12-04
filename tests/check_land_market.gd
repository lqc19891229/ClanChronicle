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
	var old := Fixture.as_v18(s)
	old["schema_version"] = 14
	for key in ["local_households", "land_resources", "land_listings"]:
		old.erase(key)
	var migrated := Schema.migrate(old)
	check(Schema.validate(migrated), "v14 migration")
	check(migrated["accounts"] == old["accounts"] and migrated["assets"] == old["assets"], "legacy wealth preserved")
	Land.seed_new_game(s)
	check(Schema.validate(s), "fresh scenario")
	var summary := Regions.summary(s, 4)
	check(summary["population"] == 39 and summary["local_population"] == 15, "independent residents")
	check(summary["land"] == 440 and summary["player_land"] == 320 and summary["undeveloped"] == 560, "land capacity")
	var offer: Dictionary = s["land_listings"][0]
	var asset_id := int(offer["asset_id"])
	var price := int(offer["unit_price"])
	var seller := Economy.account(s, "local_households", int(offer["seller_id"]))
	var buyer := Economy.account(s, "clans", 1)
	var cash := int(buyer["cash"])
	var seller_cash := int(seller["cash"])
	var before := s.duplicate(true)
	check(not Land.buy(s, asset_id, 21, "clans", 1) and s == before, "reject excess")
	check(Land.buy(s, asset_id, 5, "clans", 1), "partial purchase")
	check(buyer["cash"] == cash - price * 5 and seller["cash"] == seller_cash + price * 5, "cash conserved")
	check(Land.used(s, 1) == 440 and Regions.summary(s, 4)["player_land"] == 325, "title and area conserved")
	check(Schema.validate(s), "valid purchase")
	check(Land.buy(s, asset_id, 15, "clans", 1), "remaining listing")
	check(Land.listing(s, asset_id).is_empty(), "listing exhausted")
	var bad := s.duplicate(true)
	bad["land_resources"][0]["capacity"] = 1
	check(not Schema.validate(bad), "capacity enforced")
	s["day"] = 30
	var grain := int(seller["grain"])
	Economy.settle_month(s, 30)
	check(seller["grain"] == grain - 500, "resident ration")
	check(Schema.validate(s), "monthly validity")
	print("Land market failures: ", failures)
	quit(0 if failures == 0 else 1)
