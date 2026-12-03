extends RefCounted
## Monthly demographic prototype. Stable deterministic rolls, no global RNG.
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
	return absi(hash("%d:%d:%d" % [id, day, salt])) % 10000

static func note(s: Dictionary, message: String) -> void:
	s["chronicle"].append({"day": s["day"], "text": message})

static func new_account(s: Dictionary, kind: String, id: int) -> Dictionary:
	var a := {"id": next_id(s, "accounts"), "owner_kind": kind, "owner_id": id, "cash": 0, "grain": 0}
	s["accounts"].append(a)
	return a

static func add_person(s: Dictionary, template: Dictionary, birth: int, sex: String, name: String, father: int = -1, mother: int = -1) -> Dictionary:
	var id := next_id(s, "characters")
	var p := {"id": id, "name": name, "sex": sex, "birth_day": birth, "death_day": -1, "health": int(Rules.get_value("initial_health")), "nutrition": int(Rules.get_value("initial_nutrition")), "father_id": father, "mother_id": mother, "spouse_id": -1, "household_id": template["household_id"], "branch_id": template["branch_id"], "clan_id": template["clan_id"], "settlement_id": template["settlement_id"], "occupation": "幼童" if birth == s["day"] else "家庭事务", "skills": [20, 20, 20, 20, 20, 20]}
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
	for spec in [["households", "head_id", "household_id"], ["branches", "head_id", "branch_id"], ["clans", "leader_id", "clan_id"]]:
		for h in s[spec[0]]:
			if not alive(lookup(s, "characters", int(h[spec[1]]))):
				h[spec[1]] = choose_head(s, spec[2], int(h["id"]))
	for e in s["enterprises"]:
		if not alive(lookup(s, "characters", int(e["manager_id"]))):
			var a := lookup(s, "assets", int(e["asset_id"]))
			var owner := lookup(s, str(a["owner_kind"]), int(a["owner_id"]))
			e["manager_id"] = int(owner.get("head_id", owner.get("leader_id", -1)))

static func split(s: Dictionary, p: Dictionary) -> bool:
	if not alive(p):
		return false
	var h := lookup(s, "households", int(p["household_id"]))
	if h.is_empty() or h["head_id"] == p["id"]:
		return false
	var spouse := lookup(s, "characters", int(p["spouse_id"]))
	if not alive(spouse) or spouse["household_id"] != h["id"]:
		return false
	var members: Array = []
	var total := 0
	for q in s["characters"]:
		if alive(q) and q["household_id"] == h["id"]:
			total += 1
			if q["id"] in [p["id"], spouse["id"]] or (age(q, int(s["day"])) < 18 and (q["father_id"] == p["id"] or q["mother_id"] == p["id"])):
				members.append(q)
	if members.size() >= total or total < 4:
		return false
	for q in members:
		if q["id"] == h["head_id"]:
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
		var part: Dictionary = a.duplicate()
		part["id"] = next_id(s, "assets")
		part["owner_id"] = id
		part["area"] = area
		part["name"] = new_h["name"] + "田地"
		s["assets"].append(part)
		s["enterprises"].append({"id": next_id(s, "enterprises"), "asset_id": part["id"], "name": new_h["name"] + "田庄", "manager_id": p["id"], "policy": "self_farm", "last_harvest": 0})
	for q in members:
		q["household_id"] = id
	note(s, "%s分家，另立%d人家庭" % [p["name"], members.size()])
	return true

static func settle(s: Dictionary, day: int) -> void:
	if day % 30 != 0 or day <= int(s.get("last_lifecycle_day", 0)):
		return
	s["last_lifecycle_day"] = day
	for p in s["characters"].duplicate():
		if not alive(p):
			continue
		var years := age(p, day)
		var risk := floori(Health.death_probability(p, day) * 10000.0)
		if years >= 100 or roll(p["id"], day, 1) < risk:
			die(s, p, day)
			continue
		if years >= 18 and p["occupation"] == "幼童":
			p["occupation"] = "农户"
		if p["spouse_id"] == -1 and years >= 20 and years <= 38 and int(p["health"]) >= 50 and roll(p["id"], day, 2) < int(float(Rules.get_value("marriage_monthly")) * 10000):
			marry(s, p, day)
		if p["sex"] != "女" or years < 18 or years > 42:
			continue
		var partner := lookup(s, "characters", int(p["spouse_id"]))
		if not alive(partner) or partner["sex"] != "男":
			continue
		var recent := false
		var count := 0
		for child in s["characters"]:
			if child["mother_id"] == p["id"]:
				count += 1
				if day - int(child["birth_day"]) < 720:
					recent = true
		if not recent and roll(p["id"], day, 3) < floori(Health.fertility(p, partner, day) * 10000.0):
			var id := next_id(s, "characters")
			var sex := "男" if roll(id, day, 4) < 5000 else "女"
			var child := add_person(s, p, day, sex, "沈氏子女%d" % id, int(partner["id"]), int(p["id"]))
			note(s, "%s诞生" % child["name"])
	repair_heads(s)
	for p in s["characters"].duplicate():
		if alive(p) and p["sex"] == "男" and age(p, day) >= 25 and int(p["health"]) >= 50 and roll(p["id"], day, 5) < int(float(Rules.get_value("split_monthly")) * 10000):
			split(s, p)
