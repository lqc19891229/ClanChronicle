extends RefCounted
const Health = preload("res://core/health.gd")
const Anonymous = preload("res://core/anonymous_population.gd")
const Rules = preload("res://core/simulation_rules.gd")
const Economy = preload("res://core/economy.gd")
const Regions = preload("res://core/region_economy.gd")

static func next_id(records: Array) -> int:
	var id := 1
	for record in records:
		id = maxi(id, int(record["id"]) + 1)
	return id

static func used(s: Dictionary, settlement_id: int) -> int:
	var area := 0
	for a in s["assets"]:
		if a["settlement_id"] == settlement_id:
			area += int(a["area"])
	return area

static func upgrade(s: Dictionary) -> Dictionary:
	if s.is_empty():
		return {}
	s["local_households"] = []
	s["land_resources"] = []
	s["land_listings"] = []
	for settlement in s["settlements"]:
		var developed := used(s, int(settlement["id"]))
		s["land_resources"].append({"id": settlement["id"], "capacity": maxi(1000, developed * 2), "fertility": 100})
	s["schema_version"] = 15
	return s

## Schema 16 preserves existing wealth, residents and listed titles.
static func upgrade_development(s: Dictionary) -> Dictionary:
	if s.is_empty():
		return {}
	s["land_projects"] = []
	s["last_land_day"] = int(s["day"]) - int(s["day"]) % 30
	for h in s["local_households"]:
		h["births"] = 0
		h["deaths"] = 0
	s["schema_version"] = 16
	return s

static func reserved(s: Dictionary, settlement_id: int) -> int:
	var total := 0
	for p in s.get("land_projects", []):
		if p["settlement_id"] == settlement_id:
			total += int(p["area"])
	return total

static func available(s: Dictionary, settlement_id: int) -> int:
	var resource := Regions.find_record(s["land_resources"], settlement_id)
	return maxi(0, int(resource.get("capacity", 0)) - used(s, settlement_id) - reserved(s, settlement_id))

static func quote(s: Dictionary, settlement_id: int) -> int:
	var resource := Regions.find_record(s["land_resources"], settlement_id)
	if resource.is_empty():
		return 0
	var pressure := float(used(s, settlement_id)) / float(resource["capacity"])
	var demand := 0.0
	var supply := 0
	for h in s["local_households"]:
		if h["settlement_id"] != settlement_id or h["population"] <= 0:
			continue
		var owned := 0
		for a in s["assets"]:
			if a["owner_kind"] == "local_households" and a["owner_id"] == h["id"] and a["settlement_id"] == settlement_id:
				owned += int(a["area"])
		var desired := maxi(0, int(h["workers"]) * 15 - owned)
		var account := Economy.account(s, "local_households", int(h["id"]))
		demand += minf(float(desired), float(account.get("cash", 0)) / 3.0)
	for item in s["land_listings"]:
		var a := Regions.find_record(s["assets"], int(item["asset_id"]))
		if a.get("settlement_id", -1) == settlement_id:
			supply += int(item["remaining"])
	var market_factor := clampf((demand + 20.0) / (float(supply) + 20.0), 0.6, 1.8)
	return maxi(1, roundi(3.0 * float(resource["fertility"]) / 100.0 * (1.0 + pressure) * market_factor))

## Only called at creation of a fresh scenario, never on existing saves.
static func seed_new_game(s: Dictionary) -> void:
	if not s["local_households"].is_empty():
		return
	for settlement in s["settlements"]:
		var place := int(settlement["id"])
		var resource := Regions.find_record(s["land_resources"], place)
		for i in range(3):
			var id := next_id(s["local_households"])
			s["local_households"].append({"id": id, "name": "%s民户%d" % [settlement["name"], i + 1], "settlement_id": place, "population": 5, "workers": 3, "health": 90, "births": 0, "deaths": 0})
			s["accounts"].append({"id": next_id(s["accounts"]), "owner_kind": "local_households", "owner_id": id, "cash": 30, "grain": 20 * Economy.GRAIN_SCALE})
			var area := mini(40, int(resource["capacity"]) - used(s, place))
			if area <= 0:
				continue
			var asset_id := next_id(s["assets"])
			s["assets"].append({"id": asset_id, "name": "%s民田%d" % [settlement["name"], i + 1], "type": "farmland", "owner_kind": "local_households", "owner_id": id, "settlement_id": place, "area": area})
			s["enterprises"].append({"id": next_id(s["enterprises"]), "name": "%s民田经营" % settlement["name"], "asset_id": asset_id, "manager_id": -1, "policy": "self_farm", "last_harvest": 0, "facilities": []})
			if i == 0:
				s["land_listings"].append({"asset_id": asset_id, "remaining": mini(20, area), "unit_price": quote(s, place), "seller_kind": "local_households", "seller_id": id})

static func listing(s: Dictionary, asset_id: int) -> Dictionary:
	for item in s["land_listings"]:
		if item["asset_id"] == asset_id:
			return item
	return {}

static func valid_listing(s: Dictionary, item: Dictionary) -> bool:
	var a := Regions.find_record(s["assets"], int(item.get("asset_id", -1)))
	return not a.is_empty() and a["owner_kind"] == item.get("seller_kind") and a["owner_id"] == item.get("seller_id") and item.get("remaining", 0) > 0 and item["remaining"] <= a["area"] and item.get("unit_price", 0) > 0

static func prune(s: Dictionary) -> void:
	s["land_listings"] = s.get("land_listings", []).filter(func(item): return valid_listing(s, item))

static func offer(s: Dictionary, asset_id: int, amount: int, seller_kind: String, seller_id: int) -> bool:
	for e in s["enterprises"]:
		if e["asset_id"] != asset_id:
			continue
		for project in s.get("facility_projects", []):
			if project["enterprise_id"] == e["id"]:
				return false
		# Installed facilities stay attached to the original title. Only full sale allowed.
		var land := Regions.find_record(s["assets"], asset_id)
		if not e.get("facilities", []).is_empty() and amount != land.get("area", -1):
			return false
	var a := Regions.find_record(s["assets"], asset_id)
	if a.is_empty() or a["owner_kind"] != seller_kind or a["owner_id"] != seller_id or seller_kind not in ["clans", "local_households"] or amount <= 0 or amount > a["area"] or not listing(s, asset_id).is_empty():
		return false
	var price := quote(s, int(a["settlement_id"]))
	if price <= 0:
		return false
	s["land_listings"].append({"asset_id": asset_id, "remaining": amount, "unit_price": price, "seller_kind": seller_kind, "seller_id": seller_id})
	return true

static func cancel_offer(s: Dictionary, asset_id: int, seller_kind: String, seller_id: int) -> bool:
	var item := listing(s, asset_id)
	if item.is_empty() or item["seller_kind"] != seller_kind or item["seller_id"] != seller_id:
		return false
	s["land_listings"].erase(item)
	return true

static func buy(s: Dictionary, asset_id: int, amount: int, buyer_kind: String, buyer_id: int) -> bool:
	var item := listing(s, asset_id)
	if item.is_empty() or not valid_listing(s, item) or amount <= 0 or amount > item["remaining"] or buyer_kind not in ["clans", "local_households"]:
		return false
	var a := Regions.find_record(s["assets"], asset_id)
	var buyer := Economy.account(s, buyer_kind, buyer_id)
	var seller := Economy.account(s, str(item["seller_kind"]), int(item["seller_id"]))
	var owner := Regions.find_record(s[buyer_kind], buyer_id)
	if owner.is_empty() or (buyer_kind == "local_households" and (owner["population"] <= 0 or owner["settlement_id"] != a["settlement_id"])):
		return false
	for e in s["enterprises"]:
		if e["asset_id"] == asset_id and not e.get("facilities", []).is_empty() and amount != a["area"]:
			return false
	var cost := amount * int(item["unit_price"])
	if not Economy.transfer(s, buyer, seller, "cash", cost, "地产交易"):
		return false
	var manager := int(owner.get("leader_id", -1))
	if amount == a["area"]:
		a["owner_kind"] = buyer_kind
		a["owner_id"] = buyer_id
		for e in s["enterprises"]:
			if e["asset_id"] == asset_id:
				e["manager_id"] = manager
	else:
		a["area"] -= amount
		var parcel := a.duplicate(true)
		parcel["id"] = next_id(s["assets"])
		parcel["area"] = amount
		parcel["owner_kind"] = buyer_kind
		parcel["owner_id"] = buyer_id
		s["assets"].append(parcel)
		s["enterprises"].append({"id": next_id(s["enterprises"]), "name": str(parcel["name"]) + "田庄", "asset_id": parcel["id"], "manager_id": manager, "policy": "self_farm", "last_harvest": 0, "facilities": []})
	item["remaining"] -= amount
	prune(s)
	s["chronicle"].append({"day": s["day"], "text": "%s购地%d亩，支付%d贯" % [owner["name"], amount, cost]})
	return true

## Effective clan public labor, in worker equivalents, restricted to the target settlement.
static func labor(s: Dictionary, clan_id: int, settlement_id: int) -> float:
	var total := 0.0
	var branches: Dictionary = {}
	var homes: Dictionary = {}
	for b in s["branches"]:
		if b["clan_id"] == clan_id:
			branches[b["id"]] = true
	for h in s["households"]:
		if h["settlement_id"] == settlement_id and branches.has(h["branch_id"]) and not h.get("closed", false):
			homes[h["id"]] = true
	for p in s["characters"]:
		if homes.has(p["household_id"]) and p["death_day"] == -1:
			total += Health.labor(p, int(s["day"]))
	for g in s.get("population_groups", []):
		if homes.has(g["household_id"]):
			total += Anonymous.labor([g], int(s["day"]))
	return total if s.get("schema_version", 0) >= 18 else total * clampf(float(Rules.get_value("public_labor_share")), 0.0, 1.0)

static func start_project(s: Dictionary, clan_id: int, settlement_id: int, area: int) -> bool:
	for project in s.get("facility_projects", []):
		if project["clan_id"] == clan_id:
			return false
	# One concurrent project per clan; reserve undeveloped capacity immediately.
	if area <= 0 or area > available(s, settlement_id) or area > 1000000:
		return false
	for p in s["land_projects"]:
		if p["clan_id"] == clan_id:
			return false
	var workers := labor(s, clan_id, settlement_id)
	if workers < 1.0:
		return false
	var account := Economy.account(s, "clans", clan_id)
	var cost := area * 2
	if account.is_empty() or account["cash"] < cost:
		return false
	# Provisional construction input is consumed, not an implicit payment to residents.
	Economy.record(s, account, "cash", -cost, "开荒物料", int(s["day"]))
	s["land_projects"].append({"id": next_id(s["land_projects"]), "clan_id": clan_id, "settlement_id": settlement_id, "area": area, "work_done": 0, "work_required": area * 100, "start_day": s["day"]})
	return true

static func settle_projects(s: Dictionary, day: int) -> void:
	for p in s["land_projects"].duplicate():
		# Autumn harvest retains labor priority; no development work in harvest month.
		if day % 360 == 270 or day <= p["start_day"]:
			continue
		var capacity := floori(labor(s, int(p["clan_id"]), int(p["settlement_id"])) * 500.0)
		p["work_done"] = mini(int(p["work_required"]), int(p["work_done"]) + capacity)
		if p["work_done"] < p["work_required"]:
			continue
		var asset_id := next_id(s["assets"])
		var clan := Regions.find_record(s["clans"], int(p["clan_id"]))
		s["assets"].append({"id": asset_id, "name": "%s新垦田%d" % [clan["name"], asset_id], "type": "farmland", "owner_kind": "clans", "owner_id": clan["id"], "settlement_id": p["settlement_id"], "area": p["area"]})
		s["enterprises"].append({"id": next_id(s["enterprises"]), "name": "%s新垦田庄" % clan["name"], "asset_id": asset_id, "manager_id": clan["leader_id"], "policy": "self_farm", "last_harvest": 0, "facilities": []})
		s["land_projects"].erase(p)
		s["chronicle"].append({"day": day, "text": "%s开垦%d亩完成" % [clan["name"], p["area"]]})

static func settle_residents(s: Dictionary, day: int) -> void:
	# Annual aggregate vital events; no invented individual kinship or spouses.
	if day % 360 != 0:
		return
	for h in s["local_households"]:
		var n := int(h["population"])
		if n <= 0:
			continue
		var health := float(h["health"]) / 100.0
		var deaths := Anonymous.expected_count(n, 0.02 + 0.25 * pow(1.0 - health, 2), int(h["id"]), day, "local_death")
		var births := Anonymous.expected_count(n - deaths, 0.035 * health, int(h["id"]), day, "local_birth")
		h["deaths"] += deaths
		h["births"] += births
		h["population"] = n - deaths + births
		# Aggregate working-age approximation, not immediate child labor.
		h["workers"] = floori(float(h["population"]) * 0.6)

static func settle_market(s: Dictionary, day: int) -> void:
	prune(s)
	# Quarterly local listings: excess land, or a cash-poor household under grain stress.
	if day % 90 == 0:
		for h in s["local_households"]:
			var account := Economy.account(s, "local_households", int(h["id"]))
			var total := int(Economy.summary(s, "local_households", int(h["id"]))["land"])
			var excess := maxi(0, total - int(h["workers"]) * 15)
			var distressed = h["population"] > 0 and account["cash"] < 10 and account["grain"] < h["population"] * 200
			var amount := maxi(excess, 5 if distressed else 0)
			if h["population"] <= 0:
				amount = total
			for a in s["assets"]:
				if amount > 0 and a["owner_kind"] == "local_households" and a["owner_id"] == h["id"] and listing(s, int(a["id"])).is_empty():
					var qty := mini(amount, int(a["area"]))
					if offer(s, int(a["id"]), qty, "local_households", int(h["id"])):
						amount -= qty
		# Snapshot prices so one listing's repricing cannot recursively affect others.
		var prices: Dictionary = {}
		for resource in s["land_resources"]:
			prices[resource["id"]] = quote(s, int(resource["id"]))
		for item in s["land_listings"]:
			var a := Regions.find_record(s["assets"], int(item["asset_id"]))
			item["unit_price"] = prices[a["settlement_id"]]
		# Solvent residents can purchase in their own settlement, retaining 10 guan.
		for h in s["local_households"]:
			if h["population"] <= 0 or h["health"] < 50:
				continue
			var id := int(h["id"])
			var account := Economy.account(s, "local_households", id)
			var shortage := maxi(0, int(h["workers"]) * 15 - int(Economy.summary(s, "local_households", id)["land"]))
			for item in s["land_listings"].duplicate():
				if shortage <= 0:
					break
				if not valid_listing(s, item) or (item["seller_kind"] == "local_households" and item["seller_id"] == id):
					continue
				var a := Regions.find_record(s["assets"], int(item["asset_id"]))
				if a["settlement_id"] != h["settlement_id"]:
					continue
				var budget := maxi(0, int(account["cash"]) - 10)
				var qty := mini(shortage, mini(int(item["remaining"]), int(budget / int(item["unit_price"]))))
				if qty > 0 and buy(s, int(item["asset_id"]), qty, "local_households", id):
					shortage -= qty

static func settle(s: Dictionary, day: int) -> void:
	if day % 30 != 0 or day <= int(s.get("last_land_day", 0)):
		return
	s["last_land_day"] = day
	settle_residents(s, day)
	settle_projects(s, day)
	settle_market(s, day)

static func validate_development(s: Dictionary) -> bool:
	if not s.get("land_projects") is Array or not s.get("last_land_day") is int or s["last_land_day"] < 0 or s["last_land_day"] > s["day"] or s["last_land_day"] % 30 != 0:
		return false
	var ids: Dictionary = {}
	var clans: Dictionary = {}
	for p in s["land_projects"]:
		if not p is Dictionary:
			return false
		for key in ["id", "clan_id", "settlement_id", "area", "work_done", "work_required", "start_day"]:
			if not p.get(key) is int:
				return false
		if p["id"] <= 0 or ids.has(p["id"]) or clans.has(p["clan_id"]) or Regions.find_record(s["clans"], int(p["clan_id"])).is_empty() or Regions.find_record(s["land_resources"], int(p["settlement_id"])).is_empty():
			return false
		if p["area"] <= 0 or p["area"] > 1000000 or p["work_required"] != p["area"] * 100 or p["work_done"] < 0 or p["work_done"] >= p["work_required"] or p["start_day"] < 0 or p["start_day"] > s["day"]:
			return false
		ids[p["id"]] = true
		clans[p["clan_id"]] = true
	for resource in s["land_resources"]:
		if used(s, int(resource["id"])) + reserved(s, int(resource["id"])) > resource["capacity"]:
			return false
	for h in s["local_households"]:
		for key in ["births", "deaths"]:
			if not h.get(key) is int or h[key] < 0:
				return false
	return true

static func validate(s: Dictionary) -> bool:
	for key in ["local_households", "land_resources", "land_listings"]:
		if not s.get(key) is Array:
			return false
	var seen: Dictionary = {}
	for resource in s["land_resources"]:
		if not resource is Dictionary:
			return false
		for key in ["id", "capacity", "fertility"]:
			if not resource.get(key) is int:
				return false
		var id := int(resource["id"])
		if seen.has(id) or Regions.find_record(s["settlements"], id).is_empty() or resource["capacity"] <= 0 or resource["capacity"] < used(s, id) or resource["fertility"] < 1 or resource["fertility"] > 200:
			return false
		seen[id] = true
	if seen.size() != s["settlements"].size():
		return false
	for h in s["local_households"]:
		if not h is Dictionary or not h.get("name") is String:
			return false
		for key in ["id", "settlement_id", "population", "workers", "health"]:
			if not h.get(key) is int:
				return false
		if not seen.has(h["settlement_id"]) or h["population"] < 0 or h["workers"] < 0 or h["workers"] > h["population"] or h["health"] < 0 or h["health"] > 100:
			return false
	var listed: Dictionary = {}
	for item in s["land_listings"]:
		if not item is Dictionary:
			return false
		for key in ["asset_id", "remaining", "unit_price", "seller_id"]:
			if not item.get(key) is int:
				return false
		if item.get("seller_kind") not in ["clans", "local_households"] or listed.has(item["asset_id"]) or not valid_listing(s, item):
			return false
		listed[item["asset_id"]] = true
	return true
