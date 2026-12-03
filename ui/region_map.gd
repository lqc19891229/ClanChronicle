extends Control
## Schematic administrative map: one polygon per child region, not a land grid.
signal region_selected(id: int)
var entries: Array = []
var polygons: Array = []
var selected := -1
var font: Font

func configure(children: Array, selected_id: int, display_font: Font) -> void:
	entries = children
	selected = selected_id
	font = display_font
	custom_minimum_size = Vector2(0, 240)
	mouse_filter = Control.MOUSE_FILTER_STOP
	queue_redraw()

func _draw() -> void:
	polygons.clear()
	if entries.is_empty():
		return
	var columns := mini(4, entries.size())
	var rows := ceili(float(entries.size()) / columns)
	var w := maxf(1.0, size.x / columns)
	var h := maxf(1.0, size.y / rows)
	for i in range(entries.size()):
		var origin := Vector2((i % columns) * w, floori(float(i) / columns) * h)
		var p := PackedVector2Array([origin + Vector2(4, 7), origin + Vector2(w - 8, 3), origin + Vector2(w - 3, h * 0.48), origin + Vector2(w - 9, h - 5), origin + Vector2(6, h - 4), origin + Vector2(2, h * 0.53)])
		polygons.append(p)
		var color: Color = [Color("73896d"), Color("8d9874"), Color("879c9b"), Color("a39473")][i % 4]
		if entries[i]["id"] == selected:
			color = Color("b79a63")
		draw_colored_polygon(p, color)
		var outline := p.duplicate()
		outline.append(p[0])
		draw_polyline(outline, Color("dfcc9c") if entries[i]["id"] == selected else Color("34433a"), 2.0)
		if font != null:
			var name := str(entries[i]["name"])
			var text_width := font.get_string_size(name, HORIZONTAL_ALIGNMENT_LEFT, -1, 17).x
			draw_string(font, origin + Vector2((w - text_width) / 2, h / 2), name, HORIZONTAL_ALIGNMENT_LEFT, -1, 17, Color("17231c"))

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		for i in range(polygons.size()):
			if Geometry2D.is_point_in_polygon(event.position, polygons[i]):
				region_selected.emit(int(entries[i]["id"]))
				accept_event()
				return
