extends RefCounted
const FacilityRules = preload("res://core/facility_rules.gd")
const Archive = preload("res://core/person_archive.gd")
## Regional aggregate data and holding queries; never duplicates asset ownership.
static func find_record(records: Array, id: int) -> Dictionary:
	for item in records:
		if int(item["id"]) == id:
			return item
	return {}

static func within(s: Dictionary, region_id: int, ancestor_id: int) -> bool:
	var seen: Dictionary = {}
	while region_id != -1 and not seen.has(region_id):
		if region_id == ancestor_id:
			return true
		seen[region_id] = true
		var region := find_record(s["regions"], region_id)
		if region.is_empty():
			return false
		region_id = int(region["parent_id"])
	return false

static func township_for(s: Dictionary, region_id: int) -> int:
	var seen: Dictionary = {}
	while region_id != -1 and not seen.has(region_id):
		seen[region_id] = true
		var region := find_record(s["regions"], region_id)
		if region.is_empty():
			return -1
		if region["level"] == "xiang":
			return region_id
		region_id = int(region["parent_id"])
	return -1

static func assets_in(s: Dictionary, region_id: int) -> Array:
	var result: Array = []
	var places: Dictionary = {}
	for settlement in s["settlements"]:
		if within(s, int(settlement["region_id"]), region_id):
			places[settlement["id"]] = true
	for asset in s["assets"]:
		if places.has(asset["settlement_id"]):
			result.append(asset)
	return result

static func owner_clan(s: Dictionary, asset: Dictionary) -> int:
	var id := int(asset["owner_id"])
	match asset["owner_kind"]:
		"clans":
			return id
		"branches":
			return int(find_record(s["branches"], id).get("clan_id", -1))
		"households":
			var h := find_record(s["households"], id)
			return int(find_record(s["branches"], int(h.get("branch_id", -1))).get("clan_id", -1))
		"characters":
			return int(Archive.find(s, id).get("clan_id", -1))
	return -1

static func summary(s: Dictionary, region_id: int) -> Dictionary:
	var places: Dictionary = {}
	for settlement in s["settlements"]:
		if within(s, int(settlement["region_id"]), region_id):
			places[settlement["id"]] = true
	var households := 0
	for h in s["households"]:
		if places.has(h["settlement_id"]) and not h.get("closed", false):
			households += 1
	var population := 0
	for p in s["characters"]:
		if places.has(p["settlement_id"]) and p["death_day"] == -1:
			population += 1
	for g in s.get("population_groups", []):
		var h := find_record(s["households"], int(g["household_id"]))
		if places.has(h.get("settlement_id", -1)):
			population += int(g["count"])
	var local_population := 0
	var local_households := 0
	var capacity := 0
	var reserved := 0
	for project in s.get("land_projects", []):
		if places.has(project["settlement_id"]):
			reserved += int(project["area"])
	for h in s.get("local_households", []):
		if places.has(h["settlement_id"]):
			local_population += int(h["population"])
			local_households += 1
	for resource in s.get("land_resources", []):
		if places.has(resource["id"]):
			capacity += int(resource["capacity"])
	var land := 0
	var player_land := 0
	var by_clan: Dictionary = {}
	var holdings := assets_in(s, region_id)
	for a in holdings:
		land += int(a["area"])
		var clan_id := owner_clan(s, a)
		by_clan[clan_id] = int(by_clan.get(clan_id, 0)) + int(a["area"])
		if clan_id == s["player_clan_id"]:
			player_land += int(a["area"])
	return {"population": population + local_population, "households": households + local_households, "local_population": local_population, "local_households": local_households, "land_capacity": capacity, "undeveloped": maxi(0, capacity - land), "reserved": reserved, "available": maxi(0, capacity - land - reserved), "settlements": places.size(), "land": land, "player_land": player_land, "holdings": holdings.size(), "by_clan": by_clan}

## V7 migration discards only spatial grid metadata, not recorded assets or accounts.
## Legacy V6 and earlier generate administrative li directly, without creating tiles.
static func migrate(s: Dictionary) -> Dictionary:
	if s.is_empty():
		return {}
	s.erase("township_maps")
	s.erase("buildings") # V7 residential markers had no independent economic value.
	var next_region := 1
	for region in s["regions"]:
		next_region = maxi(next_region, int(region["id"]) + 1)
	for region in s["regions"].duplicate():
		if region["level"] != "xiang":
			continue
		var li_ids: Array = []
		for li in s["regions"]:
			if li["level"] == "li" and li["parent_id"] == region["id"]:
				li_ids.append(li["id"])
		if li_ids.is_empty():
			for label in ["西里", "中里", "东里"]:
				s["regions"].append({"id": next_region, "name": str(region["name"]) + label, "level": "li", "parent_id": region["id"], "legal_polity_id": region["legal_polity_id"], "controlling_polity_id": region["controlling_polity_id"]})
				li_ids.append(next_region)
				next_region += 1
		for settlement in s["settlements"]:
			if settlement["region_id"] == region["id"]:
				settlement["region_id"] = li_ids[floori(float(li_ids.size()) / 2.0)]
	for settlement in s["settlements"]:
		settlement.erase("township_id")
		settlement.erase("tile_index")
	for asset in s["assets"]:
		asset.erase("township_id")
		asset.erase("tile_indices")
		asset.erase("legacy_partial_area")
	for e in s["enterprises"]:
		e["facilities"] = []
	s["schema_version"] = 8
	return s

static func validate(s: Dictionary) -> bool:
	if s.has("township_maps") or s.has("buildings"):
		return false
	for settlement in s["settlements"]:
		if settlement.has("tile_index") or settlement.has("township_id"):
			return false
		if township_for(s, int(settlement["region_id"])) == -1:
			return false
	for a in s["assets"]:
		for key in ["tile_indices", "township_id", "legacy_partial_area"]:
			if a.has(key):
				return false
	for e in s["enterprises"]:
		if not e.get("facilities") is Array:
			return false
		if s.get("schema_version", 0) < 17 and not e["facilities"].is_empty():
			return false
		if s.get("schema_version", 0) >= 17 and not FacilityRules.valid(e):
			return false
	return true
