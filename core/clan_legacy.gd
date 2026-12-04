extends RefCounted
## Historical achievement ledger; levels are derived, not separately spendable points.
const Archive = preload("res://core/person_archive.gd")
const DOMAINS = ["military", "politics", "commerce", "martial", "strategy", "social"]
const LABELS = ["军", "政", "商", "武", "谋", "交"]
const TITLES = ["将门", "簪缨", "商贾", "尚武", "智谋", "名士"]
const THRESHOLDS = [0, 1, 3, 6, 10, 15]
const BONUS = [0, 2, 4, 7, 11, 15]
const TRAITS = ["善于统兵", "政治敏锐", "精于经营", "勇猛", "善察", "能言善辩"]
# Stable event codes are reserved for future authoritative career systems.
const ACHIEVEMENTS = {
	"military_command": "military", "high_office": "politics",
	"commercial_success": "commerce", "martial_distinction": "martial",
	"intelligence_success": "strategy", "diplomatic_success": "social"
}

static func empty_levels() -> Dictionary:
	var result: Dictionary = {}
	for domain in DOMAINS:
		result[domain] = 0
	return result

static func levels(s: Dictionary, clan_id: int) -> Dictionary:
	var points := empty_levels()
	for event in s.get("legacy_achievements", []):
		if event["clan_id"] == clan_id:
			points[event["domain"]] += int(event["rank"])
	var result := empty_levels()
	for domain in DOMAINS:
		for i in range(1, THRESHOLDS.size()):
			if points[domain] >= THRESHOLDS[i]:
				result[domain] = i
	return result

static func household_levels(s: Dictionary, household_id: int) -> Dictionary:
	for h in s["households"]:
		if h["id"] != household_id:
			continue
		for b in s["branches"]:
			if b["id"] == h["branch_id"]:
				return levels(s, int(b["clan_id"]))
	return empty_levels()

static func valid_levels(value: Variant) -> bool:
	if not value is Dictionary or value.size() != DOMAINS.size():
		return false
	for domain in DOMAINS:
		if not value.get(domain) is int or value[domain] < 0 or value[domain] > 5:
			return false
	return true

## Called only by an authoritative achievement-producing simulation subsystem.
## Rank 1..5 represents actual achievement magnitude; repeat appointments cannot stack.
## A later higher achievement upgrades the same actor/event record by adding a new
## historical row with only the incremental credit. No existing birth snapshots change.
static func record(s: Dictionary, person_id: int, code: String, rank: int) -> bool:
	if s.get("schema_version") != 19 or not ACHIEVEMENTS.has(code) or rank < 1 or rank > 5:
		return false
	var p := Archive.find(s, person_id)
	if p.is_empty() or p["death_day"] != -1 or p.get("birth_status") == "married_in":
		return false
	var clan_id := int(p["clan_id"])
	var previous := 0
	for event in s["legacy_achievements"]:
		if event["person_id"] == person_id and event["code"] == code:
			previous += int(event["rank"])
	if rank <= previous:
		return false
	s["legacy_achievements"].append({"clan_id": clan_id, "person_id": person_id, "code": code,
		"domain": ACHIEVEMENTS[code], "rank": rank - previous, "day": int(s["day"])})
	return true

static func validate(s: Dictionary) -> bool:
	if not s.get("legacy_achievements") is Array:
		return false
	var credited: Dictionary = {}
	for event in s["legacy_achievements"]:
		if not event is Dictionary:
			return false
		for key in ["clan_id", "person_id", "rank", "day"]:
			if not event.get(key) is int:
				return false
		if not ACHIEVEMENTS.has(event.get("code")) or event.get("domain") != ACHIEVEMENTS[event["code"]]:
			return false
		var p := Archive.find(s, int(event["person_id"]))
		if p.is_empty() or p["clan_id"] != event["clan_id"] or p.get("birth_status") == "married_in":
			return false
		if event["rank"] < 1 or event["rank"] > 5 or event["day"] < 0 or event["day"] > s["day"] or event["day"] < p["birth_day"] or (p["death_day"] != -1 and event["day"] > p["death_day"]):
			return false
		var key := "%d:%s" % [event["person_id"], event["code"]]
		credited[key] = int(credited.get(key, 0)) + int(event["rank"])
		if credited[key] > 5:
			return false
	for g in s["population_groups"]:
		if not valid_levels(g.get("birth_legacy")):
			return false
		if g["birth_status"] == "married_in" and g["birth_legacy"] != empty_levels():
			return false
	return true
