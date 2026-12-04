extends RefCounted
## Schema 17 to 18 operational ownership migration.
const Economy = preload("res://core/economy.gd")
const Archive = preload("res://core/person_archive.gd")

## Resolve membership through canonical kinship, never through shared settlement.
static func membership(s: Dictionary) -> Dictionary:
	var result: Dictionary = {}
	var branch_clan: Dictionary = {}
	for b in s["branches"]:
		branch_clan[b["id"]] = int(b["clan_id"])
		result[Economy.owner_key("branches", int(b["id"]))] = int(b["clan_id"])
	for h in s["households"]:
		var clan_id := int(branch_clan.get(h["branch_id"], -1))
		result[Economy.owner_key("households", int(h["id"]))] = clan_id
	for p in Archive.all(s):
		result[Economy.owner_key("characters", int(p["id"]))] = int(p["clan_id"])
	return result

static func totals(s: Dictionary) -> Dictionary:
	var result := {"cash": 0, "grain": 0, "land": 0}
	for a in s["accounts"]:
		result["cash"] += int(a["cash"])
		result["grain"] += int(a["grain"])
	for a in s["assets"]:
		result["land"] += int(a["area"])
	return result

## Pure, atomic preparation of a candidate from an already validated Schema 17 world.
## Historical accounts and ledger IDs remain. All existing clan-associated operational
## cash, grain and farmland are pooled; independent residents and states are untouched.
## Personal allowances are a future separate attribute, not a second resource balance.
## Returns {} for unresolvable membership or a failed conservation check.
static func prepare(s: Dictionary) -> Dictionary:
	if s.get("schema_version") != 17:
		return {}
	var candidate := s.duplicate(true)
	var members := membership(candidate)
	var before := totals(candidate)
	var clan_accounts: Dictionary = {}
	var clan_ids: Dictionary = {}
	for clan in candidate["clans"]:
		clan_ids[int(clan["id"])] = true
	for account in candidate["accounts"]:
		if account["owner_kind"] == "clans":
			clan_accounts[int(account["owner_id"])] = account
	for clan_id in clan_ids:
		if not clan_accounts.has(clan_id):
			return {}
	for owner in members:
		if not clan_ids.has(members[owner]):
			return {}
	for a in candidate["accounts"]:
		if a["owner_kind"] not in ["branches", "households", "characters"]:
			continue
		var key := Economy.owner_key(str(a["owner_kind"]), int(a["owner_id"]))
		if not members.has(key):
			return {}
		var target: Dictionary = clan_accounts[members[key]]
		for resource in ["cash", "grain"]:
			var amount := int(a[resource])
			if amount < 0 or int(target[resource]) > 9007199254740991 - amount:
				return {}
			if amount > 0 and not Economy.transfer(candidate, a, target, resource, amount, "统一经营迁移"):
				return {}
	for asset in candidate["assets"]:
		if asset["owner_kind"] not in ["branches", "households", "characters"]:
			continue
		var key := Economy.owner_key(str(asset["owner_kind"]), int(asset["owner_id"]))
		if not members.has(key):
			return {}
		asset["owner_kind"] = "clans"
		asset["owner_id"] = members[key]
	# Do not change manager slots, production history, facilities or land capacity.
	# Existing listings are only issued by clans/local households, so their seller
	# identity remains unchanged. No household-owned listing is silently accepted.
	if totals(candidate) != before:
		return {}
	for a in candidate["accounts"]:
		if a["owner_kind"] in ["branches", "households", "characters"] and (a["cash"] != 0 or a["grain"] != 0):
			return {}
	candidate["chronicle"].append({"day": candidate["day"], "text": "宗族经营资产归集；原账户及产业记录保留"})
	return candidate

static func unified(s: Dictionary) -> bool:
	for a in s["accounts"]:
		if a["owner_kind"] in ["branches", "households", "characters"] and (a["cash"] != 0 or a["grain"] != 0):
			return false
	for a in s["assets"]:
		if a["owner_kind"] in ["branches", "households", "characters"]:
			return false
	return true
