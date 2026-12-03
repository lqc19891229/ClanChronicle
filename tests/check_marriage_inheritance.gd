extends SceneTree
const Store = preload("res://core/world_store.gd")
const Schema = preload("res://core/world_schema.gd")
const Life = preload("res://core/lifecycle.gd")
const Marriage = preload("res://core/marriage.gd")
const Economy = preload("res://core/economy.gd")
const Inheritance = preload("res://core/inheritance.gd")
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
	check(s["schema_version"] == 11, "migration")
	var p := Life.lookup(s, "characters", 1)
	check(Marriage.has_wife(s, 1), "legacy wife")
	Life.marry(s, p, 0, "concubine")
	Life.marry(s, p, 0, "concubine")
	var count: int = s["characters"].size()
	Life.marry(s, p, 0, "concubine")
	check(s["characters"].size() == count, "concubine cap")
	check(Marriage.active_for(s, 1).size() == 3, "three relations")
	check(Schema.validate(s), "marriage validity")
	var bad := s.duplicate(true)
	bad["marriages"].append(bad["marriages"][0].duplicate(true))
	check(not Schema.validate(bad), "duplicate marriage rejected")
	var pub := Economy.summary(s, "clans", 1)
	var source := Economy.account(s, "characters", 1)
	source["cash"] = 101
	var h1 := Economy.account(s, "households", 1)
	var h2 := Economy.account(s, "households", 2)
	var c1 := int(h1["cash"])
	var c2 := int(h2["cash"])
	Life.die(s, p, 0)
	Life.repair_heads(s)
	check(h1["cash"] - c1 == 50 and h2["cash"] - c2 == 51, "sons share including remainder")
	check(source["cash"] == 0, "estate exhausted")
	check(Marriage.active_for(s, 1).is_empty(), "death terminates all marriages")
	check(Economy.summary(s, "clans", 1) == pub, "public estate unchanged")
	check(Schema.validate(s), "death validity")
	print("Marriage and inheritance failures: ", failures)
	quit(0 if failures == 0 else 1)
