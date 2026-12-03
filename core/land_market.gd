extends RefCounted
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

static func quote(s: Dictionary, settlement_id: int) -> int:
	var resource := Regions.find_record(s["land_resources"], settlement_id)
	if resource.is_empty():
		return 0
	var pressure := float(used(s, settlement_id)) / float(resource["capacity"])
	return maxi(1, roundi(3.0 * float(resource["fertility"]) / 100.0 * (1.0 + pressure)))

## Only called at creation of a fresh scenario, never on existing saves.
static func seed_new_game(s: Dictionary) -> void:
	if not s["local_households"].is_empty():
		return
	for settlement in s["settlements"]:
		var place := int(settlement["id"])
		var resource := Regions.find_record(s["land_resources"], place)
		for i in range(3):
			var id := next_id(s["local_households"])
			s["local_households"].append({"id": id, "name": "%s民户%d" % [settlement["name"], i + 1], "settlement_id": place, "population": 5, "workers": 3, "health": 90})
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

static func buy(s: Dictionary, asset_id: int, amount: int, buyer_kind: String, buyer_id: int) -> bool:
	var item := listing(s, asset_id)
	if item.is_empty() or not valid_listing(s, item) or amount <= 0 or amount > item["remaining"] or buyer_kind not in ["clans", "local_households"]:
		return false
	var a := Regions.find_record(s["assets"], asset_id)
	var buyer := Economy.account(s, buyer_kind, buyer_id)
	var seller := Economy.account(s, str(item["seller_kind"]), int(item["seller_id"]))
	var owner := Regions.find_record(s[buyer_kind], buyer_id)
	if owner.is_empty():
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
