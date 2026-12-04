extends Node
## Compatibility facade for the UI. Canonical data lives in world_state.
signal changed
signal day_ended(day: int)
signal month_started(day: int)
signal year_started(day: int)

const Estate = preload("res://core/estate.gd")
const Facilities = preload("res://core/facility_construction.gd")
const Land = preload("res://core/land_market.gd")
const Anonymous = preload("res://core/anonymous_population.gd")
const Marriage = preload("res://core/marriage.gd")
const Lineage = preload("res://core/lineage.gd")
const Life = preload("res://core/lifecycle.gd")
const Economy = preload("res://core/economy.gd")
const Clock = preload("res://core/simulation_clock.gd")
const Registry = preload("res://core/entity_registry.gd")
const Store = preload("res://core/world_store.gd")
const Schema = preload("res://core/world_schema.gd")
var world_state: Dictionary = {}
var registry = Registry.new()
var clock = Clock.new()
var advancing := false
# Legacy UI projection; property fields are derived from canonical accounts.
var state: Dictionary:
	get:
		if world_state.is_empty():
			return {}
		var clan := with_property(entity("clans", int(world_state["player_clan_id"])), "clans")
		var id := int(clan["id"])
		return {"day": world_state["day"], "clan": clan,
			"branches": world_state["branches"].filter(func(b): return int(b["clan_id"]) == id),
			"households": world_state["households"].filter(func(h): return int(entity("branches", int(h["branch_id"])).get("clan_id", -1)) == id).map(func(h): return with_property(h, "households")),
			"characters": world_state["characters"].filter(func(p): return int(p["clan_id"]) == id),
			"ancestors": world_state["ancestors"]}

func with_property(property_owner: Dictionary, kind: String) -> Dictionary:
	var view := property_owner.duplicate()
	view.merge(Economy.summary(world_state, kind, int(property_owner["id"])), true)
	return view

func grant_grain(household_id: int, amount: int) -> bool:
	if world_state.get("schema_version", 0) >= 18:
		return false # Monthly clan ration settlement replaces household transfers.
	if advancing or world_state.is_empty():
		return false
	var h := entity("households", household_id)
	var clan_id := int(world_state["player_clan_id"])
	if h.is_empty() or h.get("closed", false) or int(entity("branches", int(h["branch_id"])).get("clan_id", -1)) != clan_id:
		return false
	var success := Economy.transfer(world_state, Economy.account(world_state, "clans", clan_id), Economy.account(world_state, "households", household_id), "grain", amount * Economy.GRAIN_SCALE, "宗族救济")
	if success:
		world_state["chronicle"].append({"day": world_state["day"], "text": "%s获得宗族救济%d石" % [h["name"], amount]})
		changed.emit()
	return success

func arrange_marriage(person_id: int, kind: String) -> bool:
	if advancing or world_state.is_empty() or kind not in ["wife", "concubine"]:
		return false
	var candidate := world_state.duplicate(true)
	var p := Lineage.person(candidate, person_id)
	if not Lineage.living(p) or p["clan_id"] != candidate["player_clan_id"] or not Lineage.is_core(candidate, p) or age_of(p) < 18 or p["health"] < 50:
		return false
	var account := Economy.account(candidate, "clans", int(p["clan_id"])) if candidate.get("schema_version", 0) >= 18 else Economy.account(candidate, "households", int(p["household_id"]))
	# Placeholder marriage costs, consumed as ceremony expenditure until market exists.
	var cost := 20 if kind == "wife" else 40
	if account["cash"] < cost:
		return false
	var before: int = candidate["marriages"].size()
	Life.marry(candidate, p, int(candidate["day"]), kind)
	if candidate["marriages"].size() == before:
		return false
	Economy.record(candidate, account, "cash", -cost, "婚姻费用", int(candidate["day"]))
	return replace_world(candidate)

func arrange_adoption(child_id: int) -> bool:
	if advancing or world_state.is_empty():
		return false
	var candidate := world_state.duplicate(true)
	var clan := Life.lookup(candidate, "clans", int(candidate["player_clan_id"]))
	var father := Lineage.person(candidate, int(clan["lineage_holder_id"]))
	var child := Lineage.person(candidate, child_id)
	if not Lineage.adopt(candidate, father, child):
		return false
	return replace_world(candidate)

func arrange_group_adoption(group_id: int) -> bool:
	if advancing or world_state.is_empty():
		return false
	var candidate := world_state.duplicate(true)
	var clan := Life.lookup(candidate, "clans", int(candidate["player_clan_id"]))
	var father := Lineage.person(candidate, int(clan["lineage_holder_id"]))
	var g := Anonymous.find(candidate, "population_groups", group_id)
	if g.is_empty() or g["sex"] != "男" or g["married"] or g["birth_status"] == "married_in":
		return false
	var child := Life.materialize(candidate, g, int(candidate["day"]))
	if not Lineage.can_adopt(candidate, father, child):
		return false
	if not Lineage.adopt(candidate, father, child):
		return false
	Anonymous.prune(candidate)
	return replace_world(candidate)

func arrange_partition(person_id: int) -> bool:
	if advancing or world_state.is_empty():
		return false
	var candidate := world_state.duplicate(true)
	var p := Lineage.person(candidate, person_id)
	if not Lineage.living(p) or p["clan_id"] != candidate["player_clan_id"] or not Lineage.is_core(candidate, p):
		return false
	if not Life.split(candidate, p):
		return false
	Life.repair_heads(candidate)
	return replace_world(candidate)

func buy_land(asset_id: int, amount: int) -> bool:
	if advancing or world_state.is_empty():
		return false
	var candidate := world_state.duplicate(true)
	if not Land.buy(candidate, asset_id, amount, "clans", int(candidate["player_clan_id"])):
		return false
	return replace_world(candidate)

func offer_land(asset_id: int, amount: int) -> bool:
	if advancing or world_state.is_empty():
		return false
	var candidate := world_state.duplicate(true)
	if not Land.offer(candidate, asset_id, amount, "clans", int(candidate["player_clan_id"])):
		return false
	return replace_world(candidate)

func cancel_land_offer(asset_id: int) -> bool:
	if advancing or world_state.is_empty():
		return false
	var candidate := world_state.duplicate(true)
	if not Land.cancel_offer(candidate, asset_id, "clans", int(candidate["player_clan_id"])):
		return false
	return replace_world(candidate)

func start_reclamation(settlement_id: int, area: int) -> bool:
	if advancing or world_state.is_empty():
		return false
	var candidate := world_state.duplicate(true)
	if not Land.start_project(candidate, int(candidate["player_clan_id"]), settlement_id, area):
		return false
	return replace_world(candidate)

func build_facility(enterprise_id: int, kind: String) -> bool:
	if advancing or world_state.is_empty():
		return false
	var candidate := world_state.duplicate(true)
	if not Facilities.start(candidate, int(candidate["player_clan_id"]), enterprise_id, kind):
		return false
	return replace_world(candidate)

func cancel_facility(enterprise_id: int) -> bool:
	if advancing or world_state.is_empty():
		return false
	var candidate := world_state.duplicate(true)
	if not Facilities.cancel(candidate, int(candidate["player_clan_id"]), enterprise_id):
		return false
	return replace_world(candidate)

func appoint_estate_manager(key: String, person_id: int) -> bool:
	if advancing or world_state.is_empty():
		return false
	var candidate := world_state.duplicate(true)
	if not Estate.appoint(candidate, key, person_id):
		return false
	return replace_world(candidate)

func _ready() -> void:
	clock.day_ended.connect(func(day): day_ended.emit(day))
	clock.month_started.connect(func(day):
		Economy.settle_month(world_state, day)
		Life.settle(world_state, day)
		Land.settle(world_state, day)
		Facilities.settle(world_state, day)
		registry.rebuild(world_state)
		month_started.emit(day)
	)
	clock.year_started.connect(func(day): year_started.emit(day))
	new_game()

func replace_world(candidate: Dictionary) -> bool:
	if advancing or candidate.is_empty() or not Schema.validate(candidate):
		return false
	var next_registry = Registry.new()
	if not next_registry.rebuild(candidate):
		return false
	world_state = candidate
	registry = next_registry
	changed.emit()
	return true

func new_game() -> void:
	var candidate := Store.read(Store.SCENARIO)
	if not candidate.is_empty():
		Land.seed_new_game(candidate)
	if not replace_world(candidate):
		push_error("Initial scenario is invalid")

func advance_days(days: int) -> void:
	if advancing or days <= 0 or world_state.is_empty():
		return
	advancing = true
	clock.advance(world_state, days)
	advancing = false
	changed.emit()

func date_text() -> String:
	return Clock.date_text(int(world_state.get("day", 0)))

func age_of(person: Dictionary) -> int:
	return Clock.age(int(person.get("death_day", -1)) if not Life.alive(person) else int(world_state.get("day", 0)), int(person.get("birth_day", 0)))

func entity(kind: String, id: int) -> Dictionary:
	return registry.find(kind, id)

func person_by_id(id: int) -> Dictionary:
	return entity("characters", id)

func person_name(id: int) -> String:
	return str(person_by_id(id).get("name", "空缺"))

func branch_name(id: int) -> String:
	return str(entity("branches", id).get("name", "未归属"))

func save_game() -> Error:
	if advancing:
		return ERR_BUSY
	return Store.write(world_state)

func load_game() -> Error:
	if advancing:
		return ERR_BUSY
	if not FileAccess.file_exists(Store.SAVE_PATH):
		return ERR_FILE_NOT_FOUND
	return OK if replace_world(Store.read(Store.SAVE_PATH)) else ERR_FILE_CORRUPT
