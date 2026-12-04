extends RefCounted
## Integer grain (shi), cash (guan), land (mu). No implicit market creation of cash.
const FacilityRules = preload("res://core/facility_rules.gd")
const Anonymous = preload("res://core/anonymous_population.gd")
const Population = preload("res://core/population.gd")
const Health = preload("res://core/health.gd")
const Household = preload("res://core/household.gd")
const Rules = preload("res://core/simulation_rules.gd")
const GRAIN_SCALE = 400
const OWNER_TYPES = ["clans", "branches", "households", "characters", "polities", "local_households"]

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
		for owner in s.get(kind, []):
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

## V6 keeps grain in integer 1/400-shi units (cash and land unchanged).
static func upgrade_units(s: Dictionary) -> Dictionary:
	if s.is_empty() or not s.get("accounts") is Array or not s.get("enterprises") is Array or not s.get("ledger") is Array:
		return {}
	for a in s["accounts"]:
		if not a is Dictionary or not a.get("grain") is int or a["grain"] < 0 or a["grain"] > 22517998136852:
			return {}
		a["grain"] *= GRAIN_SCALE
	for e in s["enterprises"]:
		if not e is Dictionary or not e.get("last_harvest") is int:
			return {}
		e["last_harvest"] *= GRAIN_SCALE
	for entry in s["ledger"]:
		if not entry is Dictionary:
			return {}
		if entry.get("resource") == "grain":
			if not entry.get("delta") is int:
				return {}
			entry["delta"] *= GRAIN_SCALE
	s["schema_version"] = 6
	return s

static func grain_text(units: int) -> String:
	return "%.2f" % (float(units) / GRAIN_SCALE)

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
	var by_house := Household.group_members(s)
	var anonymous_by_house := Anonymous.groups_by_house(s)
	var cohorts_by_house: Dictionary = {}
	for id in by_house:
		cohorts_by_house[id] = Population.cohorts(by_house[id], day)
	if s.get("schema_version", 0) >= 18:
		settle_unified(s, day, cohorts_by_house, anonymous_by_house)
		return
	var pools: Dictionary = {}
	var public_pools: Dictionary = {}
	var clan_by_branch: Dictionary = {}
	var asset_by_id: Dictionary = {}
	var person_by_id: Dictionary = {}
	var fertility: Dictionary = {}
	for resource in s.get("land_resources", []):
		fertility[resource["id"]] = float(resource["fertility"]) / 100.0
	for b in s["branches"]:
		clan_by_branch[b["id"]] = b["clan_id"]
	for a in s["assets"]:
		asset_by_id[a["id"]] = a
	for p in s["characters"]:
		person_by_id[p["id"]] = p
	var public_share := clampf(float(Rules.get_value("public_labor_share")), 0.0, 1.0)
	for h in s["households"]:
		var labor := Population.cohort_labor(cohorts_by_house.get(h["id"], []), day) + Anonymous.labor(anonymous_by_house.get(h["id"], []), day)
		var clan_id := int(clan_by_branch.get(h["branch_id"], -1))
		pools[h["id"]] = labor * (1.0 - public_share)
		public_pools[clan_id] = float(public_pools.get(clan_id, 0.0)) + labor * public_share
	if day % 360 == 270:
		for owner_type in ["households", "clans"]:
			if owner_type == "clans":
				for h in s["households"]:
					var clan_id := int(clan_by_branch.get(h["branch_id"], -1))
					public_pools[clan_id] = float(public_pools.get(clan_id, 0.0)) + float(pools.get(h["id"], 0.0))
			var pool: Dictionary = pools if owner_type == "households" else public_pools
			for e in s["enterprises"]:
				var asset: Dictionary = asset_by_id.get(e["asset_id"], {})
				if asset.is_empty() or asset["owner_kind"] != owner_type:
					continue
				var id := int(asset["owner_id"])
				var capacity := float(Rules.get_value("mu_per_worker"))
				var cultivated := minf(float(asset["area"]), float(pool.get(id, 0.0)) * capacity)
				pool[id] = maxf(0.0, float(pool.get(id, 0.0)) - cultivated / capacity)
				var manager: Dictionary = person_by_id.get(e["manager_id"], {})
				var skill := 50
				if not manager.is_empty() and manager["death_day"] == -1:
					skill = int(manager["skills"][2])
				var efficiency := 0.8 + float(skill) * 0.004
				var output := floori(cultivated * float(Rules.get_value("base_yield")) * efficiency * float(fertility.get(asset["settlement_id"], 1.0)) * FacilityRules.yield_multiplier(e, cultivated) * GRAIN_SCALE)
				var a := account(s, owner_type, id)
				e["last_harvest"] = output
				record(s, a, "grain", output, "秋收", day)
				s["chronicle"].append({"day": day, "text": "%s秋收%s石" % [e["name"], grain_text(output)]})
	# Independent local households do not contribute clan labor or receive clan relief.
	for h in s.get("local_households", []):
		var a := account(s, "local_households", int(h["id"]))
		if day % 360 == 270:
			var capacity := float(h["workers"]) * float(h["health"]) / 100.0 * float(Rules.get_value("mu_per_worker"))
			for enterprise in s["enterprises"]:
				var land: Dictionary = asset_by_id.get(enterprise["asset_id"], {})
				if land.get("owner_kind") != "local_households" or land.get("owner_id") != h["id"]:
					continue
				var cultivated := minf(capacity, float(land["area"]))
				capacity -= cultivated
				var output := floori(cultivated * float(Rules.get_value("base_yield")) * float(fertility.get(land["settlement_id"], 1.0)) * FacilityRules.yield_multiplier(enterprise, cultivated) * GRAIN_SCALE)
				enterprise["last_harvest"] = output
				record(s, a, "grain", output, "民户秋收", day)
		var need := int(h["population"]) * 100
		if need > 0:
			var supplied := mini(need, int(a["grain"]))
			record(s, a, "grain", -supplied, "民户口粮", day)
			h["health"] = clampi(int(h["health"]) + (3 if supplied == need else -5), 0, 100)
	# Compute all claims before distributing a limited public stock proportionally.
	var demands: Dictionary = {}
	var claims: Dictionary = {}
	for h in s["households"]:
		var id := int(h["id"])
		var demand := Population.cohort_demand(cohorts_by_house.get(id, []), day) + Anonymous.demand(anonymous_by_house.get(id, []), day)
		demands[id] = demand
		var shortfall := maxi(0, demand - int(account(s, "households", id)["grain"]))
		if shortfall > 0:
			var clan_id := int(clan_by_branch.get(h["branch_id"], -1))
			if not claims.has(clan_id):
				claims[clan_id] = []
			claims[clan_id].append({"id": id, "need": shortfall, "grant": 0})
	for clan_id in claims:
		var requests: Array = claims[clan_id]
		requests.sort_custom(func(a, b): return a["id"] < b["id"])
		var total := 0
		for request in requests:
			total += int(request["need"])
		var public_account := account(s, "clans", int(clan_id))
		var budget := mini(total, int(public_account.get("grain", 0)))
		var remaining := budget
		for request in requests:
			request["grant"] = floori(float(budget) * int(request["need"]) / total)
			remaining -= int(request["grant"])
		for request in requests:
			if remaining > 0 and request["grant"] < request["need"]:
				request["grant"] += 1
				remaining -= 1
			transfer(s, public_account, account(s, "households", int(request["id"])), "grain", int(request["grant"]), "自动救济")
	for h in s["households"]:
		var id := int(h["id"])
		var demand := int(demands[id])
		if demand == 0:
			continue
		var a := account(s, "households", id)
		var supplied := mini(demand, int(a["grain"]))
		record(s, a, "grain", -supplied, "家庭口粮", day)
		Population.feed(cohorts_by_house.get(id, []), float(supplied) / demand)
		Anonymous.feed(anonymous_by_house.get(id, []), float(supplied) / demand)
		if supplied < demand:
			s["chronicle"].append({"day": day, "text": "%s缺粮%s石" % [h["name"], grain_text(demand - supplied)]})

	settle_storage(s, day)

## Existing accounts retain unlimited baseline storage; grain beyond dedicated
## granary capacity incurs 0.5% monthly spoilage in the new schema.
static func settle_storage(s: Dictionary, day: int) -> void:
	if s.get("schema_version", 0) < 17:
		return
	var assets: Dictionary = {}
	var capacity: Dictionary = {}
	for a in s["assets"]:
		assets[a["id"]] = a
	for enterprise in s["enterprises"]:
		var a: Dictionary = assets.get(enterprise["asset_id"], {})
		if a.is_empty():
			continue
		var key := owner_key(str(a["owner_kind"]), int(a["owner_id"]))
		capacity[key] = int(capacity.get(key, 0)) + FacilityRules.storage_units(enterprise)
	for a in s["accounts"]:
		if a["owner_kind"] not in ["clans", "households", "local_households"]:
			continue
		var key := owner_key(str(a["owner_kind"]), int(a["owner_id"]))
		# Baseline 20 shi per account; no hard storage cap or silent truncation.
		var exposed := maxi(0, int(a["grain"]) - 20 * GRAIN_SCALE - int(capacity.get(key, 0)))
		var loss := floori(float(exposed) * 0.005)
		record(s, a, "grain", -loss, "储粮损耗", day)

static func transfer(s: Dictionary, source: Dictionary, target: Dictionary, resource: String, amount: int, reason: String) -> bool:
	if s.get("schema_version", 0) >= 18 and (source.get("owner_kind") in ["branches", "households", "characters"] or target.get("owner_kind") in ["branches", "households", "characters"]):
		return false
	if source.is_empty() or target.is_empty() or source["id"] == target["id"] or resource not in ["cash", "grain"] or amount <= 0 or int(source[resource]) < amount:
		return false
	var day := int(s["day"])
	record(s, source, resource, -amount, reason, day)
	record(s, target, resource, amount, reason, day)
	return true

## Unified clan resources, local labor pools, direct household nutrition.
static func settle_unified(s: Dictionary, day: int, cohorts: Dictionary, anonymous: Dictionary) -> void:
	var clan_by_branch: Dictionary = {}
	var pools: Dictionary = {}
	var claims: Dictionary = {}
	var asset_by_id: Dictionary = {}
	var fertility: Dictionary = {}
	var person_by_id: Dictionary = {}
	for b in s["branches"]:
		clan_by_branch[b["id"]] = b["clan_id"]
	for a in s["assets"]:
		asset_by_id[a["id"]] = a
	for r in s["land_resources"]:
		fertility[r["id"]] = float(r["fertility"]) / 100.0
	for p in s["characters"]:
		person_by_id[p["id"]] = p
	for h in s["households"]:
		if h.get("closed", false):
			continue
		var id := int(h["id"])
		var clan_id := int(clan_by_branch[h["branch_id"]])
		var key := "%d:%d" % [clan_id, h["settlement_id"]]
		var labor := Population.cohort_labor(cohorts.get(id, []), day) + Anonymous.labor(anonymous.get(id, []), day)
		pools[key] = float(pools.get(key, 0.0)) + labor
		var demand := Population.cohort_demand(cohorts.get(id, []), day) + Anonymous.demand(anonymous.get(id, []), day)
		if demand <= 0:
			continue
		if not claims.has(clan_id):
			claims[clan_id] = []
		claims[clan_id].append({"id": id, "need": demand, "grant": 0})
	if day % 360 == 270:
		var enterprises: Array = s["enterprises"].duplicate()
		enterprises.sort_custom(func(a, b): return a["id"] < b["id"])
		var capacity := float(Rules.get_value("mu_per_worker"))
		for e in enterprises:
			var asset: Dictionary = asset_by_id.get(e["asset_id"], {})
			if asset.get("owner_kind") != "clans":
				continue
			var key := "%d:%d" % [asset["owner_id"], asset["settlement_id"]]
			var cultivated := minf(float(asset["area"]), float(pools.get(key, 0.0)) * capacity)
			pools[key] = maxf(0.0, float(pools.get(key, 0.0)) - cultivated / capacity)
			var manager: Dictionary = person_by_id.get(e["manager_id"], {})
			var skill := 50
			if not manager.is_empty() and manager["death_day"] == -1 and manager["clan_id"] == asset["owner_id"]:
				skill = int(manager["skills"][2])
			var output := floori(cultivated * float(Rules.get_value("base_yield")) * (0.8 + float(skill) * 0.004) * float(fertility.get(asset["settlement_id"], 1.0)) * FacilityRules.yield_multiplier(e, cultivated) * GRAIN_SCALE)
			e["last_harvest"] = output
			record(s, account(s, "clans", int(asset["owner_id"])), "grain", output, "庄园秋收", day)
			s["chronicle"].append({"day": day, "text": "%s秋收%s石" % [e["name"], grain_text(output)]})
	# Independent local households do not contribute clan labor or receive clan relief.
	for h in s.get("local_households", []):
		var a := account(s, "local_households", int(h["id"]))
		if day % 360 == 270:
			var capacity := float(h["workers"]) * float(h["health"]) / 100.0 * float(Rules.get_value("mu_per_worker"))
			for enterprise in s["enterprises"]:
				var land: Dictionary = asset_by_id.get(enterprise["asset_id"], {})
				if land.get("owner_kind") != "local_households" or land.get("owner_id") != h["id"]:
					continue
				var cultivated := minf(capacity, float(land["area"]))
				capacity -= cultivated
				var output := floori(cultivated * float(Rules.get_value("base_yield")) * float(fertility.get(land["settlement_id"], 1.0)) * FacilityRules.yield_multiplier(enterprise, cultivated) * GRAIN_SCALE)
				enterprise["last_harvest"] = output
				record(s, a, "grain", output, "民户秋收", day)
		var need := int(h["population"]) * 100
		if need > 0:
			var supplied := mini(need, int(a["grain"]))
			record(s, a, "grain", -supplied, "民户口粮", day)
			h["health"] = clampi(int(h["health"]) + (3 if supplied == need else -5), 0, 100)
	for clan_id in claims:
		var requests: Array = claims[clan_id]
		requests.sort_custom(func(a, b): return a["id"] < b["id"])
		var total := 0
		for request in requests:
			total += int(request["need"])
		var treasury := account(s, "clans", int(clan_id))
		var budget := mini(total, int(treasury["grain"]))
		var remaining := budget
		for request in requests:
			request["grant"] = mini(remaining, floori(float(budget) * int(request["need"]) / total))
			remaining -= int(request["grant"])
		for request in requests:
			if remaining > 0 and request["grant"] < request["need"]:
				request["grant"] += 1
				remaining -= 1
			var id := int(request["id"])
			var ratio := float(request["grant"]) / int(request["need"])
			Population.feed(cohorts.get(id, []), ratio)
			Anonymous.feed(anonymous.get(id, []), ratio)
		record(s, treasury, "grain", -(budget - remaining), "宗族统一口粮", day)
		if budget < total:
			s["chronicle"].append({"day": day, "text": "宗族%d口粮不足%s石" % [clan_id, grain_text(total - budget)]})
	settle_storage(s, day)
