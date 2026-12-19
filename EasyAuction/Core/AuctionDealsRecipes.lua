-- 用同一份全量快照比较已缓存配方的材料成本和成品卖价。
local _, ns = ...
local L = ns.L
local Recipes = {}
local cache
ns.AuctionDealsRecipes = Recipes

local function MaterialQuotes(items)
    local materials, hasBuyout = {}, false
    for _, item in pairs(items) do
        local key = item.itemKey
        if item.minUnit then hasBuyout = true end
        if key and key.itemSuffix == 0 and key.battlePetSpeciesID == 0 and item.median and item.median > 0 then
            local quotes = materials[key.itemID]
            if not quotes then quotes = {}; materials[key.itemID] = quotes end
            quotes[#quotes + 1] = item
        end
    end
    return materials, hasBuyout
end

local function Cost(recipe, materials, vendorPrices)
    local total = 0
    for _, reagent in ipairs(recipe.reagents) do
        local quantity, unit = reagent.quantity
        if type(quantity) ~= "number" or quantity <= 0 then return end
        for _, item in ipairs(materials[reagent.itemID] or {}) do
            if item.quantity >= quantity and (not unit or item.median < unit) then unit = item.median end
        end
        local vendor = vendorPrices[reagent.itemID]
        local price = type(vendor) == "table" and vendor.limited == false and vendor.unitPrice
        if type(price) == "number" and price > 0 and (not unit or price < unit) then unit = price end
        if not unit then return end
        total = total + unit * quantity
    end
    return math.ceil(total)
end

local function Build(report, engine)
    local records = engine.AllRecipes(true)
    if #records == 0 then return {}, L["打开专业面板后可载入已学配方。"] end
    local materials, hasBuyout = MaterialQuotes(report.items)
    if not hasBuyout then return {}, L["重新全量扫描后可计算配方利润。"] end
    local economics, vendorPrices = engine.Economics, engine.db.vendorPrices or {}
    local outputs, bestByOutput, rows = {}, {}, {}
    for _, record in ipairs(records) do
        local recipe = record.recipe
        local itemID, quantity = recipe.outputItemID, recipe.quantityMin
        if itemID and recipe.complete == true and recipe.materialsVersion == 2
            and type(quantity) == "number" and quantity > 0 and quantity == math.floor(quantity)
            and type(recipe.reagents) == "table" and #recipe.reagents > 0 and #(recipe.slots or {}) == 0 then
            if outputs[itemID] == nil then
                local key = materials[itemID] and economics.ResolveItemKey(itemID)
                local output = key and report.items[ns.Store.Key(key)]
                outputs[itemID] = output and output.listingCount >= 5 and output.minUnit
                    and economics.IsBoundOnCreate(itemID) == false and output or false
            end
            local output = outputs[itemID]
            local cost = output and Cost(recipe, materials, vendorPrices)
            if cost then
                local sellUnit = math.floor(math.min(output.median, output.minUnit))
                local revenue = sellUnit * quantity
                local profit = math.floor(revenue * (100 - report.cutPercent) / 100) - cost
                local best = bestByOutput[output.key]
                if profit > 0 and (not best or profit > best.profit
                    or (profit == best.profit and record.recipeID < best.recipeID)) then
                    bestByOutput[output.key] = {
                        itemKey = output.itemKey, key = output.key, name = output.name, link = output.link,
                        recipeID = record.recipeID, recipeName = recipe.name, profession = recipe.profession,
                        quantity = quantity, cost = cost, sellUnit = sellUnit, revenue = revenue, profit = profit,
                    }
                end
            end
        end
    end
    for _, row in pairs(bestByOutput) do rows[#rows + 1] = row end
    table.sort(rows, function(a, b)
        if a.profit ~= b.profit then return a.profit > b.profit end
        return a.key < b.key
    end)
    return rows
end

function Recipes.GetRows(report)
    local engine = ns.ProfessionEngine
    if not report or not report.items or not engine or not engine.ready then return nil end
    if not cache or cache.time ~= report.time or cache.revision ~= engine.revision then
        local rows, reason = Build(report, engine)
        cache = { time = report.time, revision = engine.revision, rows = rows, reason = reason }
    end
    return cache.rows, cache.reason
end

function Recipes.Open(row)
    local assistant = ns.ProfessionAssistant
    if not assistant or not ns.UI then return end
    assistant.Options("profit").search = row and row.recipeName or ""
    assistant.SelectTab("profit")
    ns.UI.Open("assistant")
    assistant.Refresh(true)
end
