extends RefCounted
## Integer grain (shi), cash (guan), land (mu). No implicit market creation of cash.
const Health = preload("res://core/health.gd")
const Household = preload("res://core/household.gd")
const Rules = preload("res://core/simulation_rules.gd")
const OWNER_TYPES = ["clans", "branches", "households", "characters", "polities"]

static func owner_key(kind: String, id: int) -> String:
	return "%s:%d" % [kind, id]

static func account(s: Dictionary, kind: String, id: int) -> Dictionary:
	for a in s["accounts"]:
		if a["owner_kind"] == kind and int(a["owner_id"]) == id:
			return a
	return {}

static func migrate(s: Dictionary) -> Dictionary:
	s["accounts"] = []
	s["assets"] = []
	s["enterprises"] = []
	s["ledger"] = []
	s["chronicle"] = []
	s["last_economy_day"] = int(s["day"]) - int(s["day"]) % 30
	for kind in OWNER_TYPES:
		for owner in s[kind]:
			var id := int(owner["id"])
			var a := {"id": s["accounts"].size() + 1, "owner_kind": kind, "owner_id": id, "cash": int(owner.get("cash", 0)), "grain": int(owner.get("grain", 0))}
			s["accounts"].append(a)
			var land := int(owner.get("land", 0))
			if land > 0:
				var asset_id: int = s["assets"].size() + 1
				var location := int(owner.get("home_settlement_id", owner.get("settlement_id", -1)))
				var manager := int(owner.get("leader_id", owner.get("head_id", -1)))
				s["assets"].append({"id": asset_id, "name": str(owner["name"]) + "田地", "type": "farmland", "owner_kind": kind, "owner_id": id, "settlement_id": location, "area": land})
				s["enterprises"].append({"id": asset_id, "name": str(owner["name"]) + "田庄", "asset_id": asset_id, "manager_id": manager, "policy": "self_farm", "last_harvest": 0})
			owner.erase("cash")
			owner.erase("grain")
			owner.erase("land")
	s["schema_version"] = 3
	return s

static func summary(s: Dictionary, kind: String, id: int) -> Dictionary:
	var a := account(s, kind, id)
	var land := 0
	for asset in s["assets"]:
		if asset["owner_kind"] == kind and int(asset["owner_id"]) == id:
			land += int(asset["area"])
	return {"cash": int(a.get("cash", 0)), "grain": int(a.get("grain", 0)), "land": land}

static func record(s: Dictionary, a: Dictionary, resource: String, delta: int, reason: String, day: int) -> void:
	if delta == 0:
		return
	a[resource] = int(a[resource]) + delta
	s["ledger"].append({"day": day, "account_id": a["id"], "resource": resource, "delta": delta, "reason": reason})

static func settle_month(s: Dictionary, day: int) -> void:
	if day % 30 != 0 or day <= int(s["last_economy_day"]):
		return
	s["last_economy_day"] = day
	# Allocate each household's labor once. Private land first; remaining labor supports public land.
	var pools: Dictionary = {}
	for h in s["households"]:
		var people := Household.members(s, int(h["id"]))
		var key := owner_key("households", int(h["id"]))
		pools[key] = Household.labor(people, day)
	if day % 360 == 270:
		for e in s["enterprises"]:
			e["last_harvest"] = 0
		for owner_type in ["households", "clans"]:
			for e in s["enterprises"]:
				var asset: Dictionary = {}
				for candidate in s["assets"]:
					if candidate["id"] == e["asset_id"]:
						asset = candidate
						break
				if asset.is_empty() or asset["owner_kind"] != owner_type:
					continue
				var key := owner_key(owner_type, int(asset["owner_id"]))
				if owner_type == "clans" and not pools.has(key):
					var available := 0.0
					for h in s["households"]:
						var clan_id := -1
						for b in s["branches"]:
							if b["id"] == h["branch_id"]:
								clan_id = int(b["clan_id"])
								break
						if clan_id == int(asset["owner_id"]):
							var hk := owner_key("households", int(h["id"]))
							available += float(pools.get(hk, 0.0))
							pools[hk] = 0.0
					pools[key] = available
				var capacity := float(Rules.get_value("mu_per_worker"))
				var cultivated := minf(float(asset["area"]), float(pools.get(key, 0.0)) * capacity)
				pools[key] = maxf(0.0, float(pools.get(key, 0.0)) - cultivated / capacity)
				var a := account(s, owner_type, int(asset["owner_id"]))
				var output := floori(cultivated * float(Rules.get_value("base_yield")))
				e["last_harvest"] = output
				record(s, a, "grain", output, "秋收", day)
				s["chronicle"].append({"day": day, "text": "%s秋收%d石" % [e["name"], output]})
	# Relief before consumption, limited to existing public stocks.
	for h in s["households"]:
		var people := Household.members(s, int(h["id"]))
		var demand := Household.demand(people, day)
		if demand == 0:
			continue
		var a := account(s, "households", int(h["id"]))
		var shortfall := maxi(0, demand - int(a["grain"]))
		if shortfall > 0:
			for b in s["branches"]:
				if b["id"] == h["branch_id"]:
					var public_account := account(s, "clans", int(b["clan_id"]))
					transfer(s, public_account, a, "grain", mini(shortfall, int(public_account.get("grain", 0))), "自动救济")
					break
		var supplied := mini(demand, int(a["grain"]))
		record(s, a, "grain", -supplied, "家庭口粮", day)
		var ratio := float(supplied) / demand
		for p in people:
			Health.feed(p, ratio)
		if supplied < demand:
			s["chronicle"].append({"day": day, "text": "%s缺粮%d石" % [h["name"], demand - supplied]})

static func transfer(s: Dictionary, source: Dictionary, target: Dictionary, resource: String, amount: int, reason: String) -> bool:
	if source.is_empty() or target.is_empty() or source["id"] == target["id"] or resource not in ["cash", "grain"] or amount <= 0 or int(source[resource]) < amount:
		return false
	var day := int(s["day"])
	record(s, source, resource, -amount, reason, day)
	record(s, target, resource, amount, reason, day)
	return true
