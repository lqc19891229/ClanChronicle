extends RefCounted
const Archive = preload("res://core/person_archive.gd")
## Transient cohort index. Named characters remain the sole population authority.
## No stored duplicate population and no lost genealogy; anonymous groups are a later migration.
const Anonymous = preload("res://core/anonymous_population.gd")
const Health = preload("res://core/health.gd")

static func living_by_house(s: Dictionary) -> Dictionary:
	var result: Dictionary = {}
	for p in s["characters"]:
		if p["death_day"] != -1:
			continue
		var id := int(p["household_id"])
		if not result.has(id):
			result[id] = []
		result[id].append(p)
	return result

static func active(s: Dictionary) -> Array:
	return s["characters"].filter(func(p): return p["death_day"] == -1)

static func cohorts(people: Array, day: int) -> Array:
	var grouped: Dictionary = {}
	for p in people:
		if p.get("death_day", -1) != -1:
			continue
		# Exact ages and state, never approximate nutritional or labor differences.
		var key := "%d|%s|%d|%d|%s" % [Health.age(p, day), p["sex"], p["health"], p["nutrition"], p["occupation"]]
		if not grouped.has(key):
			grouped[key] = {"sample": p, "members": [], "count": 0}
		grouped[key]["members"].append(p)
		grouped[key]["count"] += 1
	return grouped.values()

static func cohort_demand(groups: Array, day: int) -> int:
	var total := 0
	for group in groups:
		total += int(group["count"]) * roundi(Health.food(group["sample"], day) * 400.0)
	return total

static func cohort_labor(groups: Array, day: int) -> float:
	var total := 0.0
	for group in groups:
		total += int(group["count"]) * Health.labor(group["sample"], day)
	return total

static func feed(groups: Array, ratio: float) -> void:
	for group in groups:
		var sample: Dictionary = group["sample"]
		Health.feed(sample, ratio)
		for p in group["members"]:
			p["health"] = sample["health"]
			p["nutrition"] = sample["nutrition"]

static func clan_summary(s: Dictionary, clan_id: int) -> Dictionary:
	var result := {"living": 0, "historical": 0, "core": 0, "talents": 0, "ordinary": 0, "anonymous": 0, "children": 0, "adults": 0, "elders": 0}
	var core_id := -1
	for clan in s["clans"]:
		if clan["id"] == clan_id:
			core_id = int(clan.get("core_household_id", -1))
			break
	for p in s["characters"]:
		if p["clan_id"] != clan_id:
			continue
		if p["death_day"] != -1:
			result["historical"] += 1
			continue
		result["living"] += 1
		if p["household_id"] == core_id:
			result["core"] += 1
		elif p.get("talent_discovered", false):
			result["talents"] += 1
		else:
			result["ordinary"] += 1
		var age := Health.age(p, int(s["day"]))
		var category := "children" if age < 18 else ("adults" if age < 60 else "elders")
		result[category] += 1
	for p in s.get("character_archive", []):
		if p["clan_id"] == clan_id:
			result["historical"] += 1
	for g in s.get("population_groups", []):
		var h := Anonymous.find(s, "households", int(g["household_id"]))
		var b := Anonymous.find(s, "branches", int(h.get("branch_id", -1)))
		if b.get("clan_id", -1) != clan_id:
			continue
		var n := int(g["count"])
		result["living"] += n
		result["anonymous"] += n
		result["ordinary"] += n
		var age := Health.age(g, int(s["day"]))
		var category := "children" if age < 18 else ("adults" if age < 60 else "elders")
		result[category] += n
	return result

static func migrate(s: Dictionary) -> Dictionary:
	if s.is_empty():
		return {}
	for p in s["characters"]:
		# Preserve all previously established adult abilities, including placeholders.
		p["potential_assessed"] = p["death_day"] != -1 or Health.age(p, int(s["day"])) >= 18
	s["schema_version"] = 12
	return s

static func validate(s: Dictionary) -> bool:
	for p in Archive.all(s):
		if not p.get("potential_assessed") is bool:
			return false
	return true
