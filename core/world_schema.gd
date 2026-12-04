extends RefCounted
## Schema v2: independent polity, administrative geography and kinship.
const VERSION = 19
const Abilities = preload("res://core/person_abilities.gd")
const Legacy = preload("res://core/clan_legacy.gd")
const ClanMigration = preload("res://core/clan_economy_migration.gd")
const Facilities = preload("res://core/facility_construction.gd")
const Land = preload("res://core/land_market.gd")
const Archive = preload("res://core/person_archive.gd")
const Anonymous = preload("res://core/anonymous_population.gd")
const Population = preload("res://core/population.gd")
const Marriage = preload("res://core/marriage.gd")
const Lineage = preload("res://core/lineage.gd")
const Regions = preload("res://core/region_economy.gd")
const Life = preload("res://core/lifecycle.gd")
const Economy = preload("res://core/economy.gd")
const Registry = preload("res://core/entity_registry.gd")

static func migrate(raw: Dictionary) -> Dictionary:
	var normalized: Dictionary = normalize_json(raw)
	if normalized.get("schema_version") == VERSION:
		return normalized
	if normalized.get("schema_version") == 18:
		if not validate_v17(normalized) or not ClanMigration.unified(normalized) or not valid_clan_managers(normalized):
			return {}
		var upgraded := Abilities.upgrade(normalized)
		return upgraded if validate(upgraded) else {}
	var old := migrate_v17(normalized)
	if old.is_empty() or not validate_v17(old):
		return {}
	var next := ClanMigration.prepare(old)
	if next.is_empty():
		return {}
	next["schema_version"] = 18
	# Normalize only invalid historical clan-manager appointments; retain valid appointments.
	if not valid_clan_managers(next):
		Life.repair_heads(next)
	if not validate_v17(next) or not ClanMigration.unified(next) or not valid_clan_managers(next):
		return {}
	next = Abilities.upgrade(next)
	return next if validate(next) else {}

static func migrate_v17(raw: Dictionary) -> Dictionary:
	var s: Dictionary = normalize_json(raw)
	var version = s.get("schema_version", -1)
	if not valid_int(version):
		return {}
	version = int(version)
	if version == 17:
		return s
	if version == 16:
		return Facilities.upgrade(s) if validate_v6(s) and Regions.validate(s) and Lineage.validate(s) and Marriage.validate(s) and Lineage.validate_adoption(s) and Population.validate(s) and Anonymous.validate(s) and Land.validate(s) and Land.validate_development(s) else {}
	if version == 15:
		return Facilities.upgrade(Land.upgrade_development(s)) if validate_v6(s) and Regions.validate(s) and Lineage.validate(s) and Marriage.validate(s) and Lineage.validate_adoption(s) and Population.validate(s) and Anonymous.validate(s) and Land.validate(s) else {}
	if version == 14:
		return Facilities.upgrade(Land.upgrade_development(Land.upgrade(s))) if validate_v6(s) and Regions.validate(s) and Lineage.validate(s) and Marriage.validate(s) and Lineage.validate_adoption(s) and Population.validate(s) and Anonymous.validate(s) else {}
	if version == 13:
		return Facilities.upgrade(Land.upgrade_development(Land.upgrade(Archive.upgrade(s)))) if validate_v6(s) and Regions.validate(s) and Lineage.validate(s) and Marriage.validate(s) and Lineage.validate_adoption(s) and Population.validate(s) and Anonymous.validate(s) else {}
	if version == 12:
		return Facilities.upgrade(Land.upgrade_development(Land.upgrade(Archive.upgrade(Anonymous.upgrade(s))))) if validate_v6(s) and Regions.validate(s) and Lineage.validate(s) and Marriage.validate(s) and Lineage.validate_adoption(s) and Population.validate(s) else {}
	if version == 11:
		return Facilities.upgrade(Land.upgrade_development(Land.upgrade(Archive.upgrade(Anonymous.upgrade(Population.migrate(s)))))) if validate_v6(s) and Regions.validate(s) and Lineage.validate(s) and Marriage.validate(s) and Lineage.validate_adoption(s) else {}
	if version == 10:
		return Facilities.upgrade(Land.upgrade_development(Land.upgrade(Archive.upgrade(Anonymous.upgrade(Population.migrate(Lineage.upgrade_adoption(s))))))) if validate_v6(s) and Regions.validate(s) and Lineage.validate(s) and Marriage.validate(s) else {}
	if version == 9:
		return Facilities.upgrade(Land.upgrade_development(Land.upgrade(Archive.upgrade(Anonymous.upgrade(Population.migrate(Lineage.upgrade_adoption(Marriage.migrate(s)))))))) if validate_v6(s) and Regions.validate(s) and Lineage.validate(s) else {}
	if version == 8:
		return Facilities.upgrade(Land.upgrade_development(Land.upgrade(Archive.upgrade(Anonymous.upgrade(Population.migrate(Lineage.upgrade_adoption(Marriage.migrate(Lineage.migrate(s))))))))) if validate_v6(s) and Regions.validate(s) else {}
	if version in [6, 7]:
		return Facilities.upgrade(Land.upgrade_development(Land.upgrade(Archive.upgrade(Anonymous.upgrade(Population.migrate(Lineage.upgrade_adoption(Marriage.migrate(Lineage.migrate(Regions.migrate(s)))))))))) if validate_v6(s) else {}
	if version == 5:
		return upgrade_v6(s)
	if version == 4:
		return upgrade_v6(Life.upgrade_health(s))
	if version == 3:
		return upgrade_v6(Life.upgrade_health(Life.migrate(s)))
	if version == 2:
		return upgrade_v6(Life.upgrade_health(Life.migrate(Economy.migrate(s)))) if validate_legacy(s) else {}
	if version != 1 or not s.get("clan") is Dictionary:
		return {}
	for key in ["branches", "households", "characters", "ancestors"]:
		if not s.get(key) is Array:
			return {}
		for record in s[key]:
			if not record is Dictionary:
				return {}
	var clan: Dictionary = s["clan"]
	var clan_id = clan.get("id", -1)
	s["polities"] = [{"id": 1, "name": "大梁", "capital_settlement_id": -1}]
	s["regions"] = []
	var names := ["青州", "清河郡", "清河县", "东乡"]
	var levels := ["zhou", "jun", "xian", "xiang"]
	for i in range(4):
		s["regions"].append({"id": i + 1, "name": names[i], "level": levels[i], "parent_id": -1 if i == 0 else i, "legal_polity_id": 1, "controlling_polity_id": 1})
	s["settlements"] = [{"id": 1, "name": "沈家村", "region_id": 4}]
	clan["home_settlement_id"] = 1
	s["clans"] = [clan]
	s["player_clan_id"] = clan_id
	s.erase("clan")
	for b in s["branches"]:
		b["clan_id"] = clan_id
	for h in s["households"]:
		h["settlement_id"] = 1
	for p in s["characters"]:
		p["clan_id"] = clan_id
		p["settlement_id"] = 1
	s["schema_version"] = 2
	return upgrade_v6(Life.upgrade_health(Life.migrate(Economy.migrate(s)))) if validate_legacy(s) else {}

static func upgrade_v6(s: Dictionary) -> Dictionary:
	var result := Economy.upgrade_units(s)
	if result.is_empty():
		return {}
	# Old saves may contain vacant/underage office holders; repair only after structural validation.
	if not validate_base(result):
		return {}
	for e in result["enterprises"]:
		if not e.has("asset_id") or not e.has("manager_id"):
			return {}
		if Life.lookup(result, "assets", int(e["asset_id"])).is_empty():
			return {}
	Life.repair_heads(result)
	return Facilities.upgrade(Land.upgrade_development(Land.upgrade(Archive.upgrade(Anonymous.upgrade(Population.migrate(Lineage.upgrade_adoption(Marriage.migrate(Lineage.migrate(Regions.migrate(result)))))))))) if validate_v6(result) else {}

## Godot JSON parses numbers as floats. Normalize whole numbers before
## array membership, ID comparison and schema migration.
static func normalize_json(value: Variant) -> Variant:
	if value is Dictionary:
		var result: Dictionary = {}
		for key in value:
			result[key] = normalize_json(value[key])
		return result
	if value is Array:
		var result: Array = []
		for item in value:
			result.append(normalize_json(item))
		return result
	if value is float and is_finite(value) and absf(value) < 9007199254740992.0 and value == floorf(value):
		return int(value)
	return value

static func validate_legacy(s: Dictionary) -> bool:
	if not validate_base(s):
		push_warning("validate_legacy: if not validate_base(s):")
		return false
	for kind in Economy.OWNER_TYPES:
		for owner in s.get(kind, []):
			for key in ["cash", "grain", "land"]:
				if (kind in ["clans", "households"] or owner.has(key)) and (not valid_int(owner.get(key)) or owner[key] < 0):
					push_warning("validate_legacy: if (kind in [\"clans\", \"households\"] or owner.has(key)) and (not valid_int(owner.get(key)) or owner[key] < 0):")
					return false
	return true

static func valid_int(value: Variant) -> bool:
	return value is int or (value is float and is_finite(value) and absf(value) < 9007199254740992.0 and value == floorf(value))

static func validate_base(s: Dictionary) -> bool:
	if not valid_int(s.get("schema_version")) or int(s["schema_version"]) not in [2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19] or not valid_int(s.get("day")) or s["day"] < 0:
		push_warning("validate_base: if not valid_int(s.get(\"schema_version\")) or int(s[\"schema_version\"]) not in [2, 3] or not valid_int(s.get(\"day\")) or s[\"day\"] < 0:")
		return false
	for key in ["polities", "regions", "settlements", "clans", "branches", "households", "characters", "ancestors"]:
		if not s.get(key) is Array:
			push_warning("validate_base: if not s.get(key) is Array:")
			return false
	if s.get("schema_version") >= 14 and not Archive.validate(s):
		return false
	var registry = Registry.new()
	if not registry.rebuild(s):
		push_warning("validate_base: if not registry.rebuild(s):")
		return false
	if not valid_int(s.get("player_clan_id")) or registry.find("clans", int(s["player_clan_id"])).is_empty():
		push_warning("validate_base: if not valid_int(s.get(\"player_clan_id\")) or registry.find(\"clans\", int(s[\"player_clan_id\"])).is_empty():")
		return false
	for r in s["regions"]:
		if not r.get("level") in ["zhou", "jun", "xian", "xiang", "li"]:
			push_warning("validate_base: if not r.get(\"level\") in [\"zhou\", \"jun\", \"xian\", \"xiang\", \"li\"]:")
			return false
		for key in ["parent_id", "legal_polity_id", "controlling_polity_id"]:
			if not valid_int(r.get(key)):
				push_warning("validate_base: if not valid_int(r.get(key)):")
				return false
		for key in ["legal_polity_id", "controlling_polity_id"]:
			if int(r[key]) != -1 and registry.find("polities", int(r[key])).is_empty():
				push_warning("validate_base: if int(r[key]) != -1 and registry.find(\"polities\", int(r[key])).is_empty():")
				return false
		var visited: Dictionary = {}
		var current: Dictionary = r
		while not current.is_empty():
			var id := int(current["id"])
			if visited.has(id) or not valid_int(current.get("parent_id")):
				push_warning("validate_base: if visited.has(id) or not valid_int(current.get(\"parent_id\")):")
				return false
			visited[id] = true
			var parent := int(current["parent_id"])
			if parent == -1:
				break
			current = registry.find("regions", parent)
			if current.is_empty():
				push_warning("validate_base: if current.is_empty():")
				return false
	for settlement in s["settlements"]:
		if not valid_int(settlement.get("region_id")) or registry.find("regions", int(settlement["region_id"])).is_empty():
			push_warning("validate_base: if not valid_int(settlement.get(\"region_id\")) or registry.find(\"regions\", int(settlement[\"region_id\"])).is_empty():")
			return false
	for b in s["branches"]:
		if not valid_int(b.get("clan_id")) or registry.find("clans", int(b["clan_id"])).is_empty():
			push_warning("validate_base: if not valid_int(b.get(\"clan_id\")) or registry.find(\"clans\", int(b[\"clan_id\"])).is_empty():")
			return false
		if not valid_int(b.get("head_id")):
			push_warning("validate_base: if not valid_int(b.get(\"head_id\")):")
			return false
		var head: Dictionary = registry.find("characters", int(b["head_id"]))
		if b["head_id"] != -1 and head.get("branch_id") != b["id"]:
			push_warning("validate_base: if head.get(\"branch_id\") != b[\"id\"]:")
			return false
	for h in s["households"]:
		for key in ["branch_id", "settlement_id", "head_id"]:
			if not valid_int(h.get(key)):
				push_warning("validate_base: if not valid_int(h.get(key)):")
				return false
		if registry.find("branches", int(h["branch_id"])).is_empty() or registry.find("settlements", int(h["settlement_id"])).is_empty():
			push_warning("validate_base: if registry.find(\"branches\", int(h[\"branch_id\"])).is_empty() or registry.find(\"settlements\", int(h[\"settlement_id\"])).is_empty():")
			return false
		if h["head_id"] != -1 and registry.find("characters", int(h["head_id"])).get("household_id") != h["id"]:
			push_warning("validate_base: if registry.find(\"characters\", int(h[\"head_id\"])).get(\"household_id\") != h[\"id\"]:")
			return false
	for c in s["clans"]:
		for key in ["leader_id", "home_settlement_id"]:
			if not valid_int(c.get(key)):
				push_warning("validate_base: if not valid_int(c.get(key)):")
				return false
		if (c["leader_id"] != -1 and registry.find("characters", int(c["leader_id"])).get("clan_id") != c["id"]) or registry.find("settlements", int(c["home_settlement_id"])).is_empty():
			push_warning("validate_base: if registry.find(\"characters\", int(c[\"leader_id\"])).get(\"clan_id\") != c[\"id\"] or registry.find(\"settlements\", int(c[\"home_settlement_id\"])).is_empty():")
			return false
		if not c.get("name") is String or not c.get("location") is String:
			push_warning("validate_base: if not c.get(\"name\") is String or not c.get(\"location\") is String:")
			return false
	for p in Archive.all(s):
		for key in ["birth_day", "clan_id", "branch_id", "household_id", "settlement_id", "father_id", "mother_id", "spouse_id"]:
			if not valid_int(p.get(key)):
				push_warning("validate_base: if not valid_int(p.get(key)):")
				return false
		if p["birth_day"] > s["day"]:
			push_warning("validate_base: if p[\"birth_day\"] > s[\"day\"]:")
			return false
		for key in ["name", "sex", "occupation"]:
			if not p.get(key) is String:
				push_warning("validate_base: if not p.get(key) is String:")
				return false
		if s["schema_version"] >= 4 and (not valid_int(p.get("death_day")) or p["death_day"] < -1 or p["death_day"] > s["day"]):
			return false
		if s["schema_version"] >= 5:
			for key in ["health", "nutrition"]:
				if not valid_int(p.get(key)) or p[key] < 0 or p[key] > 100:
					return false
		if s["schema_version"] >= 6 and p["death_day"] != -1 and p["death_day"] < p["birth_day"]:
			return false
		var b: Dictionary = registry.find("branches", int(p["branch_id"]))
		var h: Dictionary = registry.find("households", int(p["household_id"]))
		if b.get("clan_id") != p["clan_id"] or h.get("branch_id") != p["branch_id"] or registry.find("settlements", int(p["settlement_id"])).is_empty():
			push_warning("validate_base: if b.get(\"clan_id\") != p[\"clan_id\"] or h.get(\"branch_id\") != p[\"branch_id\"] or registry.find(\"settlements\", int(p[\"settlement_id\"])).is_empty():")
			return false
		if s["schema_version"] >= 19:
			if not Abilities.validate_person(p):
				return false
		else:
			if not p.get("skills") is Array or p["skills"].size() != 6:
				return false
			for skill in p["skills"]:
				if not valid_int(skill) or skill < 0 or skill > 100:
					return false
		for key in ["father_id", "mother_id", "spouse_id"]:
			var relative := int(p[key])
			if relative == int(p["id"]) or (relative != -1 and registry.find("characters", relative).is_empty()):
				push_warning("validate_base: if relative == int(p[\"id\"]) or (relative != -1 and registry.find(\"characters\", relative).is_empty()):")
				return false
		if s["schema_version"] >= 6:
			if h.get("settlement_id") != p["settlement_id"] or (h.get("closed", false) and p["death_day"] == -1):
				return false
			for parent_key in ["father_id", "mother_id"]:
				var parent: Dictionary = registry.find("characters", int(p[parent_key]))
				if parent.has("birth_day") and int(parent["birth_day"]) >= int(p["birth_day"]):
					return false
			if p["spouse_id"] != -1 and (p["death_day"] != -1 or registry.find("characters", int(p["spouse_id"])).get("death_day", 0) != -1):
				return false
		if int(p["spouse_id"]) != -1 and registry.find("characters", int(p["spouse_id"])).get("spouse_id") != p["id"]:
			push_warning("validate_base: if int(p[\"spouse_id\"]) != -1 and registry.find(\"characters\", int(p[\"spouse_id\"])).get(\"spouse_id\") != p[\"id\"]:")
			return false
	return true

static func validate(s: Dictionary) -> bool:
	return s.get("schema_version") == VERSION and validate_v17(s) and ClanMigration.unified(s) and valid_clan_managers(s) and Legacy.validate(s)

## Current ownership policy: clan managers must belong to the owning clan.
static func valid_clan_managers(s: Dictionary) -> bool:
	var owners: Dictionary = {}
	var people: Dictionary = {}
	for a in s["assets"]:
		if a["owner_kind"] == "clans":
			owners[a["id"]] = a["owner_id"]
	for p in s["characters"]:
		people[p["id"]] = p["clan_id"]
	for e in s["enterprises"]:
		if owners.has(e["asset_id"]) and e["manager_id"] != -1 and people.get(e["manager_id"], -1) != owners[e["asset_id"]]:
			return false
	return true

static func validate_v17(s: Dictionary) -> bool:
	return s.get("schema_version") in [17, 18, 19] and validate_v6(s) and Regions.validate(s) and Lineage.validate(s) and Marriage.validate(s) and Lineage.validate_adoption(s) and Population.validate(s) and Anonymous.validate(s) and Land.validate(s) and Land.validate_development(s) and Facilities.validate(s)

static func validate_v6(s: Dictionary) -> bool:
	if s.get("schema_version") not in [6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19] or not validate_base(s):
		push_warning("validate: if s.get(\"schema_version\") != VERSION or not validate_base(s):")
		return false
	if not valid_int(s.get("last_lifecycle_day")) or s["last_lifecycle_day"] < 0 or s["last_lifecycle_day"] > s["day"] or int(s["last_lifecycle_day"]) % 30 != 0:
		return false
	for key in ["accounts", "assets", "enterprises", "ledger", "chronicle"]:
		if not s.get(key) is Array:
			push_warning("validate: if not s.get(key) is Array:")
			return false
	if not valid_int(s.get("last_economy_day")) or s["last_economy_day"] < 0 or s["last_economy_day"] > s["day"] or int(s["last_economy_day"]) % 30 != 0:
		push_warning("validate: if not valid_int(s.get(\"last_economy_day\")) or s[\"last_economy_day\"] < 0 or s[\"last_economy_day\"] > s[\"day\"] or int(s[\"last_economy_day\"]) % 30 != 0:")
		return false
	var registry = Registry.new()
	registry.rebuild(s)
	for spec in [["households", "head_id"], ["branches", "head_id"], ["clans", "leader_id"]]:
		for org in s[spec[0]]:
			var id := int(org[spec[1]])
			if id == -1:
				continue
			var leader: Dictionary = registry.find("characters", id)
			if leader.is_empty() or int(leader.get("death_day", 0)) != -1 or int(s["day"]) - int(leader["birth_day"]) < 18 * 360:
				return false
	var owners: Dictionary = {}
	var account_ids: Dictionary = {}
	for a in s["accounts"]:
		if not a is Dictionary:
			push_warning("validate: if not a is Dictionary:")
			return false
		for key in ["id", "owner_id", "cash", "grain"]:
			if not valid_int(a.get(key)) or a[key] < 0:
				push_warning("validate: if not valid_int(a.get(key)) or a[key] < 0:")
				return false
		if a["id"] == 0 or a.get("owner_kind") not in Economy.OWNER_TYPES:
			push_warning("validate: if a[\"id\"] == 0 or a.get(\"owner_kind\") not in Economy.OWNER_TYPES:")
			return false
		var kind := str(a["owner_kind"])
		var id := int(a["owner_id"])
		var owner := Economy.owner_key(kind, id)
		if owners.has(owner) or account_ids.has(int(a["id"])) or registry.find(kind, id).is_empty():
			push_warning("validate: if owners.has(owner) or account_ids.has(int(a[\"id\"])) or registry.find(kind, id).is_empty():")
			return false
		owners[owner] = true
		account_ids[int(a["id"])] = true
	for kind in Economy.OWNER_TYPES:
		for entity in (Archive.all(s) if kind == "characters" else s.get(kind, [])):
			if not owners.has(Economy.owner_key(kind, int(entity["id"]))):
				push_warning("validate: if not owners.has(Economy.owner_key(kind, int(entity[\"id\"]))):")
				return false
			for key in ["cash", "grain", "land"]:
				if entity.has(key):
					push_warning("validate: if entity.has(key):")
					return false
	var assets: Dictionary = {}
	for a in s["assets"]:
		if not a is Dictionary:
			push_warning("validate: if not a is Dictionary:")
			return false
		for key in ["id", "owner_id", "settlement_id", "area"]:
			if not valid_int(a.get(key)):
				push_warning("validate: if not valid_int(a.get(key)):")
				return false
		if a["id"] <= 0 or a["area"] <= 0 or assets.has(int(a["id"])) or a.get("type") != "farmland" or not a.get("name") is String:
			push_warning("validate: if a[\"id\"] <= 0 or a[\"area\"] <= 0 or assets.has(int(a[\"id\"])) or a.get(\"type\") != \"farmland\" or not a.get(\"name\") is String:")
			return false
		if not owners.has(Economy.owner_key(str(a.get("owner_kind")), int(a["owner_id"]))) or registry.find("settlements", int(a["settlement_id"])).is_empty():
			push_warning("validate: if not owners.has(Economy.owner_key(str(a.get(\"owner_kind\")), int(a[\"owner_id\"]))) or registry.find(\"settlements\", int(a[\"settlement_id\"])).is_empty():")
			return false
		assets[int(a["id"])] = true
	var operated: Dictionary = {}
	var enterprises: Dictionary = {}
	for e in s["enterprises"]:
		if not e is Dictionary:
			push_warning("validate: if not e is Dictionary:")
			return false
		for key in ["id", "asset_id", "manager_id", "last_harvest"]:
			if not valid_int(e.get(key)):
				push_warning("validate: if not valid_int(e.get(key)):")
				return false
		if e["id"] <= 0 or e["last_harvest"] < 0 or enterprises.has(int(e["id"])) or operated.has(int(e["asset_id"])) or not assets.has(int(e["asset_id"])):
			push_warning("validate: if e[\"id\"] <= 0 or e[\"last_harvest\"] < 0 or enterprises.has(int(e[\"id\"])) or operated.has(int(e[\"asset_id\"])) or not assets.has(int(e[\"asset_id\"])):")
			return false
		if e.get("policy") != "self_farm" or not e.get("name") is String:
			push_warning("validate: if e.get(\"policy\") != \"self_farm\" or not e.get(\"name\") is String:")
			return false
		if e["manager_id"] != -1 and not s["characters"].any(func(p): return p["id"] == e["manager_id"] and p["death_day"] == -1 and s["day"] - p["birth_day"] >= 18 * 360):
			push_warning("validate: if e[\"manager_id\"] != -1 and not s[\"characters\"].any(func(p): return p[\"id\"] == e[\"manager_id\"]):")
			return false
		operated[int(e["asset_id"])] = true
		enterprises[int(e["id"])] = true
	for entry in s["ledger"]:
		if not entry is Dictionary:
			push_warning("validate: if not entry is Dictionary:")
			return false
		for key in ["day", "account_id", "delta"]:
			if not valid_int(entry.get(key)):
				push_warning("validate: if not valid_int(entry.get(key)):")
				return false
		if entry["day"] < 0 or entry["day"] > s["day"] or not account_ids.has(int(entry["account_id"])) or entry.get("resource") not in ["cash", "grain"] or not entry.get("reason") is String:
			push_warning("validate: if entry[\"day\"] < 0 or entry[\"day\"] > s[\"day\"] or not account_ids.has(int(entry[\"account_id\"])) or entry.get(\"resource\") not in [\"cash\", \"grain\"] or not entry.get(\"reason\") is Stri")
			return false
	for entry in s["chronicle"]:
		if not entry is Dictionary or not valid_int(entry.get("day")) or not entry.get("text") is String:
			push_warning("validate: if not entry is Dictionary or not valid_int(entry.get(\"day\")) or not entry.get(\"text\") is String:")
			return false
	return true
