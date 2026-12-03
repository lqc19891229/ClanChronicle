extends RefCounted
## Tiles have no independent owner; the asset referencing a tile owns it exclusively.
const WIDTH = 80
const HEIGHT = 64
const AREA = 5

static func find_record(records: Array, id: int) -> Dictionary:
	for item in records:
		if int(item["id"]) == id:
			return item
	return {}

static func township_for(s: Dictionary, region_id: int) -> int:
	var seen: Dictionary = {}
	while region_id != -1 and not seen.has(region_id):
		seen[region_id] = true
		var region := find_record(s["regions"], region_id)
		if region.is_empty():
			return -1
		if region["level"] == "xiang":
			return region_id
		region_id = int(region["parent_id"])
	return -1

static func map_for(s: Dictionary, township_id: int) -> Dictionary:
	for m in s.get("township_maps", []):
		if m["township_id"] == township_id:
			return m
	return {}

static func make_map(township_id: int, li_ids: Array) -> Dictionary:
	var tiles: Array = []
	for y in range(HEIGHT):
		for x in range(WIDTH):
			var terrain := "plain"
			if x < 12 and y < 26:
				terrain = "mountain"
			elif x < 20 and y < 38:
				terrain = "forest"
			elif x == 42 + floori(float(y) / 12.0) % 3:
				terrain = "water"
			var li_index := mini(li_ids.size() - 1, floori(float(x) * li_ids.size() / WIDTH))
			tiles.append({"terrain": terrain, "land_use": "wild" if terrain == "plain" else terrain, "li_id": li_ids[li_index], "fertility": 65 if terrain == "plain" else 0, "resource": "wood" if terrain == "forest" else ("water" if terrain == "water" else ""), "settlement_id": -1, "building_ids": []})
	return {"township_id": township_id, "width": WIDTH, "height": HEIGHT, "tile_area": AREA, "tiles": tiles}

## Legacy residual acres occupy one exclusive tile; no area is created or destroyed.
static func migrate(s: Dictionary) -> Dictionary:
	if s.is_empty():
		return {}
	s["township_maps"] = []
	s["buildings"] = []
	var next_region := 1
	for region in s["regions"]:
		next_region = maxi(next_region, int(region["id"]) + 1)
	for region in s["regions"].duplicate():
		if region["level"] != "xiang":
			continue
		var li_ids: Array = []
		for li in s["regions"]:
			if li["level"] == "li" and li["parent_id"] == region["id"]:
				li_ids.append(li["id"])
		if li_ids.is_empty():
			for label in ["西里", "中里", "东里"]:
				s["regions"].append({"id": next_region, "name": str(region["name"]) + label, "level": "li", "parent_id": region["id"], "legal_polity_id": region["legal_polity_id"], "controlling_polity_id": region["controlling_polity_id"]})
				li_ids.append(next_region)
				next_region += 1
		var m := make_map(int(region["id"]), li_ids)
		s["township_maps"].append(m)
		var used: Dictionary = {}
		for settlement in s["settlements"]:
			if township_for(s, int(settlement["region_id"])) != region["id"]:
				continue
			var index := -1
			for i in range(HEIGHT * WIDTH):
				var candidate := (32 * WIDTH + 28 + i) % (HEIGHT * WIDTH)
				if m["tiles"][candidate]["terrain"] == "plain" and not used.has(candidate):
					index = candidate
					break
			if index == -1:
				return {}
			used[index] = true
			var tile: Dictionary = m["tiles"][index]
			settlement["region_id"] = tile["li_id"]
			settlement["township_id"] = region["id"]
			settlement["tile_index"] = index
			tile["land_use"] = "settlement"
			tile["settlement_id"] = settlement["id"]
			var building_id: int = s["buildings"].size() + 1
			s["buildings"].append({"id": building_id, "name": str(settlement["name"]) + "民居群", "type": "residential", "township_id": region["id"], "tile_index": index, "settlement_id": settlement["id"]})
			tile["building_ids"].append(building_id)
		var assets: Array = []
		for asset in s["assets"]:
			var settlement := find_record(s["settlements"], int(asset["settlement_id"]))
			if settlement.get("township_id", -1) == region["id"]:
				assets.append(asset)
		assets.sort_custom(func(a, b): return a["id"] < b["id"])
		for asset in assets:
			var settlement := find_record(s["settlements"], int(asset["settlement_id"]))
			var origin := int(settlement["tile_index"])
			var candidates: Array = []
			for i in range(WIDTH * HEIGHT):
				if m["tiles"][i]["terrain"] == "plain" and not used.has(i):
					candidates.append(i)
			candidates.sort_custom(func(a, b):
				var da := absi(int(a) % WIDTH - origin % WIDTH) + absi(floori(float(a) / WIDTH) - floori(float(origin) / WIDTH))
				var db := absi(int(b) % WIDTH - origin % WIDTH) + absi(floori(float(b) / WIDTH) - floori(float(origin) / WIDTH))
				return da < db if da != db else a < b)
			var count := ceili(float(asset["area"]) / AREA)
			if count > candidates.size():
				return {}
			asset["township_id"] = region["id"]
			asset["tile_indices"] = []
			asset["legacy_partial_area"] = int(asset["area"]) % AREA
			for i in range(count):
				var index: int = candidates[i]
				used[index] = true
				asset["tile_indices"].append(index)
				m["tiles"][index]["land_use"] = "farmland"
	for asset in s["assets"]:
		if not asset.has("tile_indices"):
			return {}
	s["schema_version"] = 7
	return s

static func asset_index(s: Dictionary, township_id: int) -> Dictionary:
	var result: Dictionary = {}
	for asset in s["assets"]:
		if asset.get("township_id", -1) == township_id:
			for index in asset["tile_indices"]:
				result[index] = asset
	return result

static func validate(s: Dictionary) -> bool:
	if not s.get("township_maps") is Array or not s.get("buildings") is Array:
		return false
	var maps: Dictionary = {}
	for m in s["township_maps"]:
		if not m is Dictionary or not m.get("township_id") is int or maps.has(m["township_id"]):
			return false
		if find_record(s["regions"], m["township_id"]).get("level") != "xiang":
			return false
		if m.get("width") != WIDTH or m.get("height") != HEIGHT or m.get("tile_area") != AREA or not m.get("tiles") is Array or m["tiles"].size() != WIDTH * HEIGHT:
			return false
		var valid_li: Dictionary = {}
		for region in s["regions"]:
			if region["level"] == "li" and region["parent_id"] == m["township_id"]:
				valid_li[region["id"]] = true
		for tile in m["tiles"]:
			if not tile is Dictionary or not valid_li.has(tile.get("li_id")) or tile.get("terrain") not in ["plain", "forest", "mountain", "water"] or tile.get("land_use") not in ["wild", "farmland", "settlement", "forest", "mountain", "water"]:
				return false
			if not tile.get("fertility") is int or tile["fertility"] < 0 or tile["fertility"] > 100 or not tile.get("building_ids") is Array:
				return false
		maps[m["township_id"]] = m
	for region in s["regions"]:
		if region["level"] == "xiang" and not maps.has(region["id"]):
			return false
	var occupied: Dictionary = {}
	for asset in s["assets"]:
		var township_id = asset.get("township_id")
		if not maps.has(township_id) or not asset.get("tile_indices") is Array or not asset.get("legacy_partial_area") is int:
			return false
		var settlement := find_record(s["settlements"], int(asset["settlement_id"]))
		if settlement.get("township_id") != township_id:
			return false
		var rem := int(asset["legacy_partial_area"])
		if rem < 0 or rem >= AREA or asset["tile_indices"].is_empty():
			return false
		if int(asset["area"]) != asset["tile_indices"].size() * AREA - (AREA - rem if rem > 0 else 0):
			return false
		for index in asset["tile_indices"]:
			if not index is int or index < 0 or index >= WIDTH * HEIGHT:
				return false
			var key := Vector2i(int(township_id), index)
			if occupied.has(key):
				return false
			var tile: Dictionary = maps[township_id]["tiles"][index]
			if tile["land_use"] != "farmland" or tile["terrain"] != "plain":
				return false
			occupied[key] = true
	var buildings: Dictionary = {}
	for b in s["buildings"]:
		if not b is Dictionary or not b.get("id") is int or b["id"] <= 0 or buildings.has(b["id"]):
			return false
		if not maps.has(b.get("township_id")) or not b.get("tile_index") is int or b["tile_index"] < 0 or b["tile_index"] >= WIDTH * HEIGHT:
			return false
		var tile: Dictionary = maps[b["township_id"]]["tiles"][b["tile_index"]]
		if not b["id"] in tile["building_ids"] or tile.get("settlement_id") != b.get("settlement_id"):
			return false
		buildings[b["id"]] = b
	for settlement in s["settlements"]:
		if not maps.has(settlement.get("township_id")) or not settlement.get("tile_index") is int:
			return false
		var i := int(settlement["tile_index"])
		if i < 0 or i >= WIDTH * HEIGHT:
			return false
		var tile: Dictionary = maps[settlement["township_id"]]["tiles"][i]
		if tile.get("settlement_id") != settlement["id"] or tile["li_id"] != settlement["region_id"] or tile["land_use"] != "settlement":
			return false
	for township_id in maps:
		var tiles: Array = maps[township_id]["tiles"]
		for i in range(tiles.size()):
			var tile: Dictionary = tiles[i]
			if tile["land_use"] == "farmland" and not occupied.has(Vector2i(int(township_id), i)):
				return false
			var local_ids: Dictionary = {}
			for building_id in tile["building_ids"]:
				if not buildings.has(building_id) or local_ids.has(building_id):
					return false
				if buildings[building_id]["township_id"] != township_id or buildings[building_id]["tile_index"] != i:
					return false
				local_ids[building_id] = true
	return true
