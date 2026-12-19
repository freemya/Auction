-- 用同一套无限服指引材料比较完整快照的冲级采购成本。
local _, ns = ...
local Costs = {}
local abs, floor, max, min = math.abs, math.floor, math.max, math.min
local EMPTY = {}
ns.AuctionDealsProfessionCosts = Costs

function Costs.GetRouteMode()
    local db=ns.Store and ns.Store.GetDB()
    local mode=db and db.settings and db.settings.auctionDealsRoute
    if mode=="auto" and ns.clientVersion=="1.60.1" then return mode end
    if mode=="wuxian" or mode=="wuxian_no_patterns" then return mode end
    return "fixed2"
end

function Costs.SetRouteMode(mode)
    if mode~="wuxian" and mode~="wuxian_no_patterns" and mode~="fixed2"
        and (mode~="auto" or ns.clientVersion~="1.60.1") then return false end
    local db=ns.Store and ns.Store.GetDB()
    if not db then return false end
    db.settings=db.settings or {}
    db.settings.auctionDealsRoute=mode
    return true
end

local function Positive(value)
    return type(value) == "number" and value > 0 and value < math.huge
end

local function Integer(value)
    return Positive(value) and value == floor(value)
end

local function FixedBasket(steps, target, onMaterial)
    steps = steps or EMPTY
    local firstSkill = steps[1] and steps[1].from
    if not Integer(firstSkill) or not Integer(target) or target <= firstSkill then return end
    local cursor, materials, carried, gaps = firstSkill, {}, {}, {}
    for index, step in ipairs(steps) do
        local preparation=step.preparation==true and step.to==cursor
        if step.from ~= cursor or not Integer(step.to) or (step.to <= cursor and not preparation)
            or step.to>target then return end
        if step.note=="wuxian_gap" then
            gaps[#gaps+1]={from=step.from,to=step.to}
        else
            if not Integer(step.count) or type(step.materials)~="table" or #step.materials==0 then return end
            for _, material in ipairs(step.materials) do
                local id, quantity = material.itemID, material.quantity
                if not Integer(id) or not Integer(quantity) then return end
                local needed, available = quantity * step.count, carried[id] or 0
                local purchased, prior = max(0, needed - available), materials[id] or 0
                if onMaterial then onMaterial(index, id, needed, purchased, prior) end
                if purchased > 0 then materials[id] = prior + purchased end
                carried[id] = max(0, available - needed)
            end
            local output = step.outputItemID or step.itemID
            if Integer(output) then
                local yield = step.yield or 1
                if not Integer(yield) then return end
                carried[output] = (carried[output] or 0) + yield * step.count
            end
        end
        cursor = step.to
    end
    if cursor == target and next(materials) then return materials, firstSkill, gaps end
end

local function Complete(snapshot)
    return snapshot and snapshot.complete == true and type(snapshot.items) == "table"
end

local function GuidePrices(snapshot, needed)
    local prices = {}
    if not Complete(snapshot) then return prices end
    for key, row in pairs(snapshot.items) do
        local identity = row.itemKey
        local id = identity and identity.itemID
        if needed[id] and (identity.itemSuffix or 0) == 0 and (identity.battlePetSpeciesID or 0) == 0
            and Positive(row.median) then
            local quote = prices[id]
            if not quote or row.median < quote.row.median
                or (row.median == quote.row.median and key < quote.key) then
                prices[id] = {row=row,key=key}
            end
        end
    end
    return prices
end

local function UnitPrice(quote, vendor)
    local unit = quote and quote.row.median
    if type(vendor) == "table" and vendor.limited == false and Positive(vendor.unitPrice) then
        unit = unit and min(unit, vendor.unitPrice) or vendor.unitPrice
    end
    return unit
end

local function RoundedCost(unit, quantity)
    return floor(unit * quantity + .5)
end

function Costs.GetStepCosts(row)
    if not row then return EMPTY end
    local prices = row.currentUnits or EMPTY
    local details, missing = {}, {}
    local materials = FixedBasket(row.steps, row.target, function(index, id, needed, purchased, prior)
        local detail = details[index]
        if not detail then
            detail = {materials={},unpriced=0}
            details[index] = detail
        end
        local unit, cost = prices[id], nil
        if purchased == 0 then
            cost = 0
        elseif unit then
            -- 每种材料按整条路线的累计采购数量取整，分步小计与总价一致。
            cost = RoundedCost(unit, prior + purchased) - RoundedCost(unit, prior)
            detail.cost = (detail.cost or 0) + cost
        elseif missing[id] ~= index then
            missing[id] = index
            detail.unpriced = detail.unpriced + 1
        end
        detail.materials[#detail.materials + 1] = {itemID=id,quantity=needed,reused=needed-purchased,cost=cost}
    end)
    if not materials then return EMPTY end
    for _, detail in pairs(details) do
        if detail.unpriced == 0 and detail.cost == nil then detail.cost = 0 end
    end
    return details
end

function Costs.Build(_, current, previous)
    local engine = ns.ProfessionEngine
    local service = engine and engine.Guides
    if not service or not service.GetFixedRoute then return {} end
    local routeMode=Costs.GetRouteMode()
    if routeMode=="auto" then return {} end
    local rows, needed = {}, {}
    for _, profession in ipairs(service.GetProfessions()) do
        local route,routeName = service.GetFixedRoute(profession.key,routeMode)
        local materials, firstSkill, gaps
        if route then materials, firstSkill, gaps = FixedBasket(route.steps, route.covers) end
        if materials then
            rows[#rows + 1] = {
                key=profession.key, name=profession.label, icon=profession.icon, source=route.source,
                routeMode=routeMode, routeName=routeName, steps=route.steps,
                gaps=gaps, routeComplete=#gaps==0,
                firstSkill=firstSkill, target=route.covers, priced=0, totalMaterials=0, compared=0, contributors={},
                materials=materials,
            }
            for id in pairs(materials) do needed[id] = true end
        end
    end

    local hasCurrent = Complete(current)
    local compare = hasCurrent and Complete(previous) and current.market == previous.market
        and type(current.time) == "number" and type(previous.time) == "number" and previous.time < current.time
    local currentPrices = GuidePrices(current, needed)
    local previousPrices = compare and GuidePrices(previous, needed) or EMPTY
    local vendors = engine.db and engine.db.vendorPrices or EMPTY
    local currentUnits = {}
    if hasCurrent then
        for id in pairs(needed) do currentUnits[id] = UnitPrice(currentPrices[id], vendors[id]) end
    end
    for _, row in ipairs(rows) do
        row.currentUnits = currentUnits
        local total, matchedNow, matchedBefore = 0, 0, 0
        for id, quantity in pairs(row.materials) do
            row.totalMaterials = row.totalMaterials + 1
            local vendor, quote, oldQuote = vendors[id], currentPrices[id], previousPrices[id]
            local unit = currentUnits[id]
            if unit then
                local now = RoundedCost(unit, quantity)
                total, row.priced = total + now, row.priced + 1
                local oldUnit = compare and UnitPrice(oldQuote, vendor)
                if oldUnit then
                    local before = RoundedCost(oldUnit, quantity)
                    row.compared = row.compared + 1
                    matchedNow, matchedBefore = matchedNow + now, matchedBefore + before
                    if now ~= before then
                        local item = (quote or oldQuote).row
                        row.contributors[#row.contributors + 1] = {
                            itemID=id, itemKey=item.itemKey, name=item.name or tostring(id), link=item.link,
                            quantity=quantity, current=now, previous=before, change=now-before,
                        }
                    end
                end
            end
        end
        row.materials = nil
        row.total = row.priced > 0 and total or nil
        row.complete = row.priced == row.totalMaterials and row.routeComplete
        if row.compared > 0 then
            row.comparableTotal, row.previous, row.change = matchedNow, matchedBefore, matchedNow - matchedBefore
        end
        table.sort(row.contributors, function(a, b)
            if abs(a.change) ~= abs(b.change) then return abs(a.change) > abs(b.change) end
            return a.itemID < b.itemID
        end)
    end
    return rows
end
