extends RefCounted
## Personal estate only; household joint property and clan property are not the deceased's estate.
const Economy = preload("res://core/economy.gd")
const Lineage = preload("res://core/lineage.gd")

static func next_id(s: Dictionary, kind: String) -> int:
	var id := 1
	for item in s[kind]:
		id = maxi(id, int(item["id"]) + 1)
	return id

static func eligible_sons(s: Dictionary, p: Dictionary) -> Array:
	var sons: Array = []
	for q in s["characters"]:
		if Lineage.living(q) and q["sex"] == "男" and p["id"] in [q["father_id"], q["mother_id"]] and q["clan_id"] == p["clan_id"]:
			sons.append(q)
	sons.sort_custom(Lineage.son_order)
	return sons

static func shares(s: Dictionary, p: Dictionary, amount: int) -> Dictionary:
	var result: Dictionary = {}
	var sons := eligible_sons(s, p)
	if sons.is_empty():
		result[p["household_id"]] = amount
		return result
	var unit := int(amount / sons.size())
	var remainder := amount % sons.size()
	for i in range(sons.size()):
		var id := int(sons[i]["household_id"])
		result[id] = int(result.get(id, 0)) + unit + (1 if i < remainder else 0)
	return result

static func settle(s: Dictionary, p: Dictionary) -> void:
	var source := Economy.account(s, "characters", int(p["id"]))
	for resource in ["cash", "grain"]:
		var distribution := shares(s, p, int(source[resource]))
		for id in distribution:
			Economy.transfer(s, source, Economy.account(s, "households", int(id)), resource, int(distribution[id]), "个人遗产诸子分配")
	for asset in s["assets"].duplicate():
		if asset["owner_kind"] != "characters" or asset["owner_id"] != p["id"]:
			continue
		var distribution := shares(s, p, int(asset["area"]))
		var first := true
		for id in distribution:
			var area := int(distribution[id])
			if area <= 0:
				continue
			var part: Dictionary = asset if first else asset.duplicate(true)
			if not first:
				part["id"] = next_id(s, "assets")
				s["assets"].append(part)
			part["owner_kind"] = "households"
			part["owner_id"] = id
			part["area"] = area
			# Existing enterprise follows first parcel, new parcels get independent enterprises.
			if not first:
				s["enterprises"].append({"id": next_id(s, "enterprises"), "name": str(part["name"]), "asset_id": part["id"], "manager_id": -1, "policy": "self_farm", "last_harvest": 0, "facilities": []})
			first = false
	s["chronicle"].append({"day": s["day"], "text": "%s个人遗产已按存活儿子分配至其家庭；公产及原家庭共有财产不分" % p["name"]})
