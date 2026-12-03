extends RefCounted
static var values: Dictionary = {}

static func get_value(key: String) -> Variant:
	if values.is_empty():
		var parsed = JSON.parse_string(FileAccess.get_file_as_string("res://data/simulation_rules.json"))
		assert(parsed is Dictionary, "Invalid simulation rules")
		values = parsed
	return values[key]

static func band(years: int) -> Array:
	var bands: Array = get_value("age_bands")
	var result: Array = bands[0]
	for item in bands:
		if years < int(item[0]):
			break
		result = item
	return result
