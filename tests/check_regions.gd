extends SceneTree
const Fixture = preload("res://tests/legacy_fixture.gd")
const Store = preload("res://core/world_store.gd")
const Schema = preload("res://core/world_schema.gd")
const Regions = preload("res://core/region_economy.gd")
const Life = preload("res://core/lifecycle.gd")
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
	var data := Regions.summary(s, 4)
	check(data["land"] == 320 and data["player_land"] == 320, "regional land")
	check(data["population"] == 24 and data["households"] == 6, "regional population")
	check(Regions.summary(s, 3)["land"] == 320, "county aggregation")
	check(not s.has("township_maps"), "no grid")
	var old := Fixture.as_v18(s)
	old["schema_version"] = 7
	old["township_maps"] = [{"tiles": []}]
	old["buildings"] = []
	old["assets"][0]["tile_indices"] = [1]
	old["assets"][0]["legacy_partial_area"] = 0
	old["settlements"][0]["tile_index"] = 1
	var migrated := Schema.migrate(old)
	check(Schema.validate(migrated), "legacy v7 migration")
	check(migrated["accounts"] == s["accounts"], "accounts conserved")
	check(migrated["assets"] == s["assets"], "assets conserved")
	var p: Dictionary = s["characters"][2]
	s["day"] = 7 * 360
	Life.marry(s, p, int(s["day"]))
	check(Life.split(s, p), "split")
	check(Regions.summary(s, 4)["land"] == 320, "split land conservation")
	check(Schema.validate(s), "split validity")
	var path := "user://regions_test.json"
	check(Store.write(s, path) == OK, "save")
	check(Store.read(path) == s, "round trip")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	print("Region failures: ", failures)
	quit(0 if failures == 0 else 1)
