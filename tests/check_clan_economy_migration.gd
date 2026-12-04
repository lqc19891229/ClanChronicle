extends SceneTree
const Store = preload("res://core/world_store.gd")
const Schema = preload("res://core/world_schema.gd")
const Migration = preload("res://core/clan_economy_migration.gd")
const Economy = preload("res://core/economy.gd")
const Land = preload("res://core/land_market.gd")
const Estate = preload("res://core/estate.gd")
var failures := 0
func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		push_error(label)
func _initialize() -> void:
	var s := Schema.migrate_v17(JSON.parse_string(FileAccess.get_file_as_string(Store.SCENARIO)))
	if s.is_empty():
		quit(1)
		return
	Land.seed_new_game(s)
	var before := s.duplicate(true)
	var expected := {"cash": 0, "grain": 0}
	for a in s["accounts"]:
		if a["owner_kind"] in ["clans", "branches", "households", "characters"]:
			for resource in expected:
				expected[resource] += int(a[resource])
	var next := Migration.prepare(s)
	check(not next.is_empty(), "migration candidate")
	if next.is_empty():
		quit(1)
		return
	check(s == before, "source untouched")
	check(Migration.totals(next) == Migration.totals(before), "resource conservation")
	check(next["characters"] == before["characters"] and next["households"] == before["households"], "population and kinship unchanged")
	check(next["enterprises"] == before["enterprises"], "enterprise ids, facilities and production history retained")
	check(next["land_resources"] == before["land_resources"], "land capacity retained")
	check(next["accounts"].size() == before["accounts"].size(), "historical account ids retained")
	var public_account := Economy.account(next, "clans", 1)
	check(public_account["cash"] == expected["cash"] and public_account["grain"] == expected["grain"], "clan cash and grain pooled")
	for a in before["accounts"]:
		if a["owner_kind"] in ["local_households", "polities"]:
			check(Economy.account(next, a["owner_kind"], a["owner_id"]) == a, "external owner unchanged")
	for a in next["accounts"]:
		if a["owner_kind"] in ["branches", "households", "characters"]:
			check(a["cash"] == 0 and a["grain"] == 0, "legacy balance cleared")
	for a in next["assets"]:
		check(a["owner_kind"] in ["clans", "local_households", "polities"], "operational property consolidated")
	check(Schema.validate_v17(next), "candidate still structurally valid")
	var activated := Schema.migrate(s)
	check(Schema.validate(activated), "schema 19 migration")
	check(Migration.totals(activated) == Migration.totals(before), "activated migration conserved")
	check(Schema.migrate(activated) == activated, "schema migration idempotent")
	var groups := Estate.player_estates(next)
	check(groups.size() == 1 and groups[0]["area"] == 320, "single starting clan estate")
	var again := Migration.prepare(next)
	check(Migration.totals(again) == Migration.totals(next), "repeat resource conservation")
	var bad := s.duplicate(true)
	bad["branches"][0]["clan_id"] = -123
	check(Migration.prepare(bad).is_empty(), "unknown membership refused")
	print("Clan economy migration failures: ", failures)
	quit(0 if failures == 0 else 1)
