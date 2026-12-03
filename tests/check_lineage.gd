extends SceneTree
const Store = preload("res://core/world_store.gd")
const Schema = preload("res://core/world_schema.gd")
const Life = preload("res://core/lifecycle.gd")
const Lineage = preload("res://core/lineage.gd")
const Economy = preload("res://core/economy.gd")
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
	var clan: Dictionary = s["clans"][0]
	check(clan["lineage_holder_id"] == 1, "initial holder")
	check(clan["core_household_id"] == 1, "initial core")
	var public_before := Economy.summary(s, "clans", 1)
	var father := Lineage.person(s, 1)
	var older := Lineage.person(s, 5)
	var younger := Lineage.person(s, 3)
	older["birth_status"] = "concubine"
	younger["birth_status"] = "wife"
	Life.die(s, father, 0)
	Life.repair_heads(s)
	check(clan["lineage_holder_id"] == 3, "wife son precedes older concubine son")
	check(clan["leader_id"] == 3, "adult successor")
	check(Economy.summary(s, "clans", 1) == public_before, "public estate unchanged")
	check(Schema.validate(s), "valid after succession")
	var bad := s.duplicate(true)
	bad["clans"][0]["lineage_holder_id"] = 1
	check(not Schema.validate(bad), "dead holder rejected")
	var regency := Store.read(Store.SCENARIO)
	Life.die(regency, Lineage.person(regency, 5), 0)
	Life.die(regency, Lineage.person(regency, 1), 0)
	Life.repair_heads(regency)
	var rc: Dictionary = regency["clans"][0]
	check(rc["lineage_holder_id"] == 7, "senior line grandson precedes younger son")
	check(rc["regent_id"] != -1 and rc["leader_id"] == rc["regent_id"], "minor regency")
	check(Schema.validate(regency), "valid regency")
	var before := s["characters"].size()
	s["day"] = 360
	Lineage.evaluate_talents(s, 360)
	Lineage.evaluate_talents(s, 360)
	check(s["characters"].size() == before, "discovery no population creation")
	check(s["last_talent_year"] == 1, "year guard")
	print("Lineage failures: ", failures)
	quit(0 if failures == 0 else 1)
