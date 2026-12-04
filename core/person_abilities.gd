extends RefCounted
const Legacy = preload("res://core/clan_legacy.gd")
const Archive = preload("res://core/person_archive.gd")

static func blank() -> Dictionary:
	var result: Dictionary = {}
	for key in Legacy.DOMAINS:
		result[key] = 20
	return result

static func roll(p: Dictionary, salt: String) -> int:
	return ("%d:%d:%s" % [p["id"], p["birth_day"], salt]).sha256_text().substr(0, 8).hex_to_int() % 100

static func initialize_birth(p: Dictionary, snapshot: Dictionary) -> void:
	p["birth_legacy"] = snapshot.duplicate(true)
	p["high_aptitudes"] = []
	p["traits"] = []
	for i in range(Legacy.DOMAINS.size()):
		var key: String = Legacy.DOMAINS[i]
		var chance := 5 + int(Legacy.BONUS[int(snapshot[key])])
		if roll(p, "aptitude:" + key) < chance:
			p["high_aptitudes"].append(key)
		if roll(p, "trait:" + key) < chance:
			p["traits"].append(key)

static func maximum(p: Dictionary) -> int:
	return int(p["abilities"].values().max())

static func upgrade(s: Dictionary) -> Dictionary:
	# Schema 18 already validated. Preserve five corresponding attributes exactly.
	for p in Archive.all(s):
		var old: Array = p["skills"]
		var value := blank()
		value["military"] = old[0]
		value["politics"] = old[1]
		value["commerce"] = old[2]
		value["strategy"] = old[3]
		value["social"] = old[4]
		if p.get("potential_assessed", false):
			value["martial"] = 15 + (("%d:martial:migration" % p["id"]).sha256_text().substr(0, 8).hex_to_int() % 51)
		p["abilities"] = value
		p.erase("skills")
		initialize_birth(p, Legacy.empty_levels())
		# Do not retroactively grant traits or rare aptitude to already assessed people.
		if p.get("potential_assessed", false):
			p["high_aptitudes"] = []
			p["traits"] = []
	for g in s["population_groups"]:
		g["birth_legacy"] = Legacy.empty_levels()
	s["legacy_achievements"] = []
	s["schema_version"] = 19
	return s

static func validate_person(p: Dictionary) -> bool:
	if p.has("skills") or not p.get("abilities") is Dictionary or p["abilities"].size() != Legacy.DOMAINS.size():
		return false
	for key in Legacy.DOMAINS:
		var value = p["abilities"].get(key)
		if not value is int or value < 0 or value > 100:
			return false
	if not Legacy.valid_levels(p.get("birth_legacy")):
		return false
	for field in ["high_aptitudes", "traits"]:
		if not p.get(field) is Array:
			return false
		var seen: Dictionary = {}
		for key in p[field]:
			if key not in Legacy.DOMAINS or seen.has(key):
				return false
			seen[key] = true
	return true
