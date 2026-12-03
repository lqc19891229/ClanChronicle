extends RefCounted
const Health = preload("res://core/health.gd")

static func members(s: Dictionary, id: int) -> Array:
	return s["characters"].filter(func(p): return p["household_id"] == id and int(p.get("death_day", -1)) == -1)

static func group_members(s: Dictionary) -> Dictionary:
	var result: Dictionary = {}
	for p in s["characters"]:
		if int(p.get("death_day", -1)) != -1:
			continue
		var id := int(p["household_id"])
		if not result.has(id):
			result[id] = []
		result[id].append(p)
	return result

static func demand(people: Array, day: int) -> int:
	var amount := 0.0
	for p in people:
		amount += roundi(Health.food(p, day) * 400.0)
	return int(amount)

static func labor(people: Array, day: int) -> float:
	var amount := 0.0
	for p in people:
		amount += Health.labor(p, day)
	return amount
