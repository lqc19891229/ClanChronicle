extends SceneTree
const Store = preload("res://core/world_store.gd")
const Economy = preload("res://core/economy.gd")
const Life = preload("res://core/lifecycle.gd")
const Health = preload("res://core/health.gd")
const Clock = preload("res://core/simulation_clock.gd")
const Schema = preload("res://core/world_schema.gd")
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
	var p: Dictionary = s["characters"][0].duplicate()
	for i in range(6):
		Health.feed(p, 0.0)
	check(p["health"] < 90 and p["nutrition"] == 0, "hunger affects health")
	var starving := Health.death_probability(p, 0)
	p["health"] = 100
	check(starving > Health.death_probability(p, 0), "health affects mortality")
	var clock = Clock.new()
	clock.month_started.connect(func(day):
		Economy.settle_month(s, day)
		Life.settle(s, day))
	for year in range(100):
		clock.advance(s, 360)
		check(Schema.validate(s), "year %d validation" % year)
		if failures > 0:
			break
	var land := 0
	for a in s["assets"]:
		land += int(a["area"])
	check(land == 320, "land conservation")
	check(s["branches"].size() == 3, "branch stability")
	for a in s["accounts"]:
		check(a["grain"] >= 0 and a["cash"] >= 0, "nonnegative resources")
	print("Population economy failures: ", failures)
	quit(0 if failures == 0 else 1)
