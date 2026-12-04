extends RefCounted
const Archive = preload("res://core/person_archive.gd")
## Monthly demographic prototype. Stable deterministic rolls, no global RNG.
const Anonymous = preload("res://core/anonymous_population.gd")
const Population = preload("res://core/population.gd")
const Marriage = preload("res://core/marriage.gd")
const Inheritance = preload("res://core/inheritance.gd")
const Lineage = preload("res://core/lineage.gd")
const Health = preload("res://core/health.gd")
const Rules = preload("res://core/simulation_rules.gd")
const Economy = preload("res://core/economy.gd")

static func alive(p: Dictionary) -> bool:
	return not p.is_empty() and int(p.get("death_day", -1)) == -1

static func migrate(s: Dictionary) -> Dictionary:
	if not s.get("characters") is Array:
		return {}
	for p in s["characters"]:
		if not p is Dictionary:
			return {}
		p["death_day"] = -1
	s["schema_version"] = 4
	s["last_lifecycle_day"] = int(s.get("day", 0)) - int(s.get("day", 0)) % 30
	return s

static func upgrade_health(s: Dictionary) -> Dictionary:
	if s.is_empty() or not s.get("characters") is Array:
		return {}
	for p in s["characters"]:
		if not p is Dictionary:
			return {}
		p["health"] = int(Rules.get_value("initial_health"))
		p["nutrition"] = int(Rules.get_value("initial_nutrition"))
	s["schema_version"] = 5
	return s

static func next_id(s: Dictionary, kind: String) -> int:
	var n := 0
	for p in s[kind]:
		n = maxi(n, int(p["id"]))
	if kind == "characters":
		for p in s["ancestors"] + s.get("character_archive", []):
			n = maxi(n, int(p["id"]))
	return n + 1

static func lookup(s: Dictionary, kind: String, id: int) -> Dictionary:
	if kind == "characters":
		return Archive.find(s, id)
	for p in s[kind]:
		if int(p["id"]) == id:
			return p
	return {}

static func age(p: Dictionary, day: int) -> int:
	return floori((day - int(p["birth_day"])) / 360.0)

static func roll(id: int, day: int, salt: int) -> int:
	return ("%d:%d:%d" % [id, day, salt]).sha256_text().substr(0, 8).hex_to_int() % 10000

static func note(s: Dictionary, message: String) -> void:
	s["chronicle"].append({"day": s["day"], "text": message})

static func new_account(s: Dictionary, kind: String, id: int) -> Dictionary:
	var a := {"id": next_id(s, "accounts"), "owner_kind": kind, "owner_id": id, "cash": 0, "grain": 0}
	s["accounts"].append(a)
	return a

static func add_person(s: Dictionary, template: Dictionary, birth: int, sex: String, name: String, father: int = -1, mother: int = -1) -> Dictionary:
	var id := next_id(s, "characters")
	var p := {"id": id, "name": name, "sex": sex, "birth_day": birth, "death_day": -1, "health": int(Rules.get_value("initial_health")), "nutrition": int(Rules.get_value("initial_nutrition")), "father_id": father, "mother_id": mother, "spouse_id": -1, "household_id": template["household_id"], "branch_id": template["branch_id"], "clan_id": template["clan_id"], "settlement_id": template["settlement_id"], "occupation": "幼童" if birth == s["day"] else "家庭事务", "skills": [20, 20, 20, 20, 20, 20]}
	p["birth_status"] = "wife" if father != -1 and mother != -1 else "married_in"
	p["talent_discovered"] = false
	p["adoptive_father_id"] = -1
	p["potential_assessed"] = birth != s["day"]
	s["characters"].append(p)
	new_account(s, "characters", id)
	return p

## Preserve named male heirs, close core relatives, officeholders and existing identities.
## Only ordinary distant female births may initially enter the anonymous sector.
static func protected_parent(s: Dictionary, p: Dictionary) -> bool:
	if Lineage.is_core(s, p) or p.get("talent_discovered", false) or p.get("adoptive_father_id", -1) != -1:
		return true
	for c in s["clans"]:
		if p["id"] in [c["leader_id"], c.get("lineage_holder_id", -1), c.get("regent_id", -1)]:
			return true
		var holder := Lineage.person(s, int(c.get("lineage_holder_id", -1)))
		if not holder.is_empty() and (p["id"] in [holder["father_id"], holder["mother_id"]] or holder["id"] in [p["father_id"], p["mother_id"]]):
			return true
	for b in s["branches"]:
		if b["head_id"] == p["id"]:
			return true
	for e in s["enterprises"]:
		if e["manager_id"] == p["id"]:
			return true
	return false

static func materialize_one(s: Dictionary, g: Dictionary, day: int, talent: bool = false) -> Dictionary:
	if g["count"] <= 0:
		return {}
	var h := lookup(s, "households", int(g["household_id"]))
	var b := lookup(s, "branches", int(h.get("branch_id", -1)))
	if h.is_empty() or b.is_empty() or h.get("closed", false):
		return {}
	var template := {"household_id": h["id"], "branch_id": b["id"], "clan_id": b["clan_id"], "settlement_id": h["settlement_id"]}
	var p := add_person(s, template, int(g["birth_day"]), str(g["sex"]), "%s族人%d" % [b["name"], next_id(s, "characters")], int(g["father_id"]), int(g["mother_id"]))
	p["birth_status"] = g["birth_status"]
	p["health"] = g["health"]
	p["nutrition"] = g["nutrition"]
	p["occupation"] = "幼童" if age(p, day) < 18 else "农户"
	p["potential_assessed"] = false
	Lineage.assess_potential(p, day)
	p["talent_discovered"] = talent
	g["count"] -= 1
	return p

## Anonymous spouses are only known as aggregate pairs. Choose a deterministic
## counterpart without claiming to recover the historical identity of the spouse.
static func materialize(s: Dictionary, g: Dictionary, day: int, talent: bool = false) -> Dictionary:
	if g["count"] <= 0:
		return {}
	if not g["married"]:
		return materialize_one(s, g, day, talent)
	var candidates: Array = []
	for q in s["population_groups"]:
		if q["household_id"] == g["household_id"] and q["sex"] != g["sex"] and q["married"] and q["count"] > 0 and age(q, day) >= 18:
			# Avoid reconstructing a marriage between known close relatives.
			if g["father_id"] != -1 and g["father_id"] == q["father_id"]:
				continue
			if g["mother_id"] != -1 and g["mother_id"] == q["mother_id"]:
				continue
			candidates.append(q)
	if candidates.is_empty() or age(g, day) < 18:
		return {}
	candidates.sort_custom(func(a, b):
		var da := absi(int(a["birth_day"]) - int(g["birth_day"]))
		var db := absi(int(b["birth_day"]) - int(g["birth_day"]))
		return da < db if da != db else a["id"] < b["id"])
	var partner: Dictionary = candidates[0]
	var h := lookup(s, "households", int(g["household_id"]))
	if h.is_empty() or h.get("closed", false) or lookup(s, "branches", int(h["branch_id"])).is_empty():
		return {}
	var p := materialize_one(s, g, day, talent)
	var q := materialize_one(s, partner, day)
	var man := p if p["sex"] == "男" else q
	var woman := q if p["sex"] == "男" else p
	Marriage.append_relation(s, man, woman, "wife", -1)
	# No exact previous birth history is known. Apply conservative interval.
	woman["last_group_birth_day"] = day
	note(s, "匿名夫妻联合转为具名人物：%s、%s（原婚期未知）" % [man["name"], woman["name"]])
	return p

static func materialize_group_talents(s: Dictionary, day: int) -> void:
	if day % 360 != 0 or day <= int(s.get("last_group_talent_day", 0)):
		return
	s["last_group_talent_day"] = day
	# At most one per cohort per year; 2% per eligible person, environment adjustment.
	for g in s["population_groups"]:
		var years := Health.age(g, day)
		if s["clans"].any(func(c): return c.get("core_household_id", -1) == g["household_id"]):
			continue
		if g["count"] <= 0 or years < 18 or years > 45 or g["health"] < 50 or g["birth_status"] == "married_in":
			continue
		var probability := 1.0 - pow(1.0 - 0.02 * float(g["nutrition"]) / 100.0, float(g["count"]))
		if Anonymous.roll(int(g["id"]), day, "talent") >= probability:
			continue
		var p := materialize(s, g, day, true)
		if not p.is_empty():
			# Discovery selects a talented member, not a reroll of an existing named person.
			var skill := int(Anonymous.roll(int(g["id"]), day, "aptitude") * 6.0)
			p["skills"][skill] = maxi(int(p["skills"][skill]), 60)
			note(s, "从旁支人口发现人才：%s" % p["name"])
	Anonymous.prune(s)

static func materialize_protected(s: Dictionary, day: int) -> void:
	# Restore core households, including matched married pairs.
	for clan in s["clans"]:
		var id := int(clan.get("core_household_id", -1))
		for g in s["population_groups"]:
			if g["household_id"] == id:
				while g["count"] > 0:
					if materialize(s, g, day).is_empty():
						break
	Anonymous.prune(s)

## Fill vacant offices from actual cohort population, not new immigrants.
static func promote_for_office(s: Dictionary, key: String, id: int, ritual: bool = false) -> int:
	var candidates: Array = []
	for g in s.get("population_groups", []):
		if g["count"] <= 0 or age(g, int(s["day"])) < 18:
			continue
		var h := lookup(s, "households", int(g["household_id"]))
		var b := lookup(s, "branches", int(h.get("branch_id", -1)))
		var value := int(h["id"]) if key == "household_id" else (int(b.get("id", -1)) if key == "branch_id" else int(b.get("clan_id", -1)))
		if value != id:
			continue
		if ritual and (g["sex"] != "男" or g["birth_status"] == "married_in"):
			continue
		candidates.append(g)
	candidates.sort_custom(func(a, b):
		return a["birth_day"] < b["birth_day"] if a["birth_day"] != b["birth_day"] else a["id"] < b["id"])
	for g in candidates:
		var p := materialize(s, g, int(s["day"]))
		if not p.is_empty():
			Anonymous.prune(s)
			return int(p["id"])
	return -1

static func marry(s: Dictionary, p: Dictionary, day: int, kind: String = "wife") -> void:
	# External spouse placeholders until the independent population and marriage market exist.
	if not alive(p) or age(p, day) < 18:
		return
	if p["sex"] == "男":
		if not Marriage.can_add(s, p, kind):
			return
		var woman := add_person(s, p, day - maxi(18, age(p, day) - 2) * 360, "女", "外姓配偶%d" % next_id(s, "characters"))
		Marriage.append_relation(s, p, woman, kind, day)
	elif p["sex"] == "女" and kind == "wife" and Marriage.active_for(s, int(p["id"])).is_empty():
		var man := add_person(s, p, day - maxi(18, age(p, day) - 2) * 360, "男", "外姓配偶%d" % next_id(s, "characters"))
		Marriage.append_relation(s, man, p, kind, day)
	else:
		return
	note(s, "%s%s" % [p["name"], "成婚" if kind == "wife" else "纳妾"])

static func die(s: Dictionary, p: Dictionary, day: int) -> void:
	if not alive(p):
		return
	p["death_day"] = day
	Marriage.end_for(s, p, day)
	Inheritance.settle(s, p)
	note(s, "%s去世，享年%d岁" % [p["name"], age(p, day)])

static func choose_head(s: Dictionary, key: String, id: int) -> int:
	var best: Dictionary = {}
	for p in s["characters"]:
		if alive(p) and age(p, int(s["day"])) >= 18 and int(p[key]) == id and (best.is_empty() or int(p["birth_day"]) < int(best["birth_day"])):
			best = p
	return int(best.get("id", -1))

static func repair_heads(s: Dictionary) -> void:
	var adults: Dictionary = {}
	for p in s["characters"]:
		if not alive(p) or age(p, int(s["day"])) < 18:
			continue
		for key in ["household_id", "branch_id"]:
			var index := "%s:%d" % [key, p[key]]
			var previous: Dictionary = adults.get(index, {})
			if previous.is_empty() or p["birth_day"] < previous["birth_day"]:
				adults[index] = p
	for spec in [["households", "head_id", "household_id"], ["branches", "head_id", "branch_id"]]:
		for h in s[spec[0]]:
			var current := lookup(s, "characters", int(h[spec[1]]))
			if not alive(current) or age(current, int(s["day"])) < 18:
				var best: Dictionary = adults.get("%s:%d" % [spec[2], h["id"]], {})
				h[spec[1]] = int(best.get("id", -1))
				if h[spec[1]] == -1 and not h.get("closed", false):
					h[spec[1]] = promote_for_office(s, spec[2], int(h["id"]))
					# A promoted pair can add two adults. Rebuild affected entries.
					for p in s["characters"]:
						if not alive(p) or age(p, int(s["day"])) < 18:
							continue
						for key in ["household_id", "branch_id"]:
							var index := "%s:%d" % [key, p[key]]
							var previous: Dictionary = adults.get(index, {})
							if previous.is_empty() or p["birth_day"] < previous["birth_day"]:
								adults[index] = p
	if s.get("schema_version", 0) >= 9:
		for clan in s["clans"]:
			var holder := Lineage.person(s, int(clan["lineage_holder_id"]))
			if not alive(holder) and Lineage.successor(s, clan, int(clan["lineage_holder_id"])) == -1:
				promote_for_office(s, "clan_id", int(clan["id"]), true)
		Lineage.reconcile(s)
	else:
		for clan in s["clans"]:
			var leader := lookup(s, "characters", int(clan["leader_id"]))
			if not alive(leader) or age(leader, int(s["day"])) < 18:
				clan["leader_id"] = choose_head(s, "clan_id", int(clan["id"]))
	for e in s["enterprises"]:
		var manager := lookup(s, "characters", int(e["manager_id"]))
		if not alive(manager) or age(manager, int(s["day"])) < 18:
			var a := lookup(s, "assets", int(e["asset_id"]))
			var owner := lookup(s, str(a["owner_kind"]), int(a["owner_id"]))
			e["manager_id"] = int(owner.get("head_id", owner.get("leader_id", -1)))

static func split(s: Dictionary, p: Dictionary) -> bool:
	if not alive(p):
		return false
	var h := lookup(s, "households", int(p["household_id"]))
	if h.is_empty() or h["head_id"] == p["id"]:
		return false
	var clan := lookup(s, "clans", int(p["clan_id"]))
	if clan.get("lineage_holder_id", -1) == p["id"]:
		return false
	if p["sex"] != "男" or age(p, int(s["day"])) < 25 or p["health"] < 50:
		return false
	var shares := Inheritance.partition_count(s, h, p)
	if shares <= 1:
		return false
	var partners := Marriage.partners(s, int(p["id"]))
	if partners.is_empty():
		return false
	var moving_parents: Array = [p["id"]]
	for partner_id in partners:
		var partner := lookup(s, "characters", int(partner_id))
		if not alive(partner) or partner["household_id"] != h["id"]:
			return false
		moving_parents.append(partner_id)
	var members: Array = []
	var total := 0
	for q in s["characters"]:
		if alive(q) and q["household_id"] == h["id"]:
			total += 1
			if q["id"] in moving_parents or (age(q, int(s["day"])) < 18 and (q["father_id"] in moving_parents or q["mother_id"] in moving_parents)):
				members.append(q)
	# Only explicitly linked, unmarried minor cohorts move with their named parents.
	# Unknown-parent groups and aggregate married pairs remain in the original household.
	var moving_groups: Array = []
	var moving_count := members.size()
	for g in s.get("population_groups", []):
		if g["household_id"] != h["id"]:
			continue
		total += int(g["count"])
		if g["married"] or age(g, int(s["day"])) >= 18:
			continue
		if g["father_id"] not in moving_parents and g["mother_id"] not in moving_parents:
			continue
		for parent_id in [g["father_id"], g["mother_id"]]:
			var parent := lookup(s, "characters", int(parent_id))
			if alive(parent) and parent["household_id"] == h["id"] and parent_id not in moving_parents:
				return false
		moving_groups.append(g)
		moving_count += int(g["count"])
	if moving_count >= total or total < 4:
		return false
	for q in members:
		if q["id"] == h["head_id"]:
			return false
	# Do not leave a minor behind if their only living parent is moving.
	var moving: Dictionary = {}
	for q in members:
		moving[q["id"]] = true
	for q in s["characters"]:
		if not alive(q) or q["household_id"] != h["id"] or age(q, int(s["day"])) >= 18:
			continue
		var father := lookup(s, "characters", int(q["father_id"]))
		var mother := lookup(s, "characters", int(q["mother_id"]))
		if moving.has(q["id"]):
			if (alive(father) and father["household_id"] == h["id"] and not moving.has(father["id"])) or (alive(mother) and mother["household_id"] == h["id"] and not moving.has(mother["id"])):
				return false
	var id := next_id(s, "households")
	var new_h := {"id": id, "name": str(p["name"]) + "家", "branch_id": h["branch_id"], "settlement_id": h["settlement_id"], "head_id": p["id"]}
	s["households"].append(new_h)
	var target := new_account(s, "households", id)
	if s.get("schema_version", 0) < 18:
		var source := Economy.account(s, "households", int(h["id"]))
		for resource in ["cash", "grain"]:
			var amount := int(int(source[resource]) / shares)
			Economy.transfer(s, source, target, resource, amount, "分家析产")
		for a in s["assets"].duplicate():
			if a["owner_kind"] != "households" or a["owner_id"] != h["id"]:
				continue
			var area := int(int(a["area"]) / shares)
			if area <= 0:
				continue
			a["area"] -= area
			var part: Dictionary = a.duplicate(true)
			part["id"] = next_id(s, "assets")
			part["owner_id"] = id
			part["area"] = area
			part["name"] = new_h["name"] + "田地"
			s["assets"].append(part)
			s["enterprises"].append({"id": next_id(s, "enterprises"), "asset_id": part["id"], "name": new_h["name"] + "田庄", "manager_id": p["id"], "policy": "self_farm", "last_harvest": 0, "facilities": []})
	for q in members:
		q["household_id"] = id
	for g in moving_groups:
		g["household_id"] = id
	note(s, "%s另立%d人家庭，宗族资产不分割" % [p["name"], moving_count] if s.get("schema_version", 0) >= 18 else "%s分家，另立%d人家庭，按%d份取一份共有财产" % [p["name"], moving_count, shares])
	return true

## Archive extinct households without deleting historical IDs or ledger accounts.
## Closest living relative by relationship tier, then ID; otherwise clan public account.
static func close_extinct(s: Dictionary) -> void:
	var occupied: Dictionary = {}
	for p in s["characters"]:
		if alive(p):
			occupied[p["household_id"]] = true
	for g in s.get("population_groups", []):
		if g["count"] > 0:
			occupied[g["household_id"]] = true
	for h in s["households"]:
		if occupied.has(h["id"]) or h.get("closed", false):
			continue
		if s.get("schema_version", 0) >= 18:
			h["closed"] = true
			h["head_id"] = -1
			note(s, "%s家庭注销，宗族资产不变" % h["name"])
			continue
		var former: Dictionary = {}
		var parents: Dictionary = {}
		for p in Archive.all(s):
			if p["household_id"] == h["id"]:
				former[p["id"]] = true
				for parent_id in [p["father_id"], p["mother_id"]]:
					if parent_id != -1:
						parents[parent_id] = true
		var best: Dictionary = {}
		var best_rank := 99
		for p in s["characters"]:
			if not alive(p) or p["household_id"] == h["id"]:
				continue
			var rank := 99
			if former.has(p["father_id"]) or former.has(p["mother_id"]):
				rank = 0
			elif parents.has(p["id"]):
				rank = 1
			elif parents.has(p["father_id"]) or parents.has(p["mother_id"]):
				rank = 2
			if rank < 99 and (rank < best_rank or (rank == best_rank and int(p["id"]) < int(best.get("id", 0)))):
				best = p
				best_rank = rank
		var branch := lookup(s, "branches", int(h["branch_id"]))
		var kind := "clans" if best.is_empty() else "households"
		var id := int(branch["clan_id"]) if best.is_empty() else int(best["household_id"])
		var source := Economy.account(s, "households", int(h["id"]))
		var target := Economy.account(s, kind, id)
		for resource in ["cash", "grain"]:
			Economy.transfer(s, source, target, resource, int(source[resource]), "绝户清算")
		for asset in s["assets"]:
			if asset["owner_kind"] == "households" and asset["owner_id"] == h["id"]:
				asset["owner_kind"] = kind
				asset["owner_id"] = id
		h["closed"] = true
		h["head_id"] = -1
		note(s, "%s绝户，财产已清算" % h["name"])

static func settle(s: Dictionary, day: int) -> void:
	if day % 30 != 0 or day <= int(s.get("last_lifecycle_day", 0)):
		return
	s["last_lifecycle_day"] = day
	Anonymous.settle(s, day)
	var snapshot: Array = Population.active(s)
	snapshot.sort_custom(func(a, b): return a["id"] < b["id"])
	# Separate all mortality from marriage and birth; use stable ID order.
	for p in snapshot:
		if not alive(p):
			continue
		var years := age(p, day)
		var risk := floori(Health.death_probability(p, day) * 10000.0)
		if years >= 100 or roll(p["id"], day, 1) < risk:
			die(s, p, day)
	for p in snapshot:
		if not alive(p):
			continue
		var years := age(p, day)
		if years >= 18 and p["occupation"] == "幼童":
			p["occupation"] = "农户"
		Lineage.assess_potential(p, day)
		if (not Marriage.has_wife(s, int(p["id"])) if p["sex"] == "男" else Marriage.active_for(s, int(p["id"])).is_empty()) and years >= 20 and years <= 38 and int(p["health"]) >= 50 and roll(p["id"], day, 2) < int(float(Rules.get_value("marriage_monthly")) * 10000):
			marry(s, p, day)
	var latest_birth: Dictionary = {}
	for child in Archive.all(s):
		var mother_id := int(child["mother_id"])
		if mother_id != -1:
			latest_birth[mother_id] = maxi(int(latest_birth.get(mother_id, -1000000)), int(child["birth_day"]))
	Anonymous.last_births(s, latest_birth)
	for p in snapshot:
		if not alive(p) or p["sex"] != "女" or age(p, day) < 18 or age(p, day) > 42:
			continue
		var relation := Marriage.female_relation(s, int(p["id"]))
		if relation.is_empty():
			continue
		var partner := lookup(s, "characters", int(relation["husband_id"]))
		if not alive(partner) or partner["sex"] != "男":
			continue
		if day - int(latest_birth.get(p["id"], -1000000)) >= 720 and roll(p["id"], day, 3) < floori(Health.fertility(p, partner, day) * 10000.0):
			var id := next_id(s, "characters")
			var sex := "男" if roll(int(p["id"]), day, 4) < 5000 else "女"
			var clan := lookup(s, "clans", int(p["clan_id"]))
			if sex == "女" and not protected_parent(s, p) and not protected_parent(s, partner):
				Anonymous.record_birth(s, int(p["household_id"]), day, sex, 1, int(partner["id"]), int(p["id"]), str(relation["kind"]))
				p["last_group_birth_day"] = day
				note(s, "%s家新增普通旁支女童" % p["name"])
			else:
				var child := add_person(s, p, day, sex, "%s子女%d" % [clan.get("name", "族"), id], int(partner["id"]), int(p["id"]))
				child["birth_status"] = relation["kind"]
				note(s, "%s诞生" % child["name"])
	repair_heads(s)
	for p in snapshot:
		if alive(p) and p["sex"] == "男" and age(p, day) >= 25 and int(p["health"]) >= 50 and roll(p["id"], day, 5) < int(float(Rules.get_value("split_monthly")) * 10000):
			split(s, p)
	close_extinct(s)
	repair_heads(s)
	materialize_protected(s, day)
	Lineage.evaluate_talents(s, day)
	materialize_group_talents(s, day)
	repair_heads(s)
	Archive.compact(s)
