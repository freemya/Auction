-- luacheck: read globals time date C_Item GetItemInfo UnitFactionGroup C_Reputation GetFactionInfoByID
-- luacheck: read globals C_CurrencyInfo C_AuctionHouse UnitLevel C_QuestLog IsQuestFlaggedCompleted
local _, ns = ...
local Favor = ns.MerchantFavor
local Runtime = { rewards = {}, repBonus = 0 }
Favor.Runtime = Runtime
local requestedItems = {}
local QUOTE_SECONDS = 30
local MAX_INTEGER = 9007199254740991

local function positive(value)
    return type(value) == "number" and value == value and value > 0 and value <= MAX_INTEGER
end

local function now()
    return (ns.Now or time)()
end

function Runtime.Name(itemID, fallback)
    local getInfo = C_Item and C_Item.GetItemInfo or GetItemInfo
    local name = getInfo and getInfo(itemID)
    return name or fallback or Favor.Catalog.names[itemID] or ("物品 " .. tostring(itemID))
end

function Runtime.Standing()
    local faction = UnitFactionGroup and UnitFactionGroup("player")
    local id = Favor.Catalog.factions[faction]
    if not id then return nil end
    if C_Reputation and C_Reputation.GetFactionDataByID then
        return C_Reputation.GetFactionDataByID(id)
    elseif GetFactionInfoByID then
        local name, _, reaction, low, high, value = GetFactionInfoByID(id)
        if name then
            return { name = name, reaction = reaction, currentStanding = value,
                currentReactionThreshold = low, nextReactionThreshold = high }
        end
    end
end

function Runtime.Currency()
    return C_CurrencyInfo and C_CurrencyInfo.GetCurrencyInfo and C_CurrencyInfo.GetCurrencyInfo(3402)
end

-- 使用同一装备语义相减，只读取本人银行和材料银行，不计战团银行。
function Runtime.BankCount(itemID)
    local count = C_Item and C_Item.GetItemCount
    if not count then return 0 end
    local okTotal, total = pcall(count, itemID, true, false, true, false)
    local okBags, bags = pcall(count, itemID, false, false, false, false)
    if not okTotal or not okBags or type(total) ~= "number" or type(bags) ~= "number"
        or total ~= total or bags ~= bags or total < 0 or bags < 0
        or total > MAX_INTEGER or bags > MAX_INTEGER then return 0 end
    return math.max(0, math.floor(total - bags))
end

local function stock(itemID, itemKey)
    local market = ns.Market
    local counts = itemKey and market and market.Restock
        and market.Restock({ itemKey = itemKey, quantity = 0 }) or {}
    local bags = math.max(0, math.floor(tonumber(counts.owned) or 0))
    local pending = math.max(0, math.floor(tonumber(counts.pending) or 0))
    local bank = Runtime.BankCount(itemID)
    return { bags = bags, pending = pending, bank = bank, total = bags + pending + bank }
end

function Runtime.RewardCap(mode)
    if mode == "rep" then
        local standing = Runtime.Standing()
        return standing and type(standing.currentStanding) == "number"
            and math.max(0, 42000 - standing.currentStanding) or nil
    end
    local info = Runtime.Currency()
    if not info then return nil end
    local cap
    if positive(info.maxQuantity) then
        local have = info.useTotalEarnedForMaxQty and info.totalEarned or info.quantity
        cap = math.max(0, info.maxQuantity - (have or 0))
    end
    if positive(info.maxWeeklyQuantity) then
        local weekly = math.max(0, info.maxWeeklyQuantity - (info.quantityEarnedThisWeek or 0))
        cap = math.min(cap or weekly, weekly)
    end
    return cap
end

-- Forever 的非商品使用实际物品等级；未缓存时请求数据，绝不猜测零等级。
function Runtime.Identity(itemID)
    local key = { itemID = itemID, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 }
    local info = C_AuctionHouse and C_AuctionHouse.GetItemKeyInfo and C_AuctionHouse.GetItemKeyInfo(key)
    if info and info.isCommodity == true then return key end
    if info and info.isCommodity == false then
        local link = C_Item and C_Item.GetItemInfo and select(2, C_Item.GetItemInfo(itemID))
        local level = link and C_Item.GetDetailedItemLevelInfo and C_Item.GetDetailedItemLevelInfo(link)
        if type(level) == "number" and level >= 0 and level <= MAX_INTEGER and level == math.floor(level) then
            requestedItems[itemID] = nil
            key.itemLevel = level
            return key
        end
    end
    if not requestedItems[itemID] and C_Item and C_Item.RequestLoadItemDataByID then
        requestedItems[itemID] = true
        C_Item.RequestLoadItemDataByID(itemID)
    end
    return nil, "identity"
end

-- 只有当前拍卖行30秒内的非自有库存报价称为实时；持久价格始终标为历史参考。
function Runtime.Price(itemID)
    local itemKey, reason = Runtime.Identity(itemID)
    if not itemKey then return nil, reason end
    local key = ns.Store.Key(itemKey)
    local item = ns.Prices.Get(itemKey)
    local market = ns.Market
    local reference = market and market.relatedReferences and market.relatedReferences[key]
    local referenceAt = reference and tonumber(reference.timestamp)
    if referenceAt and (referenceAt > now() or referenceAt ~= referenceAt) then reference, referenceAt = nil, nil end
    local quote = market and market.open and market.quotes and market.quotes[key]
    local age = quote and type(quote.timestamp) == "number" and now() - quote.timestamp
    local observed = item and math.max(tonumber(item.bookUpdated) or 0, tonumber(item.seen) or 0) or 0
    if age and age >= 0 and age <= QUOTE_SECONDS and quote.timestamp >= observed
        and (not referenceAt or quote.timestamp >= referenceAt) then
        if not positive(quote.unitPrice) or not positive(quote.available) then return nil, "unavailable" end
        return { unitPrice = math.ceil(quote.unitPrice), itemKey = itemKey, state = "fresh",
            source = "session_quote", observedAt = quote.timestamp, available = quote.available }
    end
    if referenceAt and referenceAt >= observed then
        if reference.state == "empty" then return nil, "empty" end
        if reference.state == "reference" and positive(reference.unitPrice) then
            return { unitPrice = math.ceil(reference.unitPrice), itemKey = itemKey, state = "reference",
                source = "related-browse", reference = true, observedAt = referenceAt,
                totalQuantity = reference.totalQuantity }
        end
    end
    if not item then return nil, "missing" end
    if item.bookStatus == "empty" then return nil, "empty" end
    if item.ownershipKnown and not positive(item.rivalMin) then return nil, "self-only" end
    local value = item.ownershipKnown and item.rivalMin or ns.Prices.GetValue(itemKey, "min")
    if not positive(value) then return nil, "missing" end
    return { unitPrice = math.ceil(value), itemKey = itemKey, state = "stale", source = item.source or "price_history",
        observedAt = item.bookUpdated or item.seen or item.updated,
        expired = ns.Prices.IsStale(itemKey), ownershipUnknown = not item.ownershipKnown }
end

-- Compare this fixed filling choice at the current reward rate. Both item
-- observations must exist in the same original hour; inventory is irrelevant.
function Runtime.CostTrend(route, days)
    if days ~= 7 and days ~= 30 then days = 1 end
    local prices = ns.Prices
    if not prices or type(prices.Trend) ~= "function" or type(prices.ChartTrend) ~= "function" then
        return {}, nil, nil
    end
    local _, first, ending = prices.ChartTrend(nil, days)
    local function finite(value)
        return type(value) == "number" and value == value and math.abs(value) <= MAX_INTEGER
    end
    if not finite(first) or not finite(ending) or first > ending then return {}, nil, nil end
    if type(route) ~= "table" or not positive(route.reward) or not positive(route.id)
        or route.id ~= math.floor(route.id) or type(route.material) ~= "table" then return {}, first, ending end
    local material = route.material
    if not positive(material.itemID) or material.itemID ~= math.floor(material.itemID)
        or not positive(material.quantity) or material.quantity ~= math.floor(material.quantity) then return {}, first, ending end
    local baseKey, materialKey = Runtime.Identity(route.id), Runtime.Identity(material.itemID)
    if not baseKey or not materialKey then return {}, first, ending end
    local retention = days == 1 and 1 or 30
    local baseHistory, materialHistory = prices.Trend(baseKey, retention), prices.Trend(materialKey, retention)
    if type(baseHistory) ~= "table" or type(materialHistory) ~= "table" then return {}, first, ending end
    local function valid(point)
        return type(point) == "table" and finite(point.time) and point.time >= first and point.time <= ending
            and point.time >= 0 and point.time % 3600 == 0 and positive(point.price)
    end
    local byHour, paired = {}, {}
    for _, point in ipairs(materialHistory) do
        if valid(point) then byHour[point.time] = point.price end
    end
    for _, point in ipairs(baseHistory) do
        local materialPrice = valid(point) and byHour[point.time]
        if materialPrice then
            local total = point.price + materialPrice * material.quantity
            local unit = total / route.reward
            if positive(total) and positive(unit) then
                paired[#paired + 1] = { time = point.time, price = unit, min = unit,
                    period = days == 1 and "hour" or "day" }
            end
        end
    end
    table.sort(paired, function(left, right) return left.time < right.time end)
    if days == 1 then return paired, first, ending end
    local calendar, timestamp, result, lastDay = ns.Date or date, ns.Time or time, {}, nil
    for _, point in ipairs(paired) do
        local day = calendar("%Y-%m-%d", point.time)
        local parts = calendar("*t", point.time)
        parts.hour, parts.min, parts.sec, parts.isdst = 0, 0, 0, nil
        local midnight = timestamp(parts)
        if finite(midnight) and midnight >= first and midnight <= ending then
            point.observedAt, point.time = point.time, midnight
            if day == lastDay then result[#result] = point else result[#result + 1] = point end
            lastDay = day
        end
    end
    return result, first, ending
end

function Runtime.Build(mode, target)
    if mode ~= "favor" and mode ~= "rep" then
        return { ok = false, code = "INVALID_MODE", message = "请选择青睐或声望目标。" }
    end
    if type(Runtime.repBonus) ~= "number" or Runtime.repBonus ~= Runtime.repBonus
        or Runtime.repBonus < 0 or Runtime.repBonus > 100 then
        return { ok = false, code = "INVALID_BONUS", message = "声望加成必须在0到100%之间。" }
    end
    local catalog = mode == "rep" and Favor.Catalog.writs or Favor.Catalog.crates
    local routes, rows, prices = {}, {}, {}
    local stats = { missing = 0, partial = 0, unverified = 0, done = 0, locked = 0, unknown = 0 }
    local failures = {}
    local function price(id)
        if prices[id] == nil then
            local quote, reason = Runtime.Price(id)
            prices[id], failures[id] = quote or false, reason
        end
        return prices[id] or nil
    end
    local level = UnitLevel and UnitLevel("player") or 0
    local checkDone = C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted or IsQuestFlaggedCompleted
    for _, entry in ipairs(catalog) do
        local row = { entry = entry, name = Runtime.Name(entry.id, entry.name) }
        rows[#rows + 1] = row
        local reward = Runtime.rewards[entry.id] or entry.reward
        if mode == "rep" and reward and not Runtime.rewards[entry.id] then
            reward = math.floor(reward * (1 + Runtime.repBonus / 100))
        end
        if entry.questUnverified then
            row.reason = "任务编号冲突，暂不参与"
            stats.unknown = stats.unknown + 1
        elseif mode == "rep" and not checkDone then
            row.reason = "无法读取今日任务状态"
            stats.unknown = stats.unknown + 1
        elseif mode == "rep" and checkDone(entry.questID) then
            row.reason = "今日已交付"
            stats.done = stats.done + 1
        elseif entry.unbuyable then
            row.reason = "交付物不可购买"
            stats.locked = stats.locked + 1
        elseif entry.level and level < entry.level then
            row.reason = string.format(ns.L["需要等级 %d"], entry.level)
            stats.locked = stats.locked + 1
        elseif not reward then
            row.reason = "奖励待核实（可校正）"
            stats.unverified = stats.unverified + 1
        else
            -- 已接任务不代表文书可丢弃；文书仍计入需求，实际持有由采购单统一抵扣。
            local base = price(entry.id)
            local identity = base and base.itemKey or Runtime.Identity(entry.id)
            local inventory = stock(entry.id, identity)
            row.inventory = inventory
            local best, materialPrice, missingChoice
            for _, choice in ipairs(entry.choices) do
                local quote = price(choice.itemID)
                if not quote then missingChoice = true end
                if quote and (not best
                    or quote.unitPrice * choice.quantity < materialPrice.unitPrice * best.quantity) then
                    best, materialPrice = choice, quote
                end
            end
            row.missingChoice = missingChoice
            if missingChoice and best then stats.partial = stats.partial + 1 end
            if (not base and inventory.total == 0) or not best or not identity then
                row.reason = not base and "缺箱子／文书价格" or "缺交付材料价格"
                if not base and failures[entry.id] == "identity" then
                    row.reason = "物品身份尚未加载，请稍后重算"
                end
                stats.missing = stats.missing + 1
            else
                local items = {}
                items[#items + 1] = { itemID = entry.id, itemName = row.name, quantity = 1 }
                items[#items + 1] = { itemID = best.itemID,
                    itemName = Runtime.Name(best.itemID, best.itemName), quantity = best.quantity }
                local route = { id = entry.id, name = row.name, reward = reward,
                    itemKey = identity,
                    limit = mode == "rep" and 1 or nil, items = items,
                    baseCost = base and base.unitPrice or 0, materialCost = materialPrice.unitPrice * best.quantity,
                    material = best, partialQuote = missingChoice, customReward = Runtime.rewards[entry.id] ~= nil,
                    historical = (base and base.state == "stale") or materialPrice.state == "stale",
                    reference = (base and base.reference) or materialPrice.reference,
                    ownedCount = inventory.total, inventory = inventory, buyUnavailable = not base }
                route.cost = route.baseCost + route.materialCost
                route.ownedCost = route.materialCost
                route.unitCost = (inventory.total > 0 and route.ownedCost or route.cost) / reward
                row.route = route
                routes[#routes + 1] = route
            end
        end
    end
    table.sort(rows, function(a, b)
        if (a.route ~= nil) ~= (b.route ~= nil) then return a.route ~= nil end
        if a.route and a.route.unitCost ~= b.route.unitCost then return a.route.unitCost < b.route.unitCost end
        return a.entry.id < b.entry.id
    end)
    -- 封顶允许最后一次交付溢出；只把真正可获得的点数用于每点成本。
    local cap = Runtime.RewardCap(mode)
    local validTarget = type(target) == "number" and target == target and target >= 0
        and target <= 42000 and target == math.floor(target)
    local solveTarget = validTarget and cap and math.min(target, cap) or target
    local result = Favor.Planner.Solve(routes, solveTarget)
    if result.ok then
        for _, line in ipairs(result.lines) do
            local remaining, inventory = line.ownedQuantity, line.route.inventory
            line.ownedBags = math.min(remaining, inventory.bags)
            remaining = remaining - line.ownedBags
            line.ownedPending = math.min(remaining, inventory.pending)
            remaining = remaining - line.ownedPending
            line.ownedBank = math.min(remaining, inventory.bank)
        end
        result.grossReward = result.reward
        result.reward = cap and math.min(result.reward, cap) or result.reward
        result.reached = result.reward >= target
        if cap and cap < target then result.reason = "REWARD_CAP" end
    end
    result.rows, result.stats, result.prices, result.mode, result.target = rows, stats, prices, mode, target
    result.priceFailures = failures
    return result
end

-- 计划保留总需求量；库存与待收邮件由既有 Market.Restock 统一抵扣。
function Runtime.CreateShopping(result)
    if not result or not result.ok or type(result.items) ~= "table" or #result.items == 0 then
        return nil, "没有可生成的采购方案。"
    end
    if ns.Market and ns.Market.IsBusy and ns.Market.IsBusy() then
        return nil, "请先完成当前拍卖操作，再生成临时清单。"
    end
    local entries = {}
    local delivery = {}
    for _, line in ipairs(result.lines or {}) do delivery[line.route.id] = line.route end
    for _, item in ipairs(result.items) do
        local price = result.prices and result.prices[item.itemID]
        local route = delivery[item.itemID]
        local itemKey = price and price.itemKey
            or (not price and route and route.buyUnavailable and route.itemKey)
        if not itemKey or itemKey.itemID ~= item.itemID or not ns.Store.Key(itemKey) then
            return nil, "物品身份缺失，请重新计算方案。"
        end
        entries[#entries + 1] = { itemKey = itemKey,
            name = Runtime.Name(item.itemID, item.itemName), quantity = item.quantity }
    end
    local label = result.mode == "rep" and "声望" or "青睐"
    local list = ns.Store.CreateList(string.format(ns.L["商人青睐·%s临时采购"], ns.L[label]), true)
    if not list then return nil, "采购清单尚未就绪。" end
    for _, entry in ipairs(entries) do
        if not ns.Store.SetListItem(list.id, entry.itemKey, entry.name, entry.quantity) then
            ns.Store.DeleteList(list.id)
            return nil, "采购清单写入失败，请重新计算。"
        end
        if delivery[entry.itemKey.itemID] then
            list.items[ns.Store.Key(entry.itemKey)].merchantFavorBank = true
        end
    end
    return list
end

return Runtime
