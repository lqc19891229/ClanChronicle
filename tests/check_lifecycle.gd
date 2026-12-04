extends SceneTree
const Store = preload("res://core/world_store.gd")
const Life = preload("res://core/lifecycle.gd")
const Schema = preload("res://core/world_schema.gd")
const Clock = preload("res://core/simulation_clock.gd")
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
	check(s["schema_version"] == 19, "current schema migration")
	var clock = Clock.new()
	clock.month_started.connect(func(day): Life.settle(s, day))
	for year in range(100):
		clock.advance(s, 360)
		check(Schema.validate(s), "year %d" % year)
		if failures > 0:
			break
	check(s["branches"].size() == 3, "stable branches")
	var land := 0
	for a in s["assets"]:
		land += int(a["area"])
	check(land == 320, "land conservation")
	print("Lifecycle failures: ", failures)
	quit(0 if failures == 0 else 1)
