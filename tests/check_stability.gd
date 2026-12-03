extends SceneTree
const Store = preload("res://core/world_store.gd")
const Schema = preload("res://core/world_schema.gd")
const Economy = preload("res://core/economy.gd")
const Life = preload("res://core/lifecycle.gd")
const Household = preload("res://core/household.gd")
var failures := 0
func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		push_error(label)
func total(s: Dictionary, key: String) -> int:
	var n := 0
	for a in s["accounts"]:
		n += int(a[key])
	return n
func _initialize() -> void:
	var s := Store.read(Store.SCENARIO)
	if s.is_empty():
		quit(1)
		return
	check(s["schema_version"] == 6, "schema 6")
	var p: Dictionary = s["characters"][2]
	check(Household.demand([p], 0) == 100, "adult ration exact")
	var cash := total(s, "cash")
	var grain := total(s, "grain")
	var household_id := int(p["household_id"])
	for q in s["characters"]:
		if q["household_id"] == household_id:
			Life.die(s, q, 0)
	Life.close_extinct(s)
	Life.repair_heads(s)
	check(total(s, "cash") == cash and total(s, "grain") == grain, "extinction conservation")
	check(Economy.summary(s, "households", household_id)["land"] == 0, "extinct land transferred")
	check(Schema.validate(s), "extinction validity")
	var bad := s.duplicate(true)
	bad["clans"][0]["leader_id"] = 1
	check(not Schema.validate(bad), "dead leader rejected")
	print("Stability failures: ", failures)
	quit(0 if failures == 0 else 1)
