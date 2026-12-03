extends RefCounted
## Shared namespace; full records retained for genealogy, inheritance and ledger audit.
static func all(s: Dictionary) -> Array:
	var result: Array = s["characters"].duplicate()
	result.append_array(s.get("character_archive", []))
	return result

static func find(s: Dictionary, id: int) -> Dictionary:
	for p in s["characters"]:
		if p["id"] == id:
			return p
	for p in s.get("character_archive", []):
		if p["id"] == id:
			return p
	return {}

static func compact(s: Dictionary) -> void:
	if not s.has("character_archive"):
		return
	var live: Array = []
	for p in s["characters"]:
		if p["death_day"] == -1:
			live.append(p)
		else:
			s["character_archive"].append(p)
	s["characters"] = live

static func upgrade(s: Dictionary) -> Dictionary:
	if s.is_empty():
		return {}
	s["character_archive"] = []
	s["schema_version"] = 14
	compact(s)
	return s

static func validate(s: Dictionary) -> bool:
	if not s.get("character_archive") is Array:
		return false
	for p in s["character_archive"]:
		if not p is Dictionary or not p.get("death_day") is int or p["death_day"] == -1:
			return false
	return true
