extends RefCounted
## Monthly demographic prototype. Stable deterministic rolls, no global RNG.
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
		for p in s["ancestors"]:
			n = maxi(n, int(p["id"]))
	return n + 1

static func lookup(s: Dictionary, kind: String, id: int) -> Dictionary:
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
	s["characters"].append(p)
	new_account(s, "characters", id)
	return p

static func marry(s: Dictionary, p: Dictionary, day: int) -> void:
	# External spouse placeholder until regional population exists.
	var sex := "女" if p["sex"] == "男" else "男"
	var spouse := add_person(s, p, day - maxi(18, age(p, day) - 2) * 360, sex, "外姓配偶%d" % next_id(s, "characters"))
	p["spouse_id"] = spouse["id"]
	spouse["spouse_id"] = p["id"]
	note(s, "%s成婚" % p["name"])

static func die(s: Dictionary, p: Dictionary, day: int) -> void:
	p["death_day"] = day
	var spouse := lookup(s, "characters", int(p["spouse_id"]))
	if alive(spouse):
		spouse["spouse_id"] = -1
	p["spouse_id"] = -1
	# Prototype inheritance: personal assets return to household, never clan property.
	var h := lookup(s, "households", int(p["household_id"]))
	var source := Economy.account(s, "characters", int(p["id"]))
	var target := Economy.account(s, "households", int(h["id"]))
	for resource in ["cash", "grain"]:
		Economy.transfer(s, source, target, resource, int(source[resource]), "个人遗产")
	for a in s["assets"]:
		if a["owner_kind"] == "characters" and a["owner_id"] == p["id"]:
			a["owner_kind"] = "households"
			a["owner_id"] = h["id"]
	note(s, "%s去世，享年%d岁" % [p["name"], age(p, day)])

static func choose_head(s: Dictionary, key: String, id: int) -> int:
	var best: Dictionary = {}
	for p in s["characters"]:
		if alive(p) and age(p, int(s["day"])) >= 18 and int(p[key]) == id and (best.is_empty() or int(p["birth_day"]) < int(best["birth_day"])):
			best = p
	return int(best.get("id", -1))

static func repair_heads(s: Dictionary) -> void:
	for spec in [["households", "head_id", "household_id"], ["branches", "head_id", "branch_id"]]:
		for h in s[spec[0]]:
			var current := lookup(s, "characters", int(h[spec[1]]))
			if not alive(current) or age(current, int(s["day"])) < 18:
				h[spec[1]] = choose_head(s, spec[2], int(h["id"]))
	if s.get("schema_version", 0) >= 9:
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
	var spouse := lookup(s, "characters", int(p["spouse_id"]))
	if not alive(spouse) or spouse["household_id"] != h["id"]:
		return false
	var members: Array = []
	var total := 0
	for q in s["characters"]:
		if alive(q) and q["household_id"] == h["id"]:
			total += 1
			if q["id"] in [p["id"], spouse["id"]] or (age(q, int(s["day"])) < 18 and (q["father_id"] in [p["id"], spouse["id"]] or q["mother_id"] in [p["id"], spouse["id"]])):
				members.append(q)
	if members.size() >= total or total < 4:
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
	var source := Economy.account(s, "households", int(h["id"]))
	for resource in ["cash", "grain"]:
		var amount := floori(float(source[resource]) * members.size() / total)
		Economy.transfer(s, source, target, resource, amount, "分家析产")
	for a in s["assets"].duplicate():
		if a["owner_kind"] != "households" or a["owner_id"] != h["id"]:
			continue
		var area := floori(float(a["area"]) * members.size() / total)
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
	note(s, "%s分家，另立%d人家庭" % [p["name"], members.size()])
	return true

## Archive extinct households without deleting historical IDs or ledger accounts.
## Closest living relative by relationship tier, then ID; otherwise clan public account.
static func close_extinct(s: Dictionary) -> void:
	var occupied: Dictionary = {}
	for p in s["characters"]:
		if alive(p):
			occupied[p["household_id"]] = true
	for h in s["households"]:
		if occupied.has(h["id"]) or h.get("closed", false):
			continue
		var former: Dictionary = {}
		var parents: Dictionary = {}
		for p in s["characters"]:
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
	var snapshot: Array = s["characters"].duplicate()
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
		if p["spouse_id"] == -1 and years >= 20 and years <= 38 and int(p["health"]) >= 50 and roll(p["id"], day, 2) < int(float(Rules.get_value("marriage_monthly")) * 10000):
			marry(s, p, day)
	var latest_birth: Dictionary = {}
	for child in s["characters"]:
		var mother_id := int(child["mother_id"])
		if mother_id != -1:
			latest_birth[mother_id] = maxi(int(latest_birth.get(mother_id, -1000000)), int(child["birth_day"]))
	for p in snapshot:
		if not alive(p) or p["sex"] != "女" or age(p, day) < 18 or age(p, day) > 42:
			continue
		var partner := lookup(s, "characters", int(p["spouse_id"]))
		if not alive(partner) or partner["sex"] != "男":
			continue
		if day - int(latest_birth.get(p["id"], -1000000)) >= 720 and roll(p["id"], day, 3) < floori(Health.fertility(p, partner, day) * 10000.0):
			var id := next_id(s, "characters")
			var sex := "男" if roll(id, day, 4) < 5000 else "女"
			var clan := lookup(s, "clans", int(p["clan_id"]))
			var child := add_person(s, p, day, sex, "%s子女%d" % [clan.get("name", "族"), id], int(partner["id"]), int(p["id"]))
			note(s, "%s诞生" % child["name"])
	repair_heads(s)
	for p in snapshot:
		if alive(p) and p["sex"] == "男" and age(p, day) >= 25 and int(p["health"]) >= 50 and roll(p["id"], day, 5) < int(float(Rules.get_value("split_monthly")) * 10000):
			split(s, p)
	close_extinct(s)
	repair_heads(s)
	Lineage.evaluate_talents(s, day)
