extends RefCounted
const Legacy = preload("res://core/clan_legacy.gd")
const Archive = preload("res://core/person_archive.gd")
## Stored, disjoint population cohorts. Existing named people are never erased.
## No individual genealogy invented for children of anonymous couples.
const Health = preload("res://core/health.gd")
const Rules = preload("res://core/simulation_rules.gd")

static func upgrade(s: Dictionary) -> Dictionary:
	if s.is_empty():
		return {}
	s["population_groups"] = []
	s["next_population_group_id"] = 1
	s["anonymous_births"] = 0
	s["anonymous_deaths"] = 0
	s["anonymous_immigration"] = 0
	s["schema_version"] = 13
	return s

static func find(s: Dictionary, kind: String, id: int) -> Dictionary:
	if kind == "characters":
		return Archive.find(s, id)
	for item in s[kind]:
		if item["id"] == id:
			return item
	return {}

static func count_house(s: Dictionary, id: int) -> int:
	var count := 0
	for g in s.get("population_groups", []):
		if g["household_id"] == id:
			count += int(g["count"])
	return count

static func groups_by_house(s: Dictionary) -> Dictionary:
	var result: Dictionary = {}
	for g in s.get("population_groups", []):
		if not result.has(g["household_id"]):
			result[g["household_id"]] = []
		result[g["household_id"]].append(g)
	return result

static func sample(g: Dictionary, day: int) -> Dictionary:
	return {"birth_day": g["birth_day"], "death_day": -1, "sex": g["sex"], "health": g["health"], "nutrition": g["nutrition"], "occupation": "幼童" if Health.age(g, day) < 18 else "农户"}

static func demand(groups: Array, day: int) -> int:
	var n := 0
	for g in groups:
		n += int(g["count"]) * roundi(Health.food(sample(g, day), day) * 400.0)
	return n

static func labor(groups: Array, day: int) -> float:
	var n := 0.0
	for g in groups:
		n += int(g["count"]) * Health.labor(sample(g, day), day)
	return n

static func feed(groups: Array, ratio: float) -> void:
	for g in groups:
		var p := sample(g, 0)
		Health.feed(p, ratio)
		g["health"] = p["health"]
		g["nutrition"] = p["nutrition"]

static func add(s: Dictionary, household_id: int, birth_day: int, sex: String, count: int, father_id: int = -1, mother_id: int = -1, birth_status: String = "unknown", married: bool = false, health: int = 90, nutrition: int = 90, birth_legacy: Dictionary = {}) -> void:
	if count <= 0:
		return
	var snapshot := birth_legacy.duplicate(true) if Legacy.valid_levels(birth_legacy) else Legacy.empty_levels()
	for g in s["population_groups"]:
		if g["household_id"] == household_id and g["birth_day"] == birth_day and g["sex"] == sex and g["father_id"] == father_id and g["mother_id"] == mother_id and g["birth_status"] == birth_status and g["married"] == married and g["health"] == health and g["nutrition"] == nutrition and g.get("birth_legacy", Legacy.empty_levels()) == snapshot:
			g["count"] += count
			return
	var id := int(s["next_population_group_id"])
	s["next_population_group_id"] = id + 1
	s["population_groups"].append({"id": id, "household_id": household_id, "birth_day": birth_day, "sex": sex, "count": count, "father_id": father_id, "mother_id": mother_id, "birth_status": birth_status, "married": married, "health": health, "nutrition": nutrition, "birth_legacy": snapshot})

static func record_birth(s: Dictionary, household_id: int, day: int, sex: String, count: int, father_id: int = -1, mother_id: int = -1, birth_status: String = "unknown") -> void:
	add(s, household_id, day, sex, count, father_id, mother_id, birth_status, false, 90, 90, Legacy.household_levels(s, household_id))
	s["anonymous_births"] += count

static func last_births(s: Dictionary, result: Dictionary) -> void:
	for g in s.get("population_groups", []):
		if g["mother_id"] != -1:
			result[g["mother_id"]] = maxi(int(result.get(g["mother_id"], -1000000)), int(g["birth_day"]))
	for p in s["characters"]:
		if p.has("last_group_birth_day"):
			result[p["id"]] = maxi(int(result.get(p["id"], -1000000)), int(p["last_group_birth_day"]))

static func roll(id: int, day: int, salt: String) -> float:
	return float(("%d:%d:%s" % [id, day, salt]).sha256_text().substr(0, 8).hex_to_int() % 1000000) / 1000000.0

## Bounded deterministic stochastic rounding; expected count = n * p.
static func expected_count(n: int, probability: float, id: int, day: int, salt: String) -> int:
	var expected := float(n) * clampf(probability, 0.0, 1.0)
	var whole := floori(expected)
	return mini(n, whole + (1 if roll(id, day, salt) < expected - whole else 0))

static func prune(s: Dictionary) -> void:
	s["population_groups"] = s["population_groups"].filter(func(g): return g["count"] > 0)

## Cohort-only lifecycle. Marriage to external partners is still an explicit immigration placeholder,
## same as named marriage. Pair matching within a household uses aggregate counts, not spouse IDs.
## To avoid double counting, childbearing is only attributed to married female cohorts.
static func settle(s: Dictionary, day: int) -> void:
	var snapshot: Array = s["population_groups"].duplicate()
	snapshot.sort_custom(func(a, b): return a["id"] < b["id"])
	for g in snapshot:
		var age := Health.age(g, day)
		var risk := 1.0 if age >= 100 else Health.death_probability(sample(g, day), day)
		var deaths := expected_count(int(g["count"]), risk, int(g["id"]), day, "death")
		g["count"] -= deaths
		s["anonymous_deaths"] += deaths
	# Reconcile aggregate married men/women after deaths (one wife per anonymous man).
	var by_house := groups_by_house(s)
	for household_id in by_house:
		var groups: Array = by_house[household_id]
		var men := 0
		var women := 0
		for g in groups:
			if g["married"]:
				if g["sex"] == "男":
					men += int(g["count"])
				else:
					women += int(g["count"])
		var excess := absi(men - women)
		var sex := "男" if men > women else "女"
		for g in groups:
			if excess <= 0:
				break
			if not g["married"] or g["sex"] != sex:
				continue
			var amount := mini(excess, int(g["count"]))
			g["count"] -= amount
			excess -= amount
			add(s, int(household_id), int(g["birth_day"]), sex, amount, int(g["father_id"]), int(g["mother_id"]), str(g["birth_status"]), false, int(g["health"]), int(g["nutrition"]), g.get("birth_legacy", Legacy.empty_levels()))
	# Marriages are external immigration, with the same provisional 20–38 eligibility as named people.
	# Keep aggregate spouse pairing in the anonymous sector; no invented individual couples.
	for g in snapshot:
		if g["married"] or g["count"] <= 0 or g["health"] < 50:
			continue
		var age := Health.age(g, day)
		if age < 20 or age > 38:
			continue
		var amount := expected_count(int(g["count"]), float(Rules.get_value("marriage_monthly")), int(g["id"]), day, "marriage")
		if amount <= 0:
			continue
		g["count"] -= amount
		add(s, int(g["household_id"]), int(g["birth_day"]), str(g["sex"]), amount, int(g["father_id"]), int(g["mother_id"]), str(g["birth_status"]), true, int(g["health"]), int(g["nutrition"]), g.get("birth_legacy", Legacy.empty_levels()))
		var other := "女" if g["sex"] == "男" else "男"
		add(s, int(g["household_id"]), day - maxi(18, age - 2) * 360, other, amount, -1, -1, "married_in", true)
		s["anonymous_immigration"] += amount
	# Reduced monthly rate approximates 720-day birth spacing; no individual pregnancy clock.
	for g in snapshot:
		var age := Health.age(g, day)
		if g["sex"] != "女" or not g["married"] or age < 18 or age > 42 or g["count"] <= 0:
			continue
		var partner := {"health": g["health"]}
		var probability := Health.fertility(sample(g, day), partner, day) / 1.8
		var births := expected_count(int(g["count"]), probability, int(g["id"]), day, "birth")
		var male := expected_count(births, 0.5, int(g["id"]), day, "sex")
		record_birth(s, int(g["household_id"]), day, "男", male)
		record_birth(s, int(g["household_id"]), day, "女", births - male)
	prune(s)

static func validate(s: Dictionary) -> bool:
	if not s.get("population_groups") is Array:
		return false
	for key in ["next_population_group_id", "anonymous_births", "anonymous_deaths", "anonymous_immigration"]:
		if not s.get(key) is int or s[key] < 0:
			return false
	if s["next_population_group_id"] < 1:
		return false
	var ids: Dictionary = {}
	var married_balance: Dictionary = {}
	for g in s["population_groups"]:
		if not g is Dictionary:
			return false
		for key in ["id", "household_id", "birth_day", "count", "father_id", "mother_id", "health", "nutrition"]:
			if not g.get(key) is int:
				return false
		if g["id"] <= 0 or g["id"] >= s["next_population_group_id"] or ids.has(g["id"]) or g["count"] <= 0 or g["birth_day"] > s["day"]:
			return false
		ids[g["id"]] = true
		if g.get("sex") not in ["男", "女"] or g.get("birth_status") not in ["unknown", "wife", "concubine", "married_in"] or not g.get("married") is bool:
			return false
		if g["health"] < 0 or g["health"] > 100 or g["nutrition"] < 0 or g["nutrition"] > 100:
			return false
		var h := find(s, "households", int(g["household_id"]))
		if h.is_empty() or h.get("closed", false):
			return false
		for key in ["father_id", "mother_id"]:
			if g[key] == -1:
				continue
			var p := find(s, "characters", int(g[key]))
			if p.is_empty() or p["birth_day"] >= g["birth_day"] or p["sex"] != ("男" if key == "father_id" else "女"):
				return false
		if g["married"]:
			if Health.age(g, int(s["day"])) < 18:
				return false
			var id := int(g["household_id"])
			married_balance[id] = int(married_balance.get(id, 0)) + int(g["count"]) * (1 if g["sex"] == "男" else -1)
	for value in married_balance.values():
		if value != 0:
			return false
	return true
