-- Forever turn-in quantities and ticket rewards, checked 2026-11-10.
-- recipe.quantity is output per craft; entry.quantity is input per turn-in.
-- Live learned recipes take precedence over these fixed recipe ingredients.
local _, ns = ...

ns.DarkmoonCatalog = {
    ticketCurrencyID = 515,
    factionID = 909,
    -- Unlimited profession supplies. Prefer this character's observed merchant
    -- price (including reputation discounts); these are never AH purchase lines.
    vendorMaterials = {
        [2320] = {name="粗线",unitPrice=10},
        [2321] = {name="细线",unitPrice=100},
        [8343] = {name="粗丝线",unitPrice=2000},
        [2605] = {name="绿色染料",unitPrice=100},
    },
    entries = {
        { id = 3240, name = "粗制平衡石", quantity = 10, reward = 1, questID = 7889, minLevel = 1, reputationMax = 500, reputationReward = 100,
          recipe = { recipeID = 3116, quantity = 1, professionName = "锻造", requiredSkill = 40, reagents = { { itemID = 2836, quantity = 1 } } } },
        { id = 3486, name = "重砂轮", quantity = 7, reward = 4, questID = 7890, minLevel = 10, reputationMax = 1100, reputationReward = 100,
          recipe = { recipeID = 3337, quantity = 1, professionName = "锻造", requiredSkill = 100, reagents = { { itemID = 2838, quantity = 3 } } } },
        { id = 3835, name = "绿铁护腕", quantity = 3, reward = 8, questID = 7891, minLevel = 20, reputationMax = 1700, reputationReward = 100,
          recipe = { recipeID = 3501, quantity = 1, professionName = "锻造", requiredSkill = 140, reagents = { { itemID = 3575, quantity = 6 }, { itemID = 2605, quantity = 1 } } } },
        { id = 7945, name = "巨型黑色锤", quantity = 1, reward = 12, questID = 7892, minLevel = 30, reputationMax = 2500, reputationReward = 100,
          recipe = { recipeID = 10001, quantity = 1, professionName = "锻造", requiredSkill = 205, reagents = { { itemID = 3860, quantity = 16 }, { itemID = 7971, quantity = 1 }, { itemID = 1210, quantity = 4 }, { itemID = 7966, quantity = 1 }, { itemID = 4304, quantity = 2 } } } },
        { id = 12644, name = "致密砂轮", quantity = 8, reward = 20, questID = 7893, repeatableQuestID = 7939, minLevel = 40,
          recipe = { recipeID = 16639, quantity = 1, professionName = "锻造", requiredSkill = 225, reagents = { { itemID = 12365, quantity = 4 } } } },
        { id = 4363, name = "铜质调节器", quantity = 5, reward = 1, questID = 7894, minLevel = 1, reputationMax = 500, reputationReward = 100,
          recipe = { recipeID = 3926, quantity = 1, professionName = "工程学", requiredSkill = 65, reagents = { { itemID = 4359, quantity = 2 }, { itemID = 2840, quantity = 1 }, { itemID = 2589, quantity = 2 } } } },
        { id = 4375, name = "高速青铜齿轮", quantity = 7, reward = 4, questID = 7895, minLevel = 10, reputationMax = 1100, reputationReward = 100,
          recipe = { recipeID = 3942, quantity = 1, professionName = "工程学", requiredSkill = 125, reagents = { { itemID = 2841, quantity = 2 }, { itemID = 2592, quantity = 1 } } } },
        { id = 9313, name = "绿色焰火", quantity = 36, reward = 8, questID = 7896, minLevel = 20, reputationMax = 1700, reputationReward = 100,
          recipe = { recipeID = 23068, quantity = 3, professionName = "工程学", requiredSkill = 150, reagents = { { itemID = 4377, quantity = 1 }, { itemID = 4234, quantity = 1 } } } },
        { id = 11590, name = "机械修理包", quantity = 6, reward = 12, questID = 7897, minLevel = 30, reputationMax = 2500, reputationReward = 100,
          recipe = { recipeID = 15255, quantity = 1, professionName = "工程学", requiredSkill = 200, reagents = { { itemID = 3860, quantity = 1 }, { itemID = 4338, quantity = 1 }, { itemID = 10505, quantity = 1 } } } },
        { id = 15994, name = "瑟银零件", quantity = 6, reward = 20, questID = 7898, repeatableQuestID = 7942, minLevel = 40,
          recipe = { recipeID = 19791, quantity = 1, professionName = "工程学", requiredSkill = 260, reagents = { { itemID = 12359, quantity = 3 }, { itemID = 14047, quantity = 1 } } } },
        { id = 2309, name = "雕花皮靴", quantity = 3, reward = 1, questID = 7881, minLevel = 1, reputationMax = 500, reputationReward = 100,
          recipe = { recipeID = 2161, quantity = 1, professionName = "制皮", requiredSkill = 50, reagents = { { itemID = 2318, quantity = 8 }, { itemID = 2320, quantity = 5 } } } },
        { id = 2314, name = "韧化皮甲", quantity = 3, reward = 4, questID = 7882, minLevel = 10, reputationMax = 1100, reputationReward = 100,
          recipe = { recipeID = 2166, quantity = 1, professionName = "制皮", requiredSkill = 95, reagents = { { itemID = 2319, quantity = 10 }, { itemID = 4231, quantity = 2 }, { itemID = 2321, quantity = 2 } } } },
        { id = 5739, name = "野人背心", quantity = 3, reward = 8, questID = 7883, minLevel = 20, reputationMax = 1700, reputationReward = 100,
          recipe = { recipeID = 6661, quantity = 1, professionName = "制皮", requiredSkill = 165, reagents = { { itemID = 4234, quantity = 14 }, { itemID = 2321, quantity = 2 }, { itemID = 7071, quantity = 1 } } } },
        { id = 8185, name = "龟壳护腿", quantity = 1, reward = 12, questID = 7884, minLevel = 30, reputationMax = 2500, reputationReward = 100,
          recipe = { recipeID = 10556, quantity = 1, professionName = "制皮", requiredSkill = 210, reagents = { { itemID = 4304, quantity = 14 }, { itemID = 8167, quantity = 28 }, { itemID = 8343, quantity = 1 } } } },
        { id = 15564, name = "毛皮护甲片", quantity = 8, reward = 20, questID = 7885, repeatableQuestID = 7941, minLevel = 40,
          recipe = { recipeID = 19058, quantity = 1, professionName = "制皮", requiredSkill = 225, reagents = { { itemID = 8170, quantity = 5 } } } },
        { id = 5134, name = "毛茸茸的小爪子", quantity = 5, reward = 1, questID = 7899, minLevel = 1, reputationMax = 500, reputationReward = 100 },
        { id = 11407, name = "破损的熊皮", quantity = 5, reward = 4, questID = 7900, minLevel = 10, reputationMax = 1100, reputationReward = 100 },
        { id = 4582, name = "柔软的狼尾", quantity = 5, reward = 8, questID = 7901, minLevel = 20, reputationMax = 1700, reputationReward = 100 },
        { id = 5117, name = "鲜艳的羽毛", quantity = 5, reward = 12, questID = 7902, minLevel = 30, reputationMax = 2500, reputationReward = 100 },
        { id = 11404, name = "邪恶的蝙蝠眼", quantity = 10, reward = 20, questID = 7903, repeatableQuestID = 7943, minLevel = 40 },
        { id = 19933, name = "闪光的蝎血", quantity = 10, reward = 20, questID = 8222, repeatableQuestID = 8223, minLevel = 40 },
    },
}
