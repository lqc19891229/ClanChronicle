extends Control
signal tile_selected(index: int)
const CELL = 12
var map_data: Dictionary = {}
var assets: Dictionary = {}
var selected := -1
var layer := 0
var player_clan := -1
var clan_by_house: Dictionary = {}

func configure(m: Dictionary, asset_lookup: Dictionary, clan_id: int, houses: Dictionary) -> void:
	map_data = m
	assets = asset_lookup
	player_clan = clan_id
	clan_by_house = houses
	custom_minimum_size = Vector2(int(m["width"]) * CELL, int(m["height"]) * CELL)
	mouse_filter = Control.MOUSE_FILTER_STOP
	queue_redraw()

func _draw() -> void:
	if map_data.is_empty():
		return
	var width := int(map_data["width"])
	for i in range(map_data["tiles"].size()):
		var tile: Dictionary = map_data["tiles"][i]
		var color := Color("a4b17a")
		match tile["terrain"]:
			"forest": color = Color("456a49")
			"mountain": color = Color("777e79")
			"water": color = Color("608ba6")
		match tile["land_use"]:
			"farmland": color = Color("c3ab67")
			"settlement": color = Color("ad8063")
		var asset: Dictionary = assets.get(i, {})
		if layer == 1 and not asset.is_empty():
			var own: bool = (asset["owner_kind"] == "clans" and asset["owner_id"] == player_clan) or (asset["owner_kind"] == "households" and clan_by_house.get(asset["owner_id"], -1) == player_clan)
			color = Color("d8b65a") if own else Color("829fc5")
		elif layer == 2:
			color = color.lerp([Color("c3a653"), Color("699bc4"), Color("ad83b5")][int(tile["li_id"]) % 3], 0.5)
		var rect := Rect2(Vector2((i % width) * CELL, floori(float(i) / width) * CELL), Vector2(CELL - 1, CELL - 1))
		draw_rect(rect, color)
		if not tile["building_ids"].is_empty():
			draw_rect(rect.grow(-3), Color("f2dfb8"))
		if i == selected:
			draw_rect(rect, Color.WHITE, false, 2.0)

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT and not map_data.is_empty():
		var x := floori(event.position.x / CELL)
		var y := floori(event.position.y / CELL)
		if x >= 0 and x < int(map_data["width"]) and y >= 0 and y < int(map_data["height"]):
			selected = y * int(map_data["width"]) + x
			queue_redraw()
			tile_selected.emit(selected)
			accept_event()
