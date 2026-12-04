extends RefCounted
const Rules = preload("res://core/facility_rules.gd")
const Land = preload("res://core/land_market.gd")
const Economy = preload("res://core/economy.gd")
const Regions = preload("res://core/region_economy.gd")

static func upgrade(s: Dictionary) -> Dictionary:
	if s.is_empty():
		return {}
	s["facility_projects"] = []
	s["next_facility_project_id"] = 1
	s["last_facility_day"] = int(s["day"]) - int(s["day"]) % 30
	s["schema_version"] = 17
	return s

static func for_enterprise(s: Dictionary, enterprise_id: int) -> Dictionary:
	for p in s.get("facility_projects", []):
		if p["enterprise_id"] == enterprise_id:
			return p
	return {}

static func busy(s: Dictionary, clan_id: int) -> bool:
	return s.get("facility_projects", []).any(func(p): return p["clan_id"] == clan_id)

static func start(s: Dictionary, clan_id: int, enterprise_id: int, kind: String) -> bool:
	if kind not in Rules.TYPES or busy(s, clan_id):
		return false
	for p in s["land_projects"]:
		if p["clan_id"] == clan_id:
			return false
	var e := Regions.find_record(s["enterprises"], enterprise_id)
	if e.is_empty():
		return false
	var a := Regions.find_record(s["assets"], int(e["asset_id"]))
	if a.is_empty() or a["owner_kind"] != "clans" or a["owner_id"] != clan_id or not Land.listing(s, int(a["id"])).is_empty():
		return false
	var target := Rules.level(e, kind) + 1
	if target > Rules.MAX_LEVEL or Land.labor(s, clan_id, int(a["settlement_id"])) < 1.0:
		return false
	var account := Economy.account(s, "clans", clan_id)
	var cost := Rules.cost(kind, target)
	if account.is_empty() or account["cash"] < cost:
		return false
	Economy.record(s, account, "cash", -cost, "设施建设物料", int(s["day"]))
	var id := int(s["next_facility_project_id"])
	s["next_facility_project_id"] = id + 1
	s["facility_projects"].append({"id": id, "clan_id": clan_id, "enterprise_id": enterprise_id, "kind": kind, "target_level": target, "work_required": Rules.work(kind, target), "work_done": 0, "start_day": s["day"]})
	return true

static func cancel(s: Dictionary, clan_id: int, enterprise_id: int) -> bool:
	var p := for_enterprise(s, enterprise_id)
	if p.is_empty() or p["clan_id"] != clan_id:
		return false
	s["facility_projects"].erase(p)
	s["chronicle"].append({"day": s["day"], "text": "取消设施施工，已消耗物料不退还"})
	return true

static func settle(s: Dictionary, day: int) -> void:
	if day % 30 != 0 or day <= int(s.get("last_facility_day", 0)):
		return
	s["last_facility_day"] = day
	if day % 360 == 270:
		return
	for p in s["facility_projects"].duplicate():
		if day <= p["start_day"]:
			continue
		var e := Regions.find_record(s["enterprises"], int(p["enterprise_id"]))
		var a := Regions.find_record(s["assets"], int(e.get("asset_id", -1)))
		if e.is_empty() or a.get("owner_kind") != "clans" or a.get("owner_id") != p["clan_id"]:
			s["facility_projects"].erase(p)
			continue
		var capacity := floori(Land.labor(s, int(p["clan_id"]), int(a["settlement_id"])) * 500.0)
		p["work_done"] = mini(int(p["work_required"]), int(p["work_done"]) + capacity)
		if p["work_done"] < p["work_required"]:
			continue
		var found := false
		for f in e["facilities"]:
			if f["kind"] == p["kind"]:
				f["level"] = p["target_level"]
				found = true
		if not found:
			e["facilities"].append({"kind": p["kind"], "level": p["target_level"]})
		s["facility_projects"].erase(p)
		s["chronicle"].append({"day": day, "text": "%s：%s%d级完工" % [e["name"], Rules.label(p["kind"]), p["target_level"]]})

static func validate(s: Dictionary) -> bool:
	if not s.get("facility_projects") is Array or not s.get("next_facility_project_id") is int or s["next_facility_project_id"] < 1 or not s.get("last_facility_day") is int or s["last_facility_day"] < 0 or s["last_facility_day"] > s["day"] or s["last_facility_day"] % 30 != 0:
		return false
	var ids: Dictionary = {}
	var clans: Dictionary = {}
	for p in s["facility_projects"]:
		if not p is Dictionary:
			return false
		for key in ["id", "clan_id", "enterprise_id", "target_level", "work_required", "work_done", "start_day"]:
			if not p.get(key) is int:
				return false
		if p["id"] <= 0 or p["id"] >= s["next_facility_project_id"] or ids.has(p["id"]) or clans.has(p["clan_id"]) or p.get("kind") not in Rules.TYPES:
			return false
		var e := Regions.find_record(s["enterprises"], int(p["enterprise_id"]))
		var a := Regions.find_record(s["assets"], int(e.get("asset_id", -1)))
		if e.is_empty() or a.get("owner_kind") != "clans" or a.get("owner_id") != p["clan_id"] or not Land.listing(s, int(a["id"])).is_empty():
			return false
		if p["target_level"] != Rules.level(e, p["kind"]) + 1 or p["target_level"] > Rules.MAX_LEVEL or p["work_required"] != Rules.work(p["kind"], int(p["target_level"])) or p["work_done"] < 0 or p["work_done"] >= p["work_required"] or p["start_day"] < 0 or p["start_day"] > s["day"]:
			return false
		for project in s["land_projects"]:
			if project["clan_id"] == p["clan_id"]:
				return false
		ids[p["id"]] = true
		clans[p["clan_id"]] = true
	return true
