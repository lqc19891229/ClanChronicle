extends Control
const Abilities = preload("res://core/person_abilities.gd")
const Legacy = preload("res://core/clan_legacy.gd")

const EstateManager = preload("res://ui/estate/estate_manager.gd")
const Tiers = preload("res://core/person_tiers.gd")
const Anonymous = preload("res://core/anonymous_population.gd")
const Population = preload("res://core/population.gd")
const Life = preload("res://core/lifecycle.gd")
const Marriage = preload("res://core/marriage.gd")
const Lineage = preload("res://core/lineage.gd")
const FacilityRules = preload("res://core/facility_rules.gd")
const Facilities = preload("res://core/facility_construction.gd")
const Land = preload("res://core/land_market.gd")
const Regions = preload("res://core/region_economy.gd")
const RegionMap = preload("res://ui/region_map.gd")
var selected_region := -1
var region_tab := 0
var selected_estate := -1
var estate_group_key := ""
var estate_enterprise_id := -1
var estate_page := "总览"
const INK = Color("e9dfc8")
const MUTED = Color("a9b2a5")
const GOLD = Color("c5a36a")
const PANEL = Color("202c28")
var date_label: Label
var resource_label: Label
var status_label: Label
var content: VBoxContainer
var nav: VBoxContainer
var timer: Timer
# Page IDs stay compatible with existing callbacks; primary groups are presentation only.
const MENU_GROUPS = {
    "宗族": [["总览", "宗族总览"], ["本部", "宗族本部"], ["家谱", "家谱"], ["房支家庭", "房支与家庭"]],
    "人物": [["核心人物", "核心人物"], ["人才库", "人才库"], ["人物名册", "人物名册"]],
    "庄园": [["庄园总览", "庄园管理"], ["产业", "产业经营"], ["设施", "庄园设施"], ["人口", "庄园人口"]],
    "商业": [["商品库存", "商品库存"], ["地区市场", "地区市场"], ["贸易运输", "贸易运输"], ["财产账簿", "财产账簿"]],
    "天下": [["行政区域", "国家与地区"], ["地方资源", "地方资源"], ["政治势力", "政治势力"]],
    "纪事": [["宗族纪事", "纪事"], ["历史档案", "历史档案"]]
}
var active_tab: String = "宗族总览"
var subnav: HBoxContainer
var content_scroll: ScrollContainer
var subnav_buttons: Dictionary = {}
var displayed_group := ""
var remembered_pages: Dictionary = {}
var selected_id: int = 1
var archive_page: int = 0
var nav_buttons: Dictionary = {}
var play_button: Button
var speed_button: OptionButton

func _ready() -> void:
    build_ui()
    World.changed.connect(refresh)
    refresh()

func text_label(value: String, font_size: int = 18, color: Color = INK) -> Label:
    var label = Label.new()
    label.text = value
    label.add_theme_font_size_override("font_size", font_size)
    label.add_theme_color_override("font_color", color)
    return label

func button(value: String, action: Callable) -> Button:
    var item = Button.new()
    item.text = value
    item.custom_minimum_size.y = 38
    item.pressed.connect(action)
    return item

func box_style(color: Color) -> StyleBoxFlat:
    var style = StyleBoxFlat.new()
    style.bg_color = color
    style.set_corner_radius_all(6)
    style.content_margin_left = 16
    style.content_margin_right = 16
    style.content_margin_top = 12
    style.content_margin_bottom = 12
    return style

func panel(parent: Node, color: Color = PANEL) -> VBoxContainer:
    var frame = PanelContainer.new()
    frame.add_theme_stylebox_override("panel", box_style(color))
    frame.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    parent.add_child(frame)
    var inner = VBoxContainer.new()
    inner.add_theme_constant_override("separation", 10)
    frame.add_child(inner)
    return inner

func build_ui() -> void:
    # Use installed CJK fonts; no font binaries are bundled.
    var system_font = SystemFont.new()
    system_font.font_names = PackedStringArray(["Microsoft YaHei", "Microsoft JhengHei", "PingFang SC", "Noto Sans CJK SC", "Noto Sans CJK TC", "WenQuanYi Zen Hei"])
    var ui_theme = Theme.new()
    ui_theme.default_font = system_font
    ui_theme.default_font_size = 17
    theme = ui_theme
    var bg = ColorRect.new()
    bg.color = Color("141d1a")
    bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    add_child(bg)
    var margin = MarginContainer.new()
    margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    for side in ["left", "right", "top", "bottom"]:
        margin.add_theme_constant_override("margin_" + side, 20)
    add_child(margin)
    var root = VBoxContainer.new()
    root.add_theme_constant_override("separation", 14)
    margin.add_child(root)
    var header = HBoxContainer.new()
    header.add_theme_constant_override("separation", 18)
    root.add_child(header)
    header.add_child(text_label("宗族纪事", 32, GOLD))
    resource_label = text_label("", 16)
    resource_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    header.add_child(resource_label)
    date_label = text_label("", 20)
    header.add_child(date_label)
    var toolbar = HBoxContainer.new()
    toolbar.add_theme_constant_override("separation", 8)
    root.add_child(toolbar)
    play_button = button("继续", toggle_play)
    toolbar.add_child(play_button)
    speed_button = OptionButton.new()
    speed_button.add_item("慢速 · 每秒1日")
    speed_button.add_item("中速 · 每秒5日")
    speed_button.add_item("快速 · 每秒30日")
    speed_button.select(1)
    toolbar.add_child(speed_button)
    toolbar.add_child(button("+1日", func(): World.advance_days(1)))
    toolbar.add_child(button("+1月", func(): World.advance_days(30)))
    toolbar.add_child(button("+1年", func(): World.advance_days(360)))
    var spacer = Control.new()
    spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    toolbar.add_child(spacer)
    toolbar.add_child(button("存档", save_current))
    toolbar.add_child(button("读档", load_current))
    toolbar.add_child(button("新开局", confirm_reset))
    var body = HBoxContainer.new()
    body.size_flags_vertical = Control.SIZE_EXPAND_FILL
    body.add_theme_constant_override("separation", 14)
    root.add_child(body)
    var sidebar = PanelContainer.new()
    sidebar.custom_minimum_size.x = 112
    sidebar.add_theme_stylebox_override("panel", box_style(PANEL))
    body.add_child(sidebar)
    nav = VBoxContainer.new()
    nav.add_theme_constant_override("separation", 8)
    sidebar.add_child(nav)
    nav.add_child(text_label("经营", 17, GOLD))
    for group in MENU_GROUPS:
        var b = button(group, show_group.bind(group))
        b.toggle_mode = true
        b.custom_minimum_size.y = 46
        nav_buttons[group] = b
        nav.add_child(b)
    var nav_space := Control.new()
    nav_space.size_flags_vertical = Control.SIZE_EXPAND_FILL
    nav.add_child(nav_space)
    nav.add_child(text_label("V3.4", 14, MUTED))
    var workspace := VBoxContainer.new()
    workspace.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    workspace.size_flags_vertical = Control.SIZE_EXPAND_FILL
    workspace.add_theme_constant_override("separation", 10)
    body.add_child(workspace)
    subnav = HBoxContainer.new()
    subnav.add_theme_constant_override("separation", 6)
    workspace.add_child(subnav)
    var separator := HSeparator.new()
    workspace.add_child(separator)
    content_scroll = ScrollContainer.new()
    content_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    content_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
    content_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
    workspace.add_child(content_scroll)
    content = VBoxContainer.new()
    content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    content.add_theme_constant_override("separation", 12)
    content_scroll.add_child(content)
    status_label = text_label("原型 V0.0.5.5c · 分组导航", 15, MUTED)
    root.add_child(status_label)
    timer = Timer.new()
    timer.wait_time = 1.0
    timer.timeout.connect(func(): World.advance_days([1, 5, 30][speed_button.selected]))
    add_child(timer)

func toggle_play() -> void:
    if timer.is_stopped():
        timer.start()
        play_button.text = "暂停"
    else:
        pause_time()

func pause_time() -> void:
    timer.stop()
    play_button.text = "继续"

func group_for_page(page: String) -> String:
    for group in MENU_GROUPS:
        for entry in MENU_GROUPS[group]:
            if entry[1] == page:
                return group
    return ""

func show_group(group: String) -> void:
    if not MENU_GROUPS.has(group):
        return
    var target: String = remembered_pages.get(group, MENU_GROUPS[group][0][1])
    show_tab(target)

func show_tab(tab: String) -> void:
    var group := group_for_page(tab)
    if group.is_empty():
        return
    if active_tab != tab:
        var previous_group := group_for_page(active_tab)
        active_tab = tab
        content_scroll.scroll_vertical = 0
        if tab == "庄园管理" and (previous_group == group or not remembered_pages.has(group)):
            estate_page = "总览"
        elif tab == "产业经营":
            estate_page = "产业"
        elif tab == "庄园设施":
            estate_page = "设施"
        elif tab == "庄园人口":
            estate_page = "人口"
        elif tab == "国家与地区" and (previous_group == group or not remembered_pages.has(group)):
            region_tab = 2
        elif tab == "地方资源":
            region_tab = 3
        elif tab == "政治势力":
            region_tab = 1
    remembered_pages[group] = tab
    refresh()

func refresh_navigation() -> void:
    var group := group_for_page(active_tab)
    if group.is_empty():
        active_tab = "宗族总览"
        group = "宗族"
    for key in nav_buttons:
        nav_buttons[key].set_pressed_no_signal(key == group)
    if displayed_group != group:
        for child in subnav.get_children():
            subnav.remove_child(child)
            child.queue_free()
        subnav_buttons.clear()
        for entry in MENU_GROUPS[group]:
            var b := button(str(entry[0]), show_tab.bind(str(entry[1])))
            b.toggle_mode = true
            b.custom_minimum_size.y = 34
            subnav.add_child(b)
            subnav_buttons[entry[1]] = b
        displayed_group = group
    for key in subnav_buttons:
        subnav_buttons[key].set_pressed_no_signal(key == active_tab)

func refresh() -> void:
    if not World.simulation_error.is_empty():
        pause_time()
        status_label.text = World.simulation_error
        for child in content.get_children():
            content.remove_child(child)
            child.queue_free()
        content.add_child(text_label(World.simulation_error, 20, GOLD))
        return
    refresh_navigation()
    var state: Dictionary = World.state
    if state.is_empty():
        date_label.text = "未初始化"
        resource_label.text = "世界数据加载失败"
        status_label.text = "初始剧本无效，请查看 Godot 调试器中的校验信息。"
        for child in content.get_children():
            content.remove_child(child)
            child.queue_free()
        content.add_child(text_label("世界数据加载失败", 28, GOLD))
        content.add_child(text_label("请检查 data/scenario.json 和调试器；修复后可点击新开局。"))
        return
    var clan: Dictionary = state["clan"]
    date_label.text = World.date_text()
    resource_label.text = "资金 %d贯  粮食 %s石  马匹 —  兵器 —  族人 %d" % [int(clan["cash"]), "%.2f" % (float(clan["grain"]) / 400.0), Population.clan_summary(World.world_state, int(clan["id"]))["living"]]
    for child in content.get_children():
        content.remove_child(child)
        child.queue_free()
    match active_tab:
        "宗族总览": overview()
        "宗族本部": headquarters_preview()
        "核心人物": roster("core")
        "人物名册": roster("all")
        "人才库": talents()
        "历史档案": archive_view()
        "房支与家庭": households()
        "家谱": genealogy()
        "财产账簿": property_book()
        "商品库存": commodity_overview()
        "地区市场": market_preview()
        "贸易运输": planned_page("贸易运输", "商品运输、自动采购和销售尚未实现。")
        "国家与地区", "地方资源", "政治势力": geography()
        "庄园管理", "产业经营", "庄园设施", "庄园人口": estate_management()
        "纪事": chronicle()

func headquarters_preview() -> void:
    heading("宗族本部", "规划中的功能建筑；建设与服务尚未开放")
    for item in [["祠堂", "宗族历史功绩与出生传承"], ["学堂", "基础文化教育与文才培养"], ["演武场", "基础武艺教育与武才培养"]]:
        var block := panel(content)
        block.add_child(text_label(str(item[0]), 22, GOLD))
        block.add_child(text_label(str(item[1]), 16, MUTED))
        block.add_child(text_label("尚未建设建筑系统", 15, MUTED))
        if item[0] == "祠堂":
            var clan_id := int(World.world_state["player_clan_id"])
            var levels := Legacy.levels(World.world_state, clan_id)
            for i in range(Legacy.DOMAINS.size()):
                var key: String = Legacy.DOMAINS[i]
                var level := int(levels[key])
                block.add_child(text_label("%s · %s Lv.%d | 高资质与特质概率 +%d个百分点" % [Legacy.LABELS[i], Legacy.TITLES[i], level, Legacy.BONUS[level]], 16))
            var count := 0
            for event in World.world_state["legacy_achievements"]:
                if event["clan_id"] == clan_id:
                    count += 1
                    block.add_child(text_label("%s · %s · 功绩+%d · 第%d日" % [World.person_name(int(event["person_id"])), event["code"], event["rank"], event["day"]], 16))
            if count == 0:
                block.add_child(text_label("暂无已登记功绩；官职、军事等成就来源尚未接入。", 15, MUTED))
            block.add_child(button("查看家谱（现有功能）", show_tab.bind("家谱")))
            block.add_child(button("宗祧与过继（现有功能）", show_tab.bind("宗族总览")))

func commodity_overview() -> void:
    heading("商品库存", "当前为宗族统一粮食账户；分地点库存尚未开放")
    var c: Dictionary = World.state["clan"]
    var block := panel(content)
    block.add_child(text_label("粮食 · %.2f石" % (float(c["grain"]) / 400.0), 22, GOLD))
    block.add_child(text_label("马匹 · 尚未实现", 18, MUTED))
    block.add_child(text_label("兵器 · 尚未实现", 18, MUTED))

func market_preview() -> void:
    heading("地区市场", "粮食、马匹、兵器商品市场尚未开放")
    var block := panel(content)
    block.add_child(text_label("现有地产市场", 20, GOLD))
    block.add_child(text_label("土地买卖仍可通过天下页面的地产市场进行。", 16, MUTED))
    block.add_child(button("前往地产市场", open_land_market))

func open_land_market() -> void:
    var clan: Dictionary = World.state["clan"]
    var home := World.entity("settlements", int(clan["home_settlement_id"]))
    if not home.is_empty():
        selected_region = int(home["region_id"])
    active_tab = "国家与地区"
    remembered_pages["天下"] = active_tab
    region_tab = 4
    content_scroll.scroll_vertical = 0
    refresh()

func planned_page(title: String, description: String) -> void:
    heading(title, description)
    var block := panel(content)
    block.add_child(text_label("尚未开放", 20, MUTED))

func heading(title: String, description: String) -> void:
    content.add_child(text_label(title, 28, GOLD))
    content.add_child(text_label(description, 16, MUTED))

func overview() -> void:
    var s: Dictionary = World.state
    var c: Dictionary = s["clan"]
    heading(str(c["name"]), str(c["location"]))
    var summary = panel(content)
    summary.add_child(text_label("宗祧承继人  ·  " + World.person_name(int(c["lineage_holder_id"])), 22))
    summary.add_child(text_label("实际主事：%s%s" % [World.person_name(int(c["leader_id"])), "（摄理）" if c["regent_id"] != -1 else ""]))
    var household := World.entity("households", int(c["core_household_id"]))
    summary.add_child(text_label("核心家庭：" + str(household.get("name", "待承宗"))))
    var holder := World.person_by_id(int(c["lineage_holder_id"]))
    for p in s["characters"]:
        if Lineage.can_adopt(World.world_state, holder, p):
            summary.add_child(button("过继承宗：" + str(p["name"]), arrange_adoption.bind(int(p["id"]))))
    for g in World.world_state["population_groups"]:
        var h := World.entity("households", int(g["household_id"]))
        var b := World.entity("branches", int(h.get("branch_id", -1)))
        if b.get("clan_id", -1) != c["id"] or g["sex"] != "男" or g["married"] or g["birth_status"] == "married_in" or World.world_state["day"] - g["birth_day"] >= 18 * 360:
            continue
        var preview := {"id": -2, "clan_id": c["id"], "branch_id": b["id"], "household_id": h["id"], "birth_day": g["birth_day"], "death_day": -1, "sex": "男", "birth_status": g["birth_status"], "adoptive_father_id": -1}
        if Lineage.can_adopt(World.world_state, holder, preview):
            summary.add_child(button("从%s过继男童（%d岁）" % [b["name"], floori((World.world_state["day"] - g["birth_day"]) / 360.0)], arrange_group_adoption.bind(int(g["id"]))))
    summary.add_child(text_label("%d 名成员    %d 个房支    %d 户家庭" % [Population.clan_summary(World.world_state, int(c["id"]))["living"], s["branches"].size(), s["households"].size()], 20))
    var demographics := Population.clan_summary(World.world_state, int(c["id"]))
    var population = panel(content)
    population.add_child(text_label("人口结构", 20, GOLD))
    var levels := Tiers.counts(World.world_state, int(c["id"]), Tiers.build(World.world_state))
    population.add_child(text_label("S核心 %d · A重要 %d · B普通具名 %d · C匿名 %d · H历史 %d" % [levels["S"], levels["A"], levels["B"], levels["C"], levels["H"]], 16))
    population.add_child(text_label("匿名群组人口 %d（已计入普通族人）" % demographics["anonymous"], 16, MUTED))
    population.add_child(text_label("核心 %d人 · 旁支人才 %d人 · 普通族人 %d人" % [demographics["core"], demographics["talents"], demographics["ordinary"]]))
    population.add_child(text_label("未成年 %d · 成年 %d · 60岁以上 %d · 历史记录 %d" % [demographics["children"], demographics["adults"], demographics["elders"], demographics["historical"]], 16, MUTED))
    var assets = panel(content)
    assets.add_child(text_label("宗族资产", 20, GOLD))
    assets.add_child(text_label("族田 %d亩    公库 %d贯    储粮 %s石" % [int(c["land"]), int(c["cash"]), "%.2f" % (float(c["grain"]) / 400.0)], 20))
    var note = panel(content)
    note.add_child(text_label("当前原型范围", 20, GOLD))
    note.add_child(text_label("时间推进、组织查询、产业经营、财产统计、存读档。", 18))
    note.add_child(text_label("已模拟人口生命周期、宗族统一经济、土地交易及农业设施施工。", 16, MUTED))

func roster(mode: String = "all") -> void:
    var core_only := mode == "core"
    var allowed := ["S"] if core_only else ["S", "A"]
    heading("核心人物" if core_only else "人物名册", "核心家庭与传承人物" if core_only else "S核心、A重要；B普通具名仍保留身份")
    var levels := Tiers.build(World.world_state)
    var row = HBoxContainer.new()
    row.add_theme_constant_override("separation", 12)
    content.add_child(row)
    var list = panel(row)
    list.add_child(text_label("S级核心人物" if core_only else "S级核心与A级重要人物", 19, GOLD))
    for p in World.state["characters"]:
        if levels.get(p["id"], "H") not in allowed:
            continue
        var item = button("%s  ·  %d岁  ·  %s" % [str(p["name"]) + ("（已故）" if int(p.get("death_day", -1)) != -1 else ""), World.age_of(p), World.branch_name(int(p["branch_id"]))], select_person.bind(int(p["id"])))
        item.alignment = HORIZONTAL_ALIGNMENT_LEFT
        list.add_child(item)
    var detail = panel(row)
    var selected: Dictionary = World.person_by_id(selected_id)
    if selected.is_empty() or int(selected.get("clan_id", -1)) != int(World.state["clan"]["id"]) or selected.get("death_day", 0) != -1 or levels.get(selected.get("id", -1), "H") not in allowed:
        selected = {}
        for p in World.state["characters"]:
            if levels.get(p["id"], "H") in allowed:
                selected = p
                break
        if selected.is_empty():
            detail.add_child(text_label("暂无可查看的核心人物或人才。"))
            return
        selected_id = int(selected["id"])
    detail.add_child(text_label(str(selected["name"]) + " · " + str(levels[selected["id"]]) + "级", 28, GOLD))
    detail.add_child(text_label("%s · %d岁 · %s" % [selected["sex"], World.age_of(selected), selected["occupation"]]))
    detail.add_child(text_label("健康 %d / 100 · 营养 %d / 100" % [int(selected.get("health", 90)), int(selected.get("nutrition", 90))]))
    detail.add_child(text_label("生父：%s" % World.person_name(int(selected["father_id"]))))
    if selected.get("adoptive_father_id", -1) != -1:
        detail.add_child(text_label("承宗父：%s" % World.person_name(int(selected["adoptive_father_id"]))))
    if Lineage.is_core(World.world_state, selected) and Life.can_split(World.world_state, selected):
        detail.add_child(button("申请另立家庭", arrange_partition.bind(int(selected["id"]))))
    detail.add_child(text_label("母：%s" % World.person_name(int(selected["mother_id"]))))
    detail.add_child(text_label("婚姻与出身", 20, GOLD))
    var status_names := {"wife": "嫡出", "concubine": "庶出", "unknown": "未知", "married_in": "婚入"}
    detail.add_child(text_label("出身：" + str(status_names.get(selected["birth_status"], "未知"))))
    for relation in World.world_state["marriages"]:
        if selected["id"] not in [relation["husband_id"], relation["wife_id"]]:
            continue
        var other_id := int(relation["wife_id"] if selected["id"] == relation["husband_id"] else relation["husband_id"])
        detail.add_child(text_label("%s · %s · %s" % [World.person_name(other_id), "正妻关系" if relation["kind"] == "wife" else "妾室关系", "存续" if relation["end_day"] == -1 else "已终止"]))
    if Lineage.is_core(World.world_state, selected) and World.age_of(selected) >= 18 and selected["health"] >= 50:
        if (not Marriage.has_wife(World.world_state, int(selected["id"])) if selected["sex"] == "男" else Marriage.active_for(World.world_state, int(selected["id"])).is_empty()):
            detail.add_child(button("安排正妻婚配（20贯）", arrange_marriage.bind(int(selected["id"]), "wife")))
        if Marriage.can_add(World.world_state, selected, "concubine"):
            detail.add_child(button("纳妾（40贯）", arrange_marriage.bind(int(selected["id"]), "concubine")))
    detail.add_child(text_label("六维基础能力", 20, GOLD))
    for i in range(6):
        var r = HBoxContainer.new()
        detail.add_child(r)
        r.add_child(text_label(Legacy.LABELS[i], 18))
        var bar = ProgressBar.new()
        bar.max_value = 100
        bar.value = float(selected["abilities"][Legacy.DOMAINS[i]])
        bar.show_percentage = false
        bar.custom_minimum_size = Vector2(120, 20)
        bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
        r.add_child(bar)
        r.add_child(text_label(str(int(selected["abilities"][Legacy.DOMAINS[i]])), 18))

    var traits: Array = []
    for key in selected["traits"]:
        traits.append(Legacy.TRAITS[Legacy.DOMAINS.find(key)])
    detail.add_child(text_label("特质：" + ("无" if traits.is_empty() else "、".join(traits)), 16))

func archive_view() -> void:
    heading("历史人物档案", "按死亡日期倒序；保留真实姓名、亲属及生卒记录")
    var records := Tiers.archive(World.world_state, int(World.state["clan"]["id"]))
    var pages := maxi(1, ceili(float(records.size()) / 30.0))
    archive_page = clampi(archive_page, 0, pages - 1)
    var nav := HBoxContainer.new()
    content.add_child(nav)
    nav.add_child(button("上一页", change_archive_page.bind(-1)))
    nav.add_child(text_label("%d / %d页 · %d人" % [archive_page + 1, pages, records.size()]))
    nav.add_child(button("下一页", change_archive_page.bind(1)))
    for i in range(archive_page * 30, mini(records.size(), (archive_page + 1) * 30)):
        var p: Dictionary = records[i]
        var block = panel(content)
        block.add_child(text_label("%s · H级 · 享年%d岁" % [p["name"], floori((p["death_day"] - p["birth_day"]) / 360.0)], 20, GOLD))
        block.add_child(text_label("出生纪日 %d · 去世纪日 %d · %s" % [p["birth_day"], p["death_day"], World.branch_name(int(p["branch_id"]))]))
        block.add_child(text_label("生父：%s · 生母：%s" % [World.person_name(int(p["father_id"])), World.person_name(int(p["mother_id"]))]))
    if records.is_empty():
        content.add_child(text_label("暂无历史人物。"))

func change_archive_page(delta: int) -> void:
    archive_page += delta
    refresh()

func talents() -> void:
    heading("宗族人才库", "每年评估具名及匿名旁支；实体化扣减群组人口")
    var candidates := Lineage.talent_candidates(World.world_state, int(World.state["clan"]["id"]))
    if candidates.is_empty():
        content.add_child(text_label("暂无已发现人才。推进时间后进行年度评估。", 17, MUTED))
    for p in candidates:
        var block = panel(content)
        block.add_child(text_label("%s · %s · %d岁" % [p["name"], World.branch_name(int(p["branch_id"])), World.age_of(p)], 22, GOLD))
        var values: Array = []
        for key in Legacy.DOMAINS:
            values.append(p["abilities"][key])
        block.add_child(text_label("军%d 政%d 商%d 武%d 谋%d 交%d" % values))
        block.add_child(button("查看人物", open_talent.bind(int(p["id"]))))

func open_talent(id: int) -> void:
    selected_id = id
    show_tab("人物名册")

func arrange_partition(id: int) -> void:
    pause_time()
    if not World.arrange_partition(id):
        status_label.text = "分家失败：需符合婚配、年龄、宗祧及家庭条件。"

func arrange_group_adoption(id: int) -> void:
    pause_time()
    if not World.arrange_group_adoption(id):
        status_label.text = "群组过继失败：候选不再符合条件。"

func arrange_adoption(id: int) -> void:
    pause_time()
    if not World.arrange_adoption(id):
        status_label.text = "过继失败：请检查宗祧子嗣和候选资格。"

func arrange_marriage(id: int, kind: String) -> void:
    pause_time()
    if not World.arrange_marriage(id, kind):
        status_label.text = "婚配失败：请检查宗族资金、年龄、健康及现有婚姻。"

func select_person(id: int) -> void:
    selected_id = id
    refresh()

func households() -> void:
    heading("房支与家庭", "家庭负责婚育与生活，产业及口粮由宗族统一管理")
    var members_by_house := Population.living_by_house(World.world_state)
    for b in World.state["branches"]:
        var block = panel(content)
        block.add_child(text_label("%s  ·  主事：%s" % [b["name"], World.person_name(int(b["head_id"]))], 21, GOLD))
        for h in World.state["households"]:
            if int(h["branch_id"]) != int(b["id"]):
                continue
            var names: PackedStringArray = []
            for p in members_by_house.get(h["id"], []):
                if Lineage.is_core(World.world_state, p) or p.get("talent_discovered", false) or p["id"] == h["head_id"]:
                    names.append(str(p["name"]))
            block.add_child(text_label("%s  |  %d人" % [h["name"], members_by_house.get(h["id"], []).size() + Anonymous.count_house(World.world_state, int(h["id"]))]))
            block.add_child(text_label("、".join(names), 16, MUTED))

func genealogy() -> void:
    heading("家谱", "核心家庭与旁支重要人物；普通族人仍保留在底层数据中")
    var ancestor = panel(content)
    for p in World.state["ancestors"]:
        ancestor.add_child(text_label(str(p["name"]), 24, GOLD))
    for b in World.state["branches"]:
        var group = panel(content)
        group.add_child(text_label("%s  /  %s" % [b["name"], World.person_name(int(b["head_id"]))], 22, GOLD))
        for p in World.state["characters"]:
            if int(p["branch_id"]) != int(b["id"]) or int(p["father_id"]) == -1 or not (Lineage.is_core(World.world_state, p) or p.get("talent_discovered", false)):
                continue
            if p["death_day"] != -1 and not p.get("talent_discovered", false):
                continue
            var depth: int = genealogy_depth(p)
            group.add_child(text_label("    ".repeat(depth - 1) + "└ " + str(p["name"]) + "  ·  父：" + World.person_name(int(p["father_id"])), 17))

func genealogy_depth(person: Dictionary) -> int:
    var depth: int = 0
    var visited: Dictionary = {}
    var current: Dictionary = person
    while not current.is_empty():
        var id := int(current["id"])
        if visited.has(id):
            break
        visited[id] = true
        current = World.person_by_id(int(current.get("father_id", -1)))
        if not current.is_empty():
            depth += 1
    return maxi(depth, 1)

func select_region(id: int) -> void:
    selected_region = id
    selected_estate = -1
    refresh()

func geography() -> void:
    heading("国家与地区", "区域地图 · 聚落与产业据点 · 不管理土地格子")
    var s: Dictionary = World.world_state
    var region := World.entity("regions", selected_region)
    if selected_region != -1 and region.is_empty():
        selected_region = -1
    var navigation := HBoxContainer.new()
    content.add_child(navigation)
    navigation.add_child(button("全国", select_region.bind(-1)))
    var chain: Array = []
    var current := region
    while not current.is_empty():
        chain.push_front(current)
        current = World.entity("regions", int(current["parent_id"]))
    for item in chain:
        navigation.add_child(button(str(item["name"]), select_region.bind(int(item["id"]))))
    var children: Array = []
    for item in s["regions"]:
        if item["parent_id"] == selected_region:
            children.append(item)
    if not children.is_empty():
        var map := RegionMap.new()
        map.configure(children, -1, get_theme_default_font())
        map.region_selected.connect(select_region)
        content.add_child(map)
        content.add_child(text_label("行政示意图：点击区域进入详情，位置暂不代表真实地理。", 15, MUTED))
    if selected_region == -1:
        for polity in s["polities"]:
            content.add_child(text_label(str(polity["name"]), 22, GOLD))
        return
    var data := Regions.summary(s, selected_region)
    var info = panel(content)
    info.add_child(text_label(str(region["name"]), 26, GOLD))
    info.add_child(text_label("登记人口 %d人 · 在册家庭 %d户 · 聚落 %d处" % [data["population"], data["households"], data["settlements"]]))
    info.add_child(text_label("独立居民 %d人 · 民户 %d户" % [data["local_population"], data["local_households"]], 16))
    info.add_child(text_label("登记耕地 %d亩 · 本族关联地产 %d亩 · 地产 %d项" % [data["land"], data["player_land"], data["holdings"]]))
    var legal := World.entity("polities", int(region["legal_polity_id"]))
    var actual := World.entity("polities", int(region["controlling_polity_id"]))
    info.add_child(text_label("法定归属：%s | 实际控制：%s" % [legal.get("name", "无"), actual.get("name", "无")], 16, MUTED))
    var tabs := HBoxContainer.new()
    content.add_child(tabs)
    var tab_names := ["产业与聚落", "地方势力", "行政", "资源", "地产市场"]
    for i in range(tab_names.size()):
        var tab := button(tab_names[i], change_region_tab.bind(i))
        tab.disabled = i == region_tab
        tabs.add_child(tab)
    match region_tab:
        0:
            for settlement in s["settlements"]:
                if Regions.within(s, int(settlement["region_id"]), selected_region):
                    content.add_child(text_label("聚落：" + str(settlement["name"]), 20, GOLD))
            for a in Regions.assets_in(s, selected_region):
                var owner := World.entity(str(a["owner_kind"]), int(a["owner_id"]))
                var block = panel(content)
                block.add_child(button("%s · %d亩 · %s" % [a["name"], a["area"], owner.get("name", "未知")], select_estate.bind(int(a["id"]))))
                if selected_estate == a["id"]:
                    estate_detail(block, a)
        1:
            for id in data["by_clan"]:
                var clan := World.entity("clans", int(id))
                content.add_child(text_label("%s · 登记地产%d亩" % [clan.get("name", "其他产权主体"), data["by_clan"][id]]))
            content.add_child(text_label("地产占比不等于行政权或社会影响力；影响力尚未模拟。", 16, MUTED))
        2:
            for item in children:
                content.add_child(button(str(item["name"]), select_region.bind(int(item["id"]))))
            content.add_child(text_label("行政职位及地方治理尚未实现。", 16, MUTED))
        3:
            content.add_child(text_label("已登记耕地：%d亩" % data["land"], 20))
            content.add_child(text_label("可开发容量 %d亩 · 未开发 %d亩" % [data["land_capacity"], data["undeveloped"]]))
            content.add_child(text_label("在建预留 %d亩 · 可申请开垦 %d亩" % [data["reserved"], data["available"]]))
            for settlement in s["settlements"]:
                if not Regions.within(s, int(settlement["region_id"]), selected_region):
                    continue
                var place := int(settlement["id"])
                var block = panel(content)
                var available := Land.available(s, place)
                block.add_child(text_label("%s · 可开发%d亩 · 本族公役劳力%.1f" % [settlement["name"], available, Land.labor(s, int(s["player_clan_id"]), place)], 19, GOLD))
                for project in s["land_projects"]:
                    if project["settlement_id"] == place:
                        block.add_child(text_label("开荒%d亩 · 进度 %.1f%%" % [project["area"], 100.0 * project["work_done"] / project["work_required"]]))
                if available > 0:
                    var qty := SpinBox.new()
                    qty.min_value = 1
                    qty.max_value = available
                    qty.step = 1
                    block.add_child(qty)
                    block.add_child(button("申请开垦（2贯/亩）", reclaim_land.bind(place, qty)))
            content.add_child(text_label("每公役劳力每月开垦5亩；秋收月停工，完工才登记公田。", 16, MUTED))
        4:
            for a in Regions.assets_in(s, selected_region):
                var offer := Land.listing(s, int(a["id"]))
                if offer.is_empty() or offer["seller_kind"] != "local_households":
                    continue
                var block = panel(content)
                block.add_child(text_label("%s · 挂牌%d亩 · %d贯/亩" % [a["name"], offer["remaining"], offer["unit_price"]], 20, GOLD))
                var amount := SpinBox.new()
                amount.min_value = 1
                amount.max_value = offer["remaining"]
                amount.step = 1
                block.add_child(amount)
                block.add_child(button("宗族公库购买", purchase_land.bind(int(a["id"]), amount)))
            for a in Regions.assets_in(s, selected_region):
                if a["owner_kind"] != "clans" or a["owner_id"] != s["player_clan_id"]:
                    continue
                var block = panel(content)
                var offer := Land.listing(s, int(a["id"]))
                block.add_child(text_label("%s · 公田%d亩" % [a["name"], a["area"]], 19, GOLD))
                if not offer.is_empty():
                    block.add_child(text_label("挂牌%d亩 · %d贯/亩" % [offer["remaining"], offer["unit_price"]]))
                    block.add_child(button("撤回挂牌", cancel_land.bind(int(a["id"]))))
                else:
                    var qty := SpinBox.new()
                    qty.min_value = 1
                    qty.max_value = a["area"]
                    qty.step = 1
                    block.add_child(qty)
                    block.add_child(button("挂牌出售", offer_land.bind(int(a["id"]), qty)))
            content.add_child(text_label("民户每季按资金及土地需求购买，挂牌价格每季调整。", 16, MUTED))

func offer_land(id: int, amount: SpinBox) -> void:
    var quantity := int(amount.value)
    pause_time()
    if not World.offer_land(id, quantity):
        status_label.text = "挂牌失败：仅可出售尚未挂牌的本族公田。"

func cancel_land(id: int) -> void:
    pause_time()
    if not World.cancel_land_offer(id):
        status_label.text = "撤回挂牌失败。"

func reclaim_land(id: int, amount: SpinBox) -> void:
    var quantity := int(amount.value)
    pause_time()
    if not World.start_reclamation(id, quantity):
        status_label.text = "开荒失败：检查公库、可开发面积、当地公役劳力及在建项目。"

func purchase_land(id: int, amount: SpinBox) -> void:
    var quantity := int(amount.value)
    pause_time()
    if not World.buy_land(id, quantity):
        status_label.text = "购地失败：请检查挂牌数量和公库资金。"

func change_region_tab(index: int) -> void:
    region_tab = index
    active_tab = "政治势力" if index == 1 else ("地方资源" if index == 3 else "国家与地区")
    remembered_pages["天下"] = active_tab
    refresh()

func choose_estate_page(tab: String) -> void:
    estate_page = tab
    active_tab = {"产业": "产业经营", "设施": "庄园设施", "人口": "庄园人口", "总览": "庄园管理"}.get(tab, "庄园管理")
    remembered_pages["庄园"] = active_tab
    refresh()

func select_estate(id: int) -> void:
    selected_estate = id if selected_estate != id else -1
    refresh()

func estate_detail(block: VBoxContainer, asset: Dictionary) -> void:
    var settlement := World.entity("settlements", int(asset["settlement_id"]))
    block.add_child(text_label("所在聚落：%s · 面积：%d亩" % [settlement.get("name", "未知"), asset["area"]], 16))
    for e in World.world_state["enterprises"]:
        if e["asset_id"] != asset["id"]:
            continue
        block.add_child(text_label("%s · 管事：%s · 自耕" % [e["name"], World.person_name(int(e["manager_id"]))]))
        block.add_child(text_label("最近秋收：%.2f石" % (float(e["last_harvest"]) / 400.0)))
        facility_detail(block, asset, e)

func facility_detail(block: VBoxContainer, asset: Dictionary, enterprise: Dictionary) -> void:
    var s: Dictionary = World.world_state
    var public_land: bool = asset["owner_kind"] == "clans" and asset["owner_id"] == s["player_clan_id"]
    var project := Facilities.for_enterprise(s, int(enterprise["id"]))
    for kind in FacilityRules.TYPES:
        var level := FacilityRules.level(enterprise, kind)
        block.add_child(text_label("%s · %d级" % [FacilityRules.label(kind), level], 16))
        if public_land and level < FacilityRules.MAX_LEVEL and project.is_empty():
            block.add_child(button("%s%d级（%d贯）" % ["建设" if level == 0 else "升级至", level + 1, FacilityRules.cost(kind, level + 1)], build_facility.bind(int(enterprise["id"]), kind)))
    if not project.is_empty():
        block.add_child(text_label("%s%d级在建 · %.1f%%" % [FacilityRules.label(project["kind"]), project["target_level"], 100.0 * project["work_done"] / project["work_required"]]))
        if public_land:
            block.add_child(button("取消施工（物料不退）", cancel_facility.bind(int(enterprise["id"]))))
    block.add_child(text_label("灌溉每级覆盖40亩、覆盖产量+20%；粮仓每级保护50石。", 15, MUTED))

func build_facility(id: int, kind: String) -> void:
    pause_time()
    if not World.build_facility(id, kind):
        status_label.text = "施工失败：检查公库、当地劳力、挂牌和其他施工。"

func cancel_facility(id: int) -> void:
    pause_time()
    if not World.cancel_facility(id):
        status_label.text = "取消施工失败。"

func property_book() -> void:
    heading("财产账簿", "宗族统一经营账户；家庭不再持有经营资产")
    var c: Dictionary = World.state["clan"]
    var public_box = panel(content)
    public_box.add_child(text_label("宗族资产", 21, GOLD))
    public_box.add_child(text_label("田地 %d亩  |  钱财 %d贯  |  粮食 %s石" % [int(c["land"]), int(c["cash"]), ("%.2f" % (float(c["grain"]) / 400.0))]))
    public_box.add_child(text_label("宗族口粮按月统一结算；国家、独立民户账户不属于宗族。", 16, MUTED))

    var s: Dictionary = World.world_state
    var clan_id := int(s["player_clan_id"])
    var ledger = panel(content)
    ledger.add_child(text_label("最近本族账户流水", 20, GOLD))
    var shown := 0
    var account_ids: Dictionary = {}
    for a in s["accounts"]:
        if a["owner_kind"] == "clans" and int(a["owner_id"]) == clan_id:
            account_ids[int(a["id"])] = true
    for i in range(s["ledger"].size() - 1, -1, -1):
        var entry: Dictionary = s["ledger"][i]
        if not account_ids.has(int(entry["account_id"])):
            continue
        ledger.add_child(text_label("第%d日 | 账户%d | %s | %s %s" % [int(entry["day"]), int(entry["account_id"]), entry["reason"], ("%+.2f" % (float(entry["delta"]) / 400.0) if entry["resource"] == "grain" else "%+d" % int(entry["delta"])), "石" if entry["resource"] == "grain" else "贯"], 15))
        shown += 1
        if shown >= 20:
            break

func estate_management() -> void:
    heading("庄园管理", "宗族统一经营，按聚落归集产业")
    var manager = EstateManager.new()
    content.add_child(manager)
    manager.setup(self, estate_group_key, estate_enterprise_id, estate_page)

func chronicle() -> void:
    heading("纪事", "全世界最近发生的经济事件")
    var entries: Array = World.world_state["chronicle"]
    var block = panel(content)
    if entries.is_empty():
        block.add_child(text_label("暂无纪事"))
    for i in range(entries.size() - 1, maxi(-1, entries.size() - 101), -1):
        var entry: Dictionary = entries[i]
        block.add_child(text_label("第%d日 · %s" % [int(entry["day"]), entry["text"]], 16))

func save_current() -> void:
    var result: Error = World.save_game()
    status_label.text = "已保存到 user://clan_save.json" if result == OK else "保存失败：" + error_string(result)

func load_current() -> void:
    pause_time()
    var result: Error = World.load_game()
    status_label.text = "已读取存档" if result == OK else "读取失败：" + error_string(result)

func confirm_reset() -> void:
    pause_time()
    var dialog = ConfirmationDialog.new()
    dialog.title = "重新开始"
    dialog.dialog_text = "重置当前世界？已有存档不会被删除。"
    dialog.confirmed.connect(func():
        selected_id = 1
        active_tab = "宗族总览"
        remembered_pages.clear()
        selected_region = -1
        region_tab = 0
        selected_estate = -1
        estate_group_key = ""
        estate_enterprise_id = -1
        estate_page = "总览"
        archive_page = 0
        content_scroll.scroll_vertical = 0
        World.new_game()
        status_label.text = "已建立新世界"
    )
    dialog.confirmed.connect(dialog.queue_free)
    dialog.canceled.connect(dialog.queue_free)
    add_child(dialog)
    dialog.popup_centered(Vector2i(420, 140))
