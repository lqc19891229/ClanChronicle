extends SceneTree
const Store = preload("res://core/world_store.gd")
const Schema = preload("res://core/world_schema.gd")
const Estate = preload("res://core/estate.gd")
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
	var before := s.duplicate(true)
	var views := Estate.player_estates(s)
	check(views.size() == 1, "unified starting estate")
	if views.is_empty():
		quit(1)
		return
	var ids: Dictionary = {}
	var area := 0
	for estate in views:
		for asset in estate["assets"]:
			check(not ids.has(asset["id"]), "unique asset")
			ids[asset["id"]] = true
			area += int(asset["area"])
	check(area == 320, "initial clan and household land")
	check(s == before, "projection does not mutate canonical state")
	var public_view: Dictionary = views[0]
	check(public_view["public"], "public estate first")
	var key: String = public_view["key"]
	var leader := int(s["clans"][0]["leader_id"])
	check(Estate.appoint(s, key, leader), "public manager appointment")
	check(not Estate.appoint(s, key, -999), "reject unknown candidate")
	for estate in views:
		if not estate["public"]:
			check(not Estate.appoint(s, estate["key"], leader), "reject household appointment")
	check(s["assets"] == before["assets"] and s["accounts"] == before["accounts"], "appointment preserves property")
	check(Schema.validate(s), "schema validity")
	check(Estate.find_estate(s, key)["key"] == key, "stable key")
	var copied := Estate.find_estate(s, key)
	copied["assets"][0]["area"] = 99999
	check(s["assets"] == before["assets"], "projection isolated")
	var roundtrip := Schema.migrate(JSON.parse_string(JSON.stringify(s)))
	check(Schema.validate(roundtrip), "save representation valid")
	check(Estate.find_estate(roundtrip, key) == Estate.find_estate(s, key), "roundtrip estate")
	print("Estate failures: ", failures)
	quit(0 if failures == 0 else 1)
