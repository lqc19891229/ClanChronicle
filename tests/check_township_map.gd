extends SceneTree
const Store = preload("res://core/world_store.gd")
const Schema = preload("res://core/world_schema.gd")
const Map = preload("res://core/township_map.gd")
const Life = preload("res://core/lifecycle.gd")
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
	check(s["schema_version"] == 7, "migration")
	check(s["township_maps"].size() == 1, "one township")
	var m: Dictionary = s["township_maps"][0]
	check(m["tiles"].size() == 5120, "map size")
	check(Map.asset_index(s, m["township_id"]).size() == 64, "320 mu mapped")
	var bad := s.duplicate(true)
	bad["assets"][1]["tile_indices"][0] = bad["assets"][0]["tile_indices"][0]
	check(not Schema.validate(bad), "duplicate tile rejected")
	bad = s.duplicate(true)
	bad["assets"][0]["area"] += 1
	check(not Schema.validate(bad), "asset area mismatch rejected")
	var p: Dictionary = s["characters"][2]
	Life.marry(s, p, 0)
	check(Life.split(s, p), "split")
	check(Schema.validate(s), "split maintains unique tiles")
	check(Map.asset_index(s, m["township_id"]).size() == 64, "split preserves tile count")
	var path := "user://township_test.json"
	check(Store.write(s, path) == OK, "save")
	check(Store.read(path) == s, "round trip")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	print("Township map failures: ", failures)
	quit(0 if failures == 0 else 1)
