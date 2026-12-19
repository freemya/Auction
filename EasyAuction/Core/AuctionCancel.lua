local _, ns = ...
local AH, Timer = C_AuctionHouse or {}, C_Timer -- luacheck: globals C_AuctionHouse C_Timer
local L, Market, Store = ns.L, ns.Market, ns.Store
local Cancel = {rows = {}, totals = {active = 0, sold = 0}, checks = {}, ahead = {}}
ns.AuctionCancel = Cancel

local ids, canceled = {}, {}
local visible, queryQueued, queryTimer, cancelTimer
local status = Enum and Enum.AuctionStatus or {Active = 0, Sold = 1} -- luacheck: globals Enum

local function changed()
    ns.Emit("auctioncancel:updated")
end

local function ready()
    return not AH.IsThrottledMessageSystemReady or AH.IsThrottledMessageSystemReady()
end

local function price(value)
    local amount = tonumber(value)
    return amount and amount > 0 and amount or nil
end

function Cancel.NormalizeThreshold(value)
    return math.floor(math.max(0, math.min(99999999, tonumber(value) or 0)))
end

function Cancel.ClearChecks()
    Cancel.checks, Cancel.ahead = {}, {}
end

local function threshold()
    local db = Store.GetDB and Store.GetDB()
    return Cancel.NormalizeThreshold(db and db.settings and db.settings.undercutItemsAhead)
end

local function rebuild()
    local rows, totals, byID = {}, {active = 0, sold = 0}, {}
    for _, info in ipairs(AH.GetOwnedAuctions() or {}) do
        local id, key = info.auctionID, info.itemKey
        local sold = info.status == status.Sold
        if id and key and not canceled[id] and (sold or info.status == status.Active) then
            local quantity = info.quantity
            local buyout = price(info.buyoutAmount)
            local amount = buyout or price(info.bidAmount)
            local total = amount
            if not sold then
                local item = AH.GetItemKeyInfo(key)
                if (item and item.isCommodity) or ((not item or item.isCommodity == nil) and quantity > 1) then
                    total = amount and amount * quantity
                end
            end
            local row = {auctionID = id, itemKey = key, itemLink = info.itemLink, quantity = quantity,
                status = sold and "sold" or "active", total = total, unitPrice = not sold and buyout or nil,
                timeLeftSeconds = info.timeLeftSeconds, timeLeft = info.timeLeft}
            rows[#rows + 1], byID[id] = row, row
            totals[row.status] = totals[row.status] + (total or 0)
        end
    end
    for id in pairs(Cancel.checks) do
        local current, previous = byID[id], ids[id]
        if not current or current.status ~= "active" or current.unitPrice ~= previous.unitPrice then
            Cancel.checks[id], Cancel.ahead[id] = nil, nil
        end
    end
    Cancel.rows, Cancel.totals, ids = rows, totals, byID
end

local function finishQuery(message)
    if queryTimer then queryTimer:Cancel(); queryTimer = nil end
    Cancel.loading, queryQueued = false, nil
    if message then Cancel.message = message end
end

local function sendQuery()
    if not queryQueued or not ready() then return end
    queryQueued = nil
    local order = Enum and Enum.AuctionHouseSortOrder
    local ok = pcall(AH.QueryOwnedAuctions, {{sortOrder = order and order.Name or 1, reverseSort = false}})
    if not ok then
        finishQuery(L["读取我的拍卖失败，请刷新"])
        changed()
    end
end

function Cancel.Refresh()
    if not ns.open then return false end
    visible = true
    if Cancel.loading or Cancel.pending or Cancel.scan then return false end
    if not (AH.GetOwnedAuctions and AH.QueryOwnedAuctions) then
        Cancel.message = L["当前客户端无法读取我的拍卖"]
        changed()
        return false
    end
    Cancel.loading, Cancel.message, queryQueued = true, nil, true
    queryTimer = Timer.NewTimer(20, function()
        finishQuery(L["读取我的拍卖超时，请刷新"])
        changed()
    end)
    sendQuery()
    changed()
    return true
end

function Cancel.CanCancel(id)
    return visible == true and ns.open == true and Cancel.loaded == true and not Cancel.loading
        and not Cancel.pending and not Cancel.scan and ids[id] ~= nil and ids[id].status == "active"
        and AH.CanCancelAuction ~= nil and AH.CancelAuction ~= nil and ready()
        and not Market.IsBusy() and AH.CanCancelAuction(id) == true
end

function Cancel.GetCancelCost(id)
    if not Cancel.CanCancel(id) then return end
    return AH.GetCancelCost and AH.GetCancelCost(id)
end

local function finishCancel(message)
    if cancelTimer then cancelTimer:Cancel(); cancelTimer = nil end
    Cancel.pending, Cancel.message = nil, message
    changed()
end

function Cancel.Cancel(id)
    if not Cancel.CanCancel(id) then return false end
    Cancel.pending, Cancel.message = id, nil
    cancelTimer = Timer.NewTimer(15, function()
        finishCancel(L["取消回执未确认，请核对我的拍卖"])
    end)
    -- CancelAuction requires the original click. The event can arrive inside this call.
    local ok = pcall(AH.CancelAuction, id)
    if not ok and Cancel.pending == id then
        finishCancel(L["取消拍卖失败"])
        return false
    end
    changed()
    return true
end

local function classify(task, results)
    -- Search returns the server's ascending book with separate owner rows.
    -- Aggregate by price and retain the prefix at each of our exact auction IDs.
    local counts, prices, beforeOwn = {}, {}, {}
    for _, result in ipairs(results) do
        local unit = price(result.unitPrice)
        if unit then
            if counts[unit] == nil then counts[unit] = 0; prices[#prices + 1] = unit end
            if result.auctionID then beforeOwn[result.auctionID] = counts[unit] end
            counts[unit] = counts[unit] + (not result.owned and (result.available or 0) or 0)
        end
    end
    table.sort(prices)
    table.sort(task.rows, function(a, b) return a.unitPrice < b.unitPrice end)
    local index, cheaper, allowed = 1, 0, threshold()
    for _, original in ipairs(task.rows) do
        local id, unit = original.auctionID, original.unitPrice
        local row = ids[id]
        if row and row.status == "active" and row.unitPrice == unit then
            while prices[index] and prices[index] < unit do
                cheaper = cheaper + counts[prices[index]]
                index = index + 1
            end
            local equal = counts[unit] or 0
            local ahead = beforeOwn[id]
            if ahead ~= nil or equal == 0 then
                ahead = cheaper + (ahead or 0)
                Cancel.ahead[id] = ahead
                Cancel.checks[id] = ahead > allowed and "undercut" or "clear"
            elseif cheaper > allowed then
                Cancel.checks[id] = "undercut"
            elseif cheaper + equal <= allowed then
                Cancel.checks[id] = "clear"
            end
        end
    end
end

local function step(scan)
    if Cancel.scan ~= scan then return end
    local task = scan.tasks[scan.done + 1]
    if not task then
        Cancel.scan = nil
        Cancel.message = scan.failed == 0 and L["压价检查完成"]
            or (L["压价检查完成，%d 类物品查询失败"]):format(scan.failed)
        changed()
        return
    end
    local finished = false
    local function advance(results)
        if finished or Cancel.scan ~= scan then return end
        finished, scan.request = true, nil
        if results and #results > 0 then classify(task, results)
        else scan.failed = scan.failed + 1 end
        scan.done = scan.done + 1
        changed()
        Timer.After(0, function() step(scan) end)
    end
    local ok, request = Market.Search(task.key, advance, function() advance() end)
    if not ok then advance()
    elseif not finished then scan.request = request end
end

function Cancel.StartScan()
    if Cancel.scan or Cancel.pending or Cancel.loading or not Cancel.loaded or not visible or not ns.open then return false end
    if Market.IsBusy() then
        Cancel.message = L["拍卖行忙碌，请稍后检查压价"]
        changed()
        return false
    end
    local tasks, byKey, checks = {}, {}, {}
    for _, row in ipairs(Cancel.rows) do
        if row.status == "active" then
            checks[row.auctionID] = "unknown"
            if row.unitPrice then
                local identity = Store.Key(row.itemKey)
                local task = byKey[identity]
                if not task then
                    task = {key = row.itemKey, rows = {}}
                    tasks[#tasks + 1], byKey[identity] = task, task
                end
                task.rows[#task.rows + 1] = row
            end
        end
    end
    Cancel.checks, Cancel.ahead = checks, {}
    if #tasks == 0 then
        Cancel.message = L["没有可检查压价的未售拍卖"]
        changed()
        return false
    end
    local scan = {tasks = tasks, done = 0, failed = 0, total = #tasks}
    Cancel.scan, Cancel.message = scan, nil
    changed()
    step(scan)
    return true
end

function Cancel.StopScan()
    local scan = Cancel.scan
    if not scan then return end
    Cancel.scan, Cancel.message = nil, L["压价检查已停止"]
    if scan.request then Market.CancelSearch(scan.request) end
    changed()
end

function Cancel.OnHide()
    visible = false
    Cancel.StopScan()
    finishQuery()
end

function Cancel.OnEvent(event, id)
    if event == "AUCTION_HOUSE_CLOSED" then
        Cancel.OnHide()
        if cancelTimer then cancelTimer:Cancel(); cancelTimer = nil end
        Cancel.pending, Cancel.loaded, Cancel.message = nil, false, nil
        Cancel.rows, Cancel.totals, Cancel.checks, Cancel.ahead = {}, {active = 0, sold = 0}, {}, {}
        ids, canceled = {}, {}
    elseif event == "AUCTION_CANCELED" and id and (visible or Cancel.loaded) then
        canceled[id] = true
        if ids[id] then rebuild() end
        if Cancel.pending == id then finishCancel(L["拍卖已取消"])
        elseif visible then changed() end
    elseif not visible then
        return
    elseif event == "OWNED_AUCTIONS_UPDATED" then
        rebuild()
        Cancel.loaded = not AH.HasFullOwnedAuctionResults or AH.HasFullOwnedAuctionResults()
        if Cancel.loaded then finishQuery() end
        changed()
    elseif event == "AUCTION_HOUSE_THROTTLED_SYSTEM_READY" then
        sendQuery()
    elseif event == "AUCTION_HOUSE_AUCTION_CREATED" or (event == "AUCTION_HOUSE_NEW_BID_RECEIVED" and ids[id]) then
        Cancel.Refresh()
    end
end
