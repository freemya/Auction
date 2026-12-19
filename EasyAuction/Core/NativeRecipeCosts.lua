-- Price one craft using the selected materials and the lowest priced option
-- for the unallocated portion of each required slot.
local addonName, ns = ...
local E = ns.ProfessionEngine
local C_TradeSkillUI = C_TradeSkillUI
local basic = Enum and Enum.CraftingReagentType and Enum.CraftingReagentType.Basic or 1
local ceil, floor, max = math.ceil, math.floor, math.max
local Costs = {}
ns.NativeRecipeCosts = Costs

local function positive(value)
    if not (issecretvalue and issecretvalue(value)) and type(value) == "number"
        and value > 0 and value < math.huge then return value end
end

local function method(object, key, ...)
    if object then return E.Call(object[key], object, ...) end
end

local function externalAuctionPrice(itemID)
    local addon = _G.Auctionator
    local api = addon and not addon.EasyAuctionCompat and addon.API and addon.API.v1
    return api and positive(E.Call(api.GetAuctionPriceByItemID, addonName, itemID))
end

local function makePricer(economics)
    local quotes = {}
    return function(itemID)
        local quote = quotes[itemID]
        if not quote then
            local unit, source = economics.ReagentPrice(itemID)
            unit = positive(unit)
            -- EasyAuction's pricing compares auction data with unlimited vendor stock.
            -- A real Auctionator installation can fill missing auction quotes.
            if not unit then
                unit = externalAuctionPrice(itemID)
                source = unit and "auction"
            end
            quote = {unitPrice = unit, source = unit and source or nil}
            quotes[itemID] = quote
        end
        return quote
    end
end

local function addMaterial(result, reagent, quantity, quote)
    local id = reagent and positive(reagent.itemID)
    local currencyID = reagent and positive(reagent.currencyID)
    local unit = quote and quote.unitPrice
    local row = {
        itemID = id, currencyID = currencyID, quantity = quantity,
        unitPrice = unit, total = unit and unit * quantity,
        source = quote and quote.source,
    }
    result.materials[#result.materials + 1] = row
    result.quantity = result.quantity + quantity
    if row.total and result.total then
        result.total = result.total + row.total
    else
        result.total = nil
    end
end

local function slotCost(slot, allocations, price)
    local result = {quantity = 0, total = 0, materials = {}}
    local cheapest, cheapestQuote
    local required = slot.required == true or (slot.required == nil and slot.reagentType == basic)
    local candidates = slot.reagents or {}
    local seen = {}
    for _, reagent in ipairs(candidates) do
        local itemID = positive(reagent.itemID)
        local currencyID = positive(reagent.currencyID)
        local key = itemID or currencyID and -currencyID
        if key and not seen[key] then
            seen[key] = true
            local allocation = method(allocations, "FindAllocationByReagent", reagent)
            local quantity = positive(method(allocation, "GetQuantity"))
            local quote = itemID and (quantity or required) and price(itemID)
            if quantity then addMaterial(result, reagent, quantity, quote) end
            if required and quote and quote.unitPrice
                and (not cheapestQuote or quote.unitPrice < cheapestQuote.unitPrice) then
                cheapest, cheapestQuote = reagent, quote
            end
        end
    end
    if required then
        local quantity = positive(slot.quantityRequired)
        if quantity then
            local remaining = max(0, quantity - result.quantity)
            if remaining > 0 then addMaterial(result, cheapest or candidates[1], remaining, cheapestQuote) end
        elseif slot.quantityRequired ~= 0 and result.quantity == 0 then
            -- Without a quantity there is no basis for a complete estimate.
            return {quantity = 0, materials = {}}
        end
    end
    if result.quantity > 0 then return result end
end

local function craftOutput(info, schematic, transaction, overrideQualityID)
    local recipeID = info.recipeID or info.recipeSpellID
    local qualities = E.Call(C_TradeSkillUI.GetRecipeQualityItemIDs, recipeID)
    local hasQualities = (type(qualities) == "table" and #qualities > 1)
        or (type(info.qualityIDs) == "table" and #info.qualityIDs > 1)
    if hasQualities and not (transaction and positive(overrideQualityID)) then return nil end
    if type(qualities) == "table" and #qualities > 1 then
        -- The game's quality IDs and output item IDs use corresponding indices.
        local qualityIDs = E.Call(C_TradeSkillUI.GetQualitiesForRecipe, recipeID)
        for index, qualityID in ipairs(qualityIDs or {}) do
            if qualityID == overrideQualityID then return positive(qualities[index]) end
        end
        return nil
    end
    if not hasQualities then
        local itemID = positive(schematic.outputItemID)
            or (type(qualities) == "table" and positive(qualities[1]))
        if itemID then return itemID end
    end
    local reagents = method(transaction, "CreateCraftingReagentInfoTbl")
    local guid = method(transaction, "GetAllocationItemGUID")
    local output = E.Call(C_TradeSkillUI.GetRecipeOutputItemData, recipeID, reagents, guid, overrideQualityID)
    return type(output) == "table" and positive(output.itemID)
end

function Costs.Calculate(info, schematic, transaction, overrideQualityID, includeProfit)
    if type(info) ~= "table" or type(schematic) ~= "table"
        or type(schematic.reagentSlotSchematics) ~= "table" then return nil end
    if info.isDummyRecipe or info.disabled or not C_TradeSkillUI then return nil end
    local economics = E.Economics
    if not economics or not E.db then return nil end
    local price = makePricer(economics)
    local recraft = schematic.isRecraft == true or method(transaction, "IsRecraft") == true
    local result = {materials = {}, slots = {}}
    local total, complete = 0, true
    for index, slot in ipairs(schematic.reagentSlotSchematics) do
        if not (recraft and method(transaction, "IsModificationUnchangedAtSlotIndex", index)) then
            local line = slotCost(slot, method(transaction, "GetAllocations", index), price)
            if line then
                result.slots[index] = line
                if line.total then
                    total = total + line.total
                else
                    complete = false
                end
                for _, material in ipairs(line.materials) do
                    result.materials[#result.materials + 1] = material
                end
            end
        end
    end
    if #result.materials == 0 or not complete then return result end
    result.cost = ceil(total)
    local yield = positive(schematic.quantityMin)
    if includeProfit == false or recraft or not yield then return result end
    local itemID = craftOutput(info, schematic, transaction, overrideQualityID)
    if not itemID or economics.IsBoundOnCreate(itemID) ~= false then return result end
    local outputPrice = positive(economics.Price(itemID, "min")) or externalAuctionPrice(itemID)
    if outputPrice then
        result.profit = floor(outputPrice * yield * (1 - E.Setting("auctionCut", 0.05))) - result.cost
    end
    return result
end

-- The list has no selected allocations. Use the latest unlocked level and priced
-- required materials without adding optional reagents or guessing output quality.
function Costs.ForList(info)
    local id = type(info) == "table" and positive(info.recipeID or info.recipeSpellID)
    if not id or not C_TradeSkillUI then return nil end
    local level = positive(info.unlockedRecipeLevel)
    return Costs.Calculate(info, E.Call(C_TradeSkillUI.GetRecipeSchematic, id, false, level))
end

function Costs.ForLink(recipeID)
    if not positive(recipeID) or not C_TradeSkillUI then return nil end
    local schematic = E.Call(C_TradeSkillUI.GetRecipeSchematic, recipeID, false)
    local info = E.Call(C_TradeSkillUI.GetRecipeInfo, recipeID) or {recipeID = recipeID}
    return Costs.Calculate(info, schematic, nil, nil, false)
end

function Costs.ForItem(itemID)
    local entry = ns.ForeverRecipeItems and ns.ForeverRecipeItems[itemID]
    if not entry then return nil end
    local recipeID = entry[1]
    local result = Costs.ForLink(recipeID)
    if result and #result.materials > 0 then return result end

    local slots = {}
    for index = 2, #entry, 2 do
        slots[#slots + 1] = {required = true, quantityRequired = entry[index + 1], reagents = {{itemID = entry[index]}}}
    end
    if #slots > 0 then
        return Costs.Calculate({recipeID = recipeID}, {reagentSlotSchematics = slots}, nil, nil, false)
    end
end
