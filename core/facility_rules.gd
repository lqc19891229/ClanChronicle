extends RefCounted
## Pure facility rules shared by construction, validation and production.
const TYPES = ["irrigation", "granary"]
const MAX_LEVEL = 3

static func label(kind: String) -> String:
	return "灌溉渠" if kind == "irrigation" else "粮仓"

static func level(e: Dictionary, kind: String) -> int:
	for f in e.get("facilities", []):
		if f["kind"] == kind:
			return int(f["level"])
	return 0

static func cost(kind: String, target: int) -> int:
	return (30 if kind == "irrigation" else 20) * target

static func work(kind: String, target: int) -> int:
	return (1500 if kind == "irrigation" else 1000) * target

## Effective irrigated area is bounded; a small ditch cannot irrigate an unlimited estate.
static func yield_multiplier(e: Dictionary, cultivated: float) -> float:
	if cultivated <= 0.0:
		return 1.0
	var covered := minf(cultivated, 40.0 * level(e, "irrigation"))
	return 1.0 + 0.2 * covered / cultivated

static func storage_units(e: Dictionary) -> int:
	return level(e, "granary") * 50 * 400

static func valid(e: Dictionary) -> bool:
	if not e.get("facilities") is Array:
		return false
	var seen: Dictionary = {}
	for f in e["facilities"]:
		if not f is Dictionary or f.get("kind") not in TYPES or not f.get("level") is int:
			return false
		if seen.has(f["kind"]) or f["level"] < 1 or f["level"] > MAX_LEVEL:
			return false
		seen[f["kind"]] = true
	return true
