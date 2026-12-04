# 宗族纪事 / ClanChronicle

架空古代中国多世代宗族与庄园经营模拟。玩家以嫡长系为核心，统一经营宗族庄园、产业、人才和人脉；官场政治斗争与乱世军阀投资为可选进阶玩法。宗族传承是主线，国家兴亡是外部环境，不强制称帝。采用行政区域与产业据点，不恢复土地格子。

## 设计方向 V3.4（规划）
设计原则：庄园是经营组织，不是新产权主体；同一资产至多归一个庄园管理，产权与管理关系分开。庄园统计从底层账簿、产业与契约派生，不重复结算；旧存档不凭空生成财富。宗族统一经营，独立民户、其他宗族、集团财政及国家财政独立。玩家管理宗族产业和人才，旁支生活及职业行为自治，庄园可委派。发展路线包括地主豪族、商业世家、书香门第、乱世豪强，可并行转换。核心循环：产业经营→财富积累→人才与社会关系→新机会→反哺庄园及宗族。

首版产业仅农田、马场、兵器坊，商品仅粮食、马匹、兵器。宗族本部、产业庄园、商业管理为三个经营入口；商业管理负责地区市场、自动采购销售、物流和供应契约，不新增产权主体或生产产业。其他商品及产业延期，待核心经济循环验证后扩展。

已合并 V0.0.5.5a 农业设施；V0.0.5.5b 已合并；当前改造统一经营，下一阶段为独立庄园、宗族本部及地区资源；随后建设三商品分地点库存、农田/马场/兵器坊、地区市场、自动贸易及供应契约，再推进人才科举、官府采购、官场政治及乱世军需投资。当前可运行功能仍以以下版本记录为准。

宗族本部（规划）：独立于产业庄园，位于宗族核心聚落，首版仅提供祠堂、学堂、演武场三类功能建筑，分别连接宗族传承、基础文化教育与基础武艺训练；宗宅、议事厅、藏书楼、医馆、客舍和公仓后续扩展。宗族统一产权与资金，功能服务与经济生产分开，不重复人口和库存。详情见 PROJECT_PLAN.txt。

## 当前开发版 V0.0.5.5c3
- 六维能力：军、政、商、武、谋、交（Schema 19）。祠堂宗族传承框架：真实功绩推导六类等级，出生锁定高资质和特质概率；历史功绩来源及建筑服务尚未接入，未运行 Godot。详见 PROJECT_PLAN.txt。
- V0.0.5.5c2 稳定性修复与清理（Schema 18 不变）：删除旧公私产运行结算、家庭救济、私产析产及个人经营财产继承模块（inheritance.gd 与对应 UID）；分家资格归 lifecycle.can_split，宗祧与过继仍由 lineage 处理。保留全部历史账户、账簿、旧档迁移及有效资源 UID。新增同宗族管事校验及历史迁移补位，秋收当地劳力按经营面积比例分配；月结算索引失败或调试版完整校验失败时停止推进并禁止保存，提示读取有效存档（不自动回滚）。财务流水归商业账簿，庄园产业/设施/人口统一使用庄园管理组件，移除重复内层标签。已调整相关回归脚本，尚未运行 Godot。
- UI 分组导航（基于 V0.0.5.5c / Schema 18）：左侧六个一级入口：宗族、人物、庄园、商业、天下、纪事；固定顶部二级标签，各组记忆最近页面。保留现有家谱、房支、重要人物名册（S/A）、人才库、历史档案、庄园、产业明细、设施、财产账簿、行政区域、地产交易与开荒、纪事。核心人物为 S 级过滤视图；普通 B 级完整名册尚未扩展。本部为三建筑预览，祠堂链接既有宗祧和家谱；商品库存读取真实宗族粮食，马匹/兵器及商品市场、运输明确未开放。商业市场页可跳转现有地产市场。顶部资源栏增加未开放商品标记，保留时间控制和存读档。此次仅 UI 与导航测试，不改变运行经济逻辑或存档。
- V3.4 仅规划范围调整；当前代码仍为农田、灌溉渠、粮仓，马场、兵器坊及商品市场未实现。
- V0.0.5.5c / Schema 18：宗族统一经营已接入代码（未运行验证）。旧档按原宗族归集族内经营现金、粮食与土地，保留原资产/产业/账户ID及历史账簿，独立民户及国家不归并。家庭账户为零余额兼容记录，不再参与生产或消费；每月宗族直接按需求比例供应口粮，婚配由宗族付费，分家只改变家庭组织，死亡不析分经营资产。当地劳力按宗族和聚落共享，秋收按产业ID顺序使用，不跨地区重复分配；施工仍与秋收月份互斥。当前粮食暂为宗族共享账户，真实分地点库存待实现。
- 地区化产业布局见 PROJECT_PLAN.txt V3.2；独立庄园、地方资源容量及分地点库存仍待实现。
- V0.0.5.5b 首批：庄园按产权主体与聚落派生稳定组合键；公田及族内家庭私田分组，三栏导航、总览、产业、设施、人口与产权主体账户视图。公产管事任命经 World 副本校验，沿用企业 manager_id 与既有死亡补位；家庭私产只读（保留救济）。沿用 Schema 17，无新增存档字段。独立 Estate 持久实体、多庄园独立财务归因、劳力分配、商品库存及契约后续实现。
- 基础：Godot 4.6 / GDScript；时间、家庭、婚育、健康、农业、账户、行政区域、产业与存读档。
- 新增：宗祧继承人与成年主事分离，嫡子优先及先亡长子后代优先的简化继承；未成年摄理；核心家庭与旁支人才视图；年度人才发现（现有人物）。
- 新增：正妻与妾室独立婚姻历史、核心家庭主动婚配和纳妾、嫡庶出生、存活儿子个人遗产均分至家庭。
- 新增：个人遗产按子系代位、同户儿子逐次分家析产、生前宗祧过继、核心人物分家操作。
- 新增：按户人口特征队列经济结算、存活行为快照、人口结构汇总、成年一次性能力生成；普通人物仍保留ID。
- 新增：独立匿名群组、月度人口/经济结算、远支女婴入组、群组人才实体化及人口守恒；保留旧具名人物，新增匿名夫妻联合晋升、核心户保护、混合家庭分家、群组职位补缺及匿名男童过继；精确匿名后代私产继承仍待开发。
- 新增：S/A/B/C/H动态人物分类、重要人物名册、历史档案分页、职位候选索引及年度群组人才防重。死亡档案保留完整原人物记录；扩展行为调度接口尚未接入实际事件。
- 新增：死亡人物独立存入character_archive，月结算后归档；共享人物ID、完整记录、亲属、账簿及婚姻引用，存活集合不再累计死者。新增十年万人起始合成压力脚本（未运行，不保证人口维持万人）。
- 新增：聚落有限可开发土地容量、独立民户账户及农业口粮、挂牌民田按亩购买、区域资源及地产市场界面。旧档只初始化容量，不新增人口或财产；新游戏才初始化民户。
- 新增：民户年度汇总生死、季度自动挂牌和买地、供需修正报价、公田挂牌撤回、开荒预留/劳力/工期及肥力产量修正。
- 新增：宗族公田灌溉渠、粮仓1—3级建设升级、工期、公役劳力互斥、取消及农业产量/储粮保护。
- 历史 Schema 17：保留旧档人口和资产；未知嫡庶不编造历史，现有人才发现状态初始化。
- 尚未完成：赡养、未成年财产托管、完整家庭共有财产析产及死后立嗣、完整匿名继承、任命指令、产业市场、政治军事与国家模拟。具名旁支基础婚育死亡仍逐人结算，匿名群组独立结算；人才实体化不新增人口。
- 本次未运行Godot编译及回归测试。备份旧档后再试用。

## 运行
Godot 4.6打开 project.godot，F5。左侧进入庄园管理，或查看宗族、核心人物、人才库、房支、家谱、地产、行政区域和纪事。存档 user://clan_save.json。
新游戏：宗族24名人物、6户、3房、统一土地320亩、350贯、175石；沈家村额外3民户15人、民田120亩，合计440亩已开发、560亩未开发容量。旧档迁移保持原人口与资源总量，族内经营产权归宗族。

## 测试
```sh
python tests/check_scenario.py
godot --headless --path . --script tests/check_foundation.gd
godot --headless --path . --script tests/check_economy.gd
godot --headless --path . --script tests/check_lifecycle.gd
godot --headless --path . --script tests/check_population_economy.gd
godot --headless --path . --script tests/check_stability.gd
godot --headless --path . --script tests/check_regions.gd
godot --headless --path . --script tests/check_lineage.gd
godot --headless --path . --script tests/check_marriage_inheritance.gd
godot --headless --path . --script tests/check_estate_adoption.gd
godot --headless --path . --script tests/check_population_cohorts.gd
godot --headless --path . --script tests/check_anonymous_population.gd
godot --headless --path . --script tests/check_population_integration.gd
godot --headless --path . --script tests/check_person_tiers.gd
godot --headless --path . --script tests/check_person_archive.gd
godot --headless --path . --script tests/check_land_market.gd
godot --headless --path . --script tests/check_land_development.gd
godot --headless --path . --script tests/check_facilities.gd
godot --headless --path . --script tests/check_estates.gd
godot --headless --path . --script tests/check_navigation.gd
godot --headless --path . --script tests/check_clan_economy_migration.gd
godot --headless --path . --script tests/check_clan_legacy.gd
```

## 项目文档
- [PROJECT_PLAN.txt](PROJECT_PLAN.txt)：总体目标与版本路线。
- [GAMEPLAY.txt](GAMEPLAY.txt)：现有玩法、规则及计划。
- [PROJECT_ARCHITECTURE.md](PROJECT_ARCHITECTURE.md)：架构、迁移、测试及历史记录。
