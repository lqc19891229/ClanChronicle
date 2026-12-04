extends RefCounted
## Historical migration fixtures intentionally emulate older schemas.
## Only tests use this reverse projection. It cannot recover removed original learning.
static func as_v18(s: Dictionary) -> Dictionary:
	var result := s.duplicate(true)
	for group in ["characters", "character_archive"]:
		for p in result.get(group, []):
			var a: Dictionary = p["abilities"]
			p["skills"] = [a["military"], a["politics"], a["commerce"], a["strategy"], a["social"], 20]
			for key in ["abilities", "birth_legacy", "high_aptitudes", "traits"]:
				p.erase(key)
	for g in result["population_groups"]:
		g.erase("birth_legacy")
	result.erase("legacy_achievements")
	result["schema_version"] = 18
	return result
