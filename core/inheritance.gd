extends RefCounted
const Archive = preload("res://core/person_archive.gd")
## Personal estate only; household joint property and clan property are not the deceased's estate.
const Economy = preload("res://core/economy.gd")
const Lineage = preload("res://core/lineage.gd")

static func next_id(s: Dictionary, kind: String) -> int:
	var id := 1
	for item in s[kind]:
		id = maxi(id, int(item["id"]) + 1)
	return id

## Each surviving son or surviving male descendant line receives one share.
## Biological descent for private estate, ritual adoption does not erase biological rights.
static func sons_of(s: Dictionary, p: Dictionary) -> Array:
	var sons: Array = []
	for q in Archive.all(s):
		if q["sex"] == "男" and p["id"] in [q["father_id"], q["mother_id"]] and q["clan_id"] == p["clan_id"]:
			sons.append(q)
	sons.sort_custom(Lineage.son_order)
	return sons

static func has_heirs(s: Dictionary, p: Dictionary, seen: Dictionary) -> bool:
	if seen.has(p["id"]):
		return false
	if Lineage.living(p):
		return true
	var path := seen.duplicate()
	path[p["id"]] = true
	for son in sons_of(s, p):
		if has_heirs(s, son, path):
			return true
	return false

static func allocate_lines(s: Dictionary, p: Dictionary, amount: int, result: Dictionary, seen: Dictionary) -> void:
	if amount <= 0 or seen.has(p["id"]):
		return
	var path := seen.duplicate()
	path[p["id"]] = true
	var lines: Array = []
	for son in sons_of(s, p):
		if has_heirs(s, son, path):
			lines.append(son)
	if lines.is_empty():
		return
	var unit := int(amount / lines.size())
	var remainder := amount % lines.size()
	for i in range(lines.size()):
		var son: Dictionary = lines[i]
		var share := unit + (1 if i < remainder else 0)
		if Lineage.living(son):
			var id := int(son["household_id"])
			result[id] = int(result.get(id, 0)) + share
		else:
			allocate_lines(s, son, share, result, path)

static func shares(s: Dictionary, p: Dictionary, amount: int) -> Dictionary:
	var result: Dictionary = {}
	allocate_lines(s, p, amount, result, {})
	if result.is_empty():
		result[p["household_id"]] = amount
	return result

## Co-resident married or unmarried sons are potential household partition lines.
## Only a non-head son of the current head may claim a share; no repeated claims.
## One share remains for the head/dependents, so joint household assets never all disappear.
static func partition_count(s: Dictionary, h: Dictionary, p: Dictionary) -> int:
	var head := Lineage.person(s, int(h["head_id"]))
	if head.is_empty() or p["father_id"] != head["id"]:
		return 0
	var count := 1
	for q in sons_of(s, head):
		if Lineage.living(q) and q["household_id"] == h["id"] and q["id"] != head["id"]:
			count += 1
	return count

static func settle(s: Dictionary, p: Dictionary) -> void:
	if s.get("schema_version", 0) >= 18:
		return # Clan operational assets never pass through personal inheritance.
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
	s["chronicle"].append({"day": s["day"], "text": "%s个人遗产已按存续子系分配至各家庭；公产及原家庭共有财产不分" % p["name"]})
