extends SceneTree
const Store = preload("res://core/world_store.gd")
const Economy = preload("res://core/economy.gd")
const Schema = preload("res://core/world_schema.gd")
const Clock = preload("res://core/simulation_clock.gd")
var failures := 0

func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		push_error(message)

func _initialize() -> void:
	var s := Store.read(Store.SCENARIO)
	if s.is_empty():
		quit(1)
		return
	check(s["schema_version"] == 18, "migration")
	check(s["assets"].size() == 7, "seven farmland assets")
	var public_account := Economy.account(s, "clans", 1)
	var family := Economy.account(s, "households", 1)
	check(public_account["cash"] == 350 and public_account["grain"] == 70000, "initial unified account")
	check(not Economy.transfer(s, public_account, family, "grain", 4000, "test"), "reject private transfer")
	var initial_grain := int(public_account["grain"])
	var clock = Clock.new()
	clock.month_started.connect(func(day): Economy.settle_month(s, day))
	clock.advance(s, 30)
	check(family["grain"] == 0 and public_account["grain"] < initial_grain, "unified monthly consumption")
	var after := int(public_account["grain"])
	Economy.settle_month(s, 30)
	check(public_account["grain"] == after and family["grain"] == 0, "no double settlement")
	clock.advance(s, 240)
	check(public_account["grain"] >= 0, "public stock nonnegative")
	for e in s["enterprises"]:
		check(e["last_harvest"] > 0, "proportional harvest includes every initial farm")
	check(Schema.validate(s), "post settlement validation")
	var path := "user://economy_test.json"
	check(Store.write(s, path) == OK, "save")
	check(Store.read(path) == s, "round trip")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	print("Economy failures: ", failures)
	quit(0 if failures == 0 else 1)
