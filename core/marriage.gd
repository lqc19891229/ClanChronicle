extends RefCounted
const Archive = preload("res://core/person_archive.gd")
## Authoritative relationship history. spouse_id remains a reciprocal wife-only compatibility cache.
const Lineage = preload("res://core/lineage.gd")
const Health = preload("res://core/health.gd")

static func active_for(s: Dictionary, id: int) -> Array:
	var result: Array = []
	for relation in s.get("marriages", []):
		if relation["end_day"] == -1 and id in [relation["husband_id"], relation["wife_id"]]:
			result.append(relation)
	return result

static func partners(s: Dictionary, id: int) -> Array:
	var result: Array = []
	for relation in active_for(s, id):
		result.append(relation["wife_id"] if relation["husband_id"] == id else relation["husband_id"])
	return result

static func female_relation(s: Dictionary, id: int) -> Dictionary:
	for relation in active_for(s, id):
		if relation["wife_id"] == id:
			return relation
	return {}

static func has_wife(s: Dictionary, id: int) -> bool:
	for relation in active_for(s, id):
		if relation["husband_id"] == id and relation["kind"] == "wife":
			return true
	return false

static func can_add(s: Dictionary, man: Dictionary, kind: String) -> bool:
	if not Lineage.living(man) or man["sex"] != "男" or Health.age(man, int(s["day"])) < 18 or kind not in ["wife", "concubine"]:
		return false
	if kind == "wife":
		return not has_wife(s, int(man["id"]))
	# Prototype limit: at most two concubines, and an existing wife is required.
	var count := 0
	for relation in active_for(s, int(man["id"])):
		if relation["kind"] == "concubine":
			count += 1
	return has_wife(s, int(man["id"])) and count < 2

static func append_relation(s: Dictionary, man: Dictionary, woman: Dictionary, kind: String, start_day: int) -> void:
	var id := 1
	for relation in s["marriages"]:
		id = maxi(id, int(relation["id"]) + 1)
	s["marriages"].append({"id": id, "husband_id": man["id"], "wife_id": woman["id"], "kind": kind, "start_day": start_day, "end_day": -1, "end_reason": ""})
	if kind == "wife":
		man["spouse_id"] = woman["id"]
		woman["spouse_id"] = man["id"]

static func end_for(s: Dictionary, p: Dictionary, day: int) -> void:
	for relation in active_for(s, int(p["id"])):
		relation["end_day"] = day
		relation["end_reason"] = "death"
		if relation["kind"] == "wife":
			var other := Lineage.person(s, int(relation["wife_id"] if relation["husband_id"] == p["id"] else relation["husband_id"]))
			if not other.is_empty():
				other["spouse_id"] = -1
	p["spouse_id"] = -1

static func migrate(s: Dictionary) -> Dictionary:
	if s.is_empty():
		return {}
	s["marriages"] = []
	for p in s["characters"]:
		if p["sex"] != "男" or p["spouse_id"] == -1:
			continue
		var spouse := Lineage.person(s, int(p["spouse_id"]))
		if spouse.is_empty() or spouse["sex"] != "女" or spouse["household_id"] != p["household_id"]:
			return {}
		# Unknown original wedding date; do not reconstruct lost history.
		append_relation(s, p, spouse, "wife", -1)
	s["schema_version"] = 10
	return s

static func validate(s: Dictionary) -> bool:
	if not s.get("marriages") is Array:
		return false
	var ids: Dictionary = {}
	var women: Dictionary = {}
	var wives: Dictionary = {}
	var concubines: Dictionary = {}
	var cache: Dictionary = {}
	for relation in s["marriages"]:
		if not relation is Dictionary:
			return false
		for key in ["id", "husband_id", "wife_id", "start_day", "end_day"]:
			if not relation.get(key) is int:
				return false
		if relation["id"] <= 0 or ids.has(relation["id"]) or relation["kind"] not in ["wife", "concubine"]:
			return false
		ids[relation["id"]] = true
		var man := Lineage.person(s, int(relation["husband_id"]))
		var woman := Lineage.person(s, int(relation["wife_id"]))
		if man.is_empty() or woman.is_empty() or man["sex"] != "男" or woman["sex"] != "女":
			return false
		var start := int(relation["start_day"])
		var end := int(relation["end_day"])
		if start < -1 or start > s["day"] or end < -1 or end > s["day"] or (end != -1 and end < start):
			return false
		if end != -1:
			if relation.get("end_reason") != "death" or not (man["death_day"] == end or woman["death_day"] == end):
				return false
			continue
		if relation.get("end_reason") != "" or not Lineage.living(man) or not Lineage.living(woman) or man["household_id"] != woman["household_id"] or women.has(woman["id"]):
			return false
		women[woman["id"]] = true
		if relation["kind"] == "wife":
			if wives.has(man["id"]):
				return false
			wives[man["id"]] = true
			cache[man["id"]] = woman["id"]
			cache[woman["id"]] = man["id"]
		else:
			concubines[man["id"]] = int(concubines.get(man["id"], 0)) + 1
			if concubines[man["id"]] > 2:
				return false
	for p in Archive.all(s):
		if p["spouse_id"] != cache.get(p["id"], -1):
			return false
	return true
