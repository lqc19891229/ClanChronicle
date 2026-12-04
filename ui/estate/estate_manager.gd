extends HBoxContainer
## Rebuilt from read-only projections; all writes use World commands.
const Estate = preload("res://core/estate.gd")
const Regions = preload("res://core/region_economy.gd")
const Economy = preload("res://core/economy.gd")
const Rules = preload("res://core/facility_rules.gd")
const Facilities = preload("res://core/facility_construction.gd")
var selection: String = ""
var selected_enterprise: int = -1
var page: String = "总览"
var host: Variant

func setup(owner_ui: Variant, key: String, enterprise_id: int, tab: String) -> void:
	host = owner_ui
	selection = key
	selected_enterprise = enterprise_id
	page = tab
	add_theme_constant_override("separation", 8)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var s: Dictionary = World.world_state
	var estates := Estate.player_estates(s)
	var left: VBoxContainer = host.panel(self)
	var middle: VBoxContainer = host.panel(self)
	var right: VBoxContainer = host.panel(self)
	(left.get_parent() as Control).size_flags_stretch_ratio = 0.8
	(middle.get_parent() as Control).size_flags_stretch_ratio = 1.6
	(right.get_parent() as Control).size_flags_stretch_ratio = 1.1
	line(left, "庄园列表")
	var area := 0
	for e in estates:
		area += int(e["area"])
	line(left, "%d处 · %d亩" % [estates.size(), area])
	if estates.is_empty():
		line(middle, "暂无宗族或家庭地产。")
		return
	var current := Estate.find_estate(s, selection)
	if current.is_empty():
		current = estates[0]
		selection = current["key"]
	for e in estates:
		var b: Button = host.button("%s\n%d亩 · %s" % [e["name"], e["area"], "公产" if e["public"] else "私产"], choose.bind(e["key"], -1, page))
		b.clip_text = true
		b.toggle_mode = true
		b.set_pressed_no_signal(e["key"] == selection)
		left.add_child(b)
	line(middle, current["name"])
	line(middle, "%d亩 · %d处产业" % [current["area"], current["enterprises"].size()])
	var tabs := HBoxContainer.new()
	middle.add_child(tabs)
	for name in ["总览", "产业", "设施", "人口", "财务"]:
		var b: Button = host.button(name, choose.bind(selection, selected_enterprise, name))
		b.clip_text = true
		b.toggle_mode = true
		b.set_pressed_no_signal(page == name)
		tabs.add_child(b)
	var chosen: Dictionary = {}
	for e in current["enterprises"]:
		if e["id"] == selected_enterprise:
			chosen = e
	if chosen.is_empty() and not current["enterprises"].is_empty():
		chosen = current["enterprises"][0]
		selected_enterprise = int(chosen["id"])
	host.estate_group_key = selection
	host.estate_enterprise_id = selected_enterprise
	host.estate_page = page
	match page:
		"总览":
			line(middle, "最近秋收合计：%s石" % Economy.grain_text(int(current["last_harvest"])))
			line(middle, "现阶段经营方式：自耕")
			line(middle, "公产可任命管事；家庭私产仅供查阅。")
			line(middle, "商品、契约与独立利润统计待后续版本。")
		"产业", "设施":
			for e in current["enterprises"]:
				var a := Regions.find_record(current["assets"], int(e["asset_id"]))
				var label := "%s\n%d亩 · %s石" % [e["name"], a.get("area", 0), Economy.grain_text(int(e["last_harvest"]))]
				if page == "设施":
					label = "%s\n灌溉%d级 · 粮仓%d级" % [e["name"], Rules.level(e, "irrigation"), Rules.level(e, "granary")]
				var b: Button = host.button(label, choose.bind(selection, int(e["id"]), page))
				b.clip_text = true
				b.toggle_mode = true
				b.set_pressed_no_signal(e["id"] == selected_enterprise)
				middle.add_child(b)
		"人口":
			var residents := Estate.residents(s, current)
			line(middle, "关联居住人口：%d" % residents["population"])
			line(middle, "当地%s劳力潜力：%.2f" % ["公役" if current["public"] else "家庭", residents["labor"]])
			line(middle, "不是已分配庄园劳力；公产与家庭人口不可相加。")
		"财务":
			var balance := Estate.owner_balance(s, current)
			line(middle, "产权主体账户（非庄园独立余额）")
			line(middle, "现金 %d贯" % balance["cash"])
			line(middle, "粮食 %s石" % Economy.grain_text(int(balance["grain"])))
			line(middle, "同一主体的跨地区庄园共享账户，不可相加。")
			line(middle, "独立庄园流水归因及利润尚未实现。")
	line(right, "管理与详情")
	if current["public"]:
		var candidates := OptionButton.new()
		for p in s["characters"]:
			if Estate.can_manage(s, p):
				candidates.add_item(str(p["name"]), int(p["id"]))
		candidates.fit_to_longest_item = false
		right.add_child(candidates)
		var appoint_button: Button = host.button("任命全部田庄管事", appoint.bind(candidates))
		appoint_button.disabled = candidates.item_count == 0 or current["enterprises"].is_empty()
		right.add_child(appoint_button)
	if chosen.is_empty():
		line(right, "暂无产业。")
		return
	var asset := Regions.find_record(current["assets"], int(chosen["asset_id"]))
	line(right, str(chosen["name"]))
	line(right, "管事：" + World.person_name(int(chosen["manager_id"])))
	line(right, "面积：%d亩" % asset.get("area", 0))
	line(right, "最近秋收：%s石" % Economy.grain_text(int(chosen["last_harvest"])))
	host.facility_detail(right, asset, chosen)
	if not current["public"]:
		var relief: Button = host.button("拨给家庭10石救济粮", host.grant_relief.bind(int(current["owner_id"])))
		relief.disabled = int(World.state["clan"]["grain"]) < 4000
		right.add_child(relief)

func line(parent: VBoxContainer, value: String) -> void:
	var label: Label = host.text_label(value, 15)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	parent.add_child(label)

func choose(key: String, enterprise_id: int, tab: String) -> void:
	host.estate_group_key = key
	host.estate_enterprise_id = enterprise_id
	host.estate_page = tab
	host.refresh()

func appoint(options: OptionButton) -> void:
	if options.selected < 0:
		return
	host.pause_time()
	if not World.appoint_estate_manager(selection, options.get_selected_id()):
		host.status_label.text = "任命失败：请检查产权和候选人资格。"
