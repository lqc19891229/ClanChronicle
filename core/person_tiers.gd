extends RefCounted
const Archive = preload("res://core/person_archive.gd")
## Derived tiers: no duplicated identity or population.
static func mark(ids: Dictionary, id: int) -> void:
	if id > 0:
		ids[id] = true

static func build(s: Dictionary) -> Dictionary:
	var core: Dictionary = {}
	var important: Dictionary = {}
	var homes: Dictionary = {}
	var holders: Dictionary = {}
	var by_id: Dictionary = {}
	for p in s["characters"]:
		by_id[p["id"]] = p
	for clan in s["clans"]:
		var id := int(clan.get("lineage_holder_id", -1))
		mark(holders, id)
		mark(core, id)
		mark(core, int(clan["leader_id"]))
		mark(core, int(clan.get("regent_id", -1)))
		mark(homes, int(clan.get("core_household_id", -1)))
		var holder: Dictionary = by_id.get(id, {})
		for key in ["father_id", "mother_id", "adoptive_father_id"]:
			mark(core, int(holder.get(key, -1)))
	for p in s["characters"]:
		if homes.has(p["household_id"]) or holders.has(p["father_id"]) or holders.has(p["mother_id"]) or holders.has(p.get("adoptive_father_id", -1)):
			mark(core, int(p["id"]))
	for relation in s.get("marriages", []):
		if relation["end_day"] == -1 and (holders.has(relation["husband_id"]) or holders.has(relation["wife_id"])):
			mark(core, int(relation["husband_id"]))
			mark(core, int(relation["wife_id"]))
	for h in s["households"]:
		mark(important, int(h["head_id"]))
	for b in s["branches"]:
		mark(important, int(b["head_id"]))
	for e in s["enterprises"]:
		mark(important, int(e["manager_id"]))
	for a in s["accounts"]:
		if a["owner_kind"] == "characters" and (a["cash"] > 0 or a["grain"] > 0):
			mark(important, int(a["owner_id"]))
	for a in s["assets"]:
		if a["owner_kind"] == "characters":
			mark(important, int(a["owner_id"]))
	var result: Dictionary = {}
	for p in s["characters"]:
		var id := int(p["id"])
		if p["death_day"] != -1:
			result[id] = "H"
		elif core.has(id):
			result[id] = "S"
		elif important.has(id) or p.get("talent_discovered", false) or p.get("adoptive_father_id", -1) != -1:
			result[id] = "A"
		else:
			result[id] = "B"
	for p in s.get("character_archive", []):
		result[p["id"]] = "H"
	return result

static func counts(s: Dictionary, clan_id: int, tiers: Dictionary) -> Dictionary:
	var result := {"S": 0, "A": 0, "B": 0, "C": 0, "H": 0}
	for p in Archive.all(s):
		if p["clan_id"] == clan_id:
			result[tiers[p["id"]]] += 1
	var branches: Dictionary = {}
	var houses: Dictionary = {}
	for b in s["branches"]:
		branches[b["id"]] = b["clan_id"]
	for h in s["households"]:
		houses[h["id"]] = branches.get(h["branch_id"], -1)
	for g in s.get("population_groups", []):
		if houses.get(g["household_id"], -1) == clan_id:
			result["C"] += int(g["count"])
	return result

## Reserved for optional future events, NOT the monthly demographic process.
static func behavior_due(tier: String, day: int) -> bool:
	return day > 0 and day % 30 == 0 and (tier in ["S", "A"] or (tier == "B" and day % 90 == 0))

## Historical view includes any pending death batch.
static func archive(s: Dictionary, clan_id: int) -> Array:
	var result: Array = []
	for p in Archive.all(s):
		if p["clan_id"] == clan_id and p["death_day"] != -1:
			result.append(p)
	result.sort_custom(func(a, b): return a["death_day"] > b["death_day"] if a["death_day"] != b["death_day"] else a["id"] < b["id"])
	return result
