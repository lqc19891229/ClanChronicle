extends RefCounted
const Abilities = preload("res://core/person_abilities.gd")
const Legacy = preload("res://core/clan_legacy.gd")
const Archive = preload("res://core/person_archive.gd")
## Ritual succession is independent of adult executive office and private property.
const Health = preload("res://core/health.gd")

static func person(s: Dictionary, id: int) -> Dictionary:
	return Archive.find(s, id)

static func living(p: Dictionary) -> bool:
	return not p.is_empty() and p.get("death_day", -1) == -1

static func eligible(p: Dictionary, clan_id: int) -> bool:
	return not p.is_empty() and p["clan_id"] == clan_id and p["sex"] == "男" and p.get("birth_status", "unknown") != "married_in"

static func ritual_parent(p: Dictionary) -> int:
	return int(p.get("adoptive_father_id", -1)) if int(p.get("adoptive_father_id", -1)) != -1 else int(p["father_id"])

static func can_adopt(s: Dictionary, father: Dictionary, child: Dictionary) -> bool:
	if not living(father) or not living(child) or not eligible(child, int(father["clan_id"])) or father["id"] == child["id"]:
		return false
	if father["sex"] != "男" or Health.age(father, int(s["day"])) < 30 or Health.age(child, int(s["day"])) >= 18 or father["birth_day"] >= child["birth_day"]:
		return false
	if child.get("adoptive_father_id", -1) != -1 or child["household_id"] == father["household_id"] or child["branch_id"] == father["branch_id"]:
		return false
	if father["birth_day"] + 18 * 360 > child["birth_day"]:
		return false
	for q in descendants(s, int(father["id"]), int(father["clan_id"])):
		if living(q):
			return false
	for q in descendants(s, int(child["id"]), int(father["clan_id"])):
		if q["id"] == father["id"]:
			return false
	return true

static func adopt(s: Dictionary, father: Dictionary, child: Dictionary) -> bool:
	if not can_adopt(s, father, child):
		return false
	# Ritual adoption only; residence and natal parent links remain intact.
	child["adoptive_father_id"] = father["id"]
	s["chronicle"].append({"day": s["day"], "text": "%s过继%s承宗（保留生父母与原户）" % [father["name"], child["name"]]})
	return true

static func upgrade_adoption(s: Dictionary) -> Dictionary:
	if s.is_empty():
		return {}
	for p in s["characters"]:
		p["adoptive_father_id"] = -1
	s["schema_version"] = 11
	return s

static func validate_adoption(s: Dictionary) -> bool:
	for p in Archive.all(s):
		if not p.get("adoptive_father_id") is int:
			return false
		var id := int(p["adoptive_father_id"])
		if id == -1:
			continue
		var father := person(s, id)
		if father.is_empty() or father["clan_id"] != p["clan_id"] or father["sex"] != "男" or not eligible(p, int(father["clan_id"])) or father["birth_day"] + 18 * 360 > p["birth_day"]:
			return false
		var current := father
		var seen: Dictionary = {}
		seen[p["id"]] = true
		while not current.is_empty():
			if seen.has(current["id"]):
				return false
			seen[current["id"]] = true
			current = person(s, ritual_parent(current))
	return true

static func older(a: Dictionary, b: Dictionary) -> bool:
	if a["birth_day"] != b["birth_day"]:
		return a["birth_day"] < b["birth_day"]
	return a["id"] < b["id"]

static func son_order(a: Dictionary, b: Dictionary) -> bool:
	var a_rank := 1 if a.get("birth_status") == "concubine" else 0
	var b_rank := 1 if b.get("birth_status") == "concubine" else 0
	return a_rank < b_rank if a_rank != b_rank else older(a, b)

## Depth-first by senior son's line, not by candidate age. Dead sons are traversed.
static func descendants(s: Dictionary, root: int, clan_id: int) -> Array:
	var children: Dictionary = {}
	for p in Archive.all(s):
		if eligible(p, clan_id):
			var parent := ritual_parent(p)
			if not children.has(parent):
				children[parent] = []
			children[parent].append(p)
	for key in children:
		children[key].sort_custom(son_order)
	var stack: Array = children.get(root, []).duplicate()
	stack.reverse()
	var seen: Dictionary = {}
	seen[root] = true
	var result: Array = []
	while not stack.is_empty():
		var p: Dictionary = stack.pop_back()
		if seen.has(p["id"]):
			continue
		seen[p["id"]] = true
		result.append(p)
		var sons: Array = children.get(p["id"], [])
		for i in range(sons.size() - 1, -1, -1):
			stack.append(sons[i])
	return result

static func successor(s: Dictionary, clan: Dictionary, root: int) -> int:
	var clan_id := int(clan["id"])
	var current := person(s, root)
	var seen: Dictionary = {}
	while not current.is_empty() and not seen.has(current["id"]):
		seen[current["id"]] = true
		for p in descendants(s, int(current["id"]), clan_id):
			if living(p):
				return int(p["id"])
		var parent_id := ritual_parent(current)
		if parent_id == -1:
			break
		for p in descendants(s, parent_id, clan_id):
			if living(p) and p["id"] != root:
				return int(p["id"])
		current = person(s, parent_id)
	# Temporary collateral succession; no fictional adoption or parent links.
	var candidates: Array = []
	for p in s["characters"]:
		if living(p) and eligible(p, clan_id):
			candidates.append(p)
	candidates.sort_custom(older)
	return -1 if candidates.is_empty() else int(candidates[0]["id"])

static func adult_manager(s: Dictionary, clan_id: int, preferred_branch: int) -> int:
	var candidates: Array = []
	for p in s["characters"]:
		if living(p) and p["clan_id"] == clan_id and Health.age(p, int(s["day"])) >= 18:
			candidates.append(p)
	candidates.sort_custom(func(a, b):
		var a_rank := 0 if a["branch_id"] == preferred_branch else 1
		var b_rank := 0 if b["branch_id"] == preferred_branch else 1
		return a_rank < b_rank if a_rank != b_rank else older(a, b))
	return -1 if candidates.is_empty() else int(candidates[0]["id"])

static func reconcile(s: Dictionary, log_events: bool = true) -> void:
	for clan in s["clans"]:
		if not clan.has("lineage_holder_id"):
			continue
		var previous := int(clan["lineage_holder_id"])
		var holder := person(s, previous)
		if not living(holder) or not eligible(holder, int(clan["id"])):
			clan["lineage_holder_id"] = successor(s, clan, previous)
			holder = person(s, int(clan["lineage_holder_id"]))
			if log_events and previous != clan["lineage_holder_id"]:
				s["chronicle"].append({"day": s["day"], "text": "%s宗祧承继：%s" % [clan["name"], holder.get("name", "待承宗")]})
		if not holder.is_empty():
			clan["core_household_id"] = holder["household_id"]
			clan["core_branch_id"] = holder["branch_id"]
		else:
			clan["core_household_id"] = -1
		var adult := living(holder) and Health.age(holder, int(s["day"])) >= 18
		var manager := int(holder["id"]) if adult else adult_manager(s, int(clan["id"]), int(clan["core_branch_id"]))
		clan["leader_id"] = manager
		clan["regent_id"] = -1 if adult else manager

static func migrate(s: Dictionary) -> Dictionary:
	if s.is_empty():
		return {}
	for p in s["characters"]:
		# Legacy spouse/parent data cannot establish historical legal status.
		p["birth_status"] = "unknown"
		if p["father_id"] == -1 and p["mother_id"] == -1 and p["spouse_id"] != -1:
			var spouse := person(s, int(p["spouse_id"]))
			if spouse.get("father_id", -1) != -1 or spouse.get("mother_id", -1) != -1:
				p["birth_status"] = "married_in"
		p["talent_discovered"] = false
	for clan in s["clans"]:
		var leader := person(s, int(clan["leader_id"]))
		if not leader.is_empty() and leader["sex"] == "男":
			leader["birth_status"] = "unknown"
		clan["lineage_holder_id"] = int(clan["leader_id"])
		clan["core_household_id"] = int(leader.get("household_id", -1))
		clan["core_branch_id"] = int(leader.get("branch_id", -1))
		clan["regent_id"] = -1
	s["last_talent_year"] = floori(float(s["day"]) / 360.0)
	s["schema_version"] = 9
	reconcile(s, false)
	return s

static func is_core(s: Dictionary, p: Dictionary) -> bool:
	for clan in s["clans"]:
		if clan["id"] == p["clan_id"]:
			return p["household_id"] == clan.get("core_household_id", -1)
	return false

static func talent_candidates(s: Dictionary, clan_id: int) -> Array:
	var result: Array = []
	for p in s["characters"]:
		if living(p) and p["clan_id"] == clan_id and p.get("talent_discovered", false) and not is_core(s, p):
			result.append(p)
	result.sort_custom(func(a, b):
		var av := Abilities.maximum(a)
		var bv := Abilities.maximum(b)
		return av > bv if av != bv else a["id"] < b["id"])
	return result

## One-time coming-of-age ability generation; no re-roll on discovery.
## Preserve earlier adults, generate deterministic variation for new generations.
static func assess_potential(p: Dictionary, day: int) -> void:
	if not living(p) or p.get("potential_assessed", true) or Health.age(p, day) < 18:
		return
	var environment := floori((float(p["health"]) + float(p["nutrition"])) / 20.0)
	for key in Legacy.DOMAINS:
		var hash_value := ("%d:%s:ability" % [p["id"], key]).sha256_text().substr(0, 8).hex_to_int()
		var ability := 15 + hash_value % 51 + environment
		if key in p["high_aptitudes"]:
			ability += 15
		p["abilities"][key] = clampi(maxi(int(p["abilities"][key]), ability), 0, 100)
	p["potential_assessed"] = true

static func evaluate_talents(s: Dictionary, day: int) -> void:
	if not s.has("last_talent_year") or day % 360 != 0:
		return
	var year := floori(float(day) / 360.0)
	if year <= s["last_talent_year"]:
		return
	s["last_talent_year"] = year
	for p in s["characters"]:
		if not living(p) or is_core(s, p) or p["talent_discovered"]:
			continue
		var years := Health.age(p, day)
		if years < 18 or years > 45 or p["health"] < 50:
			continue
		var score := Abilities.maximum(p)
		# Discover an existing skilled person; no new population or reroll of abilities.
		var chance := clampi((score - 39) * 100, 0, 6000)
		var roll := ("%d:%d:talent" % [p["id"], year]).sha256_text().substr(0, 8).hex_to_int() % 10000
		if roll < chance:
			p["talent_discovered"] = true
			s["chronicle"].append({"day": day, "text": "发现族中人才：%s" % p["name"]})

static func validate(s: Dictionary) -> bool:
	if not s.get("last_talent_year") is int or s["last_talent_year"] < 0 or s["last_talent_year"] > floori(float(s["day"]) / 360.0):
		return false
	for p in Archive.all(s):
		if p.get("birth_status") not in ["unknown", "wife", "concubine", "married_in"] or not p.get("talent_discovered") is bool:
			return false
	for clan in s["clans"]:
		for key in ["lineage_holder_id", "core_household_id", "core_branch_id", "regent_id"]:
			if not clan.get(key) is int:
				return false
		var holder := person(s, int(clan["lineage_holder_id"]))
		if clan["lineage_holder_id"] == -1:
			if clan["core_household_id"] != -1:
				return false
		elif not living(holder) or not eligible(holder, int(clan["id"])) or holder["household_id"] != clan["core_household_id"] or holder["branch_id"] != clan["core_branch_id"]:
			return false
		var adult := living(holder) and Health.age(holder, int(s["day"])) >= 18
		if adult:
			if clan["leader_id"] != holder["id"] or clan["regent_id"] != -1:
				return false
		elif clan["regent_id"] != clan["leader_id"]:
			return false
	return true
