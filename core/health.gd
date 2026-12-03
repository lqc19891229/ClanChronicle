extends RefCounted
const RULES = preload("res://core/simulation_rules.gd")

static func age(p: Dictionary, day: int) -> int:
	return maxi(0, floori((day - int(p["birth_day"])) / 360.0))

static func labor(p: Dictionary, day: int) -> float:
	if int(p.get("death_day", -1)) != -1:
		return 0.0
	var occupation := str(p.get("occupation", ""))
	var factor := 0.5 if occupation in ["商人", "教习", "读书"] else 1.0
	return float(RULES.band(age(p, day))[1]) * float(p.get("health", 90)) / 100.0 * factor

static func food(p: Dictionary, day: int) -> float:
	return float(RULES.band(age(p, day))[2]) * float(RULES.get_value("adult_monthly_grain"))

static func feed(p: Dictionary, ratio: float) -> void:
	var delta := 5 if ratio >= 1.0 else (-2 if ratio >= 0.8 else (-5 if ratio >= 0.6 else (-10 if ratio >= 0.3 else -20)))
	p["nutrition"] = clampi(int(p["nutrition"]) + delta, 0, 100)
	var nutrition := int(p["nutrition"])
	var change := 3 if nutrition >= 80 else (0 if nutrition >= 60 else (-3 if nutrition >= 30 else -8))
	p["health"] = clampi(int(p["health"]) + change, 0, 100)

static func death_probability(p: Dictionary, day: int) -> float:
	var annual := float(RULES.band(age(p, day))[3])
	var monthly := 1.0 - pow(1.0 - annual, 1.0 / 12.0)
	var health := float(p["health"]) / 100.0
	return clampf(monthly * (1.0 + 4.0 * pow(1.0 - health, 2.0)) + (0.08 if health <= 0.1 else 0.0), 0.0, 1.0)

static func fertility(p: Dictionary, partner: Dictionary, day: int) -> float:
	var years := age(p, day)
	var factor := 1.0 if years <= 29 else (0.75 if years <= 34 else (0.4 if years <= 39 else 0.15))
	return float(RULES.get_value("birth_monthly")) * factor * float(p["health"]) / 100.0 * float(partner["health"]) / 100.0 * float(p["nutrition"]) / 100.0
