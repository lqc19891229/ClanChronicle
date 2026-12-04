extends SceneTree
const Store = preload("res://core/world_store.gd")
const Schema = preload("res://core/world_schema.gd")
const Economy = preload("res://core/economy.gd")
const Life = preload("res://core/lifecycle.gd")
const Household = preload("res://core/household.gd")
const Clock = preload("res://core/simulation_clock.gd")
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
	check(s["schema_version"] == 18, "schema 18")
	var invalid_manager := s.duplicate(true)
	var manager_id := int(invalid_manager["enterprises"][0]["manager_id"])
	var manager := Life.lookup(invalid_manager, "characters", manager_id)
	check(Schema.valid_clan_managers(invalid_manager), "initial manager ownership")
	if not manager.is_empty():
		manager["clan_id"] = -999
		check(not Schema.valid_clan_managers(invalid_manager), "reject mismatched manager clan")
	var clock := Clock.new()
	var clock_state := {"day": 0}
	clock.month_started.connect(func(_day): clock.stop_requested = true)
	clock.advance(clock_state, 360)
	check(clock_state["day"] == 30, "failed monthly settlement stops clock")
	var p: Dictionary = s["characters"][2]
	check(Household.demand([p], 0) == 100, "adult ration exact")
	check(Household.demand([p,p,p,p], 0) == 4 * Household.demand([p], 0), "ration additive")
	var relief_state := s.duplicate(true)
	for a in relief_state["accounts"]:
		a["grain"] = 0
	Economy.account(relief_state, "clans", 1)["grain"] = 600
	relief_state["day"] = 30
	Economy.settle_month(relief_state, 30)
	check(Economy.account(relief_state, "clans", 1)["grain"] == 0, "relief uses available stock")
	var ration := 0
	for entry in relief_state["ledger"]:
		if entry["reason"] == "宗族统一口粮":
			ration -= int(entry["delta"])
	check(ration == 600, "ration consumed once")
	for a in relief_state["accounts"]:
		if a["owner_kind"] == "households":
			check(a["grain"] == 0, "no household stock")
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
