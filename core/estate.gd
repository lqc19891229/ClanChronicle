extends RefCounted
## First-pass estate projection: one owner and settlement per estate.
## No duplicate ownership, balances, population or harvest settlement.
const Regions = preload("res://core/region_economy.gd")
const Household = preload("res://core/household.gd")
const Anonymous = preload("res://core/anonymous_population.gd")
const Land = preload("res://core/land_market.gd")
const Economy = preload("res://core/economy.gd")

static func key_for(asset: Dictionary) -> String:
	return "%s:%d:%d" % [asset["owner_kind"], asset["owner_id"], asset["settlement_id"]]

static func player_estates(s: Dictionary) -> Array:
	var clan_id := int(s.get("player_clan_id", -1))
	var branches: Dictionary = {}
	var households: Dictionary = {}
	for b in s["branches"]:
		if b["clan_id"] == clan_id:
			branches[b["id"]] = true
	for h in s["households"]:
		if branches.has(h["branch_id"]):
			households[h["id"]] = h
	var grouped: Dictionary = {}
	var enterprises: Dictionary = {}
	for e in s["enterprises"]:
		enterprises[e["asset_id"]] = e
	for asset in s["assets"]:
		var kind := str(asset["owner_kind"])
		var owner_id := int(asset["owner_id"])
		var public_land: bool = kind == "clans" and owner_id == clan_id
		if not public_land and (s.get("schema_version", 0) >= 18 or not (kind == "households" and households.has(owner_id))):
			continue
		var key := key_for(asset)
		if not grouped.has(key):
			var owner := Regions.find_record(s[kind], owner_id)
			var location := Regions.find_record(s["settlements"], int(asset["settlement_id"]))
			grouped[key] = {"key": key, "name": "%s · %s" % [owner.get("name", "未知"), location.get("name", "未知")],
				"owner_kind": kind, "owner_id": owner_id, "settlement_id": asset["settlement_id"],
				"public": public_land, "area": 0, "last_harvest": 0, "assets": [], "enterprises": []}
		var view: Dictionary = grouped[key]
		view["area"] += int(asset["area"])
		view["assets"].append(asset.duplicate(true))
		var e: Dictionary = enterprises.get(asset["id"], {})
		if not e.is_empty():
			view["enterprises"].append(e.duplicate(true))
			view["last_harvest"] += int(e["last_harvest"])
	var result: Array = grouped.values()
	result.sort_custom(func(a, b):
		if a["public"] != b["public"]:
			return a["public"]
		return a["key"] < b["key"])
	return result

static func find_estate(s: Dictionary, key: String) -> Dictionary:
	for estate in player_estates(s):
		if estate["key"] == key:
			return estate
	return {}

## Resident population and shared local labor potential, never assigned workers.
static func residents(s: Dictionary, estate: Dictionary) -> Dictionary:
	var homes: Dictionary = {}
	var branches: Dictionary = {}
	for b in s["branches"]:
		if b["clan_id"] == s["player_clan_id"]:
			branches[b["id"]] = true
	for h in s["households"]:
		if h.get("closed", false) or h["settlement_id"] != estate["settlement_id"]:
			continue
		if (estate["public"] and branches.has(h["branch_id"])) or (not estate["public"] and h["id"] == estate["owner_id"]):
			homes[h["id"]] = true
	var people: Array = []
	var groups: Array = []
	var count := 0
	for p in s["characters"]:
		if p["death_day"] == -1 and homes.has(p["household_id"]):
			people.append(p)
			count += 1
	for g in s.get("population_groups", []):
		if homes.has(g["household_id"]):
			groups.append(g)
			count += int(g["count"])
	var labor := Land.labor(s, int(s["player_clan_id"]), int(estate["settlement_id"])) if estate["public"] else Household.labor(people, int(s["day"])) + Anonymous.labor(groups, int(s["day"]))
	return {"population": count, "labor": labor}

static func can_manage(s: Dictionary, person: Dictionary) -> bool:
	return not person.is_empty() and person.get("clan_id", -1) == s["player_clan_id"] and person.get("death_day", 0) == -1 and int(s["day"]) - int(person.get("birth_day", 0)) >= 18 * 360

## Public estate appointment writes the existing enterprise manager slots.
## Household land is visible but cannot be reassigned by the clan player.
static func appoint(s: Dictionary, key: String, person_id: int) -> bool:
	var estate := find_estate(s, key)
	if estate.is_empty() or not estate["public"] or estate["enterprises"].is_empty():
		return false
	var p := Regions.find_record(s["characters"], person_id)
	if not can_manage(s, p):
		return false
	var ids: Dictionary = {}
	for e in estate["enterprises"]:
		ids[e["id"]] = true
	for e in s["enterprises"]:
		if ids.has(e["id"]):
			e["manager_id"] = person_id
	s["chronicle"].append({"day": s["day"], "text": "%s任命%s管理所属田庄" % [estate["name"], p["name"]]})
	return true

static func owner_balance(s: Dictionary, estate: Dictionary) -> Dictionary:
	return Economy.summary(s, str(estate["owner_kind"]), int(estate["owner_id"]))
