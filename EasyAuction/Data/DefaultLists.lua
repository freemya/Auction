-- Default item catalogs. Runtime logic belongs in Store / UI, not this file.
-- Exact IDs are alternatives chosen by the user, never an automatic purchase bundle.
-- 1.60.1 intentionally has no retail item IDs; see docs/default_lists.md.
local addonName, ns = ... -- luacheck: ignore addonName
local L = ns.L

ns.DefaultLists = {
    schema = 1,
    versions = {
        ["12.1"] = {
            interface = 120100,
            revision = 1,
            lists = {
                {
                    id = "consumables", name = "默认消耗品", displayName = L["消耗品"], quantity = 1,
                    groups = {
                        { id = "buffs", name = "增益", items = {
                            { ids = {241320, 241321}, tag = "全能" },
                            { ids = {241326, 241327}, tag = "爆击" },
                            { ids = {241322, 241323}, tag = "精通" },
                            { ids = {241324, 241325}, tag = "急速" },
                            { ids = {259085}, tag = "符文" },
                            { ids = {272195, 272194}, tag = "团本" },
                            { ids = {243735, 243736}, tag = "治疗" },
                            { ids = {243733, 243734}, tag = "属性" },
                            { ids = {243737, 243738}, tag = "伤害" },
                            { ids = {237369, 237367}, tag = "钝器" },
                            { ids = {237371, 237370}, tag = "利刃" },
                            { ids = {237373, 237372}, tag = "精细" },
                        } },
                        { id = "food", name = "食物", items = {
                            { ids = {255845}, tag = "主属" },
                            { ids = {255846}, tag = "主属" },
                            { ids = {275264}, tag = "副属" },
                            { ids = {275265}, tag = "副属" },
                            { ids = {275266}, tag = "副属" },
                            { ids = {242272}, tag = "副属" },
                            { ids = {242273}, tag = "副属" },
                            { ids = {242275}, tag = "主属" },
                            { ids = {255848}, tag = "副属" },
                            { ids = {242274}, tag = "副属" },
                            { ids = {242277}, tag = "急速" },
                            { ids = {242286}, tag = "急速" },
                            { ids = {242278}, tag = "爆击" },
                            { ids = {242283}, tag = "爆击" },
                            { ids = {242287}, tag = "爆击" },
                            { ids = {242276}, tag = "全能" },
                            { ids = {242280}, tag = "全能" },
                            { ids = {242284}, tag = "全能" },
                            { ids = {242281}, tag = "精通" },
                            { ids = {242285}, tag = "精通" },
                            { ids = {242299}, tag = "加速" },
                            { ids = {242298}, tag = "加速" },
                            { ids = {242289}, tag = "肉柳" },
                        } },
                        { id = "potions", name = "药水", items = {
                            { ids = {241308, 241309}, tag = "主属" },
                            { ids = {241288, 241289}, tag = "副属" },
                            { ids = {271887, 271886}, tag = "全能" },
                            { ids = {271890, 271889}, tag = "暗伤" },
                            { ids = {241296, 241297}, tag = "伤害" },
                            { ids = {241286, 241287}, tag = "护盾" },
                            { ids = {241292, 241293}, tag = "主属" },
                            { ids = {271884, 271883}, tag = "生命" },
                            { ids = {241304, 241305}, tag = "生命" },
                            { ids = {241299}, tag = "生命" },
                            { ids = {241300, 241301}, tag = "法力" },
                            { ids = {241294, 241295}, tag = "法力" },
                            { ids = {241306, 241307}, tag = "血清" },
                            { ids = {241338, 241339}, tag = "缓落" },
                            { ids = {241302, 241303}, tag = "隐形" },
                        } },
                        { id = "other", name = "其他", items = {
                            { ids = {244639}, tag = "嗜血" },
                            { ids = {248486, 269586}, tag = "战复" },
                            { ids = {132514}, tag = "修理" },
                            { ids = {260232}, tag = "钥匙" },
                            { ids = {245799, 245800}, tag = "银月" },
                            { ids = {245793, 245794}, tag = "奇点" },
                            { ids = {245795, 245796}, tag = "哈籁" },
                            { ids = {245797, 245798}, tag = "阿曼" },
                        } },
                    },
                },
                {
                    id = "gems", name = "默认宝石", displayName = L["宝石"], quantity = 1,
                    groups = {
                        { id = "diamonds", name = "钻石", items = {
                            { ids = {240968, 240969}, tag = "法力" },
                            { ids = {240970, 240971}, tag = "护甲" },
                            { ids = {240966, 240967}, tag = "爆效" },
                            { ids = {240982, 240983}, tag = "主属" },
                        } },
                        { id = "bloodstones", name = "血石", items = {
                            { ids = {241142}, tag = "决心" },
                            { ids = {241143}, tag = "感知" },
                            { ids = {241144}, tag = "坚韧" },
                        } },
                        { id = "high_gems", name = "高级宝石", items = {
                            { ids = {240903, 240904}, tag = "爆击" },
                            { ids = {240907, 240908}, tag = "爆精" },
                            { ids = {240905, 240906}, tag = "爆急" },
                            { ids = {240909, 240910}, tag = "爆全" },
                            { ids = {240895, 240896}, tag = "精通" },
                            { ids = {240897, 240898}, tag = "精爆" },
                            { ids = {240899, 240900}, tag = "精急" },
                            { ids = {240901, 240902}, tag = "精全" },
                            { ids = {240887, 240888}, tag = "急速" },
                            { ids = {240889, 240890}, tag = "急爆" },
                            { ids = {240891, 240892}, tag = "急精" },
                            { ids = {240893, 240894}, tag = "急全" },
                            { ids = {240911, 240912}, tag = "全能" },
                            { ids = {240913, 240914}, tag = "全爆" },
                            { ids = {240917, 240918}, tag = "全精" },
                            { ids = {240915, 240916}, tag = "全急" },
                        } },
                        { id = "low_gems", name = "初级宝石", items = {
                            { ids = {240871, 240872}, tag = "爆击" },
                            { ids = {240875, 240876}, tag = "爆精" },
                            { ids = {240873, 240874}, tag = "爆急" },
                            { ids = {240877, 240878}, tag = "爆全" },
                            { ids = {240863, 240864}, tag = "精通" },
                            { ids = {240865, 240866}, tag = "精爆" },
                            { ids = {240867, 240868}, tag = "精急" },
                            { ids = {240869, 240870}, tag = "精全" },
                            { ids = {240855, 240856}, tag = "急速" },
                            { ids = {240857, 240858}, tag = "急爆" },
                            { ids = {240859, 240860}, tag = "急精" },
                            { ids = {240861, 240862}, tag = "急全" },
                            { ids = {240879, 240880}, tag = "全能" },
                            { ids = {240881, 240882}, tag = "全爆" },
                            { ids = {240885, 240886}, tag = "全精" },
                            { ids = {240883, 240884}, tag = "全急" },
                        } },
                    },
                },
                {
                    id = "enchants", name = "默认附魔", displayName = L["附魔"], quantity = 1,
                    groups = {
                        { id = "enchant_weapon", name = "武器", items = {
                            { ids = {244028, 244029}, tag = "主属" },
                            { ids = {273072, 273071}, tag = "副属" },
                            { ids = {243970, 243971}, tag = "爆击" },
                            { ids = {244030, 244031}, tag = "精通" },
                            { ids = {243972, 243973}, tag = "急速" },
                            { ids = {244001, 244000}, tag = "全能" },
                            { ids = {243998, 243999}, tag = "伤害" },
                            { ids = {243996, 243997}, tag = "治疗" },
                            { ids = {243968, 243969}, tag = "流血" },
                            { ids = {244026, 244027}, tag = "火焰" },
                            { ids = {257745, 257746}, tag = "鹰眼" },
                            { ids = {257747, 257748}, tag = "猫眼" },
                            { ids = {257749, 257750}, tag = "毒弹" },
                            { ids = {257751, 257752}, tag = "轰弹" },
                        } },
                        { id = "enchant_helm", name = "头盔", items = {
                            { ids = {243980, 243981}, tag = "加速" },
                            { ids = {243950, 243951}, tag = "吸血" },
                            { ids = {244006, 244007}, tag = "闪避" },
                            { ids = {243978, 243979}, tag = "加速" },
                            { ids = {243948, 243949}, tag = "吸血" },
                            { ids = {244004, 244005}, tag = "闪避" },
                        } },
                        { id = "enchant_shoulder", name = "护肩", items = {
                            { ids = {243962, 243963}, tag = "加速" },
                            { ids = {244020, 244021}, tag = "吸血" },
                            { ids = {243990, 243991}, tag = "闪避" },
                            { ids = {243960, 243961}, tag = "加速" },
                            { ids = {244018, 244019}, tag = "吸血" },
                            { ids = {243988, 243989}, tag = "闪避" },
                        } },
                        { id = "enchant_chest", name = "胸甲", items = {
                            { ids = {243976, 243977}, tag = "主属" },
                            { ids = {243974, 243975}, tag = "敏捷" },
                            { ids = {243946, 243947}, tag = "力量" },
                            { ids = {244002, 244003}, tag = "智力" },
                        } },
                        { id = "enchant_legs", name = "腿甲", items = {
                            { ids = {244642, 244643}, tag = "护甲" },
                            { ids = {244640, 244641}, tag = "耐力" },
                            { ids = {244644, 244645}, tag = "弱效" },
                            { ids = {240154, 240155}, tag = "法力" },
                            { ids = {240094, 240133}, tag = "耐力" },
                            { ids = {240156, 240157}, tag = "弱效" },
                        } },
                        { id = "enchant_boots", name = "靴子", items = {
                            { ids = {244008, 244009}, tag = "加速" },
                            { ids = {243982, 243983}, tag = "吸血" },
                            { ids = {243952, 243953}, tag = "闪避" },
                        } },
                        { id = "enchant_gloves", name = "手套", items = {
                            { ids = {34330}, tag = "耐力" },
                        } },
                        { id = "enchant_ring", name = "戒指", items = {
                            { ids = {243986, 243987}, tag = "爆击" },
                            { ids = {243958, 243959}, tag = "精通" },
                            { ids = {244014, 244015}, tag = "急速" },
                            { ids = {244016, 244017}, tag = "全能" },
                            { ids = {243956, 243957}, tag = "爆效" },
                            { ids = {243984, 243985}, tag = "爆击" },
                            { ids = {243954, 243955}, tag = "精通" },
                            { ids = {244010, 244011}, tag = "急速" },
                            { ids = {244012, 244013}, tag = "全能" },
                        } },
                        { id = "enchant_tool", name = "工具", items = {
                            { ids = {244024, 244025}, tag = "奇思" },
                            { ids = {243966, 243967}, tag = "充裕" },
                            { ids = {243994, 243995}, tag = "产能" },
                            { ids = {243964, 243965}, tag = "感知" },
                            { ids = {244022, 244023}, tag = "熟练" },
                            { ids = {243992, 243993}, tag = "精细" },
                        } },
                    },
                },
                {
                    id = "crafting", name = "默认制造", displayName = L["制造"], quantity = 1,
                    groups = {
                        { id = "missive_gear", name = "装备公函", items = {
                            { ids = {245789, 245790}, tag = "爆精" },
                            { ids = {245785, 245786}, tag = "爆急" },
                            { ids = {245791, 245792}, tag = "爆全" },
                            { ids = {245783, 245784}, tag = "急精" },
                            { ids = {245781, 245782}, tag = "急全" },
                            { ids = {245787, 245788}, tag = "精全" },
                        } },
                        { id = "missive_tool", name = "工具公函", items = {
                            { ids = {245820, 245821}, tag = "加速" },
                            { ids = {245818, 245819}, tag = "产能" },
                            { ids = {245814, 245815}, tag = "奇思" },
                            { ids = {245826, 245827}, tag = "熟练" },
                            { ids = {245816, 245817}, tag = "充裕" },
                            { ids = {245824, 245825}, tag = "感知" },
                            { ids = {245822, 245823}, tag = "精细" },
                        } },
                        { id = "embellishments", name = "美化材料", items = {
                            { ids = {244603, 244604}, tag = "穿山" },
                            { ids = {244607, 244608}, tag = "孢子" },
                            { ids = {244674, 244675}, tag = "吞噬" },
                            { ids = {240166, 240167}, tag = "奥纹" },
                            { ids = {240164, 240165}, tag = "阳炎" },
                            { ids = {251489, 251490}, tag = "珠宝" },
                            { ids = {245871, 245872}, tag = "鲜血" },
                            { ids = {245875, 245876}, tag = "狩猎" },
                            { ids = {245877, 245878}, tag = "腐烂" },
                            { ids = {245873, 245874}, tag = "虚空" },
                            { ids = {248130}, tag = "清除" },
                            { ids = {273060, 273059}, tag = "猎人" },
                        } },
                        { id = "engineering_gears", name = "工程齿轮", items = {
                            { ids = {244697, 244698}, tag = "爆击" },
                            { ids = {244699, 244700}, tag = "急速" },
                            { ids = {244703, 244704}, tag = "全能" },
                            { ids = {244701, 244702}, tag = "精通" },
                        } },
                    },
                },
            },
        },
        ["1.60.1"] = {
            interface = 16001,
            revision = 6,
            -- Forever facts: Kovarel + DungeonsForever + 1.60.1 live tooltips.
            -- Two-character purpose tags follow the Titan style, never its WLK item IDs.
            lists = {
                {
                    id = "consumables", name = "默认消耗品", displayName = L["消耗品"], quantity = 1,
                    qualityFilter = false,
                    groups = {
                        { id = "flasks", name = "合剂", items = {
                            { ids = {13510}, tag = "血量" }, -- 泰坦合剂
                            { ids = {13511}, tag = "法力" }, -- 精炼智慧合剂
                            { ids = {13512}, tag = "法伤" }, -- 超级能量合剂
                            { ids = {13513}, tag = "全抗" }, -- 多重抗性合剂
                            { ids = {13506}, tag = "免伤" }, -- 石化合剂
                            { ids = {274273}, tag = "命中" }, -- 自然精准合剂
                            { ids = {274274}, tag = "暴击" }, -- 自然侵攻合剂
                            { ids = {274275}, tag = "精准" }, -- 自然精确合剂
                            { ids = {274276}, tag = "急速" }, -- 自然迅捷合剂
                        } },
                        { id = "elixirs", name = "药剂", items = {
                            { ids = {13452}, tag = "敏捷" }, -- 猫鼬药剂
                            { ids = {13454}, tag = "法伤" }, -- 强效奥法药剂
                            { ids = {250351}, tag = "力爆" }, -- 灰熊药剂
                            { ids = {250343}, tag = "自然" }, -- 自然能量药剂
                            { ids = {250336}, tag = "双回" }, -- 邪恶恢复药剂
                            { ids = {250337}, tag = "智爆" }, -- 夜枭药剂
                            { ids = {250338}, tag = "精爆" }, -- 先知药剂
                            { ids = {250350}, tag = "力敏" }, -- 凶猛药剂
                            { ids = {20007}, tag = "回蓝" }, -- 魔血药剂
                            { ids = {9206}, tag = "力量" }, -- 强效力量药剂
                            { ids = {3391}, tag = "力量" }, -- 食人魔力量药剂
                            { ids = {3383}, tag = "智力" }, -- 智慧药剂
                            { ids = {2458}, tag = "血量" }, -- 初级坚韧药剂
                            { ids = {19440}, tag = "解毒" }, -- 特效抗毒药剂
                            { ids = {6453}, tag = "解毒" }, -- 强力抗毒药剂
                            { ids = {6452}, tag = "解毒" }, -- 抗毒药剂
                        } },
                        { id = "potions", name = "药水", items = {
                            { ids = {13446}, tag = "回血" }, -- 特效治疗药水
                            { ids = {3928}, tag = "回血" }, -- 超强治疗药水
                            { ids = {1710}, tag = "回血" }, -- 强效治疗药水
                            { ids = {13444}, tag = "回蓝" }, -- 特效法力药水
                            { ids = {13443}, tag = "回蓝" }, -- 超强法力药水
                            { ids = {6149}, tag = "回蓝" }, -- 强效法力药水
                            { ids = {3827}, tag = "回蓝" }, -- 法力药水
                            { ids = {3385}, tag = "回蓝" }, -- 次级法力药水
                            { ids = {2455}, tag = "回蓝" }, -- 初级法力药水
                            { ids = {18253}, tag = "双回" }, -- 特效活力药水
                            { ids = {20002}, tag = "双回" }, -- 强效昏睡药水
                            { ids = {250943}, tag = "攻强" }, -- 特效狂乱药水
                            { ids = {250937}, tag = "法伤" }, -- 特效法术爆破药水
                            { ids = {13442}, tag = "怒气" }, -- 强效怒气药水
                            { ids = {250955}, tag = "屠兽" }, -- 屠兽药水
                            { ids = {250954}, tag = "元素" }, -- 元素清除药水
                            { ids = {13456}, tag = "冰防" }, -- 强效冰霜防护药水
                            { ids = {13461}, tag = "奥防" }, -- 强效奥术防护药水
                            { ids = {13459}, tag = "暗防" }, -- 强效暗影防护药水
                            { ids = {6048}, tag = "暗防" }, -- 暗影防护药水
                            { ids = {13457}, tag = "火防" }, -- 强效火焰防护药水
                            { ids = {13460}, tag = "圣防" }, -- 强效神圣防护药水
                            { ids = {13458}, tag = "自防" }, -- 强效自然防护药水
                            { ids = {20008}, tag = "免控" }, -- 活力行动药水
                            { ids = {2459}, tag = "移速" }, -- 迅捷药水
                            { ids = {13462}, tag = "净化" }, -- 净化药水
                        } },
                        { id = "food", name = "食物", items = {
                            { ids = {13931}, tag = "法伤" }, -- 夜鳞鱼汤
                            { ids = {13928}, tag = "暴击" }, -- 烤鱿鱼
                            { ids = {238642}, tag = "盛宴" }, -- 奢华龙虾盛宴
                            { ids = {238641}, tag = "盛宴" }, -- 斑鳍筵席
                            { ids = {250071}, tag = "力量" }, -- 冒热气的雄鹿排
                            { ids = {250075}, tag = "智力" }, -- 史前手撕迅猛龙肉
                            { ids = {250072}, tag = "敏捷" }, -- 迅击肉排
                            { ids = {267341}, tag = "移速" }, -- 甜爪果酱
                            { ids = {20452}, tag = "力量" }, -- 沙漠肉丸子
                            { ids = {250070}, tag = "力量" }, -- 熊肉普切塔
                            { ids = {250066}, tag = "智力" }, -- 翱翔的潘普洛纳
                            { ids = {250067}, tag = "智力" }, -- 蝙蝠肉碎
                            { ids = {250069}, tag = "敏捷" }, -- 黑椒侧腹肉
                        } },
                        { id = "camping", name = "营地物件",
                          subgroups = {
                              { id = "attributes", name = "属性增益", icon = "Interface\\Icons\\Spell_Holy_WordFortitude" },
                              { id = "recovery", name = "生命法力", icon = "Interface\\Icons\\INV_Potion_76" },
                              { id = "crafting", name = "制造采集", icon = "Interface\\Icons\\Trade_BlackSmithing" },
                              { id = "supplies", name = "修理补给", icon = "Interface\\Icons\\Trade_Engineering" },
                              { id = "rest", name = "营火休憩", icon = "Interface\\Icons\\Spell_Fire_Fire" },
                          }, items = {
                            { ids = {279978}, tag = "休息", effects = {"rest"} }, -- 营地帐篷
                            { ids = {279941}, tag = "制革", effects = {"rest", "crafting"} }, -- 制革架
                            { ids = {279945}, tag = "制皮", effects = {"rest", "crafting"} }, -- 缝纫机
                            { ids = {279944}, tag = "6力量", effects = {"attributes"} }, -- 磨刀石
                            { ids = {279988}, tag = "6力量", effects = {"attributes", "crafting"} }, -- 铁砧
                            { ids = {279955}, tag = "6力量", effects = {"attributes", "crafting"} }, -- 大师级熔炉
                            { ids = {279972}, tag = "14精神", effects = {"attributes"} }, -- 阵营旗帜（部落）
                            { ids = {279973}, tag = "14精神", effects = {"attributes"} }, -- 阵营旗帜（联盟）
                            { ids = {279943}, tag = "14精神", effects = {"attributes", "crafting"} }, -- 纺车
                            { ids = {279959}, tag = "14精神", effects = {"attributes", "crafting"} }, -- 织布机
                            { ids = {279976}, tag = "4全属", effects = {"attributes"} }, -- 附魔的鲁特琴
                            { ids = {279985}, tag = "4全属", effects = {"attributes", "crafting"} }, -- 奥术回收器
                            { ids = {279987}, tag = "4全属", effects = {"attributes", "crafting"} }, -- 奥术熔炉
                            { ids = {279950}, tag = "补给", effects = {"supplies"} }, -- 试剂机器人
                            { ids = {279949}, tag = "修理", effects = {"supplies"} }, -- 修理机器人
                            { ids = {279989}, tag = "工程", effects = {"crafting"} }, -- 无政府主义者的工作台
                            { ids = {279960}, tag = "20近攻", effects = {"attributes"} }, -- 磁石
                            { ids = {279948}, tag = "20近攻", effects = {"attributes", "crafting"} }, -- 岩石园
                            { ids = {279952}, tag = "20近攻", effects = {"attributes", "crafting"} }, -- 熔火铸造厂
                            { ids = {279962}, tag = "6智力", effects = {"attributes"} }, -- 熏香蜡烛
                            { ids = {279964}, tag = "6智力", effects = {"attributes", "crafting"} }, -- 温室
                            { ids = {279947}, tag = "6智力", effects = {"attributes", "crafting"} }, -- 种子杂交器
                            { ids = {279979}, tag = "2%暴击", effects = {"attributes"} }, -- 营地椅子
                            { ids = {279969}, tag = "2%暴击", effects = {"attributes", "supplies"} }, -- 野外指南
                            { ids = {279938}, tag = "2%暴击", effects = {"attributes", "supplies"} }, -- 捕兽者工作台
                            { ids = {279956}, tag = "回蓝", effects = {"recovery"} }, -- 法力之井
                            { ids = {279970}, tag = "炼金", effects = {"recovery", "crafting"} }, -- 发酵桶
                            { ids = {279990}, tag = "炼金", effects = {"recovery", "crafting"} }, -- 炼金实验室
                            { ids = {279968}, tag = "8耐力", effects = {"attributes"} }, -- 急救包
                            { ids = {279940}, tag = "8耐力", effects = {"attributes", "supplies"} }, -- 毒素研究
                            { ids = {279951}, tag = "8耐力", effects = {"attributes", "supplies"} }, -- 瘟疫医生实验室
                            { ids = {279967}, tag = "8%全属", effects = {"attributes"} }, -- 鱼缸
                            { ids = {279965}, tag = "8%全属", effects = {"attributes", "crafting"} }, -- 钓鱼架
                            { ids = {279966}, tag = "8%全属", effects = {"attributes", "crafting"} }, -- 钓鱼小屋
                            { ids = {279981}, tag = "营火", effects = {"rest", "crafting"} }, -- 基础营火工具包
                            { ids = {279961}, tag = "营火", effects = {"rest", "crafting"} }, -- 中级营火工具包
                            { ids = {279957}, tag = "耐力", effects = {"supplies"} }, -- 曲奇的大餐
                            { ids = {279974}, tag = "营火", effects = {"rest", "crafting"} }, -- 高级营火工具包
                            { ids = {279982}, tag = "烹饪", effects = {"crafting"} }, -- 铁炉
                        } },
                        { id = "armor_kits", name = "护甲片", items = {
                            { ids = {279258}, tag = "防耐" }, -- 蛮皮护甲片
                            { ids = {18251}, tag = "防御" }, -- 熔火护甲片
                            { ids = {252488}, tag = "攻强" }, -- 力效毛皮护甲片
                            { ids = {252487}, tag = "法强" }, -- 秘法毛皮护甲片
                            { ids = {15564}, tag = "耐力" }, -- 毛皮护甲片
                            { ids = {252463}, tag = "攻强" }, -- 力效厚重护甲片
                            { ids = {252462}, tag = "法强" }, -- 秘法厚重护甲片
                            { ids = {8173}, tag = "耐力" }, -- 厚重护甲片
                            { ids = {4265}, tag = "耐力" }, -- 重型护甲片
                            { ids = {2313}, tag = "耐力" }, -- 中型护甲片
                        } },
                        { id = "ammo", name = "弹药",
                          subgroups = {
                              { id = "bullets", name = "子弹", icon = "Interface\\Icons\\INV_Ammo_Bullet_02" },
                              { id = "arrows", name = "箭矢", icon = "Interface\\Icons\\INV_Weapon_Bow_07" },
                              { id = "explosives", name = "爆炸物", icon = "Interface\\Icons\\INV_Misc_Bomb_08" },
                              { id = "scopes", name = "瞄准镜", icon = "Interface\\Icons\\INV_Misc_Spyglass_02" },
                          }, items = {
                            { ids = {2516}, tag = "1.5秒伤", effects = {"bullets"} }, -- 轻弹丸
                            { ids = {8067}, tag = "2秒伤", effects = {"bullets"} }, -- 精制轻弹丸
                            { ids = {2519}, tag = "3.5秒伤", effects = {"bullets"} }, -- 重弹丸
                            { ids = {8068}, tag = "4.5秒伤", effects = {"bullets"} }, -- 精制重弹丸
                            { ids = {3033}, tag = "7.5秒伤", effects = {"bullets"} }, -- 实心子弹
                            { ids = {8069}, tag = "8.5秒伤", effects = {"bullets"} }, -- 精制实心弹丸
                            { ids = {3465}, tag = "9.5秒伤", effects = {"bullets"} }, -- 爆破弹药
                            { ids = {10512}, tag = "12.5秒伤", effects = {"bullets"} }, -- 高速秘银弹头
                            { ids = {11284}, tag = "13秒伤", effects = {"bullets"} }, -- 精准弹丸
                            { ids = {10513}, tag = "15秒伤", effects = {"bullets"} }, -- 秘银螺旋弹
                            { ids = {15997}, tag = "17.5秒伤", effects = {"bullets"} }, -- 瑟银弹
                            { ids = {2512}, tag = "1.5秒伤", effects = {"arrows"} }, -- 劣质箭
                            { ids = {2515}, tag = "3.5秒伤", effects = {"arrows"} }, -- 锋利的箭
                            { ids = {3030}, tag = "7.5秒伤", effects = {"arrows"} }, -- 锐锋箭
                            { ids = {3464}, tag = "9.5秒伤", effects = {"arrows"} }, -- 火焰之箭
                            { ids = {11285}, tag = "13秒伤", effects = {"arrows"} }, -- 锯齿箭
                            { ids = {10579}, tag = "14.5秒伤", effects = {"arrows"} }, -- 爆炸箭
                            { ids = {18042}, tag = "17.5秒伤", effects = {"arrows"} }, -- 瑟银之箭
                            { ids = {260817}, tag = "眩晕", effects = {"explosives"} }, -- 简易投掷暗影炸弹
                            { ids = {260818}, tag = "炸蓝", effects = {"explosives"} }, -- 简易投掷法力炸弹
                            { ids = {260816}, tag = "眩晕", effects = {"explosives"} }, -- 简易投掷瑟银手榴弹
                            { ids = {260814}, tag = "爆炸", effects = {"explosives"} }, -- 安全型号灵巧炸药
                            { ids = {16040}, tag = "炸蓝", effects = {"explosives"} }, -- 奥术炸弹
                            { ids = {16005}, tag = "眩晕", effects = {"explosives"} }, -- 黑铁炸弹
                            { ids = {15993}, tag = "眩晕", effects = {"explosives"} }, -- 瑟银手榴弹
                            { ids = {18594}, tag = "开锁", effects = {"explosives"} }, -- 强力爆盐炸弹
                            { ids = {18641}, tag = "爆炸", effects = {"explosives"} }, -- 致密炸弹
                            { ids = {10646}, tag = "群伤", effects = {"explosives"} }, -- 地精工兵炸药
                            { ids = {10514}, tag = "眩晕", effects = {"explosives"} }, -- 秘银破片炸弹
                            { ids = {4394}, tag = "眩晕", effects = {"explosives"} }, -- 重磅铁制炸弹
                            { ids = {279272}, tag = "暴击", effects = {"scopes"} }, -- 安全型超级精确瞄准镜
                            { ids = {18283}, tag = "命中", effects = {"scopes"} }, -- 比兹尼克247x128精确瞄准镜
                            { ids = {10548}, tag = "伤害", effects = {"scopes"} }, -- 狙击瞄准镜
                            { ids = {10546}, tag = "伤害", effects = {"scopes"} }, -- 致命瞄准镜
                            { ids = {4407}, tag = "伤害", effects = {"scopes"} }, -- 精确瞄准镜
                            { ids = {4406}, tag = "伤害", effects = {"scopes"} }, -- 普通瞄准镜
                            { ids = {4405}, tag = "伤害", effects = {"scopes"} }, -- 粗制瞄准镜
                        } },
                        { id = "other", name = "其他", items = {
                            { ids = {20748}, tag = "回蓝" }, -- 卓越法力之油
                            { ids = {20749}, tag = "法强" }, -- 卓越巫师之油
                            { ids = {3829}, tag = "冰伤" }, -- 冰霜之油
                            { ids = {3824}, tag = "暗伤" }, -- 暗影之油
                            { ids = {18262}, tag = "暴击" }, -- 元素磨刀石
                            { ids = {12404}, tag = "伤害" }, -- 致密磨刀石
                            { ids = {7964}, tag = "伤害" }, -- 坚固的磨刀石
                            { ids = {2871}, tag = "伤害" }, -- 重磨刀石
                            { ids = {2863}, tag = "伤害" }, -- 粗制磨刀石
                            { ids = {14530}, tag = "回血" }, -- 厚符文布绷带
                            { ids = {232433}, tag = "回血" }, -- 致密符文布绷带
                            { ids = {8544}, tag = "回血" }, -- 魔纹绷带
                            { ids = {1251}, tag = "回血" }, -- 亚麻绷带
                            { ids = {18232}, tag = "修理" }, -- 修理机器人74A型
                            { ids = {5507}, tag = "远望" }, -- 精制望远镜
                        } },
                    },
                },
                {
                    id = "crafting", name = "默认制造", displayName = L["制造"], quantity = 1,
                    qualityFilter = false,
                    -- 无限图鉴 1.60.1.70959 配方材料，按引用该材料的配方 ID 数降序排列。
                    -- 省略普通商人不限量出售的耗材。保留限量商品和黑市高价材料。
                    -- 锭、布卷等中间材料保留在制造目录；可直接使用的制成品归入消耗品。
                    groups = {
                        { id = "herbs", name = "草药", items = {
                            { ids = {13463}, tag = "梦叶", recipeCount = 24 }, -- 梦叶草
                            { ids = {8831}, tag = "紫莲", recipeCount = 23 }, -- 紫莲花
                            { ids = {3356}, tag = "皇血", recipeCount = 17 }, -- 皇血草
                            { ids = {3821}, tag = "金棘", recipeCount = 16 }, -- 金棘草
                            { ids = {4625}, tag = "火焰", recipeCount = 15 }, -- 火焰花
                            { ids = {8153}, tag = "野藤", recipeCount = 14 }, -- 野藤
                            { ids = {8838}, tag = "太阳", recipeCount = 14 }, -- 太阳草
                            { ids = {8846}, tag = "格血", recipeCount = 14 }, -- 格罗姆之血
                            { ids = {2447}, tag = "宁神", recipeCount = 13 }, -- 宁神花
                            { ids = {13465}, tag = "山鼠", recipeCount = 13 }, -- 山鼠草
                            { ids = {785}, tag = "魔皇", recipeCount = 12 }, -- 魔皇草
                            { ids = {3818}, tag = "枯叶", recipeCount = 11 }, -- 枯叶草
                            { ids = {13466}, tag = "瘟疫", recipeCount = 11 }, -- 瘟疫花
                            { ids = {3358}, tag = "卡须", recipeCount = 10 }, -- 卡德加的胡须
                            { ids = {2449}, tag = "地根", recipeCount = 9 }, -- 地根草
                            { ids = {3355}, tag = "野钢", recipeCount = 9 }, -- 野钢花
                            { ids = {3819}, tag = "冬刺", recipeCount = 9 }, -- 冬刺草
                            { ids = {8839}, tag = "盲目", recipeCount = 9 }, -- 盲目草
                            { ids = {13467}, tag = "冰盖", recipeCount = 9 }, -- 冰盖草
                            { ids = {13468}, tag = "黑莲", recipeCount = 9 }, -- 黑莲花
                            { ids = {248822}, tag = "死莲", recipeCount = 9 }, -- 死亡莲花
                            { ids = {765}, tag = "银叶", recipeCount = 8 }, -- 银叶草
                            { ids = {2450}, tag = "石南", recipeCount = 8 }, -- 石南草
                            { ids = {2452}, tag = "迅蓟", recipeCount = 8 }, -- 迅蓟叶
                            { ids = {2453}, tag = "跌打", recipeCount = 8 }, -- 跌打草
                            { ids = {3820}, tag = "荆棘", recipeCount = 8 }, -- 荆棘藻
                            { ids = {8836}, tag = "阿泪", recipeCount = 8 }, -- 阿尔萨斯之泪
                            { ids = {13464}, tag = "黄金", recipeCount = 8 }, -- 黄金参
                            { ids = {3357}, tag = "活根", recipeCount = 7 }, -- 活根草
                            { ids = {8845}, tag = "幽菇", recipeCount = 7 }, -- 幽灵菇
                            { ids = {3369}, tag = "墓苔", recipeCount = 5 }, -- 墓地苔
                            { ids = {248823}, tag = "梦魇", recipeCount = 3 }, -- 梦魇草
                            { ids = {248821}, tag = "魔贤", recipeCount = 2 }, -- 恶魔贤者
                            { ids = {249274}, tag = "窒藤", recipeCount = 2 }, -- 窒息藤
                            { ids = {249399}, tag = "地衣", recipeCount = 2 }, -- 褶皱地衣
                            { ids = {249424}, tag = "玫菇", recipeCount = 2 }, -- 玫瑰盖菇
                        } },
                        { id = "metals", name = "矿石金属", items = {
                            { ids = {12359}, tag = "瑟银", recipeCount = 132 }, -- 瑟银锭
                            { ids = {3860}, tag = "秘银", recipeCount = 92 }, -- 秘银锭
                            { ids = {12360}, tag = "奥金", recipeCount = 88 }, -- 奥金锭
                            { ids = {2841}, tag = "青铜", recipeCount = 81 }, -- 青铜锭
                            { ids = {3486}, tag = "重轮", recipeCount = 70 }, -- 重砂轮
                            { ids = {2840}, tag = "铜锭", recipeCount = 65 }, -- 铜锭
                            { ids = {2842}, tag = "银锭", recipeCount = 55 }, -- 银锭
                            { ids = {3478}, tag = "粗轮", recipeCount = 54 }, -- 粗制砂轮
                            { ids = {7966}, tag = "坚轮", recipeCount = 52 }, -- 坚固的砂轮
                            { ids = {6037}, tag = "真银", recipeCount = 50 }, -- 真银锭
                            { ids = {3575}, tag = "铁锭", recipeCount = 48 }, -- 铁锭
                            { ids = {3577}, tag = "金锭", recipeCount = 45 }, -- 金锭
                            { ids = {12655}, tag = "魔锭", recipeCount = 44 }, -- 魔化瑟银锭
                            { ids = {251291}, tag = "重锭", recipeCount = 42 }, -- 沉重的瑟银锭
                            { ids = {3859}, tag = "钢锭", recipeCount = 41 }, -- 钢锭
                            { ids = {3470}, tag = "劣轮", recipeCount = 31 }, -- 劣质砂轮
                            { ids = {11371}, tag = "黑铁", recipeCount = 30 }, -- 黑铁锭
                            { ids = {12644}, tag = "密轮", recipeCount = 23 }, -- 致密砂轮
                            { ids = {251290}, tag = "军团", recipeCount = 22 }, -- 军团石锭
                            { ids = {249391}, tag = "黄铁", recipeCount = 15 }, -- 黄铁矿
                            { ids = {7071}, tag = "铁扣", recipeCount = 14 }, -- 铁扣环
                            { ids = {249726}, tag = "艾金", recipeCount = 14 }, -- 艾泽拉斯金锭
                            { ids = {12809}, tag = "护石", recipeCount = 13 }, -- 守护之石
                            { ids = {12365}, tag = "厚石", recipeCount = 8 }, -- 厚重的石头
                            { ids = {2835}, tag = "劣石", recipeCount = 6 }, -- 劣质的石头
                            { ids = {2838}, tag = "沉石", recipeCount = 5 }, -- 沉重的石头
                            { ids = {2836}, tag = "粗石", recipeCount = 4 }, -- 粗糙的石头
                            { ids = {7912}, tag = "坚石", recipeCount = 4 }, -- 坚固的石头
                            { ids = {248820}, tag = "云母", recipeCount = 4 }, -- 铜铀云母
                            { ids = {2772}, tag = "铁矿", recipeCount = 3 }, -- 铁矿石
                            { ids = {12363}, tag = "水晶", recipeCount = 3 }, -- 奥术水晶
                            { ids = {2775}, tag = "银矿", recipeCount = 2 }, -- 银矿石
                            { ids = {3858}, tag = "秘矿", recipeCount = 2 }, -- 秘银矿石
                            { ids = {10620}, tag = "瑟矿", recipeCount = 2 }, -- 瑟银矿石
                            { ids = {249425}, tag = "铝土", recipeCount = 2 }, -- 铝土矿
                            { ids = {249426}, tag = "沥矿", recipeCount = 2 }, -- 沥青铀矿
                            { ids = {2770}, tag = "铜矿", recipeCount = 1 }, -- 铜矿石
                            { ids = {2771}, tag = "锡矿", recipeCount = 1 }, -- 锡矿石
                            { ids = {2776}, tag = "金矿", recipeCount = 1 }, -- 金矿石
                            { ids = {3576}, tag = "锡锭", recipeCount = 1 }, -- 锡锭
                            { ids = {7911}, tag = "真矿", recipeCount = 1 }, -- 真银矿石
                            { ids = {11370}, tag = "黑矿", recipeCount = 1 }, -- 黑铁矿石
                            { ids = {248815}, tag = "重矿", recipeCount = 1 }, -- 沉重的瑟银矿石
                        } },
                        { id = "leather_materials", name = "皮革与毛皮", items = {
                            { ids = {8170}, tag = "硬甲", recipeCount = 213 }, -- 硬甲皮
                            { ids = {15407}, tag = "熟毛", recipeCount = 144 }, -- 熟化毛皮
                            { ids = {4234}, tag = "重皮", recipeCount = 133 }, -- 重皮
                            { ids = {249427}, tag = "净皮", recipeCount = 126 }, -- 无瑕皮革
                            { ids = {12810}, tag = "魔化", recipeCount = 119 }, -- 魔化皮
                            { ids = {4304}, tag = "厚皮", recipeCount = 112 }, -- 厚皮
                            { ids = {2318}, tag = "轻皮", recipeCount = 100 }, -- 轻皮
                            { ids = {2319}, tag = "中皮", recipeCount = 90 }, -- 中皮
                            { ids = {248825}, tag = "邪皮", recipeCount = 52 }, -- 邪能皮革
                            { ids = {4231}, tag = "熟轻", recipeCount = 49 }, -- 熟化轻毛皮
                            { ids = {4236}, tag = "重毛", recipeCount = 49 }, -- 熟化重毛皮
                            { ids = {15408}, tag = "蝎鳞", recipeCount = 46 }, -- 厚蝎鳞
                            { ids = {249428}, tag = "净毛", recipeCount = 46 }, -- 无瑕毛皮
                            { ids = {4233}, tag = "熟中", recipeCount = 45 }, -- 熟化中毛皮
                            { ids = {8172}, tag = "熟厚", recipeCount = 45 }, -- 熟化厚毛皮
                            { ids = {249429}, tag = "净鳞", recipeCount = 16 }, -- 无瑕鳞片
                            { ids = {15416}, tag = "黑龙", recipeCount = 13 }, -- 黑龙鳞片
                            { ids = {6470}, tag = "飞蛇", recipeCount = 12 }, -- 飞蛇鳞片
                            { ids = {20498}, tag = "几丁", recipeCount = 12 }, -- 异种虫几丁质
                            { ids = {15412}, tag = "绿龙", recipeCount = 8 }, -- 绿龙鳞片
                            { ids = {15415}, tag = "蓝龙", recipeCount = 8 }, -- 蓝龙鳞片
                            { ids = {248824}, tag = "魔皮", recipeCount = 8 }, -- 魔皮
                            { ids = {8154}, tag = "蝎壳", recipeCount = 7 }, -- 蝎壳
                            { ids = {8167}, tag = "龟壳", recipeCount = 7 }, -- 龟壳
                            { ids = {20500}, tag = "虫壳", recipeCount = 6 }, -- 轻型异种虫壳
                            { ids = {20501}, tag = "蝎甲", recipeCount = 6 }, -- 重型异种蝎甲壳
                            { ids = {15417}, tag = "暴皮", recipeCount = 5 }, -- 魔暴龙皮
                            { ids = {15420}, tag = "铁羽", recipeCount = 5 }, -- 铁羽毛
                            { ids = {15423}, tag = "奇皮", recipeCount = 5 }, -- 奇美拉皮革
                            { ids = {5784}, tag = "黏鳞", recipeCount = 4 }, -- 粘糊糊的鱼人鳞片
                            { ids = {15414}, tag = "红龙", recipeCount = 4 }, -- 红龙鳞片
                            { ids = {15422}, tag = "霜豹", recipeCount = 4 }, -- 霜刃豹皮革
                            { ids = {4461}, tag = "迅皮", recipeCount = 3 }, -- 迅猛龙的外皮
                            { ids = {5785}, tag = "厚鳞", recipeCount = 3 }, -- 厚鱼人鳞片
                            { ids = {7286}, tag = "黑雏", recipeCount = 3 }, -- 黑色雏龙鳞片
                            { ids = {7392}, tag = "绿幼", recipeCount = 3 }, -- 绿色幼龙鳞片
                            { ids = {8150}, tag = "石盐", recipeCount = 3 }, -- 石中盐
                            { ids = {8168}, tag = "乌黑", recipeCount = 3 }, -- 乌黑的羽毛
                            { ids = {12607}, tag = "彩鳞", recipeCount = 3 }, -- 闪亮的彩色龙鳞
                            { ids = {15419}, tag = "战熊", recipeCount = 3 }, -- 战熊皮
                            { ids = {6471}, tag = "完鳞", recipeCount = 2 }, -- 完美的飞蛇鳞片
                            { ids = {7428}, tag = "暗影", recipeCount = 2 }, -- 暗影猎豹毛皮
                            { ids = {8165}, tag = "龙鳞", recipeCount = 2 }, -- 龙鳞
                            { ids = {783}, tag = "轻毛", recipeCount = 1 }, -- 轻毛皮
                            { ids = {2934}, tag = "破皮", recipeCount = 1 }, -- 破烂的皮革
                            { ids = {4232}, tag = "中毛", recipeCount = 1 }, -- 中毛皮
                            { ids = {4235}, tag = "生重", recipeCount = 1 }, -- 重毛皮
                            { ids = {8169}, tag = "厚毛", recipeCount = 1 }, -- 厚毛皮
                            { ids = {8171}, tag = "硬毛", recipeCount = 1 }, -- 硬甲毛皮
                            { ids = {15409}, tag = "精盐", recipeCount = 1 }, -- 精炼石中盐
                        } },
                        { id = "cloth_materials", name = "布料与布卷", items = {
                            { ids = {14048}, tag = "符卷", recipeCount = 179 }, -- 符文布卷
                            { ids = {249409}, tag = "天蓝", recipeCount = 131 }, -- 天蓝染料
                            { ids = {4305}, tag = "丝卷", recipeCount = 105 }, -- 丝绸卷
                            { ids = {4339}, tag = "魔卷", recipeCount = 83 }, -- 魔纹布卷
                            { ids = {14227}, tag = "铁蛛", recipeCount = 76 }, -- 铁网蛛丝
                            { ids = {249430}, tag = "品红", recipeCount = 65 }, -- 品红染料
                            { ids = {14342}, tag = "月布", recipeCount = 61 }, -- 月布
                            { ids = {2997}, tag = "毛卷", recipeCount = 51 }, -- 毛布卷
                            { ids = {2996}, tag = "麻卷", recipeCount = 46 }, -- 亚麻布卷
                            { ids = {14047}, tag = "符文", recipeCount = 30 }, -- 符文布
                            { ids = {3182}, tag = "蛛丝", recipeCount = 22 }, -- 蜘蛛丝
                            { ids = {14256}, tag = "恶魔", recipeCount = 18 }, -- 恶魔布
                            { ids = {249431}, tag = "翠绿", recipeCount = 15 }, -- 翠绿染料
                            { ids = {2592}, tag = "毛料", recipeCount = 14 }, -- 毛料
                            { ids = {4338}, tag = "魔纹", recipeCount = 13 }, -- 魔纹布
                            { ids = {2589}, tag = "亚麻", recipeCount = 12 }, -- 亚麻布
                            { ids = {9210}, tag = "幻染", recipeCount = 12 }, -- 幻象染料
                            { ids = {4306}, tag = "丝绸", recipeCount = 10 }, -- 丝绸
                            { ids = {4337}, tag = "粗蛛", recipeCount = 8 }, -- 粗蜘蛛丝
                            { ids = {10285}, tag = "暗蛛", recipeCount = 8 }, -- 暗影蛛丝
                        } },
                        { id = "enchant_materials", name = "附魔材料", items = {
                            { ids = {14344}, tag = "魔光", recipeCount = 60 }, -- 大块魔光碎片
                            { ids = {20725}, tag = "连结", recipeCount = 53 }, -- 连结水晶
                            { ids = {16203}, tag = "不灭", recipeCount = 50 }, -- 强效不灭精华
                            { ids = {16204}, tag = "影尘", recipeCount = 47 }, -- 幻影之尘
                            { ids = {10940}, tag = "奇尘", recipeCount = 43 }, -- 奇异之尘
                            { ids = {11176}, tag = "梦尘", recipeCount = 38 }, -- 梦境之尘
                            { ids = {11175}, tag = "强虚", recipeCount = 31 }, -- 强效虚空精华
                            { ids = {11137}, tag = "象尘", recipeCount = 30 }, -- 幻象之尘
                            { ids = {11082}, tag = "星界", recipeCount = 28 }, -- 强效星界精华
                            { ids = {11178}, tag = "大强", recipeCount = 27 }, -- 大块强光碎片
                            { ids = {10938}, tag = "魔精", recipeCount = 26 }, -- 次级魔法精华
                            { ids = {11083}, tag = "灵尘", recipeCount = 23 }, -- 灵魂之尘
                            { ids = {11139}, tag = "大闪", recipeCount = 17 }, -- 大块闪光碎片
                            { ids = {11174}, tag = "虚空", recipeCount = 16 }, -- 次级虚空精华
                            { ids = {11134}, tag = "次秘", recipeCount = 15 }, -- 次级秘法精华
                            { ids = {14343}, tag = "小魔", recipeCount = 15 }, -- 小块魔光碎片
                            { ids = {10998}, tag = "次星", recipeCount = 11 }, -- 次级星界精华
                            { ids = {11084}, tag = "大微", recipeCount = 11 }, -- 大块微光碎片
                            { ids = {10978}, tag = "小微", recipeCount = 9 }, -- 小块微光碎片
                            { ids = {16202}, tag = "次灭", recipeCount = 9 }, -- 次级不灭精华
                            { ids = {11177}, tag = "小强", recipeCount = 8 }, -- 小块强光碎片
                            { ids = {11135}, tag = "秘法", recipeCount = 7 }, -- 强效秘法精华
                            { ids = {10939}, tag = "强魔", recipeCount = 5 }, -- 强效魔法精华
                            { ids = {11138}, tag = "小闪", recipeCount = 3 }, -- 小块闪光碎片
                            { ids = {6338}, tag = "银棒", recipeCount = 1 }, -- 银棒
                            { ids = {11128}, tag = "金棒", recipeCount = 1 }, -- 金棒
                            { ids = {11144}, tag = "真棒", recipeCount = 1 }, -- 真银棒
                            { ids = {16206}, tag = "奥棒", recipeCount = 1 }, -- 奥金棒
                        } },
                        { id = "elemental_materials", name = "元素材料", items = {
                            { ids = {7080}, tag = "水精", recipeCount = 73 }, -- 水之精华
                            { ids = {7078}, tag = "火精", recipeCount = 54 }, -- 火焰精华
                            { ids = {12803}, tag = "生精", recipeCount = 54 }, -- 生命精华
                            { ids = {7076}, tag = "地精", recipeCount = 52 }, -- 大地精华
                            { ids = {7082}, tag = "气精", recipeCount = 35 }, -- 空气精华
                            { ids = {7077}, tag = "火心", recipeCount = 34 }, -- 火焰之心
                            { ids = {7067}, tag = "元土", recipeCount = 33 }, -- 元素之土
                            { ids = {17010}, tag = "炽核", recipeCount = 29 }, -- 炽热之核
                            { ids = {7079}, tag = "水球", recipeCount = 28 }, -- 纯水之球
                            { ids = {17011}, tag = "熔核", recipeCount = 27 }, -- 熔岩之核
                            { ids = {7069}, tag = "元气", recipeCount = 21 }, -- 元素空气
                            { ids = {7070}, tag = "元水", recipeCount = 20 }, -- 元素之水
                            { ids = {12808}, tag = "死精", recipeCount = 17 }, -- 死灵精华
                            { ids = {7068}, tag = "元火", recipeCount = 13 }, -- 元素火焰
                            { ids = {7075}, tag = "地核", recipeCount = 12 }, -- 大地之核
                            { ids = {10286}, tag = "野性", recipeCount = 6 }, -- 野性之心
                            { ids = {7972}, tag = "腐液", recipeCount = 5 }, -- 亡灵腐液
                            { ids = {7081}, tag = "风息", recipeCount = 3 }, -- 风之气息
                        } },
                        { id = "engineering_parts", name = "工程零件", items = {
                            { ids = {10505}, tag = "实炸", recipeCount = 27 }, -- 实心炸药
                            { ids = {10560}, tag = "扳机", recipeCount = 27 }, -- 不牢固的扳机
                            { ids = {249432}, tag = "砂纸", recipeCount = 27 }, -- 砂纸
                            { ids = {4377}, tag = "烈药", recipeCount = 23 }, -- 烈性火药
                            { ids = {10561}, tag = "秘壳", recipeCount = 22 }, -- 秘银外壳
                            { ids = {15994}, tag = "瑟件", recipeCount = 22 }, -- 瑟银零件
                            { ids = {10558}, tag = "能核", recipeCount = 20 }, -- 黄金能量核心
                            { ids = {4389}, tag = "陀螺", recipeCount = 18 }, -- 发条式同步协调陀螺仪
                            { ids = {15992}, tag = "致粉", recipeCount = 17 }, -- 致密炸药粉
                            { ids = {4375}, tag = "齿轮", recipeCount = 16 }, -- 高速青铜齿轮
                            { ids = {4364}, tag = "粗粉", recipeCount = 15 }, -- 粗制火药粉
                            { ids = {10559}, tag = "秘管", recipeCount = 15 }, -- 秘银管
                            { ids = {16006}, tag = "奥转", recipeCount = 15 }, -- 精密奥金转换器
                            { ids = {4371}, tag = "青管", recipeCount = 13 }, -- 青铜管
                            { ids = {4359}, tag = "螺栓", recipeCount = 12 }, -- 一把螺栓
                            { ids = {18631}, tag = "真变", recipeCount = 12 }, -- 真银变压器
                            { ids = {16000}, tag = "瑟管", recipeCount = 11 }, -- 瑟银管
                            { ids = {4382}, tag = "青框", recipeCount = 10 }, -- 青铜框架
                            { ids = {4387}, tag = "铁棒", recipeCount = 9 }, -- 铁棒
                            { ids = {4404}, tag = "银触", recipeCount = 8 }, -- 银触媒
                            { ids = {7191}, tag = "保险", recipeCount = 8 }, -- 保险丝
                            { ids = {9061}, tag = "火油", recipeCount = 8 }, -- 地精火箭燃油
                            { ids = {4363}, tag = "铜调", recipeCount = 7 }, -- 铜质调节器
                            { ids = {9060}, tag = "秘杆", recipeCount = 6 }, -- 秘银杆
                            { ids = {260815}, tag = "外壳", recipeCount = 6 }, -- 简易投掷外壳
                            { ids = {4357}, tag = "劣药", recipeCount = 5 }, -- 劣质火药
                            { ids = {260813}, tag = "安管", recipeCount = 5 }, -- 安全型号管子
                            { ids = {4361}, tag = "铜管", recipeCount = 4 }, -- 铜管
                            { ids = {814}, tag = "灯油", recipeCount = 3 }, -- 灯油
                            { ids = {260801}, tag = "火引", recipeCount = 3 }, -- 简易投掷防火引信
                            { ids = {260804}, tag = "安壳", recipeCount = 3 }, -- 安全型号外壳
                            { ids = {260794}, tag = "投包", recipeCount = 2 }, -- 简易投掷包装
                            { ids = {260796}, tag = "衬垫", recipeCount = 2 }, -- 防滑安全型号衬垫
                            { ids = {255007}, tag = "弹簧", recipeCount = 1 }, -- 魔像同位弹簧
                            { ids = {260784}, tag = "拉环", recipeCount = 1 }, -- 安全型号拉环
                            { ids = {260799}, tag = "铃铛", recipeCount = 1 }, -- 安全型号铃铛
                        } },
                        { id = "camping_materials", name = "营地材料", items = {
                            { ids = {273125}, tag = "食指", recipeCount = 1 }, -- 巫妖的食指
                            { ids = {273127}, tag = "魔心", recipeCount = 1 }, -- 魔像之心
                            { ids = {273128}, tag = "火花", recipeCount = 1 }, -- 造物者火花
                            { ids = {273129}, tag = "无政", recipeCount = 1 }, -- 无政府状态精华
                            { ids = {273130}, tag = "引擎", recipeCount = 1 }, -- 亡灵引擎
                            { ids = {273131}, tag = "尖叫", recipeCount = 1 }, -- 瓶装尖叫
                            { ids = {273295}, tag = "鱼排", recipeCount = 1 }, -- 时令鱼排
                        } },
                        { id = "cooking_materials", name = "烹饪食材", items = {
                            { ids = {730}, tag = "鱼眼", recipeCount = 8 }, -- 鱼人的眼球
                            { ids = {12184}, tag = "龙肉", recipeCount = 6 }, -- 迅猛龙肉
                            { ids = {6889}, tag = "小蛋", recipeCount = 5 }, -- 小蛋
                            { ids = {5471}, tag = "鹿肉", recipeCount = 4 }, -- 鹿肉
                            { ids = {12037}, tag = "秘肉", recipeCount = 4 }, -- 神秘的肉
                            { ids = {12207}, tag = "巨蛋", recipeCount = 4 }, -- 巨蛋
                            { ids = {1468}, tag = "鱼鳍", recipeCount = 3 }, -- 鱼人的鳍
                            { ids = {3174}, tag = "蛛毒", recipeCount = 3 }, -- 蜘蛛的毒液
                            { ids = {3404}, tag = "鹫翅", recipeCount = 3 }, -- 秃鹫的翅膀
                            { ids = {3712}, tag = "龟肉", recipeCount = 3 }, -- 海龟肉
                            { ids = {3730}, tag = "大熊", recipeCount = 3 }, -- 大块的熊肉
                            { ids = {12202}, tag = "虎肉", recipeCount = 3 }, -- 虎肉
                            { ids = {12203}, tag = "红狼", recipeCount = 3 }, -- 红狼肉
                            { ids = {13888}, tag = "龙虾", recipeCount = 3 }, -- 黑爪龙虾
                            { ids = {769}, tag = "野猪", recipeCount = 2 }, -- 大块野猪肉
                            { ids = {1015}, tag = "狼排", recipeCount = 2 }, -- 狼肋排
                            { ids = {2672}, tag = "狼肉", recipeCount = 2 }, -- 多汁狼肉
                            { ids = {2675}, tag = "蟹爪", recipeCount = 2 }, -- 蟹爪
                            { ids = {2677}, tag = "猪排", recipeCount = 2 }, -- 猪排
                            { ids = {3173}, tag = "熊肉", recipeCount = 2 }, -- 熊肉
                            { ids = {3667}, tag = "鳄肉", recipeCount = 2 }, -- 嫩鳄鱼肉
                            { ids = {3685}, tag = "龙蛋", recipeCount = 2 }, -- 迅猛龙蛋
                            { ids = {3731}, tag = "狮肉", recipeCount = 2 }, -- 狮肉
                            { ids = {4603}, tag = "黄尾", recipeCount = 2 }, -- 新鲜的斑点黄尾鱼
                            { ids = {5503}, tag = "蚌肉", recipeCount = 2 }, -- 蚌肉
                            { ids = {6291}, tag = "小鱼", recipeCount = 2 }, -- 新鲜的闪亮小鱼
                            { ids = {6362}, tag = "鳕鱼", recipeCount = 2 }, -- 新鲜的石鳞鳕鱼
                            { ids = {6522}, tag = "变鱼", recipeCount = 2 }, -- 变异鱼
                            { ids = {7974}, tag = "美蚌", recipeCount = 2 }, -- 美味的蚌肉
                            { ids = {8365}, tag = "冠鳟", recipeCount = 2 }, -- 新鲜的秘银冠鳟
                            { ids = {12204}, tag = "科肉", recipeCount = 2 }, -- 科多兽肉
                            { ids = {12206}, tag = "嫩蟹", recipeCount = 2 }, -- 嫩螃蟹肉
                            { ids = {12223}, tag = "翅根", recipeCount = 2 }, -- 肥美翅根
                            { ids = {13758}, tag = "红腮", recipeCount = 2 }, -- 新鲜的红腮鱼
                            { ids = {239017}, tag = "香料", recipeCount = 2 }, -- 绝伦香料
                            { ids = {2674}, tag = "蟹肉", recipeCount = 1 }, -- 蟹肉
                            { ids = {5051}, tag = "地鼠", recipeCount = 1 }, -- 掘地鼠
                            { ids = {5465}, tag = "蛛腿", recipeCount = 1 }, -- 小蜘蛛腿
                            { ids = {5467}, tag = "科多", recipeCount = 1 }, -- 科多兽的肉
                            { ids = {6289}, tag = "泥鲷", recipeCount = 1 }, -- 新鲜的长颌泥鲷
                            { ids = {6303}, tag = "鲭鱼", recipeCount = 1 }, -- 新鲜的滑皮鲭鱼
                            { ids = {6308}, tag = "鲶鱼", recipeCount = 1 }, -- 新鲜的刺须鲶鱼
                            { ids = {6358}, tag = "黑口", recipeCount = 1 }, -- 黑口鱼
                            { ids = {6359}, tag = "火鳍", recipeCount = 1 }, -- 火鳍鲷鱼
                            { ids = {6361}, tag = "彩鳍", recipeCount = 1 }, -- 新鲜的彩鳍鱼
                            { ids = {8959}, tag = "刺脊", recipeCount = 1 }, -- 新鲜的刺脊比目鱼
                            { ids = {12205}, tag = "蛛肉", recipeCount = 1 }, -- 白蜘蛛肉
                            { ids = {12208}, tag = "嫩狼", recipeCount = 1 }, -- 嫩狼肉
                            { ids = {13422}, tag = "石鳞", recipeCount = 1 }, -- 石鳞鳗
                            { ids = {13754}, tag = "滑鱼", recipeCount = 1 }, -- 新鲜的光滑大鱼
                            { ids = {13755}, tag = "冬鱿", recipeCount = 1 }, -- 新鲜的冬鱿鱼
                            { ids = {13759}, tag = "夜鳍", recipeCount = 1 }, -- 新鲜的夜鳍鲷鱼
                            { ids = {13760}, tag = "阳鳞", recipeCount = 1 }, -- 新鲜的阳鳞鲑鱼
                            { ids = {13889}, tag = "白鲑", recipeCount = 1 }, -- 新鲜的白鳞鲑鱼
                            { ids = {13890}, tag = "板鳞", recipeCount = 1 }, -- 新鲜的板鳞鱼
                            { ids = {20424}, tag = "沙虫", recipeCount = 1 }, -- 沙虫的肉
                            { ids = {21071}, tag = "鼠尾", recipeCount = 1 }, -- 新鲜的鼠尾鱼
                            { ids = {21153}, tag = "大尾", recipeCount = 1 }, -- 新鲜的大鼠尾鱼
                            { ids = {249796}, tag = "浆果", recipeCount = 1 }, -- 海加尔浆果
                        } },
                        { id = "gems", name = "宝石", items = {
                            { ids = {12811}, tag = "正义", recipeCount = 45 }, -- 正义宝珠
                            { ids = {1210}, tag = "暗影", recipeCount = 43 }, -- 暗影石
                            { ids = {7910}, tag = "红宝", recipeCount = 39 }, -- 星光红宝石
                            { ids = {5498}, tag = "小珠", recipeCount = 36 }, -- 有光泽的小珍珠
                            { ids = {3864}, tag = "黄水", recipeCount = 35 }, -- 黄水晶
                            { ids = {1529}, tag = "翡翠", recipeCount = 34 }, -- 翡翠
                            { ids = {12361}, tag = "蓝宝", recipeCount = 29 }, -- 蓝宝石
                            { ids = {7971}, tag = "黑珍", recipeCount = 26 }, -- 黑珍珠
                            { ids = {12800}, tag = "钻石", recipeCount = 24 }, -- 艾泽拉斯钻石
                            { ids = {13926}, tag = "金珍", recipeCount = 24 }, -- 金珍珠
                            { ids = {5500}, tag = "彩色", recipeCount = 22 }, -- 彩色珍珠
                            { ids = {12364}, tag = "绿宝", recipeCount = 21 }, -- 巨型绿宝石
                            { ids = {12799}, tag = "大块", recipeCount = 20 }, -- 大块欧泊
                            { ids = {818}, tag = "虎眼", recipeCount = 19 }, -- 虎眼石
                            { ids = {7909}, tag = "海蓝", recipeCount = 18 }, -- 海蓝宝石
                            { ids = {1705}, tag = "月石", recipeCount = 16 }, -- 次级月亮石
                            { ids = {1206}, tag = "苔藓", recipeCount = 12 }, -- 苔藓玛瑙
                            { ids = {774}, tag = "孔雀", recipeCount = 9 }, -- 孔雀石
                        } },
                        { id = "other_materials", name = "其他材料", items = {
                            { ids = {249410}, tag = "硫酸", recipeCount = 45 }, -- 硫酸
                            { ids = {6371}, tag = "焰油", recipeCount = 17 }, -- 火焰之油
                            { ids = {12804}, tag = "强精", recipeCount = 15 }, -- 强力魔精
                            { ids = {18512}, tag = "酸液", recipeCount = 12 }, -- 幼虫酸液
                            { ids = {11382}, tag = "山脉", recipeCount = 10 }, -- 山脉之血
                            { ids = {5637}, tag = "大牙", recipeCount = 9 }, -- 大牙齿
                            { ids = {20520}, tag = "暗符", recipeCount = 8 }, -- 黑暗符文
                            { ids = {8146}, tag = "邪爪", recipeCount = 7 }, -- 邪恶之爪
                            { ids = {8151}, tag = "魔精", recipeCount = 7 }, -- 魔精
                            { ids = {6370}, tag = "黑油", recipeCount = 5 }, -- 黑口鱼油
                            { ids = {13423}, tag = "鳞油", recipeCount = 5 }, -- 石鳞鱼油
                            { ids = {4402}, tag = "火囊", recipeCount = 4 }, -- 火囊
                            { ids = {5635}, tag = "利爪", recipeCount = 3 }, -- 锋利的爪子
                            { ids = {8152}, tag = "大精", recipeCount = 3 }, -- 大瓶魔精
                            { ids = {9262}, tag = "硫盐", recipeCount = 3 }, -- 黑色硫酸盐
                            { ids = {248819}, tag = "邪晶", recipeCount = 3 }, -- 邪能水晶
                            { ids = {1288}, tag = "大毒", recipeCount = 2 }, -- 大毒囊
                            { ids = {1475}, tag = "小毒", recipeCount = 2 }, -- 小毒囊
                            { ids = {4611}, tag = "蓝珠", recipeCount = 1 }, -- 蓝珍珠
                            { ids = {19441}, tag = "巨囊", recipeCount = 1 }, -- 巨型毒囊
                        } },
                        { id = "bags", name = "背包", items = {
                            { ids = {10050}, tag = "12格" }, -- 魔纹包
                            { ids = {14046}, tag = "14格" }, -- 符文布背包
                            { ids = {14155}, tag = "18格" }, -- 月布包
                            { ids = {14156}, tag = "20格" }, -- 无底包
                            { ids = {227844}, tag = "18格" }, -- 皮衬符文布包
                            { ids = {253664}, tag = "6格" }, -- 亚麻材料包
                            { ids = {253667}, tag = "8格" }, -- 毛纺材料包
                            { ids = {253973}, tag = "10格" }, -- 丝绸材料包
                            { ids = {254035}, tag = "12格" }, -- 魔纹布材料包
                            { ids = {254079}, tag = "14格" }, -- 符文布材料包
                            { ids = {254133}, tag = "18格" }, -- 月布材料包
                            { ids = {254139}, tag = "20格" }, -- 无底材料包
                            { ids = {22252}, tag = "32格" }, -- 塞纳留斯之袋
                            { ids = {22249}, tag = "32格" }, -- 大附魔袋
                        } },
                    },
                },
            },
        },
    },
}
