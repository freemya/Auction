-- Fixed exchange groups and explicit purchase strategies. Market values compare
-- a complete group; stock only reduces the selected plan's remaining purchases.
-- luacheck: read globals C_Item C_TradeSkillUI C_Reputation C_CurrencyInfo UnitLevel
local _, ns = ...
local D = {}
ns.Darkmoon = D
local floor, ceil, max = math.floor, math.ceil, math.max
local MAX_TARGET = 42000
local function integer(value, minimum, maximum)
    return type(value)=="number" and value==value and value>=minimum
        and value<=maximum and value==floor(value)
end
local function catalog() return ns.DarkmoonCatalog or {entries={}} end
local function runtime() return ns.MerchantFavor.Runtime end
local function name(id, fallback) return runtime().Name(id, fallback) end

-- Only observed merchant purchase prices qualify. Item sell values are not a
-- source of supply, and limited stock cannot fund a bulk crafting plan.
local function materialPrice(id, price)
    local engine=ns.ProfessionEngine
    local record=engine and engine.db and engine.db.vendorPrices and engine.db.vendorPrices[id]
    local unit=type(record)=="table" and record.unitPrice
    local vendor=catalog().vendorMaterials and catalog().vendorMaterials[id]
    if vendor then
        if not (type(unit)=="number" and unit>0 and unit<math.huge and not record.limited) then unit=vendor.unitPrice end
        return {unitPrice=unit,itemKey=runtime().Identity(id),vendor=true,source="vendor"}
    end
    local auction=price(id)
    if type(unit)=="number" and unit>0 and unit<math.huge and not record.limited
        and (not auction or unit<auction.unitPrice) then
        return {unitPrice=unit,itemKey=runtime().Identity(id),vendor=true,source="vendor"}
    end
    return auction
end

local function entryFor(id, quantity, quote)
    return {itemID=id,itemKey=quote and quote.itemKey or runtime().Identity(id),name=name(id),
        quantity=quantity,estimateUnit=quote and quote.unitPrice,
        vendor=quote and quote.vendor==true or false,source=quote and quote.source or "auction",
        darkmoonInventory=true,merchantFavorBank=true}
end

-- Restock is also the purchase controller's source of truth. Its carried stock
-- includes equipment only for the explicit Darkmoon allowance; bank and incoming
-- mail keep their existing reconciliation and are not subtracted a second time.
function D.Inventory(itemID, quantity, itemKey)
    local entry=entryFor(itemID,quantity or 0)
    entry.itemKey=itemKey or entry.itemKey
    if entry.itemKey and ns.Market and ns.Market.Restock then
        local stock=ns.Market.Restock(entry)
        stock.total=(stock.owned or 0)+(stock.bank or 0)+(stock.pending or 0)
        return stock
    end
    local owned=0
    if C_Item and C_Item.GetItemCount then
        local ok,value=pcall(C_Item.GetItemCount,itemID,false,false,false,false)
        if ok and integer(value,0,9007199254740991) then owned=value end
    end
    local bank=runtime().BankCount(itemID) or 0
    return {owned=owned,bank=bank,pending=0,total=owned+bank,
        missing=max(0,(quantity or 0)-owned-bank)}
end

local function normalizedRecipe(recipe)
    if type(recipe)~="table" or recipe.complete==false or recipe.unsupportedReagents then return nil end
    local quantity=recipe.quantity or recipe.quantityMin
    if not integer(quantity,1,100000) or type(recipe.reagents)~="table" or #recipe.reagents==0 then return nil end
    local totals={}
    for _,material in ipairs(recipe.reagents) do
        if not integer(material.itemID,1,9007199254740991) or not integer(material.quantity,1,100000) then return nil end
        totals[material.itemID]=(totals[material.itemID] or 0)+material.quantity
    end
    local reagents={}
    for id,count in pairs(totals) do reagents[#reagents+1]={itemID=id,quantity=count} end
    table.sort(reagents,function(a,b)return a.itemID<b.itemID end)
    return {recipeID=recipe.recipeID,quantity=quantity,reagents=reagents,
        variableYield=recipe.quantityMax and recipe.quantityMax~=quantity or false}
end

local function recipeFor(entry)
    local known=ns.Professions and ns.Professions.GetRecipeForItem and ns.Professions.GetRecipeForItem(entry.id)
    local recipe=known and normalizedRecipe(known)
    if recipe then return recipe,true,"learned" end
    recipe=normalizedRecipe(entry.recipe)
    if not recipe then return nil,false,"none" end
    if recipe and recipe.recipeID and C_TradeSkillUI and C_TradeSkillUI.GetRecipeInfo then
        local ok,info=pcall(C_TradeSkillUI.GetRecipeInfo,recipe.recipeID)
        if ok and type(info)=="table" then
            if info.learned==true then return recipe,true,"learned" end
            if info.learned==false then return recipe,false,"unlearned" end
        end
    end
    -- Only this character's harvested explicit false establishes "unlearned".
    -- Missing API data (including a closed profession window) is not evidence.
    local engine=ns.ProfessionEngine
    local record=engine and engine.db and engine.db.characters and engine.db.characters[engine.character]
    local unlearned=record and record.learnable and record.learnable[recipe.recipeID]
    if unlearned and unlearned.learned==false then return recipe,false,"unlearned" end
    return recipe,false,"unknown"
end

function D.Reputation()
    local faction=catalog().factionID
    local standing=faction and C_Reputation and C_Reputation.GetFactionDataByID
        and C_Reputation.GetFactionDataByID(faction)
    local bonus=tonumber(runtime().repBonus) or 0
    bonus=math.max(0,math.min(100,bonus))
    return {current=standing and standing.currentStanding,bonus=bonus,gain=floor(100*(1+bonus/100)+0.0001)}
end

local function eligibility(entry)
    if entry.unverified or not integer(entry.reward,1,MAX_TARGET) then return "兑换奖励待核实" end
    if not integer(entry.quantity,1,100000) then return "兑换组数待核实" end
    if entry.minLevel and (not UnitLevel or UnitLevel("player")<entry.minLevel) then
        return "角色等级不足"
    end
    if entry.reputationMax then
        local current=D.Reputation().current
        if type(current)~="number" then return "声望尚未读取" end
        if current>=entry.reputationMax then return "已达声望上限" end
    end
end

local function groupLimit(entry)
    if not entry.reputationMax then return nil end
    local rep=D.Reputation()
    if type(rep.current)~="number" then return 0 end
    local gain=floor((entry.reputationReward or 100)*(1+rep.bonus/100)+0.0001)
    -- Forever's published cutoffs are estimates until server acceptance is
    -- observed; do not silently replace them with Classic-era quest boundaries.
    return max(0,ceil((entry.reputationMax-rep.current)/max(1,gain)))
end

local function valueEntries(entries, price)
    local total,missing,unpriced,vendorCost,vendorMissing=0,0,0,0,0
    for _,entry in ipairs(entries) do
        local stock=D.Inventory(entry.itemID,entry.quantity,entry.itemKey)
        local need=stock.missing
        missing=missing+need
        if need>0 then
            local quote=not entry.vendor and price(entry.itemID)
            local unit=entry.vendor and entry.estimateUnit or (quote and quote.unitPrice)
            if unit then total=total+need*unit else unpriced=unpriced+1 end
            if entry.vendor then vendorCost=vendorCost+need*(unit or 0); vendorMissing=vendorMissing+need end
        end
    end
    return unpriced==0 and total or nil,missing,unpriced,vendorCost,vendorMissing
end

local function purchase(route, count, price, outputQuantity)
    if not integer(count,1,MAX_TARGET) then
        return {},{invalid=true,reason="INVALID_QUANTITY",message="请输入整数兑换组数。"}
    end
    local entry=route.entry
    local blocked=eligibility(entry)
    local extraStock=outputQuantity~=nil
    if extraStock and not integer(outputQuantity,1,MAX_TARGET) then
        return {},{invalid=true,reason="INVALID_QUANTITY",message="准备数量需为1–42000个整数。"}
    end
    if blocked and not (extraStock and blocked=="已达声望上限") then
        return {},{invalid=true,reason=blocked,message=blocked,maxGroups=groupLimit(entry)}
    end
    local limit=groupLimit(entry)
    if not extraStock and limit and count>limit then
        return {},{invalid=true,reason="REPUTATION_LIMIT",maxGroups=limit,
            message=string.format("按当前声望预计可兑 %d 组，请重新计算。",limit)}
    end
    local wanted=outputQuantity or entry.quantity*count
    local exchangeGroups=math.min(floor(wanted/entry.quantity),limit or MAX_TARGET)
    local held=D.Inventory(entry.id,wanted,route.itemKey)
    local info={groupQuantity=entry.quantity,reward=entry.reward*exchangeGroups,groups=exchangeGroups,
        outputQuantity=wanted,extraOutput=wanted-exchangeGroups*entry.quantity,
        outputNeeded=held.missing,crafts=0,surplus=0,inventory=held,method=route.method}
    local entries={}
    if route.method=="craft" then
        local recipe,learned,state=recipeFor(entry)
        if not learned or not recipe then
            return {},{invalid=true,reason="RECIPE_UNAVAILABLE",recipeState=state,
                message=state=="unknown" and "请先打开对应专业，读取已学配方。" or "当前角色未学会此配方，请选择直接购买。"}
        end
        info.crafts=ceil(held.missing/recipe.quantity)
        info.recipeID=recipe.recipeID
        info.surplus=info.crafts*recipe.quantity-held.missing
        if info.crafts>0 then
            for _,material in ipairs(recipe.reagents) do
                entries[#entries+1]=entryFor(material.itemID,material.quantity*info.crafts,materialPrice(material.itemID,price))
            end
            info.message=string.format("制作 %d 次，交付 %d 组；多余成品 %d 个。",info.crafts,count,info.surplus)
            if recipe.variableYield then info.message=info.message.." 按最低产量备料。" end
        else info.message="成品已备齐，无需制作。" end
    else
        entries[1]=entryFor(entry.id,wanted,price(entry.id))
        entries[1].name=name(entry.id,entry.name)
        info.message=string.format("每组 %d 个，交付 %d 组。",entry.quantity,count)
    end
    info.cost,info.missing,info.unpriced,info.vendorCost,info.vendorMissing=valueEntries(entries,price)
    if info.vendorMissing>0 then info.message=info.message.." 部分材料需向商人购买。" end
    info.maxGroups=limit
    info.reputationEstimated=entry.reputationMax~=nil
    return entries,info
end

function D.RebuildPurchase(route,count,outputQuantity)
    if type(route)~="table" or not route.entry then return {},{invalid=true,message="请重新选择兑换方案。"} end
    return purchase(route,count,function(id)return runtime().Price(id) end,outputQuantity)
end

local function makeRoute(entry,method,recipe)
    local route={id=entry.id,name=name(entry.id,entry.name),reward=entry.reward,method=method,
        entry=entry,recipe=recipe,itemKey=runtime().Identity(entry.id),limit=groupLimit(entry)}
    route.BuildPurchase=function(count,outputQuantity)return D.RebuildPurchase(route,count,outputQuantity) end
    return route
end

function D.Build(target)
    local result={mode="tickets",target=target,rows={},prices={},ok=false}
    if ns.clientVersion and ns.clientVersion~="1.60.1" then result.code="UNSUPPORTED_CLIENT"; return result end
    if not integer(target,0,MAX_TARGET) then result.code="INVALID_TARGET"; return result end
    result.ok=true
    local function price(id)
        if result.prices[id]==nil then result.prices[id]=runtime().Price(id) or false end
        return result.prices[id] or nil
    end
    local best,partial
    for _,entry in ipairs(catalog().entries or {}) do
        local row={entry=entry,name=name(entry.id,entry.name),reward=entry.reward,
            quantity=integer(entry.reward,1,MAX_TARGET) and ceil(target/entry.reward) or 0,recommended=false}
        result.rows[#result.rows+1]=row
        row.reason=eligibility(entry)
        row.maxGroups=groupLimit(entry)
        row.wantedGroups=row.quantity
        if row.maxGroups then row.quantity=math.min(row.quantity,row.maxGroups) end
        row.reached=not row.reason and row.quantity*(entry.reward or 0)>=target
        row.shortfall=max(0,target-row.quantity*(entry.reward or 0))
        row.reputationEstimated=entry.reputationMax~=nil
        if not row.reason and row.maxGroups==0 then row.reason="兑换声望条件待核实" end
        local direct=price(entry.id)
        row.inventory=D.Inventory(entry.id,0,direct and direct.itemKey)
        if integer(entry.quantity,1,100000) and direct then row.directCost=direct.unitPrice*entry.quantity end
        local recipe,learned,state=recipeFor(entry)
        row.recipe,row.craftable,row.recipeState=recipe,learned,state
        if recipe and integer(entry.quantity,1,100000) then
            local craftTotal,complete=0,true
            for _,material in ipairs(recipe.reagents) do
                local quote=materialPrice(material.itemID,price)
                material.vendor=quote and quote.vendor==true or false
                material.source=material.vendor and "vendor" or "auction"
                material.estimateUnit=quote and quote.unitPrice
                if quote and quote.unitPrice then craftTotal=craftTotal+quote.unitPrice*material.quantity else complete=false end
            end
            if complete then row.craftCost=craftTotal*ceil(entry.quantity/recipe.quantity) end
        end
        if not row.reason and target>0 then
            row.buyRoute=makeRoute(entry,"buy")
            local _,buy=purchase(row.buyRoute,row.quantity,price)
            row.buyPlanCost=buy.cost
            local craft
            if recipe and learned then
                row.craftRoute=makeRoute(entry,"craft",recipe)
                craft=select(2,purchase(row.craftRoute,row.quantity,price))
                row.craftPlanCost=craft.cost
            end
            row.route=row.buyRoute
            if craft and not craft.invalid and craft.cost~=nil and (buy.cost==nil or craft.cost<buy.cost) then
                row.route=row.craftRoute
            end
            row.method=row.route.method
            row.cost,row.planCost=row.directCost,row.buyPlanCost
            if learned and row.craftCost and (not row.cost or row.craftCost<row.cost) then row.cost=row.craftCost end
            if row.method=="craft" then row.planCost=row.craftPlanCost end
            row.unitCost=row.cost and row.cost/entry.reward or nil
            row.route.cost,row.route.unitCost=row.cost,row.unitCost
            if row.planCost==nil then row.reason="缺少采购报价" end
            if row.reached and row.planCost~=nil and (not best or row.planCost<best.planCost
                or (row.planCost==best.planCost and row.quantity*entry.reward<best.quantity*best.reward)) then best=row end
            if not row.reached and row.planCost~=nil and row.quantity>0 then
                row.planUnitCost=row.planCost/(row.quantity*entry.reward)
                if not partial or row.planUnitCost<partial.planUnitCost
                    or (row.planUnitCost==partial.planUnitCost and row.planCost<partial.planCost) then partial=row end
            end
        else
            row.cost=row.directCost
            if learned and row.craftCost and (not row.cost or row.craftCost<row.cost) then row.cost=row.craftCost end
            row.unitCost=integer(entry.reward,1,MAX_TARGET) and row.cost and row.cost/entry.reward or nil
        end
    end
    if best then best.recommended=true; result.recommended=best
    elseif partial then result.partialRecommendation=true; result.partial=partial end
    result.reputationEstimated=true
    table.sort(result.rows,function(a,b)
        local availableA,availableB=a.route~=nil and not a.reason,b.route~=nil and not b.reason
        if availableA~=availableB then return availableA end
        local ac,bc=a.unitCost or math.huge,b.unitCost or math.huge
        if ac~=bc then return ac<bc end
        return a.entry.id<b.entry.id
    end)
    return result
end

function D.ItemIDs()
    local found,ids={},{}
    local function add(id,material)
        if material and catalog().vendorMaterials and catalog().vendorMaterials[id] then return end
        if integer(id,1,9007199254740991) and not found[id] then found[id]=true; ids[#ids+1]=id end
    end
    for _,entry in ipairs(catalog().entries or {}) do
        add(entry.id)
        local recipe=recipeFor(entry)
        for _,material in ipairs(recipe and recipe.reagents or {}) do add(material.itemID,true) end
        -- Keep catalog ingredients in the scan even when the current profession
        -- record has newer/different materials, so both displayed choices work.
        for _,material in ipairs(entry.recipe and entry.recipe.reagents or {}) do add(material.itemID,true) end
    end
    table.sort(ids)
    return ids
end

function D.CountTickets()
    local data=catalog()
    if data.ticketItemID then return D.Inventory(data.ticketItemID,0).total end
    if data.ticketCurrencyID and C_CurrencyInfo and C_CurrencyInfo.GetCurrencyInfo then
        local info=C_CurrencyInfo.GetCurrencyInfo(data.ticketCurrencyID)
        return info and info.quantity or nil
    end
end

return D
