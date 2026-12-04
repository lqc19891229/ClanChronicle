extends SceneTree
## UI smoke test: run with project autoloads and the normal main scene.
var failures := 0

func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		push_error(label)

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	var scene := load("res://ui/main.tscn") as PackedScene
	var ui: Variant = scene.instantiate()
	root.add_child(ui)
	await process_frame
	var world: Variant = root.get_node("World")
	check(not world.world_state.is_empty(), "scenario loaded")
	if world.world_state.is_empty():
		quit(1)
		return
	var before: Dictionary = world.world_state.duplicate(true)
	check(ui.nav_buttons.size() == 6, "six primary menus")
	for group in ui.MENU_GROUPS:
		ui.show_group(group)
		check(ui.group_for_page(ui.active_tab) == group, "group route " + group)
		for entry in ui.MENU_GROUPS[group]:
			ui.show_tab(entry[1])
			check(ui.active_tab == entry[1], "page route " + str(entry[1]))
			check(ui.nav_buttons[group].button_pressed, "primary highlight")
			check(ui.subnav_buttons[entry[1]].button_pressed, "secondary highlight")
			check(ui.content.get_child_count() > 0, "page content")
	ui.show_tab("产业经营")
	check(ui.estate_page == "产业", "single estate industry page")
	ui.show_tab("庄园设施")
	check(ui.estate_page == "设施", "estate facility route")
	ui.choose_estate_page("人口")
	check(ui.active_tab == "庄园人口", "estate nested route")
	ui.show_tab("宗族总览")
	ui.show_group("庄园")
	check(ui.active_tab == "庄园人口", "remember last page")
	ui.show_tab("地区市场")
	ui.open_land_market()
	check(ui.active_tab == "国家与地区" and ui.region_tab == 4, "land market route")
	ui.change_region_tab(3)
	check(ui.active_tab == "地方资源", "region nested route")
	ui.show_tab("未知页面")
	check(ui.active_tab == "地方资源", "reject unknown page")
	check(world.world_state == before, "navigation is read-only")
	ui.queue_free()
	print("Navigation failures: ", failures)
	quit(0 if failures == 0 else 1)
