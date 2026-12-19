-- EasyAuction market boundary for the 12.1 Auction House API.
-- This module deliberately keeps quote/purchase state explicit: a submit call
-- is never treated as a successful trade until Blizzard's receipt event arrives.
local addonName, addonTable = ... -- luacheck: ignore addonName
local C_AuctionHouse = C_AuctionHouse
local C_Timer = C_Timer
local C_Container = C_Container
local ItemLocation = ItemLocation
local NUM_BAG_SLOTS = NUM_BAG_SLOTS
local C_Item = C_Item
local Enum = Enum
local GetMoney = GetMoney
local GetMoneyString = GetMoneyString
local StaticPopupDialogs, StaticPopup_Show, StaticPopup_Hide = StaticPopupDialogs, StaticPopup_Show, StaticPopup_Hide
local GetTime = GetTime
local UnitName = UnitName -- luacheck: read globals UnitName
local UnitFullName, GetUnitName = UnitFullName, GetUnitName -- luacheck: read globals UnitFullName GetUnitName
local GetNormalizedRealmName, GetRealmName = GetNormalizedRealmName, GetRealmName -- luacheck: read globals GetNormalizedRealmName GetRealmName
local issecretvalue = issecretvalue -- luacheck: read globals issecretvalue
local debugprofilestop = debugprofilestop -- luacheck: read globals debugprofilestop
local next = next
local time = time
local type, pcall, tonumber, tostring, pairs, select = type, pcall, tonumber, tostring, pairs, select
local min, max, floor, ceil = math.min, math.max, math.floor, math.ceil
local concat, sort, remove = table.concat, table.sort, table.remove
local AUCTION_HOUSE_THROTTLED_SYSTEM_READY = "AUCTION_HOUSE_THROTTLED_SYSTEM_READY"
local AUCTION_HOUSE_CLOSED = "AUCTION_HOUSE_CLOSED"

addonTable = addonTable or {}
local ns = addonTable
local L = ns.L
local format = string.format
local Store = ns.Store or {}
local Emit = ns.Emit or function() end
local now = ns.Now or time
local AH = C_AuctionHouse or {}
local M = { results = {}, browse = {}, browseState = {}, buy = {}, scan = {}, relatedScan = {}, relatedScanTimes = {},
    relatedReferences = {}, open = false,
    quotes = {}, listRefresh = {}, clear = {} }
ns.Market = M
local observations, observationOrder = {}, {}
local itemDataRequests={}
local incoming={}
local advanceClear
local failScan
local activeTransaction
local LOW_PRICE_POPUP = "EASYAUCTION_CONFIRM_LOW_PRICE"
local purchaseTrace={}
local SCAN_BATCH_SIZE=500
local SCAN_ROW_LIMIT, SCAN_KEY_LIMIT, SCAN_LEVEL_LIMIT=750000,98304,300000
local SCAN_CAPACITY_MESSAGE="全量扫描数据超出缓存容量，已保留上一次扫描结果"
-- A full replicate can legitimately exceed two minutes. The watcher only
-- aborts after a long global ceiling or when both the batch and item-data
-- queues stop moving, so a slow but healthy scan is allowed to finish.
local SCAN_WATCH_INTERVAL=5
local SCAN_QUEUE_SECONDS=15
local SCAN_MAX_SECONDS=900
local SCAN_STALL_SECONDS=180

local function clearTable(target)
    if type(target) ~= "table" then return end
    for key in pairs(target) do target[key] = nil end
end

local function cancelTimer(owner)
    if owner and owner.timer and type(owner.timer.Cancel) == "function" then
        pcall(owner.timer.Cancel, owner.timer)
    end
    if owner then owner.timer = nil end
end

local function buyPending(buy)
    if type(buy) ~= "table" then return false end
    if buy == M.unresolved then return true end
    local state = buy.state
    return state == "quoting" or state == "ready" or state == "needs-click"
        or state == "awaiting_quote" or state == "submitting" or state == "submitted"
end

function M.IsShoppingListPurchaseActive(list, itemKey)
    local buy = M.unresolved or M.buy
    if not buyPending(buy) then return false end
    if buy.source and buy.source.list == list then return true end
    local single = buy.entries and buy.entries[1]
    local entry = single and single.restockEntry
    return entry ~= nil and list.items[itemKey or Store.Key(entry.itemKey)] == entry
end

local function pruneIncoming()
    for key, tracked in pairs(incoming) do
        if type(tracked) ~= "table" or ((tracked.quantity or 0) <= 0 and (tracked.early or 0) <= 0
            and not buyPending(tracked.inFlight)) then
            incoming[key] = nil
        end
    end
end

local function releaseSingleQuote()
    local buy=M.buy
    if buy.singleRequest and not M.unresolved and (buy.state=="quoting" or buy.state=="ready" or buy.state=="needs-click") then
        M.CancelBuy()
    end
end

local function normalizePostPrice(price)
    if type(price)~="number" or price<=0 then return price end
    -- Retail silently ignores posts with copper remainders. Match Blizzard's
    -- SanitizeAuctionHousePrice; normalize previews as well as API arguments.
    local step=AH.SupportsCopperValues and AH.SupportsCopperValues() and 1 or 100
    return max(step,ceil(price/step)*step)
end
M.NormalizePostPrice=normalizePostPrice

function M.EstimateSaleProceeds(total,cut)
    cut=cut or (ns.ProfessionSettings and ns.ProfessionSettings.Get("auctionCut")) or 0.05
    return floor(total-total*cut)
end

local function normalizeUndercutAmount(value)
    return max(1,floor(tonumber(value) or 1))
end
M.NormalizeUndercutAmount=normalizeUndercutAmount

local function salePrice(price)
    if type(price)~="number" or price<=0 then return price end
    local root=Store.GetDB and Store.GetDB()
    local settings=root and root.settings or {}
    if settings.undercut==true then
        local amount=normalizeUndercutAmount(settings.undercutAmount)
        price=max(1,price-amount)
    end
    return normalizePostPrice(price)
end
M.SalePrice=salePrice

local function batchBusy(excludeList, ignoreGearScan)
    local state=M.clear and M.clear.state
    return (not ignoreGearScan and ns.GearAssistant and ns.GearAssistant.scan and not ns.GearAssistant.scan.saved)
        or M.relatedScan.active or (not excludeList and M.listRefresh and M.listRefresh.state=="quoting") or state=="quoting" or state=="ready"
        or state=="running" or state=="needs-click"
end

function M.IsBusy(ignoreGearScan)
    local state=M.buy.state
    return M.scan.active or M.unresolved~=nil or M.postActive~=nil or (M.post and M.post.state=="warning")
        or M.buy.refreshPending or batchBusy(nil, ignoreGearScan) or (state and state~="complete" and state~="failed" and state~="cancelled") or false
end

local function clearSearchRequest(owner)
    if M.pending == owner.request then M.pending = nil end
    owner.request = nil
end

function M.CancelSearch(owner)
    if not owner or M.search~=owner or owner.done then return false end
    cancelTimer(owner); clearSearchRequest(owner); owner.done=true; M.search=nil
    if owner.purchaseRefresh then
        owner.purchaseRefresh.refreshPending=nil
    end
    return true
end

function M.CancelBrowse(owner)
    if not owner or M.browseState~=owner or owner.done then return false end
    cancelTimer(owner)
    if owner.pageRequest and M.pending==owner.pageRequest then M.pending=nil end
    owner.pending,owner.active,owner.pageRequest=nil,nil,nil
    owner.onComplete,owner.onError,owner.done=nil,nil,true
    return true
end

local function cancelListRefresh()
    if M.listRefresh.state~="quoting" then return end
    M.listRefresh.state="cancelled"
    if M.search and M.search.timer then M.search.timer:Cancel() end
    if M.search then M.search.done=true end
    M.search,M.pending=nil,nil
end

local function safeCall(fn, ...)
    if type(fn) ~= "function" then return false end
    return pcall(fn, ...)
end

local function safeNumber(value)
    if type(value) == "number" then return value end
    local ok, converted = pcall(tonumber, value)
    if ok then return converted end
    return nil
end

local function keyString(itemKey)
    if type(Store.Key) == "function" then
        local ok, result = pcall(Store.Key, itemKey)
        if ok and result ~= nil then return result end
    end
    if type(itemKey) == "table" then
        return concat({ itemKey.itemID or 0, itemKey.itemLevel or 0, itemKey.itemSuffix or 0, itemKey.battlePetSpeciesID or 0 }, ":")
    end
    return tostring(itemKey)
end

local function emit(name, data)
    pcall(Emit, name, data)
end

local function resetBuy()
    if M.buy.timer and type(M.buy.timer.Cancel) == "function" then pcall(M.buy.timer.Cancel, M.buy.timer) end
    M.buy.timer = nil
    if M.buy.state == "awaiting_quote" or M.buy.state == "submitting" then
        M.buy.state=nil
        safeCall(AH.CancelCommoditiesPurchase)
    end
end

local function itemInfo(itemKey)
    local ok, info = safeCall(AH.GetItemKeyInfo, itemKey)
    if ok then return info end
    return nil
end

local function canonicalKey(itemKey,commodity)
    if not itemKey or not commodity then return itemKey end
    return {itemID=itemKey.itemID,itemLevel=0,itemSuffix=0,battlePetSpeciesID=0}
end

local function knownKey(itemKey)
    local info=itemInfo(itemKey)
    return canonicalKey(itemKey,info and info.isCommodity)
end
M.CanonicalItemKey = knownKey

function M.ShoppingListKey(itemKey)
    -- Imported IDs omit the auction key's default level. Resolve that key
    -- through the client while preserving explicitly selected variants.
    if (itemKey.itemLevel or 0)==0 and (itemKey.itemSuffix or 0)==0 and (itemKey.battlePetSpeciesID or 0)==0 then
        local ok, resolved = safeCall(AH.MakeItemKey,itemKey.itemID)
        if ok and type(resolved)=="table" and resolved.itemID==itemKey.itemID then itemKey=resolved end
    end
    return knownKey(itemKey)
end

local function cacheQuote(itemKey,rows,commodity)
    local minimum,available,saleMinimum
    available=0
    for index=1,#rows do
        local row=rows[index]
        local price=row.unitPrice
        if type(price)=="number" and price>0 then
            saleMinimum=saleMinimum and min(saleMinimum,price) or price
            if (row.available or 0)>0 then
                if not minimum or price<minimum then minimum,available=price,row.available
                elseif price==minimum then available=available+row.available end
            end
        end
    end
    local value={unitPrice=minimum,salePrice=saleMinimum and salePrice(saleMinimum) or nil,
        available=available,timestamp=now(),isCommodity=commodity,rows=rows}
    M.quotes[keyString(canonicalKey(itemKey,commodity))]=value
    return value
end

local function normalizeResult(result, itemKey, commodity)
    if type(result) ~= "table" then return nil end
    local row = {
        itemKey = canonicalKey(result.itemKey or itemKey,commodity),
        unitPrice = result.unitPrice,
        totalPrice = result.totalPrice,
        quantity = result.quantity,
        auctionID = result.auctionID,
        itemLink = result.itemLink,
        bidAmount = result.bidAmount,
        owned = result.containsOwnerItem == true or result.containsAccountItem == true,
        buyoutAmount = result.buyoutAmount,
        isCommodity = commodity,
    }
    if commodity then
        local unit, quantity = safeNumber(row.unitPrice), safeNumber(row.quantity)
        if unit and quantity then row.totalPrice = unit * quantity end
        row.available=max(0,(row.quantity or 0)-(result.numOwnerItems or 0))
    else
        -- 与原生出售界面一致，直接使用返回的一口价。全量扫描的接口另行处理。
        row.totalPrice = row.buyoutAmount
        row.unitPrice = row.buyoutAmount
        local quantity=row.quantity or 0
        local owners=result.totalNumberOfOwners or 0
        if quantity>1 and owners<=1 then
            local ok, stack=safeCall(C_Item and C_Item.GetItemMaxStackSizeByID,row.itemKey.itemID)
            row.grouped=ok and type(stack)=="number" and stack>0 and quantity>stack
        else
            row.grouped=quantity>1 and owners>1
        end
        row.purchaseQuantity=row.grouped and 1 or quantity
        row.available=row.owned and 0 or quantity
        if row.owned and row.grouped then
            -- A mixed native row can be bought. The API exposes seller count,
            -- so count only one guaranteed copy per other seller.
            local ownSellers=(result.containsOwnerItem and 1 or 0)+(result.containsAccountItem and 1 or 0)
            row.available=min(quantity,max(0,owners-ownSellers))
            row.owned=row.available==0
        end
    end
    return row
end

local function storeSnapshot(itemKey, rows, source)
    if #rows>0 then itemKey=canonicalKey(itemKey,rows[1].isCommodity) end
    -- An actual item book supersedes any planning-only browse estimate.
    M.relatedReferences[keyString(itemKey)]=nil
    if ns.Prices and ns.Prices.ObserveBook then
        local info=itemInfo(itemKey)
        local timestamp=now()
        local ok=ns.Prices.ObserveBook(itemKey,info and info.itemName,rows,timestamp,source)
        if ok then
            local key=keyString(itemKey)
            if not observations[key] then observationOrder[#observationOrder+1]=key end
            observations[key]=timestamp
            if #observationOrder>256 then observations[table.remove(observationOrder,1)]=nil end
        end
        return
    end
    if #rows == 0 or type(Store.Observe) ~= "function" then return end
    local minimum, totalQuantity, name = nil, 0, nil
    for index = 1, #rows do
        local row = rows[index]
        local unit = safeNumber(row.unitPrice)
        local quantity = safeNumber(row.quantity) or 0
        if unit and (not minimum or unit < minimum) then minimum = unit end
        totalQuantity = totalQuantity + quantity
        if not name then
            local info = itemInfo(itemKey)
            name = info and info.itemName
        end
    end
    if minimum then
        local timestamp=now()
        pcall(Store.Observe, itemKey, name, minimum, totalQuantity, timestamp, source)
        observations[keyString(itemKey)]=timestamp
    end
end

local function queryReady()
    local ok, ready = safeCall(AH.IsThrottledMessageSystemReady)
    return not ok or ready == true
end

local function timeout(object, seconds, fn)
    if object.timer then object.timer:Cancel() end
    object.timer = C_Timer.NewTimer(seconds, fn)
end

local function query(fn)
    M.pending = fn
    if queryReady() then M.pending = nil; fn() end
end

-- Bounded, session-only diagnostics. Keep scalar snapshots, never live rows or
-- callbacks, so a failed request can still be inspected after another search.
local function tracePurchase(event, first, second)
    local buy=M.buy
    if not buy.entry then return end
    local line=format("EA buy t=%s event=%s state=%s item=%s qty=%s commodity=%s auction=%s expected=%s actual=%s owned=%s a=%s b=%s",
        tostring(GetTime and GetTime() or now()),event,tostring(buy.state),tostring(buy.itemID),
        tostring(buy.quantity),tostring(buy.entry.isCommodity),tostring(buy.auctionID),
        tostring(buy.expectedTotal),tostring(buy.actualTotal),tostring(M.unresolved==buy),tostring(first),tostring(second))
    if #purchaseTrace>=24 then remove(purchaseTrace,1) end
    purchaseTrace[#purchaseTrace+1]=line
end

function M.PurchaseDiagnostics()
    return concat(purchaseTrace,"\n")
end

local function failBuy(reason)
    pcall(tracePurchase,"fail",reason)
    resetBuy()
    M.buy.state, M.buy.message = M.unresolved and "uncertain" or "failed", reason
    if M.unresolved then M.buy.cancelRequested=true end
    pruneIncoming()
    emit("market:buy", M.buy)
    return false,reason
end

-- UNKNOWN() has no API name. Attribute it only during our synchronous call,
-- never to a transaction merely waiting for its receipt.
local function transactionCall(kind, fn, ...)
    if kind=="buy" then
        local event=fn==AH.StartCommoditiesPurchase and "StartCommoditiesPurchase"
            or (fn==AH.ConfirmCommoditiesPurchase and "ConfirmCommoditiesPurchase" or "PlaceBid")
        pcall(tracePurchase,event,...)
    end
    activeTransaction=kind
    local ok,result=safeCall(fn,...)
    activeTransaction=nil
    if kind=="buy" then pcall(tracePurchase,"return",ok,result) end
    return ok,result
end

local function calculatePostDeposit(item,itemID,commodity,duration,quantity)
    local ok,deposit
    if commodity then ok,deposit=safeCall(AH.CalculateCommodityDeposit,itemID,duration,quantity)
    else ok,deposit=safeCall(AH.CalculateItemDeposit,item,duration,quantity) end
    if ok and type(deposit)=="number" and deposit>=0 and deposit<math.huge then return deposit end
end

local function postPreflight(post)
    if not queryReady() then return false,L["拍卖行繁忙，请稍后继续上架"] end
    local deposit=calculatePostDeposit(post.item,post.itemKey.itemID,post.commodity,post.duration,post.quantity)
    if not deposit then return false,L["无法计算保管费，请重新选择物品"] end
    if GetMoney()<deposit then return false,L["金币不足以支付保管费"] end
    return true
end

local function postQuantityAvailable(location,current,quantity,grouped,expectedLink)
    if not grouped then return current.stackCount>=quantity end
    if expectedLink and current.hyperlink~=expectedLink then return false end
    -- The native sell screen uses this count for both commodity and item posts.
    local ok,count=safeCall(AH.GetAvailablePostCount,location)
    return ok and type(count)=="number" and count>=quantity
end

local function submitPost(post, clientConfirm)
    post.state="submitted"
    M.postActive=post
    local ok,needs
    if post.commodity then
        local fn=AH.PostCommodity
        if clientConfirm then fn=AH.ConfirmPostCommodity end
        ok,needs=transactionCall("post",fn,post.item,post.duration,post.quantity,post.unitPrice)
    else
        local fn=AH.PostItem
        if clientConfirm then fn=AH.ConfirmPostItem end
        ok,needs=transactionCall("post",fn,post.item,post.duration,post.quantity,nil,post.unitPrice)
    end
    if M.postActive==post and post.state=="submitted" then
        if not ok then post.state="uncertain"
        elseif needs and not clientConfirm then post.state="warning"; M.postActive=nil end
    end
    if M.postActive==post and post.state=="submitted" then timeout(post,30,function()
        if M.postActive==post and post.state=="submitted" then
            post.state="uncertain"; emit("market:post",post)
            if post.clear==M.clear then
                M.clear.state,M.clear.message="failed",L["上架回执超时，已停止后续；请先核对拍卖"]
                emit("market:clear",M.clear)
            end
        end
    end) end
    emit("market:post",post)
    return ok and post.state~="failed",post.message
end

local function lowPricePending(post)
    return post and M.post==post and post.state=="warning" and post.lowPrice
end

local function cancelLowPricePost(post, hide)
    if not lowPricePending(post) then return end
    post.state,post.lowPrice="cancelled",nil
    if hide and StaticPopup_Hide then StaticPopup_Hide(LOW_PRICE_POPUP) end
    emit("market:post",post)
end

local function rejectPost(post,message)
    if not post or M.postActive~=post then return end
    cancelTimer(post)
    post.state,post.message="failed",message
    M.postActive=nil
    if post.clear==M.clear then
        M.clear.state,M.clear.message="failed",message
        emit("market:clear",M.clear)
    end
    emit("market:post",post)
end

local function failBrowse(browse, reason)
    if M.browseState~=browse or browse.done then return end
    local callback=browse.onError
    M.CancelBrowse(browse)
    emit("market:error",reason)
    if callback then pcall(callback,reason) end
end

local function sendBrowse()
    local browse = M.browseState
    local pending = browse.pending
    if not pending then return end
    if not queryReady() then return end
    browse.pending = nil
    browse.active = pending.text
    browse.done=false
    -- Rarity filters are inclusion flags. Omitting them can exclude all items.
    local quality = Enum.AuctionHouseFilter
    local ok = safeCall(AH.SendBrowseQuery, {
        searchString = pending.text,
        sorts = pending.sorts or { { sortOrder = 0, reverseSort = false } },
        minLevel = pending.minLevel or 0,
        maxLevel = pending.maxLevel or 0,
        filters = pending.filters or { quality.PoorQuality, quality.CommonQuality, quality.UncommonQuality,
            quality.RareQuality, quality.EpicQuality, quality.LegendaryQuality, quality.ArtifactQuality },
        itemClassFilters = pending.itemClassFilters,
    })
    if not ok then failBrowse(browse,L["浏览请求失败"]); return end
    if not browse.summary then emit("market:browse", { text = pending.text }) end
end

local function startBrowse(text, options, summary)
    if not M.open or type(text) ~= "string" then return false end
    if batchBusy(true) or M.postActive or M.buy.refreshPending then return false end
    releaseSingleQuote()
    if M.buy.state and M.buy.state ~= "complete" and M.buy.state ~= "failed" and M.buy.state ~= "cancelled" then return false end
    M.Cancel()
    local browse={done=false,summary=summary}
    M.browseState=browse
    if summary then
        M.scan,summary.browse=summary,browse
    else
        M.browse={}
    end
    local pending = { text = text }
    if type(options) == "table" then
        browse.onComplete=type(options.onComplete)=="function" and options.onComplete or nil
        browse.onError=type(options.onError)=="function" and options.onError or nil
        -- 与官方浏览查询同形的可选筛选：等级范围、稀有度/标记组、分类树。
        local minLevel = floor(tonumber(options.minLevel) or 0)
        local maxLevel = floor(tonumber(options.maxLevel) or 0)
        if minLevel > 0 then pending.minLevel = min(minLevel, 1000) end
        if maxLevel > 0 then pending.maxLevel = min(max(maxLevel, minLevel), 1000) end
        if type(options.filters) == "table" then
            local seen, filters = {}, {}
            for index = 1, #options.filters do
                local value = floor(tonumber(options.filters[index]) or 0)
                if value >= 1 and value <= 13 and not seen[value] then seen[value] = true end
            end
            for value = 1, 13 do if seen[value] then filters[#filters + 1] = value end end
            if #filters > 0 then pending.filters = filters end
        end
        if type(options.itemClassFilters) == "table" then
            local classFilters = {}
            for index = 1, #options.itemClassFilters do
                local entry = options.itemClassFilters[index]
                local classID = type(entry) == "table" and floor(tonumber(entry.classID) or -1) or -1
                if classID >= 0 and classID <= 20 then
                    local subClassID = type(entry) == "table" and tonumber(entry.subClassID) or nil
                    classFilters[#classFilters + 1] = { classID = classID,
                        subClassID = subClassID and subClassID >= 0 and floor(subClassID) or nil }
                end
            end
            if #classFilters > 0 then pending.itemClassFilters = classFilters end
        end
    end
    browse.pending = pending
    timeout(browse, 45, function()
        failBrowse(browse,L["浏览超时，请重试"])
    end)
    sendBrowse()
    return true,browse
end

function M.Browse(text, options)
    return startBrowse(text,options)
end

local function searchCount(itemKey, commodity)
    local countName = commodity and "GetNumCommoditySearchResults" or "GetNumItemSearchResults"
    local ok, count = safeCall(AH[countName], commodity and itemKey.itemID or itemKey)
    return ok and type(count) == "number" and count or nil
end

local function collectSearch(itemKey, commodity, previousCount, count)
    count = count or searchCount(itemKey, commodity)
    if not count then return {} end
    local infoName = commodity and "GetCommoditySearchResultInfo" or "GetItemSearchResultInfo"
    local found = {}
    local appended = previousCount ~= nil and previousCount <= count
    for index = appended and previousCount + 1 or 1, count do
        local resultOK, result = safeCall(AH[infoName], commodity and itemKey.itemID or itemKey, index)
        if resultOK then
            local normalized = normalizeResult(result, itemKey, commodity)
            if normalized then found[#found + 1] = normalized end
        end
    end
    return found, count, appended
end

local function isFull(itemKey, commodity)
    local name = commodity and "HasFullCommoditySearchResults" or "HasFullItemSearchResults"
    local ok, full = safeCall(AH[name], commodity and itemKey.itemID or itemKey)
    return ok and full == true
end

local function failSearch(pending, reason, quoteReason)
    if M.search ~= pending or pending.done then return end
    pending.done = true
    clearSearchRequest(pending)
    cancelTimer(pending)
    emit("market:search_failed", {itemKey=pending.itemKey,reason=reason})
    emit("market:error", reason)
    if quoteReason and M.buy.state == "quoting" then failBuy(quoteReason) end
    if pending.onError then pcall(pending.onError, reason) end
end

local function completeSearch(pending, commodity)
    if M.search ~= pending or pending.done then return end
    local itemKey = pending.itemKey
    local found, count = collectSearch(itemKey, commodity)
    if count == nil then failSearch(pending, L["搜索请求失败"], L["清单报价失败"]); return end
    M.results = found
    pending.done = true
    clearSearchRequest(pending)
    cancelTimer(pending)
    storeSnapshot(itemKey, found, "search")
    cacheQuote(itemKey,found,commodity)
    if type(pending.callback) == "function" then pcall(pending.callback, found, commodity) end
    emit("market:search", { itemKey = itemKey, rows = found, isCommodity = commodity })
end

local function requestMore(pending, commodity)
    if M.search ~= pending or pending.done then return end
    clearSearchRequest(pending)
    local itemKey = pending.itemKey
    if isFull(itemKey, commodity) then completeSearch(pending, commodity); return end
    pending.pageCount = searchCount(itemKey, commodity) or 0
    local name = commodity and "RequestMoreCommoditySearchResults" or "RequestMoreItemSearchResults"
    local scan=pending.relatedOwner
    if scan and scan==M.relatedScan and scan.active and type(AH[name])=="function" then
        scan.requests,scan.pages=scan.requests+1,scan.pages+1
        emit("market:related",scan)
    end
    local ok, full = safeCall(AH[name], commodity and itemKey.itemID or itemKey)
    if not ok then
        failSearch(pending, L["搜索请求失败"], L["清单报价失败"])
    elseif full == true then
        -- The client can finish from its local result book and return true
        -- without sending a further results event.
        completeSearch(pending, commodity)
    end
end

local function finishSearch(itemKey, commodity, appended)
    local pending = M.search
    if not pending or pending.done or pending.itemKey ~= itemKey then return end
    if isFull(itemKey, commodity) then completeSearch(pending, commodity); return end
    local count = searchCount(itemKey, commodity)
    if pending.onProgress and count then
        local rows, _, append = collectSearch(itemKey, commodity, appended and pending.progressCount or nil, count)
        pending.progressCount = count
        pcall(pending.onProgress, rows, commodity, append)
        if M.search ~= pending or pending.done then return end
    end
    -- UPDATED and ADDED can both announce the same page. Advance only once
    -- per result depth and do not replace an already throttled page request.
    if pending.request or (pending.pageCount and (not count or count <= pending.pageCount)) then return end
    pending.request = function() requestMore(pending, commodity) end
    query(pending.request)
end

local function search(itemKey, callback, onError, purchaseRefresh, relatedOwner, onProgress)
    if not M.open or type(itemKey) ~= "table" or not itemKey.itemID then return false end
    if M.buy.state=="awaiting_quote" or M.buy.state=="submitting" or M.buy.state=="submitted" then return false end
    if M.scan.active then return false end
    if M.search and M.search.timer then M.search.timer:Cancel() end
    M.CancelBrowse(M.browseState)
    if M.browseState.timer then M.browseState.timer:Cancel() end
    M.browseState.pending,M.browseState.active,M.pending=nil,nil,nil
    M.browseState.done=true
    M.results={}
    local info = itemInfo(itemKey)
    local commodity = info and info.isCommodity
    itemKey=canonicalKey(itemKey,commodity)
    M.search = { itemKey = itemKey, callback = callback, onError=onError, onProgress=onProgress, commodity = commodity,
        done = false, purchaseRefresh=purchaseRefresh, relatedOwner=relatedOwner }
    local pending = M.search
    emit("market:search_started",{itemKey=itemKey})
    timeout(pending, 45, function()
        pending.timedOut = true
        failSearch(pending, L["搜索超时，请重试"], L["清单报价超时"])
    end)
    pending.request = function()
        if M.search ~= pending or pending.done then return end
        clearSearchRequest(pending)
        local order=commodity==false and Enum.AuctionHouseSortOrder.Buyout or Enum.AuctionHouseSortOrder.Price
        pending.sent=true
        if relatedOwner and relatedOwner==M.relatedScan and relatedOwner.active and type(AH.SendSearchQuery)=="function" then
            relatedOwner.requests,relatedOwner.exactQueries=relatedOwner.requests+1,relatedOwner.exactQueries+1
            emit("market:related",relatedOwner)
            -- Throttle waiting does not spend the actual response deadline.
            timeout(pending,12,function()
                if relatedOwner==M.relatedScan and relatedOwner.active and M.search==pending and not pending.done then
                    M.CancelSearch(pending)
                    if onError then onError("search_timeout") end
                end
            end)
        end
        if not safeCall(AH.SendSearchQuery, itemKey, { { sortOrder = order, reverseSort = false } }, true) then
            failSearch(pending, L["搜索请求失败"], L["清单报价失败"])
        end
    end
    query(pending.request)
    return true, pending
end

function M.Search(itemKey, callback, onError, onProgress)
    if batchBusy(true) or M.postActive or M.buy.refreshPending then return false end
    if not M.open or type(itemKey)~="table" or not itemKey.itemID then return false end
    releaseSingleQuote()
    local state=M.buy.state
    if M.unresolved or state=="quoting" or state=="ready" or state=="needs-click" then return false end
    cancelListRefresh()
    return search(itemKey,callback,onError,nil,nil,onProgress)
end

-- Normal related scans use compact browse references for planning. Only owner
-- known ownership/conflicting books need exact queries; purchases still query their
-- own item book. A browse total is never a quantity offered at its minimum.
local Related = {}
function Related.owns(scan) return M.relatedScan==scan and scan.active and M.open end
function Related.progress(scan) emit("market:related",scan) end
function Related.diagnose(scan,reason)
    scan.diagnostics[reason]=(scan.diagnostics[reason] or 0)+1
end
function Related.count(scan,kind)
    scan.requests,scan[kind]=scan.requests+1,scan[kind]+1
    Related.progress(scan)
end
function Related.conflict(itemKey)
    local quote=M.quotes[keyString(itemKey)]
    if quote and not quote.unitPrice then
        for _,row in ipairs(quote.rows or {}) do
            if row.owned==true or (row.isCommodity and (row.quantity or 0)>0 and row.available==0) then return true end
        end
    end
    local item=ns.Prices and ns.Prices.Get and ns.Prices.Get(itemKey)
    return item and item.ownershipKnown and not item.rivalMin and (item.ownMin or 0)>0
end
function Related.reference(scan,id,row)
    local key=keyString(scan.keys[id])
    M.relatedReferences[key]={itemKey=scan.keys[id],timestamp=now(),source="related-browse",
        state=row and "reference" or "empty",unitPrice=row and ceil(row.minPrice) or nil,
        totalQuantity=row and row.totalQuantity or 0,ownershipUnknown=row and row.containsOwnerItem==nil or nil}
    -- Invalidate an older actionable quote, without inventing a replacement book.
    M.quotes[key]=nil
end
function Related.referenceIssue(row,itemKey)
    if row.containsOwnerItem==true then return "owner_present" end
    if Related.conflict(itemKey) then return "self_only_conflict" end
    local price,quantity=row.minPrice,row.totalQuantity
    if type(price)~="number" then return "price_type" end
    if not (price>0) then return "price_nonpositive" end
    if price>=9007199254740991 then return "price_range" end
    if type(quantity)~="number" then return "quantity_type" end
    if not (quantity>0) then return "quantity_nonpositive" end
    if quantity>=9007199254740991 then return "quantity_range" end
end
function Related.preferRow(current,candidate)
    local function valid(row)
        return row and type(row.minPrice)=="number" and row.minPrice>0
            and type(row.totalQuantity)=="number" and row.totalQuantity>0
    end
    if not current then return candidate end
    if valid(candidate) and (not valid(current) or candidate.minPrice<current.minPrice) then return candidate end
    return current
end
function Related.invalidReference(scan,id,row,reason)
    local diagnostic={itemID=id,reason=reason,priceType=type(row.minPrice),quantityType=type(row.totalQuantity),
        price=tostring(row.minPrice),quantity=tostring(row.totalQuantity),owner=tostring(row.containsOwnerItem)}
    scan.firstInvalidReference=scan.firstInvalidReference or diagnostic
    scan.lastInvalidReference=diagnostic
end
function Related.finish(scan,state)
    if not scan.active then return end
    cancelTimer(scan)
    if M.pending==scan.request then M.pending=nil end
    if scan.search and M.search==scan.search then M.CancelSearch(scan.search) end
    if state=="cancelled" and scan.current and scan.keys[scan.current] then
        scan.abandonedKey=keyString(scan.keys[scan.current]); scan.abandonedUntil=now()+45
    end
    scan.active,scan.state,scan.current=false,state,nil
    scan.elapsed=max(0,now()-scan.startedAt)
    if state=="complete" then
        scan.completedAt=now(); M.relatedScanTimes[scan.mode]=scan.completedAt
    end
    emit("market:related_complete",scan)
end
function M.CancelRelatedScan()
    if not M.relatedScan.active then return false end
    Related.finish(M.relatedScan,"cancelled"); return true
end
function Related.defer(scan,fn)
    cancelTimer(scan)
    scan.timer=C_Timer.NewTimer(0,function() if Related.owns(scan) then fn(scan) end end)
end
function Related.waitForThrottle(scan,survey)
    timeout(scan,45,function()
        if Related.owns(scan) and scan.survey==survey then
            Related.diagnose(scan,"throttle_timeout")
            scan.skipped=scan.skipped+scan.total-scan.index
            Related.finish(scan,"partial")
        end
    end)
end
function Related.waitForResponse(scan,survey)
    timeout(scan,8,function()
        if Related.owns(scan) and scan.survey==survey then Related.fallback(scan,"batch_timeout") end
    end)
end
function Related.stock(scan,id)
    local key=scan.keys[id]
    local restock=key and M.Restock({itemKey=key,quantity=0}) or {}
    return (restock.owned or 0)+(restock.pending or 0)+scan.runtime.BankCount(id)>0
end
function Related.nextPhase(scan)
    if scan.phase=="materials" then
        Related.finish(scan,scan.skipped>0 and "partial" or "complete"); return
    end
    local ids,seen={},{}
    for _,entry in ipairs(scan.catalog) do
        if scan.available[entry.id] or Related.stock(scan,entry.id) then
            for _,choice in ipairs(entry.choices) do
                if not seen[choice.itemID] and not scan.done[choice.itemID] then
                    seen[choice.itemID]=true; ids[#ids+1]=choice.itemID
                end
            end
        end
    end
    scan.phase,scan.ids="materials",ids
    scan.total=scan.total+#ids
    Related.prepare(scan,false)
end
function Related.doneItem(scan,id,failed)
    if scan.done[id] then return end
    scan.done[id]=true; scan.index=scan.index+1
    if failed then scan.skipped=scan.skipped+1; scan.failures[id]=failed end
    Related.progress(scan)
end
function Related.searchNext(scan)
    if not Related.owns(scan) then return end
    local id=remove(scan.exact,1)
    if not id then Related.nextPhase(scan); return end
    scan.state,scan.current="searching",id
    local function failed(reason)
        if not Related.owns(scan) or scan.current~=id then return end
        Related.doneItem(scan,id,reason); Related.defer(scan,Related.searchNext)
    end
    if not search(scan.keys[id],function(rows)
        if not Related.owns(scan) or scan.current~=id then return end
        for _,row in ipairs(rows) do
            if (row.available or 0)>0 and (row.unitPrice or 0)>0 then scan.available[id]=true; break end
        end
        Related.doneItem(scan,id); Related.defer(scan,Related.searchNext)
    end,failed,nil,scan) then failed("search_rejected") end
    scan.search=M.search
    Related.progress(scan)
end
function Related.fallback(scan,reason)
    if not Related.owns(scan) then return end
    scan.fallbackReason=reason or scan.fallbackReason or "no_batch_api"
    Related.diagnose(scan,scan.fallbackReason)
    cancelTimer(scan)
    if M.pending==scan.request then M.pending=nil end
    scan.survey=nil; scan.useSurvey=false; scan.exact={}
    for _,id in ipairs(scan.ids) do if scan.keys[id] and not scan.done[id] then scan.exact[#scan.exact+1]=id end end
    Related.defer(scan,Related.searchNext)
end
function Related.surveyNext(scan)
    if not Related.owns(scan) then return end
    local keys,wanted,wantedIDs,commodities={},{},{},{}
    while scan.position<=#scan.ids and #keys<50 do
        local id=scan.ids[scan.position]; scan.position=scan.position+1
        if scan.keys[id] and not scan.done[id] then
            keys[#keys+1]=scan.keys[id]; wanted[keyString(scan.keys[id])]=id; wantedIDs[id]=true
            local info=itemInfo(scan.keys[id]); commodities[id]=info and info.isCommodity==true or false
        end
    end
    if #keys==0 then Related.defer(scan,Related.searchNext); return end
    scan.state,scan.survey="survey",{wanted=wanted,wantedIDs=wantedIDs,commodities=commodities,found={},mismatched={}}
    local survey=scan.survey
    Related.waitForThrottle(scan,survey)
    scan.request=function()
        if not Related.owns(scan) or scan.survey~=survey then return end
        survey.sent=true
        Related.waitForResponse(scan,survey)
        if type(AH.SearchForItemKeys)=="function" then Related.count(scan,"batches") end
        if not safeCall(AH.SearchForItemKeys,keys,{{sortOrder=Enum.AuctionHouseSortOrder.Price,reverseSort=false}}) then
            Related.fallback(scan,"batch_error")
        end
    end
    query(scan.request); Related.progress(scan)
end
function Related.readSurvey(scan,rebuild)
    local survey=scan.survey
    if not survey or not survey.sent then return end
    local ok,rows=safeCall(AH.GetBrowseResults)
    if not ok or type(rows)~="table" then Related.fallback(scan,"browse_unreadable"); return end
    if rebuild then survey.found={}; survey.mismatched={} end
    for _,row in ipairs(rows) do
        local id=row.itemKey and survey.wanted[keyString(row.itemKey)]
        local itemID=row.itemKey and row.itemKey.itemID
        if itemID and survey.wantedIDs[itemID] and survey.commodities[itemID] then id=itemID end
        if id then
            -- Forever can return a real commodity row at its display level and
            -- a zero-level 0/0 placeholder. Commodity identity is item ID only;
            -- a placeholder must not replace the valid row in either order.
            survey.found[id]=Related.preferRow(survey.found[id],row)
        elseif row.itemKey and survey.wantedIDs[row.itemKey.itemID] then
            -- A variant/level mismatch belongs to one ID, not the whole batch.
            -- Preserve exact identities: inspect that ID instead of borrowing its price.
            survey.mismatched[row.itemKey.itemID]=true
        else
            -- A native browse replaced our batch. Never erase its missing IDs.
            Related.fallback(scan,"unrelated_browse"); return
        end
    end
    local fullOK,full=safeCall(AH.HasFullBrowseResults)
    if not fullOK then Related.fallback(scan,"coverage_unknown"); return end
    if not full then
        Related.waitForThrottle(scan,survey)
        scan.request=function()
            if Related.owns(scan) and scan.survey==survey then
                Related.waitForResponse(scan,survey)
                if type(AH.RequestMoreBrowseResults)=="function" then Related.count(scan,"pages") end
                if not safeCall(AH.RequestMoreBrowseResults) then Related.fallback(scan,"browse_page_error") end
            end
        end
        query(scan.request); return
    end
    -- Some clients publish a "full" browse before its price/quantity fields
    -- settle. Re-read locally a bounded number of times before requesting books.
    local unsettled=false
    for _,id in pairs(survey.wanted) do
        local row=survey.found[id]
        if row then
            local reason=Related.referenceIssue(row,scan.keys[id])
            if reason and reason~="owner_present" and reason~="self_only_conflict" then
                Related.invalidReference(scan,id,row,reason); unsettled=true
            end
        end
    end
    if unsettled and (survey.validationRetries or 0)<3 then
        survey.validationRetries=(survey.validationRetries or 0)+1
        Related.diagnose(scan,"local_reference_retry")
        scan.state="settling"
        timeout(scan,0.25,function()
            if Related.owns(scan) and scan.survey==survey then Related.readSurvey(scan,true) end
        end)
        Related.progress(scan); return
    end
    cancelTimer(scan)
    for _,id in pairs(survey.wanted) do
        local row=survey.found[id]
        if survey.mismatched[id] and not row then
            Related.diagnose(scan,"identity_mismatch"); scan.exact[#scan.exact+1]=id
        elseif row then
            local reason=Related.referenceIssue(row,scan.keys[id])
            if (survey.commodities[id] or not survey.mismatched[id]) and (survey.validationRetries or 0)>=3
                and row.minPrice==0 and row.totalQuantity==0 and row.containsOwnerItem~=true then
                -- A stable exact 0/0 row means no supply only when no other
                -- noncommodity variant conflicts. Commodity rows are merged by ID.
                Related.reference(scan,id)
                Related.diagnose(scan,survey.commodities[id] and "empty_commodity_reference" or "empty_item_reference")
                Related.doneItem(scan,id)
            elseif not reason then
                if row.containsOwnerItem==nil then Related.diagnose(scan,"ownership_unknown_reference") end
                Related.reference(scan,id,row); scan.available[id]=true; Related.doneItem(scan,id)
            else
                Related.diagnose(scan,reason)
                scan.exact[#scan.exact+1]=id
            end
        else
            Related.reference(scan,id)
            Related.doneItem(scan,id)
        end
    end
    scan.survey=nil
    Related.defer(scan,Related.surveyNext)
end
function Related.prepare(scan,retry)
    if not Related.owns(scan) then return end
    scan.state="metadata"
    local missing=false
    for _,id in ipairs(scan.ids) do
        if not scan.keys[id] then scan.keys[id]=scan.runtime.Identity(id) end
        if not scan.keys[id] then
            if retry then Related.doneItem(scan,id,"identity") else missing=true end
        end
    end
    Related.progress(scan)
    if missing then
        timeout(scan,3,function() if Related.owns(scan) then Related.prepare(scan,true) end end)
        return
    end
    scan.exact,scan.position={},1
    if scan.useSurvey then Related.surveyNext(scan) else Related.fallback(scan) end
end
function M.ScanRelated(mode)
    local favor=ns.MerchantFavor
    if not M.open or M.IsBusy() or not favor or not favor.Runtime
        or (mode~="favor" and mode~="rep" and mode~="tickets") then return false end
    if mode=="tickets" and (ns.clientVersion~="1.60.1" or not ns.Darkmoon) then return false end
    M.Cancel()
    local catalog=mode=="rep" and favor.Catalog.writs or favor.Catalog.crates
    local ids={}; for _,entry in ipairs(catalog) do ids[#ids+1]=entry.id end
    if mode=="tickets" then ids=ns.Darkmoon.ItemIDs(); catalog={} end
    local scan={active=true,state="metadata",phase="crates",mode=mode,index=0,total=#ids,skipped=0,
        requests=0,batches=0,exactQueries=0,pages=0,diagnostics={},
        keys={},done={},failures={},available={},ids=ids,catalog=catalog,runtime=favor.Runtime,startedAt=now(),
        useSurvey=type(AH.SearchForItemKeys)=="function" and type(AH.GetBrowseResults)=="function"
            and type(AH.HasFullBrowseResults)=="function"}
    if mode=="tickets" then scan.phase="materials" end
    M.relatedScan=scan; Related.prepare(scan,false); return true
end
function Related.event(event,...)
    local scan=M.relatedScan
    if not Related.owns(scan) then return false end
    if event=="AUCTION_HOUSE_BROWSE_RESULTS_UPDATED" or event=="AUCTION_HOUSE_BROWSE_RESULTS_ADDED" then
        if scan.survey then Related.readSurvey(scan,event=="AUCTION_HOUSE_BROWSE_RESULTS_UPDATED") end
        return true
    elseif event=="AUCTION_HOUSE_BROWSE_FAILURE" or event=="AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED" then
        if scan.survey then Related.fallback(scan,"batch_event_failure")
        elseif scan.search and M.search==scan.search and not scan.search.done then
            local request=scan.search; M.CancelSearch(request)
            if request.onError then request.onError("request_failed") end
        end
        return true
    elseif event=="ITEM_DATA_LOAD_RESULT" and scan.state=="metadata" then
        local id=...
        for _,wanted in ipairs(scan.ids) do
            if id==wanted then cancelTimer(scan); Related.prepare(scan,false); break end
        end
    end
    return false
end

local function validInteger(value)
    return type(value) == "number" and value > 0 and value < 9007199254740991 and value == floor(value)
end

function M.CanBuyOne(entry)
    if not M.open then return false,L["请先打开拍卖行"] end
    if type(entry)~="table" or type(entry.itemKey)~="table" or not entry.itemKey.itemID
        or not validInteger(entry.quantity) then return false,L["购买数据无效，请重新搜索"] end
    local state=M.buy.state
    if M.buy.refreshPending then return false,L["正在刷新成交后的价格，请稍后购买"] end
    if state=="awaiting_quote" then return false,L["等待服务器确认商品价格"] end
    if M.unresolved or state=="submitting" or state=="submitted" or state=="uncertain" then
        return false,L["等待购买回执"]
    end
    if M.scan.active or batchBusy() or M.postActive or (M.post and M.post.state=="warning") then
        return false,L["其他拍卖操作进行中，请稍后购买"]
    end
    if buyPending(M.buy) and not M.buy.singleRequest then
        return false,L["当前购买队列尚未完成"]
    end
    return true
end

local function quoteEntry(entry, rows, commodity, reserved)
    local deal, matcher = entry.deal, ns.AuctionDealsPurchase
    if deal and (not matcher or deal.commodity~=commodity) then return nil end
    entry.itemKey=canonicalKey(entry.itemKey,commodity)
    local remaining, total = entry.quantity, 0
    local tasks, sorted = {}, {}
    for index=1,#rows do sorted[index]=rows[index] end
    local function unitPrice(row)
        local price=row.unitPrice or math.huge
        if entry.allowPartial and not commodity and (row.purchaseQuantity or 0)>0 then
            return price/row.purchaseQuantity
        end
        return price
    end
    sort(sorted, function(a,b) return unitPrice(a)<unitPrice(b) end)
    local commodityStock=commodity and reserved and reserved.commodities
    local usedPrices=commodityStock and (commodityStock[entry.itemKey.itemID] or {})
    local skippedPrices, takenPrices = {}, {}
    for _,row in ipairs(sorted) do
        local price,available=row.unitPrice,row.available or 0
        if deal and not commodity then
            if matcher.MatchItem(entry,row) then
                return {{itemKey=entry.itemKey,name=entry.name,link=row.itemLink,quantity=entry.quantity,auctionID=row.auctionID,
                    totalPrice=row.totalPrice,isCommodity=false,deal=deal}},row.totalPrice
            end
        elseif price and price > 0 and available > 0
            and (not deal or matcher.MatchCommodity(entry,row)) then
            if entry.maxUnitPrice and entry.maxUnitPrice > 0 and unitPrice(row) > entry.maxUnitPrice then break end
            if commodity then
                if usedPrices then
                    local previous=skippedPrices[price] or 0
                    skippedPrices[price]=previous+available
                    available=max(0,available-max(0,(usedPrices[price] or 0)-previous))
                end
                local amount = min(remaining, available)
                total, remaining = total + amount * price, remaining - amount
                if usedPrices then takenPrices[price]=(takenPrices[price] or 0)+amount end
            elseif validInteger(row.auctionID) and (not row.bidAmount or row.bidAmount<row.totalPrice) then
                local amount=row.purchaseQuantity or row.quantity
                local used=reserved and (reserved.items[row.auctionID] or 0) or 0
                local copies=row.grouped and min(remaining,available-used) or (used==0 and 1 or 0)
                if copies>0 and amount>0 and amount*copies<=remaining then
                    tasks[#tasks + 1] = {itemKey=entry.itemKey, name=entry.name, link=row.itemLink, quantity=amount,
                        auctionID=row.auctionID, totalPrice=row.totalPrice, isCommodity=false,
                        grouped=row.grouped, copies=copies}
                    total, remaining = total + row.totalPrice*copies, remaining - amount*copies
                    if reserved then reserved.items[row.auctionID]=used+copies end
                end
            end
            if remaining == 0 then break end
        end
    end
    local quantity=entry.quantity-remaining
    if quantity==0 or (remaining>0 and (not entry.allowPartial or deal)) or (deal and total>deal.total) then
        return nil
    end
    if commodity then
        if usedPrices then
            for price,amount in pairs(takenPrices) do usedPrices[price]=(usedPrices[price] or 0)+amount end
            commodityStock[entry.itemKey.itemID]=usedPrices
        end
        tasks[1] = {itemKey=entry.itemKey, name=entry.name, quantity=quantity,
            totalPrice=total, isCommodity=true, deal=deal}
    end
    return tasks, total
end

local function freshQuote(itemKey)
    local quote=M.open and M.quotes[keyString(M.ShoppingListKey(itemKey))]
    if not quote or quote.reference or quote.state=="reference" or quote.source=="related-browse"
        or type(quote.rows)~="table" or type(quote.timestamp)~="number" then return nil end
    local age=now()-quote.timestamp
    if age>=0 and age<=30 then return quote end
end

function M.EstimatePurchase(itemKey,quantity)
    if type(itemKey)~="table" or not itemKey.itemID or not validInteger(quantity) then return nil,false end
    local quote=freshQuote(itemKey)
    if not quote then return nil,false end
    local _,total=quoteEntry({itemKey=itemKey,quantity=quantity},quote.rows,quote.isCommodity)
    return total,true
end

local function buySourceValid(buy)
    local source=buy.source
    if not source then return true end
    local items=source.list.items or source.list
    if items~=source.items then return false end
    for key,record in pairs(source.records) do
        local current=items[key]
        if current~=record.entry or current.quantity~=record.quantity or current.maxUnitPrice~=record.maxUnitPrice
            or current.includeInRestock~=record.includeInRestock or current.quantityMode~=record.quantityMode
            or not current.itemKey or keyString(current.itemKey)~=record.itemKey then return false end
    end
    for key,entry in pairs(items) do
        if type(entry)=="table" and entry.itemKey and not source.records[key] then return false end
    end
    return true
end

local function addBuyQuote(buy,entry,rows,commodity,cached)
    if not buySourceValid(buy) then failBuy(L["购物清单已修改，请重新发起补货"]); return false end
    if entry.restockEntry and M.Restock(entry.restockEntry).missing~=entry.quantity then
        failBuy(L["背包数量已变化，请按新的缺口重试"]); return false
    end
    -- Uncapped shopping-list purchases stay at the lowest quoted tier.
    if not entry.allowPartial and ((entry.restockEntry and not entry.allowPriceDepth) or buy.restockBatch) then
        local quote=cached or cacheQuote(entry.itemKey,rows,commodity)
        if not quote.unitPrice then failBuy(L["当前没有可购买的最低价库存"]); return false end
        entry.maxUnitPrice=entry.maxUnitPrice and entry.maxUnitPrice>0
            and min(entry.maxUnitPrice,quote.unitPrice) or quote.unitPrice
    end
    local tasks,total=quoteEntry(entry,rows,commodity,buy.reserved)
    if not tasks then
        if entry.allowPartial and buy.restockBatch then return true end
        failBuy(entry.deal and L["未找到符合数量和价格的在售挂单"] or L["库存不足或超过清单单价上限"])
        return false
    end
    for index=1,#tasks do
        local ceiling=entry.maxUnitPrice and entry.maxUnitPrice>0 and entry.maxUnitPrice
        local dealCeiling=entry.deal and entry.deal.unit
        tasks[index].unitCeiling=ceiling and dealCeiling and min(ceiling,dealCeiling) or ceiling or dealCeiling
        tasks[index].restockEntry=entry.restockEntry
        tasks[index].quotedAt=(not commodity or entry.deal) and (cached and cached.timestamp or now()) or nil
        buy.tasks[#buy.tasks+1]=tasks[index]
    end
    buy.total=buy.total+total
    return true
end

local function readyBuy(buy)
    if #buy.tasks==0 then return failBuy(L["库存不足或超过清单单价上限"]) end
    buy.state,buy.index="ready",1
    emit("market:buy",buy)
    return true
end

local function quoteNext()
    local buy = M.buy
    if not buySourceValid(buy) then failBuy(L["购物清单已修改，请重新发起补货"]); return end
    local entry = buy.entries[buy.quoteIndex]
    if not entry then
        readyBuy(buy)
        return
    end
    if not search(entry.itemKey, function(rows, commodity)
        if M.buy ~= buy or buy.state ~= "quoting" then return end
        if not addBuyQuote(buy,entry,rows,commodity) then return end
        buy.quoteIndex = buy.quoteIndex + 1
        quoteNext()
    end) then failBuy(L["当前不能搜索报价"]) end
end

function M.BuyList(list, source, cachedQuotes, restockBatch)
    if not M.open or type(list) ~= "table" then return false end
    if batchBusy() or M.buy.refreshPending then return false end
    if M.unresolved or M.postActive or (M.post and M.post.state=="warning") then return false end
    if M.buy.state == "awaiting_quote" or M.buy.state == "submitting" or M.buy.state == "submitted" then return false end
    M.Cancel()
    local entries = {}
    for listKey, entry in pairs(list.items or list) do
        if type(entry) == "table" and entry.itemKey and validInteger(entry.quantity) then
            entries[#entries+1] = {itemKey=entry.itemKey, name=entry.name, quantity=entry.quantity,
                maxUnitPrice=entry.maxUnitPrice, restockEntry=entry.restockEntry,
                allowPriceDepth=entry.allowPriceDepth==true, allowPartial=entry.allowPartial==true,
                order=tostring(listKey), deal=entry.deal}
        else return false end
    end
    if #entries == 0 then return false end
    sort(entries, function(a,b) return a.order < b.order end)
    M.buy = {state="quoting", entries=entries, tasks={}, quoteIndex=1, total=0, spent=0,source=source,
        restockBatch=restockBatch==true, reserved={items={},commodities={}}, purchasedAuctions={}, refreshedItems={}}
    for index=1,#entries do
        local itemKey=knownKey(entries[index].itemKey)
        local key=keyString(itemKey)
        local restock=M.Restock({itemKey=itemKey,quantity=0})
        incoming[key]=incoming[key] or {itemKey=itemKey,quantity=0,owned=restock.owned}
        incoming[key].inFlight,incoming[key].early=M.buy,0
    end
    if cachedQuotes then
        for index=1,#entries do
            local entry=entries[index]
            local quote=M.quotes[keyString(knownKey(entry.itemKey))]
            if not quote or not quote.rows then return failBuy(L["请先刷新清单价格"]) end
            -- Commodity prices are revalidated by StartCommoditiesPurchase.
            -- Individual auction IDs need a recent search snapshot as well.
            local age=now()-quote.timestamp
            if not quote.isCommodity and (age<0 or age>30) then
                return failBuy(L["请先刷新清单价格"])
            end
            if not addBuyQuote(M.buy,entry,quote.rows,quote.isCommodity,quote) then
                return false,M.buy.message
            end
        end
        return readyBuy(M.buy)
    else
        quoteNext()
    end
    return true
end

local function singlePurchase(entry)
    local available,reason=M.CanBuyOne(entry)
    if not available then return false,reason end
    local buy=M.buy
    local key=keyString(knownKey(entry.itemKey))
    local request=buy.singleRequest
    if buyPending(buy) then
        if not request or buy.state=="awaiting_quote" or buy.state=="submitting" or buy.state=="submitted" then
            return false,L["等待购买回执"]
        end
        local same=not entry.deal and not request.deal and request.key==key
            and request.maxUnitPrice==entry.maxUnitPrice and request.restockEntry==entry.restockEntry
            and request.allowPriceDepth==(entry.allowPriceDepth==true)
            and (request.quantity==entry.quantity or (entry.restockEntry and buy.state=="needs-click"
                and request.targetQuantity==entry.restockEntry.quantity))
        if same then
            if buy.state=="ready" or buy.state=="needs-click" then return M.Confirm() end
            return true -- The existing quote is still being prepared.
        end
        M.CancelBuy()
    end
    local root=Store.GetDB and Store.GetDB()
    local flash=root and root.settings and root.settings.flashBuy==true
    local quote=M.quotes[key]
    local useCachedQuote=not entry.deal and not entry.forceQuote and flash and quote and type(quote.rows)=="table"
    local started,startReason=M.BuyList({entry},nil,useCachedQuote)
    if not started then return false,startReason or M.buy.message or L["当前购买尚未准备好"] end
    M.buy.singleRequest={key=key,quantity=entry.quantity,maxUnitPrice=entry.maxUnitPrice,restockEntry=entry.restockEntry,deal=entry.deal,
        targetQuantity=entry.restockEntry and entry.restockEntry.quantity,allowPriceDepth=entry.allowPriceDepth==true}
    if useCachedQuote and (not entry.flashUnitPrice or M.buy.total<=entry.flashUnitPrice*entry.quantity) then
        return M.Confirm()
    end
    return true
end

function M.BuyOne(entry)
    return singlePurchase(entry)
end

local function finishBuy(quantity, total)
    local buy = M.buy
    local entry = buy.tasks[buy.index]
    -- Consume the receipt before cleanup; do not cancel a successful purchase
    -- (CancelCommoditiesPurchase can itself dispatch synchronous events).
    M.unresolved=nil
    cancelTimer(buy)
    buy.spent = buy.spent + total
    local key=keyString(entry.itemKey)
    if not entry.isCommodity then buy.purchasedAuctions[buy.auctionID]=true end
    buy.refreshedItems[key]=nil
    do
        local tracked=incoming[key] or {itemKey=entry.itemKey,quantity=0,owned=M.InventoryCount(entry.itemKey)}
        -- The BAG event may precede the purchase receipt. Credit observed bag
        -- gains once, then reserve only the part still expected through mail.
        local gained=max(0,M.InventoryCount(entry.itemKey)-tracked.owned)
        local delivered=min(quantity,(tracked.early or 0)+gained)
        tracked.early=max(0,(tracked.early or 0)+gained-delivered)
        tracked.owned=M.InventoryCount(entry.itemKey)
        tracked.quantity=tracked.quantity+quantity-delivered
        incoming[key]=tracked
        M.quotes[key]=nil
    end
    if entry.copies and entry.copies>1 then entry.copies=entry.copies-1
    else buy.index=buy.index+1 end
    if not buySourceValid(buy) then
        buy.cancelRequested,buy.message=true,L["购物清单已修改；已确认成交并停止后续补货"]
    end
    buy.state = buy.cancelRequested and "cancelled" or (buy.index > #buy.tasks and "complete" or "needs-click")
    pruneIncoming()
    -- Never call public Search here: it may release a single-item quote and
    -- cancel the remaining purchase queue. Refresh only; the next purchase
    -- still requires an explicit click and its original budget checks.
    if M.open then
        buy.refreshPending=true
        local function refreshed(reason)
            if M.buy~=buy then return end
            buy.refreshPending=nil
            buy.refreshError=reason
            emit("market:buy",buy)
        end
        local started=search(entry.itemKey,function()
            buy.refreshedItems[key]=now()
            refreshed()
        end,refreshed,buy)
        if not started then refreshed(L["成交后刷新失败，请重新搜索"]) end
    end
    emit("market:buy", buy)
    if ns.Professions and ns.Professions.RecordPurchase then ns.Professions.RecordPurchase(entry, quantity, total) end
end

local function validateItemAuction(buy,task)
    local used=buy.purchasedAuctions
    local replace=used[task.auctionID] and task.grouped and buy.refreshedItems[keyString(task.itemKey)]
    if used[task.auctionID] and not replace then return false end
    local ok, count=safeCall(AH.GetNumItemSearchResults,task.itemKey)
    if not ok or type(count)~="number" then return false end
    for index=1,count do
        local read, result=safeCall(AH.GetItemSearchResultInfo,task.itemKey,index)
        if read and result and validInteger(result.auctionID) and not used[result.auctionID]
            and (replace or result.auctionID==task.auctionID) then
            local row=normalizeResult(result,task.itemKey,false)
            if row and keyString(row.itemKey)==keyString(task.itemKey) and row.available>=task.quantity
                and row.purchaseQuantity==task.quantity and row.totalPrice==task.totalPrice
                and (not row.bidAmount or row.bidAmount<task.totalPrice)
                and (not task.deal or ns.AuctionDealsPurchase.MatchItem(task,row)) then
                task.auctionID,task.link=row.auctionID,row.itemLink
                return true
            end
        end
    end
    return false
end

local function confirmPost(post)
    if M.unresolved or M.postActive then return false end
    if post.quoteExpires and (now()<post.quoteAt or now()>post.quoteExpires) then
        post.state,post.message="cancelled",L["报价已过期，请重新核价。"]
        cancelTimer(post)
        emit("market:post",post)
        return false,post.message
    end
    local clear=post.clear
    if clear then
        local entry=clear.entries and clear.entries[clear.index]
        local age=entry and entry.verifiedAt and now()-entry.verifiedAt
        if clear~=M.clear or clear.state~="needs-click" or clear.index~=post.clearIndex
            or not entry or entry~=post.clearEntry or not entry.bagRow or entry.bagRow.location~=post.item
            or entry.quantity~=post.quantity or entry.unitPrice~=post.unitPrice
            or not age or age<0 or age>30 then
            post.state="cancelled"
            cancelTimer(post)
            clear.state,clear.message="failed",L["清包报价已过期或队列已变化，请重新预览并确认"]
            emit("market:post",post); emit("market:clear",clear)
            return false,clear.message
        end
    end
    local current=C_Container.GetContainerItemInfo(post.bag,post.slot)
    if M.IsLocked(post.itemKey) or not current or current.isLocked or current.itemID~=post.itemID
        or not postQuantityAvailable(post.item,current,post.quantity,post.grouped,post.expectedLink)
        or keyString(canonicalKey(AH.GetItemKeyFromItem(post.item),post.commodity))~=keyString(post.itemKey)
        or not AH.IsSellItemValid(post.item,true) then
        post.state,post.message="cancelled",L["背包物品已变化，请重新选择"]
        emit("market:post",post)
        if clear==M.clear and clear.state=="needs-click" then
            clear.state,clear.message="failed",L["物品已锁定或背包已变化，已停止清包"]
            emit("market:clear",clear)
        end
        return false,post.message
    end
    local ready,reason=postPreflight(post)
    if not ready then
        post.message=reason
        if clear==M.clear then clear.message=reason; emit("market:clear",clear) end
        return false,reason
    end
    local clientConfirm=not post.lowPrice
    if post.lowPrice then post.lowPrice,post.message=nil,nil end
    if clear==M.clear then clear.state="running" end
    local ok,message=submitPost(post,clientConfirm)
    if clear==M.clear and post.state~="complete" and post.state~="failed" then
        clear.state=post.state=="submitted" and "running"
            or ((post.state=="warning" or post.state=="needs-click") and "needs-click" or "failed")
        if post.state=="warning" then clear.message=L["客户端要求额外上架确认，请核对后继续"] end
        emit("market:clear",clear)
    end
    return ok,message
end

function M.Confirm()
    if not M.open then return false,L["请先打开拍卖行"] end
    local buy = M.buy
    if M.post and M.post.state == "warning" then
        if lowPricePending(M.post) then return false,L["确认低价上架"] end
        local ok,reason=confirmPost(M.post)
        if not ok and reason then emit("market:error",reason) end
        return ok,reason
    end
    if M.unresolved then return false,L["等待购买回执"] end
    if buy.refreshPending then return false,L["正在刷新成交后的价格，请稍后购买"] end
    if buy.state ~= "ready" and buy.state ~= "needs-click" then return false,L["当前购买尚未准备好"] end
    if not buySourceValid(buy) then return failBuy(L["购物清单已修改，请重新发起补货"]) end
    local entry = buy.tasks[buy.index]
    if not entry then return failBuy(L["当前购买尚未准备好"]) end
    local amountDue=buy.state=="ready" and buy.total or entry.totalPrice
    if GetMoney()<amountDue then return failBuy(L["金币不足"]) end
    local quotedAt=entry.grouped and buy.purchasedAuctions[entry.auctionID]
        and buy.refreshedItems[keyString(entry.itemKey)] or entry.quotedAt
    if quotedAt and (now()<quotedAt or now()-quotedAt>30) then
        return failBuy(entry.deal and L["报价已过期，请重新核价。"] or L["请先刷新清单价格"])
    end
    if not entry.isCommodity and not validateItemAuction(buy,entry) then
        return failBuy(L["挂单已变化，请重新核价。"])
    end
    if entry.restockEntry and M.Restock(entry.restockEntry).missing<entry.quantity then
        return failBuy(L["当前缺口已变化，已停止后续购买"])
    end
    if buy.state == "ready" then buy.budget = buy.total end
    if buy.spent + entry.totalPrice > buy.budget then return failBuy(L["超过已确认的清单预算"]) end
    if not queryReady() then
        buy.message=L["拍卖行繁忙，请稍后继续购买"]
        emit("market:buy",buy)
        return false,buy.message
    end
    buy.message=nil
    buy.entry, buy.itemID, buy.quantity = entry, entry.itemKey.itemID, entry.quantity
    buy.expectedTotal, buy.auctionID = entry.totalPrice, entry.auctionID
    buy.receiptQuantity,buy.receiptMismatch=nil,nil
    buy.unitCeiling=entry.unitCeiling
    buy.state = entry.isCommodity and "awaiting_quote" or "submitted"
    if not entry.isCommodity then M.unresolved=buy end
    timeout(buy, 30, function()
        if M.buy == buy and (buy.state == "awaiting_quote" or buy.state == "submitted" or buy.state == "submitting") then
            pcall(tracePurchase,"timeout")
            if M.unresolved==buy then
                buy.state,buy.cancelRequested="uncertain",true
                buy.message=L["购买已提交但回执超时，核对邮箱与金币前禁止再次购买"]
                emit("market:buy",buy)
            else failBuy(L["报价超时，请重新获取报价"]) end
        end
    end)
    local ok
    if entry.isCommodity then ok = transactionCall("buy",AH.StartCommoditiesPurchase, buy.itemID, buy.quantity)
    else ok = transactionCall("buy",AH.PlaceBid, entry.auctionID, entry.totalPrice) end
    if not ok then
        if M.unresolved then
            buy.state,buy.message="uncertain",L["请求结果不明，等待交易回执"]
            buy.cancelRequested=true
        else
            resetBuy()
            buy.state, buy.message = "needs-click", L["客户端拒绝本次请求，请点击继续"]
        end
    end
    emit("market:buy", buy)
    return ok and buy.state~="failed",buy.message
end

function M.CancelBuy()
    if M.unresolved==M.buy then
        M.buy.cancelRequested=true
        M.buy.message=L["已停止后续购买；等待已提交交易回执"]
        emit("market:buy",M.buy)
        return true
    end
    resetBuy()
    M.buy.refreshPending=nil
    if M.buy.state == "quoting" then
        if M.search and M.search.timer then M.search.timer:Cancel() end
        M.search, M.pending = nil, nil
    end
    M.buy.state = "cancelled"
    pruneIncoming()
    emit("market:buy", M.buy)
    return true
end
local function bagMetadata(info,detail)
    local target=info.hyperlink or info.itemID
    local classID,subClassID
    if C_Item and C_Item.GetItemInfoInstant then classID,subClassID=select(6,C_Item.GetItemInfoInstant(target)) end
    local metadata={name=info.itemName or (detail and detail.itemName),link=info.hyperlink,
        quality=info.quality or (detail and detail.quality),icon=info.iconFileID or (detail and detail.iconFileID),
        classID=classID,subClassID=subClassID}
    if C_Item and C_Item.GetItemInfo and (not metadata.name or not metadata.link or not metadata.quality
        or not metadata.icon or not classID or not subClassID) then
        local cached={C_Item.GetItemInfo(target)}
        metadata.name,metadata.link=metadata.name or cached[1],metadata.link or cached[2]
        metadata.quality,metadata.icon=metadata.quality or cached[3],metadata.icon or cached[10]
        metadata.classID,metadata.subClassID=metadata.classID or cached[12],metadata.subClassID or cached[13]
    end
    metadata.pending=not metadata.name or not metadata.link or not metadata.quality or not metadata.icon
        or not metadata.classID or not metadata.subClassID
    if metadata.pending and C_Item and C_Item.RequestLoadItemDataByID then
        local stamp=now()
        if not itemDataRequests[info.itemID] or stamp-itemDataRequests[info.itemID]>=5 then
            itemDataRequests[info.itemID]=stamp
            safeCall(C_Item.RequestLoadItemDataByID,info.itemID)
        end
    end
    return metadata
end

function M.Bags(grouped)
    local rows, bySaleKey = {}, {}
    if not C_Container or not C_Container.GetContainerNumSlots then return rows,bySaleKey end
    for bag = 0, (NUM_BAG_SLOTS or 4) + 1 do
        local slots = C_Container.GetContainerNumSlots(bag)
        for slot = 1, slots do
            local info = C_Container.GetContainerItemInfo(bag, slot)
            if info and info.itemID and not info.isLocked then
                local location = ItemLocation:CreateFromBagAndSlot(bag, slot)
                local validOK,valid=safeCall(AH.IsSellItemValid,location,false)
                if validOK and valid then
                    local keyOK,itemKey=safeCall(AH.GetItemKeyFromItem,location)
                    if not keyOK then itemKey=nil end
                    local statusOK,status=safeCall(AH.GetItemCommodityStatus,location)
                    if itemKey and statusOK and status~=Enum.ItemCommodityStatus.Unknown then
                        local commodity=status==Enum.ItemCommodityStatus.Commodity
                        itemKey=canonicalKey(itemKey,commodity)
                        local saleKey,expectedLink
                        if grouped then
                            expectedLink=not commodity and info.hyperlink or nil
                            local identity=commodity and "commodity" or (expectedLink or (bag..":"..slot))
                            saleKey=keyString(itemKey).."/"..identity
                        end
                        local row=saleKey and bySaleKey[saleKey]
                        if row then
                            row.quantity=row.quantity+info.stackCount
                        else
                            local metadata=bagMetadata(info,itemInfo(itemKey))
                            row={bag=bag,slot=slot,itemID=info.itemID,itemKey=itemKey,
                                name=metadata.name or tostring(info.itemID),icon=metadata.icon,quality=metadata.quality,
                                classID=metadata.classID,subClassID=metadata.subClassID,link=metadata.link,
                                metadataPending=metadata.pending,quantity=info.stackCount,location=location,
                                isCommodity=commodity,saleKey=saleKey,expectedLink=expectedLink}
                            rows[#rows+1]=row
                            if saleKey then bySaleKey[saleKey]=row end
                        end
                    end
                end
            end
        end
    end
    return rows,bySaleKey
end

local function postingReference(post)
    local quote=M.quotes[keyString(post.itemKey)]
    local age=quote and quote.timestamp and now()-quote.timestamp
    if not age or age<0 or age>30 or not quote.unitPrice then return end
    if not post.commodity then return quote.unitPrice end
    if not quote.rows then return end

    -- Look past small bait listings using the first fifth of competing units,
    -- capped at 5,000. Search results arrive in ascending price order.
    local total=0
    for _,row in ipairs(quote.rows) do
        if row.unitPrice and row.unitPrice>0 then total=total+(row.available or 0) end
    end
    local target=max(1,min(5000,floor(total*0.2)))
    local count=0
    for _,row in ipairs(quote.rows) do
        if row.unitPrice and row.unitPrice>0 and (row.available or 0)>0 then
            count=count+row.available
            if count>=target then return row.unitPrice end
        end
    end
end

local function lowPriceMessage(post, bagRow)
    local root=Store.GetDB and Store.GetDB()
    if root and root.settings and root.settings.confirmLowPrice==false then return end
    local vendorPrice
    if C_Item and C_Item.GetItemInfo then
        vendorPrice=select(11,C_Item.GetItemInfo(bagRow.link or post.itemKey.itemID))
    end
    local name=bagRow.link or bagRow.name or tostring(post.itemKey.itemID)
    local money=GetMoneyString or tostring
    if vendorPrice and vendorPrice>0 and vendorPrice*post.quantity>M.EstimateSaleProceeds(post.total) then
        return format(L["%s × %d\n上架单价：%s\n卖店单价：%s\n\n扣除拍卖行手续费后，收入低于卖店。确定要上架吗？"],
            name,post.quantity,money(post.unitPrice,true),money(vendorPrice,true))
    end
    local reference=postingReference(post)
    -- The warning threshold is 70% at 1 gold and approaches 30% as the price rises.
    if reference and post.unitPrice*10<=reference*3+min(10000,reference)*4 then
        return format(L["%s × %d\n上架单价：%s\n在售参考单价：%s\n\n确定要以此价格上架吗？"],
            name,post.quantity,money(post.unitPrice,true),money(reference,true))
    end
end

local function requestLowPriceConfirmation(post, message)
    post.state,post.lowPrice,post.message="warning",true,L["确认低价上架"]
    if StaticPopupDialogs and StaticPopup_Show then
        StaticPopupDialogs[LOW_PRICE_POPUP]={
            text="%s",button1=L["确认上架"],button2=L["取消"],timeout=0,whileDead=true,hideOnEscape=true,
            OnAccept=function(_, pending)
                if not M.open or not lowPricePending(pending) then return end
                local ok,reason=confirmPost(pending)
                if not ok and lowPricePending(pending) then
                    cancelLowPricePost(pending)
                    if pending.clear==M.clear then M.CancelClearBags() end
                end
                if not ok and reason then emit("market:error",reason) end
            end,
            OnCancel=function(_, pending)
                if not lowPricePending(pending) then return end
                cancelLowPricePost(pending)
                if pending.clear==M.clear then M.CancelClearBags() end
            end,
        }
        local ok,dialog=safeCall(StaticPopup_Show,LOW_PRICE_POPUP,message,nil,post)
        if ok and dialog then emit("market:post",post); return true end
    end
    post.state,post.lowPrice,post.message="failed",nil,L["无法显示低价确认框，物品未上架。"]
    emit("market:post",post); emit("market:error",post.message)
    return false,post.message
end

function M.EstimatePostDeposit(bagRow,quantity,duration)
    if not M.open or not bagRow or not bagRow.location or type(bagRow.isCommodity)~="boolean"
        or not validInteger(quantity) or quantity>bagRow.quantity or not validInteger(duration) or duration>3 then return end
    return calculatePostDeposit(bagRow.location,bagRow.itemID,bagRow.isCommodity,duration,quantity)
end

function M.Post(bagRow, quantity, unitPrice, duration, clearOwner, context)
    if not M.open or not bagRow or not bagRow.location or not validInteger(quantity)
        or not validInteger(unitPrice) or not validInteger(duration) or duration > 3 then return false end
    if M.IsLocked(bagRow.itemKey) or (batchBusy() and clearOwner~=M.clear) then return false end
    if M.unresolved or M.postActive or (M.post and M.post.state=="warning") then return false end
    if M.buy.state=="quoting" or M.buy.state=="ready" or M.buy.state=="needs-click"
        or M.buy.state=="awaiting_quote" then return false end
    local current = C_Container.GetContainerItemInfo(bagRow.bag, bagRow.slot)
    if not current or current.isLocked or current.itemID ~= bagRow.itemID
        or (bagRow.saleKey and quantity>bagRow.quantity)
        or not postQuantityAvailable(bagRow.location,current,quantity,bagRow.saleKey,bagRow.expectedLink) then
        emit("market:error", L["背包物品已变化，请重新选择"])
        return false
    end
    if not AH.IsSellItemValid(bagRow.location, true) then return false end
    local commodityStatus=AH.GetItemCommodityStatus(bagRow.location)
    if commodityStatus==Enum.ItemCommodityStatus.Unknown then return false end
    local commodity = commodityStatus == Enum.ItemCommodityStatus.Commodity
    local currentKey=canonicalKey(AH.GetItemKeyFromItem(bagRow.location),commodity)
    if not currentKey or (bagRow.saleKey and commodity~=bagRow.isCommodity)
        or keyString(currentKey)~=keyString(canonicalKey(bagRow.itemKey,commodity)) then return false end
    unitPrice=normalizePostPrice(unitPrice)
    local post = {item=bagRow.location,itemID=bagRow.itemID,itemKey=currentKey,quantity=quantity,unitPrice=unitPrice,
        total=quantity*unitPrice,duration=duration,commodity=commodity,bag=bagRow.bag,slot=bagRow.slot,
        grouped=bagRow.saleKey~=nil,expectedLink=bagRow.expectedLink,
        clear=clearOwner,clearIndex=clearOwner and clearOwner.index,
        clearEntry=clearOwner and clearOwner.entries[clearOwner.index]}
    if type(context)=="table" then
        post.source=context.source
        post.requestID=context.requestID
        post.quoteAt=context.quoteAt
        post.quoteExpires=context.quoteExpires
    end
    local ready,reason=postPreflight(post)
    if not ready then emit("market:error",reason); return false,reason end
    M.post = post
    local message=lowPriceMessage(post,bagRow)
    if message then return requestLowPriceConfirmation(post,message) end
    return submitPost(post)
end

local function replicateKey(scan,itemID,link,record,commodity)
    local key = {itemID=itemID,itemLevel=0,itemSuffix=0,battlePetSpeciesID=0}
    if commodity then return key,"scan",nil end
    if not link then return nil,nil,"missing-link" end
    local pet = link:match("battlepet:(%d+)")
    if pet then
        key.battlePetSpeciesID=tonumber(pet)
        if key.battlePetSpeciesID<=0 then return nil,nil,"missing-pet-species" end
        return key,"scan",nil
    end
    if itemID==82800 then return nil,nil,"missing-pet-species" end
    local payload = link:match("item:([^|]+)")
    if not payload then return nil,nil,"invalid-link" end
    local fields={}
    for part in (payload..":"):gmatch("([^:]*):") do fields[#fields+1]=part end
    key.itemSuffix=tonumber(fields[7]) or 0
    if ns.clientVersion~="1.60.1" then
        local classID=scan.classByID[itemID]
        if classID==nil then
            if not C_Item or not C_Item.GetItemInfoInstant then return nil,nil,"missing-item-info" end
            classID=select(6,C_Item.GetItemInfoInstant(link))
            if classID then scan.classByID[itemID]=classID end
        end
        if not classID then return nil,nil,"missing-class" end
        if classID==2 or classID==4 then
            local level=record and tonumber(record[6])
            if (not level or level<=0) and C_Item.GetDetailedItemLevelInfo then
                level=C_Item.GetDetailedItemLevelInfo(link)
            end
            if not level or level<=0 then return nil,nil,"missing-level" end
            key.itemLevel=level
        end
        return key,"scan",nil
    end
    -- Replicate's level is a display requirement (e.g. enchanting skill 60),
    -- not the auction item level. Resolve the instance link for all items,
    -- including non-equipment recipes such as 6344, whose actual level is 17.
    local level=C_Item and C_Item.GetDetailedItemLevelInfo and C_Item.GetDetailedItemLevelInfo(link)
    if type(level)~="number" or level<0 then return nil,nil,"missing-level" end
    key.itemLevel=level
    return key,"scan",nil
end

local function scanSkip(scan,reason)
    reason=reason or "unknown"
    scan.skipped=scan.skipped+1
    scan.skipReasons[reason]=(scan.skipReasons[reason] or 0)+1
end

local function depthText(value)
    if (not issecretvalue or not issecretvalue(value)) and type(value)=="string" and value~="" then return value end
end

local function depthRealm(realm)
    realm=depthText(realm)
    return realm and realm:gsub("[%s%-']", ""):lower()
end

local function playerDepthIdentity()
    local name, realm
    if ns.clientVersion=="1.60.1" then
        -- Forever can return the surname as the second result of UnitFullName.
        name=GetUnitName and GetUnitName("player",true)
    elseif UnitFullName then
        name,realm=UnitFullName("player")
    end
    name=depthText(name) or depthText(UnitName and UnitName("player"))
    if not name then return end
    local displayName,displayRealm=name:match("^([^-]+)%-(.+)$")
    return displayName or name, depthRealm(displayRealm) or depthRealm(realm)
        or depthRealm(GetNormalizedRealmName and GetNormalizedRealmName())
        or depthRealm(GetRealmName and GetRealmName())
end

-- true is confirmed other supply, false is unavailable, nil is uncertain.
local function depthAvailable(scan,record)
    local status=record[16]
    if issecretvalue and issecretvalue(status) then return nil end
    local auctionStatus=Enum and Enum.AuctionStatus
    if status==(auctionStatus and auctionStatus.Sold or 1) then return false end
    if status~=(auctionStatus and auctionStatus.Active or 0) then return nil end
    local owner=depthText(record[15]) or depthText(record[14])
    if not owner or not scan.depthPlayer then return nil end
    local name,realm=owner:match("^([^-]+)%-(.+)$")
    name=name or owner
    if name~=scan.depthPlayer then
        -- A short seller name can omit the player's Forever surname.
        if ns.clientVersion~="1.60.1"
            or (name~=scan.depthPlayer:match("^%S+") and name:match("^%S+")~=scan.depthPlayer) then
            return true
        end
        if realm and scan.depthRealm and depthRealm(realm)~=scan.depthRealm then return true end
        return nil
    end
    if realm and scan.depthRealm then return depthRealm(realm)~=scan.depthRealm end
    return nil
end

local function trackDepthRow(scan,aggregate,record,unit)
    aggregate.depthCommodity=true
    local quantity,price=record[3],record[10]
    local available=depthAvailable(scan,record)
    if available and quantity%1==0 and price%quantity==0 then return end
    if available~=false then aggregate.depthIncomplete=true end
    aggregate.unavailableLevels=aggregate.unavailableLevels or {}
    local levels=aggregate.unavailableLevels
    levels[unit]=(levels[unit] or 0)+quantity
end

local function addScanAggregate(scan,record,itemKey,source,commodity,link)
    local key=keyString(itemKey)
    local aggregate=scan.items[key]
    if not aggregate then
        scan.keyCount=scan.keyCount+1
        if scan.keyCount>SCAN_KEY_LIMIT then failScan(scan,L[SCAN_CAPACITY_MESSAGE]); return end
        aggregate={itemKey=itemKey,name=record[1],quantity=0,source=source,levels={}}
    end
    local unit=ceil(record[10]/record[3])
    if not aggregate.levels[unit] then
        scan.levelCount=scan.levelCount+1
        if scan.levelCount>SCAN_LEVEL_LIMIT then failScan(scan,L[SCAN_CAPACITY_MESSAGE]); return end
    end
    aggregate.quantity=aggregate.quantity+record[3]
    aggregate.min=aggregate.min and min(aggregate.min,unit) or unit
    aggregate.levels[unit]=(aggregate.levels[unit] or 0)+record[3]
    scan.items[key]=aggregate
    if scan.depthTarget and commodity then trackDepthRow(scan,aggregate,record,unit) end
    if scan.dealSnapshot and record[16]~=1 then
        local player=scan.playerName
        local owner=record[14] or record[15]
        local own=player and type(owner)=="string" and owner:match("^[^-]+")==player
        if not ns.AuctionDeals.AddListing(aggregate,key,record[3],record[10],commodity,own,not commodity and link or nil) then
            scan.dealSkipped=scan.dealSkipped+1
        end
    end
end

local function requestScanItemData(scan,index,itemID)
    if not C_Item or not C_Item.RequestLoadItemDataByID then return false end
    -- A cached item does not need another load, and that request need not
    -- produce a fresh ITEM_DATA_LOAD_RESULT for our pending queue.
    if ns.clientVersion=="1.60.1" and C_Item.IsItemDataCachedByID and C_Item.IsItemDataCachedByID(itemID) then return false end
    if not scan.pending[index] then
        scan.pending[index]=itemID; scan.pendingCount=scan.pendingCount+1
        local indexes=scan.pendingByItemID[itemID] or {}
        indexes[#indexes+1]=index; scan.pendingByItemID[itemID]=indexes
    end
    if not scan.requestedItemIDs[itemID] then
        scan.requestedItemIDs[itemID]=true; C_Item.RequestLoadItemDataByID(itemID)
    end
    return true
end

local function processScanRecord(scan,index,allowPending)
    local record={AH.GetReplicateItemInfo(index)}
    local quantity,price,itemID=record[3],record[10],record[17]
    if not itemID or itemID<=0 then scanSkip(scan,"missing-item"); return end
    if ns.clientVersion~="1.60.1" and record[18]~=true then
        if allowPending and requestScanItemData(scan,index,itemID) then return end
        scanSkip(scan,"incomplete-info"); return
    end
    -- 1.60.1 declares hasAllInfo (#18) nullable. Only the fields needed for
    -- pricing and identity must be ready; missing identity is loaded below.
    if not quantity or quantity<=0 then scanSkip(scan,"invalid-quantity"); return end
    if not price or price<=0 then
        if price==0 and scan.dealSnapshot then scan.dealBidOnly=scan.dealBidOnly+1 end
        if price==0 and scan.depthTarget then scan.depthBidOnly=scan.depthBidOnly+1 end
        scanSkip(scan,"invalid-price")
        return
    end
    -- 商品状态按 itemID 缓存：同一物品的重复堆叠不再逐条打 GetItemKeyInfo；
    -- 已知商品直接跳过链接解析（商品 key 永远是基础 key）。
    local commodity=scan.commodityByID[itemID]
    if commodity==nil then
        local detail=itemInfo({itemID=itemID,itemLevel=0,itemSuffix=0,battlePetSpeciesID=0})
        if not detail or type(detail.isCommodity)~="boolean" then
            if allowPending and requestScanItemData(scan,index,itemID) then return end
            scanSkip(scan,"missing-commodity-info"); return
        end
        commodity=detail.isCommodity
        scan.commodityByID[itemID]=commodity
    end
    local link = commodity or AH.GetReplicateItemLink(index)
    local itemKey,source,reason=replicateKey(scan,itemID,link,record,commodity)
    if not itemKey and allowPending and (reason=="missing-link" or reason=="missing-class"
        or reason=="missing-level" or reason=="missing-item-info") then
        if requestScanItemData(scan,index,itemID) then return end
    end
    if not itemKey then scanSkip(scan,reason); return end
    addScanAggregate(scan,record,itemKey,source,commodity,link)
end

local function scanClock()
    return debugprofilestop and debugprofilestop() or ((GetTime and GetTime() or 0)*1000)
end

local function scanBudget()
    return ns.ProfessionSettings and ns.ProfessionSettings.Get("scanBudgetMs") or 8
end

local function releaseScanData(scan)
    if scan.browse and M.browseState==scan.browse then
        M.CancelBrowse(scan.browse)
        M.browseState={done=true}
    end
    scan.browse=nil
    if scan.timer then scan.timer:Cancel() end
    if scan.batchTimer then scan.batchTimer:Cancel() end
    if M.pending==scan.request then M.pending=nil end
    scan.timer=nil; scan.batchTimer=nil; scan.request=nil
    scan.items=nil; scan.prepared=nil; scan.prepareKey=nil
    scan.pending=nil; scan.pendingByItemID=nil; scan.requestedItemIDs=nil
    scan.commodityByID=nil; scan.classByID=nil
    scan.depthBooks=nil; scan.depthTarget=nil
    scan.dealSnapshot=nil
end

local function finishScan(scan)
    if not scan.initialDone or scan.pendingCount>0 then return end
    local prepareBook=ns.Prices and ns.Prices.PrepareBook
    local prepareDepth=scan.depthTarget and ns.Prices.StageDepth
    local priceCapacity=prepareBook and ns.Prices.RemainingCapacity
    if (prepareBook or prepareDepth or scan.dealSnapshot) and not scan.preparedDone then
        scan.state="processing"
        if prepareBook then scan.prepared=scan.prepared or {} end
        local started,count=scanClock(),0
        local key,aggregate=next(scan.items,scan.prepareKey)
        while key do
            if prepareBook then
                local rows={}
                for price,quantity in pairs(aggregate.levels) do rows[#rows+1]={unitPrice=price,quantity=quantity} end
                local prepared=prepareBook(aggregate.itemKey,aggregate.name,rows,scan.timestamp,aggregate.source)
                if prepared then
                    scan.prepared[#scan.prepared+1]=prepared
                    if priceCapacity and not ns.Prices.Get(key) then scan.newPrices=scan.newPrices+1 end
                else scanSkip(scan,"invalid-book") end
            end
            if prepareDepth and aggregate.depthCommodity then
                prepareDepth(scan.depthBooks,key,aggregate.levels,aggregate.unavailableLevels,aggregate.depthIncomplete)
            end
            if scan.dealSnapshot then ns.AuctionDeals.Summarize(scan.dealSnapshot,key,aggregate) end
            aggregate.levels,aggregate.unavailableLevels=nil,nil
            scan.prepareKey=key; count=count+1
            key,aggregate=next(scan.items,key)
            if key and (count>=SCAN_BATCH_SIZE or scanClock()-started>=scanBudget()) then
                scan.lastProgressAt=GetTime and GetTime() or scan.lastProgressAt
                scan.batchTimer=C_Timer.NewTimer(0.01,function()
                    if M.scan==scan and scan.active then finishScan(scan) end
                end)
                return
            end
        end
        scan.preparedDone=true
    end
    if priceCapacity and scan.newPrices>priceCapacity() then
        local remaining=priceCapacity()
        -- Native search results can be observed between scan batches.
        for _, prepared in ipairs(scan.prepared) do
            if not ns.Prices.Get(prepared.key) then
                remaining=remaining-1
                if remaining<0 then failScan(scan,L[SCAN_CAPACITY_MESSAGE]); return end
            end
        end
    end
    scan.active,scan.state=false,"complete"; scan.finishedAt=GetTime and GetTime() or scan.startedAt
    local exhaustive = scan.skipped == 0
    if scan.prepared then
        for index=1,#scan.prepared do ns.Prices.ObservePrepared(scan.prepared[index], exhaustive) end
    else
        for itemKey,aggregate in pairs(scan.items) do -- luacheck: ignore itemKey
            Store.Observe(aggregate.itemKey,aggregate.name,aggregate.min,aggregate.quantity,scan.timestamp,aggregate.source)
        end
    end
    if ns.Prices and ns.Prices.MarkScanComplete then
        ns.Prices.MarkScanComplete(scan.timestamp,scan.items,exhaustive,now())
    end
    if prepareDepth and ns.Prices.CommitDepth then
        local depthExhaustive=scan.skipped==scan.depthBidOnly
        ns.Prices.CommitDepth(scan.depthBooks,scan.timestamp,depthExhaustive,scan.depthTarget)
    end
    if scan.dealSnapshot then ns.AuctionDeals.Commit(scan.dealSnapshot,scan.skipped-scan.dealBidOnly+scan.dealSkipped) end
    releaseScanData(scan)
    emit("market:scan_complete",{total=scan.total,skipped=scan.skipped,skipReasons=scan.skipReasons})
end

failScan=function(scan,reason)
    if not scan or not scan.active then return end
    scan.active,scan.state=false,"failed"
    scan.elapsed=(GetTime and GetTime() or scan.startedAt)-scan.startedAt
    releaseScanData(scan)
    scan.failureReason=reason
    emit("market:error",reason)
end

local function watchScan(scan)
    if not scan.active or M.scan~=scan then return end
    local current=GetTime and GetTime() or scan.startedAt
    scan.elapsed=current-scan.startedAt
    local stalled=current-(scan.lastProgressAt or scan.startedAt)
    if scan.elapsed>=SCAN_MAX_SECONDS then
        failScan(scan,L["全量扫描超过 15 分钟，已停止等待；请检查拍卖行连接后重试"])
        return
    end
    if not scan.sent then
        if current>=scan.queueDeadline then
            failScan(scan,L["拍卖行繁忙，未能发送全量扫描请求，请重试"])
            return
        end
        -- Poll readiness as a fallback if the native ready event is absent.
        if M.pending==scan.request and queryReady() then
            M.pending=nil
            scan.request()
            if not scan.active then return end
        end
    elseif stalled>=SCAN_STALL_SECONDS then
        failScan(scan,not scan.processing
            and L["全量扫描已超过 3 分钟未收到快照；可能受到 15 分钟账户级限流，请稍后重试"]
            or L["全量扫描已超过 3 分钟没有进度，已停止等待；请检查拍卖行连接后重试"])
        return
    end
    scan.timer=C_Timer.NewTimer(SCAN_WATCH_INTERVAL,function() watchScan(scan) end)
end

local function processPendingScanItem(scan,itemID,success)
    local indexes=scan.pendingByItemID and scan.pendingByItemID[itemID]
    if not indexes then return end
    scan.pendingByItemID[itemID]=nil; scan.requestedItemIDs[itemID]=nil
    for index=1,#indexes do
        local scanIndex=indexes[index]
        scan.pending[scanIndex]=nil; scan.pendingCount=scan.pendingCount-1
        if success then processScanRecord(scan,scanIndex,false) else scanSkip(scan,"item-data-failed") end
        if not scan.active then return end
    end
    scan.lastProgressAt=GetTime and GetTime() or scan.lastProgressAt
    if scan.pendingCount==0 and scan.initialDone then finishScan(scan) end
end

local function processScanBatch()
    local scan=M.scan
    if not scan.active or not scan.processing then return end
    local started,count=scanClock(),0
    while scan.index<scan.total do
        processScanRecord(scan,scan.index,true)
        if not scan.active then return end
        scan.index=scan.index+1; count=count+1
        if count>=SCAN_BATCH_SIZE or scanClock()-started>=scanBudget() then break end
    end
    scan.elapsed=(GetTime and GetTime() or scan.startedAt)-scan.startedAt
    scan.lastProgressAt=GetTime and GetTime() or scan.lastProgressAt
    -- 进度事件按秒节流：全量扫描上万条时每帧 emit 会触发每帧一次的完整 UI 刷新。
    if scan.index>=scan.total or not scan.lastEmitAt or now()-scan.lastEmitAt>=1 then
        scan.lastEmitAt=now()
        emit("market:scan",{done=scan.index,total=scan.total,pending=scan.pendingCount,skipped=scan.skipped})
    end
    if scan.index<scan.total then
        scan.batchTimer=C_Timer.NewTimer(0.01,function()
            if M.scan==scan and scan.active then processScanBatch() end
        end)
    else
        scan.initialDone=true; scan.state=scan.pendingCount>0 and "loading" or "processing"; finishScan(scan)
    end
end

function M.GetFullScanCooldown()
    local db=Store.GetDB and Store.GetDB()
    local lastRequest=db and tonumber(db.lastReplicateRequestAt)
    return lastRequest and max(0,ceil(lastRequest+900-now())) or 0
end

local function replicateCooldownError()
    local remaining=M.GetFullScanCooldown()
    if remaining>0 then
        return format(L["全量扫描请求有 15 分钟账户级间隔，请等待 %d 秒后重试"],remaining)
    end
end

function M.Scan()
    if not M.open or M.scan.active then return false end
    if batchBusy() or M.postActive then return false end
    if M.buy.state=="awaiting_quote" or M.buy.state=="submitting" or M.buy.state=="submitted" then return false end
    local db=Store.GetDB and Store.GetDB()
    local cooldown=replicateCooldownError()
    if cooldown then return false,cooldown end
    if type(AH.ReplicateItems)~="function" then return false,L["无法开始全量扫描"] end
    M.Cancel()
    local startedAt=GetTime and GetTime() or 0
    local scan={active=true,state="queued",index=0,total=0,items={},skipped=0,
        skipReasons={},pending={},pendingByItemID={},requestedItemIDs={},pendingCount=0,
        commodityByID={},classByID={},keyCount=0,levelCount=0,newPrices=0,
        initialDone=false,startedAt=startedAt,queueDeadline=startedAt+SCAN_QUEUE_SECONDS,
        lastProgressAt=startedAt,elapsed=0}
    if ns.Prices and ns.Prices.GetDepthTarget then
        scan.depthTarget=ns.Prices.GetDepthTarget()
        if scan.depthTarget then
            scan.depthPlayer,scan.depthRealm=playerDepthIdentity()
            scan.depthBooks,scan.depthBidOnly=ns.Prices.NewDepthStage(),0
        end
    end
    M.scan=scan
    scan.timer=C_Timer.NewTimer(SCAN_WATCH_INTERVAL,function() watchScan(scan) end)
    scan.request=function()
        if M.scan~=scan or not scan.active or scan.sent then return end
        local current=GetTime and GetTime() or scan.startedAt
        if current>=scan.queueDeadline then
            failScan(scan,L["拍卖行繁忙，未能发送全量扫描请求，请重试"])
            return
        end
        local currentCooldown=replicateCooldownError()
        if currentCooldown then failScan(scan,currentCooldown); return end
        scan.sent,scan.state,scan.lastProgressAt=true,"waiting",current
        scan.timestamp=now()
        if not safeCall(AH.ReplicateItems) then
            failScan(scan,L["无法开始全量扫描"])
        elseif db then
            db.lastReplicateRequestAt=now()
        end
    end
    query(scan.request)
    return true
end
function M.ScanSummary()
    if not M.open or M.IsBusy() then return false,L["当前不能开始扫描"] end
    if type(AH.SendBrowseQuery)~="function" or type(AH.GetBrowseResults)~="function"
        or type(AH.HasFullBrowseResults)~="function" or type(AH.RequestMoreBrowseResults)~="function" then
        return false,L["无法开始摘要扫描"]
    end
    local scan={active=true,summary=true,state="waiting",index=0,total=0,skipped=0,
        startedAt=GetTime and GetTime() or 0,elapsed=0,timestamp=now()}
    return startBrowse("",{
        onError=function(reason) failScan(scan,reason) end,
        onComplete=function(rows)
            if M.scan~=scan or not scan.active then return end
            -- A browse row's quantity spans all prices. Publish a minimum
            -- observation after the final page and keep detailed snapshots separate.
            local items={}
            for _, row in ipairs(rows) do
                if validInteger(row.unitPrice) and validInteger(row.quantity) then
                    local key=keyString(row.itemKey)
                    local prior=items[key]
                    if not prior or row.unitPrice<prior.unitPrice then items[key]=row end
                else
                    scan.skipped=scan.skipped+1
                end
            end
            for _, row in pairs(items) do
                local ok,stored=safeCall(Store.Observe,row.itemKey,row.name,row.unitPrice,row.quantity,scan.timestamp,"browse-summary")
                if ok and stored~=false then scan.total=scan.total+1
                else scan.skipped=scan.skipped+1 end
            end
            scan.index=scan.total
            scan.active,scan.state=false,"complete"
            scan.elapsed=(GetTime and GetTime() or scan.startedAt)-scan.startedAt
            releaseScanData(scan)
            emit("market:scan_complete",{summary=true,total=scan.total,skipped=scan.skipped})
        end,
    },scan)
end

local function readBrowse(rebuild)
    local browse = M.browseState
    local summary = browse.summary
    if not browse.active or (summary and (browse.done or (not rebuild and not browse.results))) then return end
    local ok,results = safeCall(AH.GetBrowseResults)
    if not ok or type(results)~="table" then
        failBrowse(browse,L["浏览失败，请重试"])
        return
    end
    local normalized = browse.results
    local start = 1
    -- UPDATED 整体替换结果，ADDED 只在尾部追加：空名称浏览全拍卖行时只归一化
    -- 新增尾部行，避免每页事件都重算整个累积列表（二次方开销）。
    if rebuild or type(normalized) ~= "table" or #results < #normalized then
        normalized = {}
    else
        start = #normalized + 1
    end
    for index=start,#results do
        local row=results[index]
        local info=itemInfo(row.itemKey)
        normalized[#normalized+1]={itemKey=canonicalKey(row.itemKey,info and info.isCommodity),
            name=info and info.itemName or tostring(row.itemKey.itemID),
            unitPrice=row.minPrice,quantity=row.totalQuantity,isCommodity=info and info.isCommodity}
    end
    browse.results=normalized
    if summary then
        summary.index=#normalized
    else
        M.browse=normalized
    end
    -- 空名称搜索会连续收到几十页结果；加载中按秒节流 emit，完成时始终发送。
    local ok,finished = safeCall(AH.HasFullBrowseResults)
    if not ok or type(finished)~="boolean" then
        failBrowse(browse,L["浏览失败，请重试"])
        return
    end
    local callback
    if finished then
        browse.done=true
        cancelTimer(browse)
        callback=browse.onComplete
        browse.onComplete,browse.onError=nil,nil
    end
    if finished or not browse.lastEmitAt or now()-browse.lastEmitAt>=1 then
        browse.lastEmitAt=now()
        if summary then emit("market:scan",{summary=true,done=summary.index,total=0})
        else emit("market:browse_results",normalized) end
    end
    if M.browseState~=browse or not browse.active then return end
    if not finished then
        if summary and (browse.pageRequest or (browse.pageSize and #results<=browse.pageSize)) then return end
        browse.done=false
        timeout(browse,45,function()
            failBrowse(browse,L["浏览超时，请重试"])
        end)
        local request
        request=function()
            if M.browseState~=browse or not browse.active or browse.done then return end
            browse.pageRequest=nil
            if summary then browse.pageSize=#results end
            if not safeCall(AH.RequestMoreBrowseResults) then failBrowse(browse,L["浏览请求失败"]) end
        end
        browse.pageRequest=request
        query(request)
    else
        -- Item searches also publish browse updates. Keep this text query's
        -- ownership until another action replaces it, so a trailing full event
        -- from an earlier list quote cannot discard the actual browse response.
        if callback then pcall(callback,normalized) end
    end
end

local function observeNativeSearch(itemKey,commodity)
    if ns.ProfessionSettings and not ns.ProfessionSettings.Get("learnFromSearches") then return end
    if not M.open or M.scan.active or M.relatedScan.active or M.unresolved or (M.search and not M.search.done)
        or M.browseState.pending or (M.browseState.active and not M.browseState.done) then return end
    local state=M.buy.state
    if state and state~="complete" and state~="failed" and state~="cancelled" then return end
    if not itemKey or not itemKey.itemID or not isFull(itemKey,commodity) then return end
    if M.relatedScan.abandonedKey==keyString(itemKey) and now()<(M.relatedScan.abandonedUntil or 0) then return end
    local last=observations[keyString(itemKey)]
    if last and now()-last>=0 and now()-last<60 then return end
    -- Blizzard's own selection can fill the price library without issuing an
    -- extra query, requesting another page, or replacing this workbench's rows.
    storeSnapshot(itemKey,collectSearch(itemKey,commodity),"native-search")
end

-- Only carried bags count. Bound items still satisfy a restock target; bank,
-- mail and account storage are intentionally outside this observable scope.
function M.InventoryCount(itemKey)
    if not itemKey or not C_Container or not C_Container.GetContainerNumSlots then return 0 end
    local wanted=knownKey(itemKey)
    local detail=itemInfo(wanted)
    local commodity=detail and detail.isCommodity
    local wantedKey,total=keyString(wanted),0
    for bag=0,(NUM_BAG_SLOTS or 4)+1 do
        for slot=1,C_Container.GetContainerNumSlots(bag) do
            local info=C_Container.GetContainerItemInfo(bag,slot)
            if info and info.itemID==wanted.itemID then
                local matched=commodity==true
                if not matched and ItemLocation and ItemLocation.CreateFromBagAndSlot then
                    local location=ItemLocation:CreateFromBagAndSlot(bag,slot)
                    local ok,key=safeCall(AH.GetItemKeyFromItem,location)
                    matched=ok and key and keyString(key)==wantedKey
                end
                if matched then total=total+(info.stackCount or 0) end
            end
        end
    end
    return total
end

local function reconcileIncoming(key,itemKey)
    local owned=M.InventoryCount(itemKey)
    local tracked=incoming[key]
    if tracked then
        local gained=max(0,owned-tracked.owned)
        local pendingDelivered=min(tracked.quantity,gained)
        tracked.quantity=tracked.quantity-pendingDelivered
        local buy=tracked.inFlight
        if buy and buy==M.buy and (buy.state=="awaiting_quote" or buy.state=="submitting"
            or buy.state=="submitted" or M.unresolved==buy) then
            tracked.early=(tracked.early or 0)+max(0,gained-pendingDelivered)
        end
        tracked.owned=owned
    end
    local pending=tracked and tracked.quantity or 0
    pruneIncoming()
    return owned,pending
end

function M.Restock(entry, estimate)
    local itemKey=M.ShoppingListKey(entry.itemKey)
    local key=keyString(itemKey)
    local owned,pending=reconcileIncoming(key,itemKey)
    local target=max(0,floor(tonumber(entry.quantity) or 0))
    local quote=M.open and M.quotes[key]
    local function withEstimate(stock)
        local cap=entry.maxUnitPrice
        if estimate and stock.missing>0 and cap and cap>0 and quote and quote.rows then
            local _,total=quoteEntry({itemKey=itemKey,quantity=stock.missing,maxUnitPrice=cap,allowPartial=true},
                quote.rows,quote.isCommodity)
            stock.purchaseTotal=total or 0
        end
        return stock
    end
    if entry.quantityMode=="required" then
        return withEstimate({owned=owned,target=owned+pending+target,missing=target,pending=pending,
            unitPrice=quote and quote.unitPrice,quoted=quote~=nil,available=quote and quote.available or 0})
    end
    -- Merchant delivery lists retain their full target. Read bank stock on each
    -- check so withdrawing a crate cannot subtract it twice. Incoming mail's
    -- carried-only baseline above must remain independent of this allowance.
    local bank=0
    local equipped=0
    if entry.darkmoonInventory and ns.clientVersion=="1.60.1" and C_Item and C_Item.GetItemCount then
        local ok,carried=pcall(C_Item.GetItemCount,itemKey.itemID,false,false,false,false)
        if ok and type(carried)=="number" and carried==carried and carried>=0 and carried<=9007199254740991 then
            equipped=max(0,floor(carried)-owned)
            owned=owned+equipped
        end
    end
    local favor=ns.MerchantFavor and ns.MerchantFavor.Runtime
    if entry.merchantFavorBank and favor and favor.BankCount then
        bank=max(0,floor(tonumber(favor.BankCount(itemKey.itemID)) or 0))
    end
    return withEstimate({owned=owned,bank=bank,equipped=equipped,target=target,
        missing=max(0,target-owned-pending-bank),pending=pending,
        unitPrice=quote and quote.unitPrice,quoted=quote~=nil,available=quote and quote.available or 0})
end

local function transactionsIdle()
    local state=M.buy.state
    return not M.unresolved and not M.buy.refreshPending and not M.postActive and not (M.post and M.post.state=="warning")
        and (not state or state=="complete" or state=="cancelled" or state=="failed")
end

function M.RefreshList(list)
    if not M.open or not list or batchBusy(true) or M.scan.active or not transactionsIdle() then return false end
    M.Cancel()
    local refresh={state="quoting",listID=list.id,index=1,entries={},total=0,missed=0}
    for entryKey,entry in pairs(list.items or list) do -- luacheck: ignore entryKey
        if type(entry)=="table" and entry.itemKey then refresh.entries[#refresh.entries+1]=entry end
    end
    refresh.total=#refresh.entries
    M.listRefresh=refresh
    local nextQuote
    local function advance()
        if M.listRefresh~=refresh or refresh.state~="quoting" then return end
        refresh.index=refresh.index+1
        emit("market:list",refresh)
        nextQuote()
    end
    local function failed(reason)
        if M.listRefresh~=refresh or refresh.state~="quoting" then return end
        local pending=M.search
        if pending and pending.onError==failed and pending.sent and pending.timedOut then
            -- A missing response after dispatch affects only this item.
            refresh.missed=refresh.missed+1
            refresh.message=reason
            advance()
            return
        end
        refresh.state,refresh.message="failed",reason
        emit("market:list",refresh)
    end
    nextQuote=function()
        if M.listRefresh~=refresh or refresh.state~="quoting" then return end
        local entry=refresh.entries[refresh.index]
        if not entry then
            refresh.state=refresh.missed==0 and "complete" or refresh.missed==refresh.total and "failed" or "partial"
            emit("market:list",refresh)
            return
        end
        if not search(M.ShoppingListKey(entry.itemKey),advance,failed) then
            refresh.state,refresh.message="failed",L["当前不能刷新清单价格"]
            emit("market:list",refresh)
        end
    end
    nextQuote()
    return true
end

function M.CancelShoppingListRefresh(listID)
    local refresh = M.listRefresh
    if refresh.listID == listID and refresh.state == "quoting" then
        cancelListRefresh()
        emit("market:list", refresh)
    end
end

function M.BuyMissing(entry)
    if not M.open or not entry or not entry.itemKey or batchBusy() or M.scan.active then return false end
    local restock=M.Restock(entry)
    if restock.missing<1 then return false end
    local capped=entry.maxUnitPrice and entry.maxUnitPrice>0
    if not restock.quoted or (not capped and not restock.unitPrice) then
        emit("market:error",L["请先刷新清单价格"]); return false
    end
    local cap=capped and entry.maxUnitPrice or restock.unitPrice
    local itemKey=M.ShoppingListKey(entry.itemKey)
    local key=keyString(itemKey)
    incoming[key]=incoming[key] or {itemKey=itemKey,quantity=0,owned=restock.owned}
    return singlePurchase({itemKey=itemKey,name=entry.name,quantity=restock.missing,maxUnitPrice=cap,
        restockEntry=entry,allowPartial=capped})
end

function M.BuyRestockList(list)
    if not M.open then return false,L["请先打开拍卖行"] end
    if type(list)~="table" then return false,L["购买数据无效，请重新搜索"] end
    local refresh=M.listRefresh
    local refreshingThisList=list.id~=nil and refresh.listID==list.id and refresh.state=="quoting"
    if batchBusy(refreshingThisList) or M.scan.active or not transactionsIdle() then
        return false,L["其他拍卖操作进行中，请稍后购买"]
    end
    local entries,entryCount,cached={},0,not refreshingThisList
    local source={list=list,items=list.items or list,records={}}
    for listKey,entry in pairs(list.items or list) do
        if type(entry)=="table" and entry.itemKey then
            source.records[listKey]={entry=entry,quantity=entry.quantity,maxUnitPrice=entry.maxUnitPrice,
                itemKey=keyString(entry.itemKey),includeInRestock=entry.includeInRestock,quantityMode=entry.quantityMode}
            local restock=M.Restock(entry)
            if entry.includeInRestock~=false and restock.missing>0 then
                if cached and not freshQuote(entry.itemKey) then cached=false end
                entries[listKey]={itemKey=M.ShoppingListKey(entry.itemKey),name=entry.name,quantity=restock.missing,
                    maxUnitPrice=entry.maxUnitPrice,restockEntry=entry,
                    allowPartial=entry.maxUnitPrice and entry.maxUnitPrice>0}
                entryCount=entryCount+1
            end
        end
    end
    if entryCount==0 then return false,L["目标已满足，无需采购。"] end
    if refreshingThisList then M.CancelShoppingListRefresh(list.id) end
    local ok,reason=M.BuyList(entries,source,cached,true)
    if not ok or M.buy.state=="failed" then return false,reason or M.buy.message or L["当前购买尚未准备好"] end
    if cached then return M.Confirm() end
    return true
end

local fallbackLocks={}
local function locks()
    local root=Store.GetDB and Store.GetDB()
    if not root then return fallbackLocks end
    root.settings=root.settings or {}
    root.settings.lockedItems=root.settings.lockedItems or {}
    return root.settings.lockedItems
end

function M.IsLocked(itemKey)
    return itemKey and locks()[keyString(knownKey(itemKey))]==true or false
end

function M.SetLocked(itemKey,locked)
    if type(itemKey)~="table" or not itemKey.itemID then return false end
    locks()[keyString(knownKey(itemKey))]=locked and true or nil
    emit("market:locks",itemKey)
    return true
end

local function clearChanged(clear,state,message)
    clear.state,clear.message=state,message
    emit("market:clear",clear)
end

local function editableClearIndex(entry)
    local clear=M.clear
    if not M.open or clear.state~="ready" then return end
    for index=1,#clear.entries do
        if clear.entries[index]==entry then return index end
    end
end

local function refreshClearTotals(clear)
    clear.total,clear.quantity=0,0
    for index=1,#clear.entries do
        local entry=clear.entries[index]
        clear.total=clear.total+entry.quantity*entry.unitPrice
        clear.quantity=clear.quantity+entry.quantity
    end
    clearChanged(clear,#clear.entries>0 and "ready" or "complete",
        #clear.entries>0 and L["报价就绪，请确认上架"] or L["没有可上架的物品"])
end

function M.SetClearBagsQuantity(entry,quantity)
    if not editableClearIndex(entry) or not validInteger(quantity)
        or quantity>entry.bagRow.quantity then return false end
    entry.quantity=quantity
    refreshClearTotals(M.clear)
    return true
end

function M.RemoveClearBagsEntry(entry)
    local index=editableClearIndex(entry)
    if not index then return false end
    remove(M.clear.entries,index)
    refreshClearTotals(M.clear)
    return true
end

local function clearRowValid(entry)
    local row=entry.bagRow
    if M.IsLocked(row.itemKey) then return false end
    local info=C_Container.GetContainerItemInfo(row.bag,row.slot)
    if not info or info.isLocked or info.itemID~=row.itemID or (info.stackCount or 0)<entry.quantity then return false end
    local keyOK,key=safeCall(AH.GetItemKeyFromItem,row.location)
    local validOK,valid=safeCall(AH.IsSellItemValid,row.location,false)
    return keyOK and key and keyString(canonicalKey(key,row.isCommodity))==keyString(row.itemKey) and validOK and valid
end

function M.PrepareClearBags(duration)
    if not M.open or batchBusy() or M.scan.active or not transactionsIdle()
        or not validInteger(duration) or duration>3 then return false end
    M.Cancel()
    local clear={state="quoting",entries={},skipped=0,total=0,quantity=0,posted=0,index=1,duration=duration}
    M.clear=clear
    local candidates=M.Bags()
    local nextQuote
    local function failed(reason)
        if M.clear==clear and clear.state=="quoting" then clearChanged(clear,"failed",reason) end
    end
    nextQuote=function()
        if M.clear~=clear or clear.state~="quoting" then return end
        local row=candidates[clear.index]
        if not row then
            clear.index=1
            clearChanged(clear,#clear.entries>0 and "ready" or "complete",#clear.entries>0 and L["报价就绪，请确认上架"] or L["没有可上架的物品"])
            return
        end
        clear.index=clear.index+1
        if M.IsLocked(row.itemKey) then clear.skipped=clear.skipped+1; nextQuote(); return end
        if not search(row.itemKey,function(found,commodity)
            if M.clear~=clear or clear.state~="quoting" then return end
            local quote=cacheQuote(row.itemKey,found,commodity)
            local entry={bagRow=row,quantity=row.quantity,unitPrice=quote.salePrice,verifiedAt=now()}
            if quote.salePrice and clearRowValid(entry) then
                clear.entries[#clear.entries+1]=entry
                clear.total=clear.total+entry.quantity*entry.unitPrice
                clear.quantity=clear.quantity+entry.quantity
            else clear.skipped=clear.skipped+1 end
            emit("market:clear",clear)
            nextQuote()
        end,failed) then failed(L["当前不能查询清包价格"]) end
    end
    nextQuote()
    return true
end

local function submitClear(clear,entry)
    if M.clear~=clear or clear.state~="running" then return false end
    if not clearRowValid(entry) then
        entry.state="skipped"; clear.skipped=clear.skipped+1; clear.index=clear.index+1
        advanceClear(clear); return false
    end
    local ok,reason=M.Post(entry.bagRow,entry.quantity,entry.unitPrice,clear.duration,clear)
    local post=M.post
    if reason and not M.postActive and (not post or post.clear~=clear or post.state=="complete") then
        clearChanged(clear,"needs-click",reason)
    elseif post and post.clear==clear and (post.state=="warning" or post.state=="needs-click") then
        clearChanged(clear,"needs-click",post.lowPrice and post.message
            or (post.state=="warning" and L["客户端要求额外上架确认，请核对后继续"] or L["请点击继续上架"]))
    elseif not ok or not post or post.clear~=clear then
        clearChanged(clear,"failed",reason or L["上架未完成，已停止后续；请核对拍卖"])
    end
    return ok,reason
end

advanceClear=function(clear)
    if M.clear~=clear or clear.state~="running" then return end
    local entry=clear.entries[clear.index]
    if not entry then clearChanged(clear,"complete",L["清包上架完成"]); return end
    if not clearRowValid(entry) then
        entry.state="skipped"; clear.skipped=clear.skipped+1; clear.index=clear.index+1
        advanceClear(clear); return
    end
    local function failed(reason)
        if M.clear==clear and clear.state=="running" then clearChanged(clear,"failed",reason) end
    end
    if not search(entry.bagRow.itemKey,function(found,commodity)
        if M.clear~=clear or clear.state~="running" then return end
        local quote=cacheQuote(entry.bagRow.itemKey,found,commodity)
        if quote.salePrice~=entry.unitPrice then
            failed(L["市场最低价已变化，请重新预览并确认清包"]); return
        end
        entry.verifiedAt=now()
        -- Search events cannot carry the hardware interaction required to post.
        if not clearRowValid(entry) then
            advanceClear(clear); return
        end
        clearChanged(clear,"needs-click",L["请点击继续上架"])
    end,failed) then failed(L["当前不能核验上架价格"]) end
end

function M.ConfirmClearBags()
    local clear=M.clear
    if not M.open or clear.state~="ready" or not transactionsIdle() then return false end
    local entry=clear.entries[clear.index]
    local age=entry and entry.verifiedAt and now()-entry.verifiedAt
    local quote=entry and M.quotes[keyString(entry.bagRow.itemKey)]
    if not age or age<0 or age>30 or not quote or quote.salePrice~=entry.unitPrice then
        clearChanged(clear,"failed",L["报价已过期，请重新预览并确认清包"]); return false
    end
    clearChanged(clear,"running",L["正在核验并逐项上架"])
    return submitClear(clear,entry)
end

function M.ContinueClearBags()
    local clear=M.clear
    if not M.open or clear.state~="needs-click" or M.postActive then return false end
    if lowPricePending(M.post) then return false,L["确认低价上架"] end
    local entry=clear.entries[clear.index]
    if not entry or not clearRowValid(entry) then
        if M.post and M.post.clear==clear then M.post.state="cancelled" end
        clearChanged(clear,"failed",L["物品已锁定或背包已变化"]); return false
    end
    if not entry.verifiedAt or now()-entry.verifiedAt>30 then
        if M.post and M.post.clear==clear then M.post.state="cancelled" end
        clearChanged(clear,"failed",L["报价已过期，请重新预览并确认清包"]); return false
    end
    if M.post and M.post.clear==clear and M.post.state=="warning" then return M.Confirm() end
    clearChanged(clear,"running",L["继续上架"])
    return submitClear(clear,entry)
end

function M.CancelClearBags()
    local clear=M.clear
    if clear.state~="quoting" and clear.state~="ready" and clear.state~="running" and clear.state~="needs-click" then return false end
    if clear.state=="quoting" or (clear.state=="running" and not M.postActive) then
        if M.search and M.search.timer then M.search.timer:Cancel() end
        if M.search then M.search.done=true end
        M.pending=nil
    end
    if M.post and M.post.clear==clear and M.post.state=="warning" then
        if M.post.lowPrice then cancelLowPricePost(M.post,true)
        else M.post.state="cancelled" end
    end
    if M.postActive and M.postActive.clear==clear and not M.postActive.commodity then safeCall(AH.CancelSell) end
    clearChanged(clear,"cancelled",M.postActive and L["已停止后续；已提交上架仍等待回执"] or L["已取消清包"])
    return true
end

local function postCompleted(post,auctionID)
    post.state,post.auctionID="complete",auctionID or post.auctionID
    M.postActive=nil
    if post.timer then post.timer:Cancel() end
    emit("market:post",post)
    local clear=post.clear
    if clear and clear==M.clear then
        local entry=clear.entries[clear.index]
        if entry then entry.state="posted" end
        clear.posted=clear.posted+1
        clear.index=clear.index+1
        emit("market:clear",clear)
        if clear.state=="running" then advanceClear(clear) end
    end
end

function M.OnEvent(event, ...)
    if event=="COMMODITY_PRICE_UPDATED" or event=="COMMODITY_PRICE_UNAVAILABLE"
        or event=="COMMODITY_PURCHASE_FAILED" or event=="COMMODITY_PURCHASE_SUCCEEDED"
        or event=="COMMODITY_PURCHASED" or event=="AUCTION_HOUSE_PURCHASE_COMPLETED"
        or event=="AUCTION_HOUSE_SHOW_ERROR" or event=="AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED"
        or event=="ADDON_ACTION_BLOCKED" or event=="ADDON_ACTION_FORBIDDEN" then
        pcall(tracePurchase,event,...)
    end
    if Related.event(event,...) then return end
    if event == "AUCTION_HOUSE_SHOW" then M.open=true; M.quotes={}
    elseif event == "BAG_UPDATE_DELAYED" then
        for key,tracked in pairs(incoming) do reconcileIncoming(key,tracked.itemKey) end
        emit("market:inventory")
    elseif event == "ITEM_DATA_LOAD_RESULT" then
        local itemID,success=...
        if itemDataRequests[itemID] and success then
            itemDataRequests[itemID]=nil
            emit("market:item_data",{itemID=itemID})
        end
        if M.scan.active and itemID then
            processPendingScanItem(M.scan,itemID,success==true)
        end
    elseif event == AUCTION_HOUSE_THROTTLED_SYSTEM_READY then
        sendBrowse()
        if M.pending and queryReady() then local pending=M.pending; M.pending=nil; pending() end
    elseif event == "COMMODITY_SEARCH_RESULTS_UPDATED" or event == "COMMODITY_SEARCH_RESULTS_ADDED" then
        local updatedItemID = ...
        if M.search and M.search.sent and not M.search.done and M.search.commodity~=false
            and updatedItemID == M.search.itemKey.itemID then
            M.search.commodity=true
            M.search.itemKey=canonicalKey(M.search.itemKey,true)
            finishSearch(M.search.itemKey, true, event == "COMMODITY_SEARCH_RESULTS_ADDED")
        elseif updatedItemID then
            observeNativeSearch({itemID=updatedItemID,itemLevel=0,itemSuffix=0,battlePetSpeciesID=0},true)
        end
    elseif event == "ITEM_SEARCH_RESULTS_UPDATED" or event == "ITEM_SEARCH_RESULTS_ADDED" then
        local updatedKey = ...
        if M.search and M.search.sent and not M.search.done and M.search.commodity~=true
            and updatedKey and keyString(updatedKey) == keyString(M.search.itemKey) then
            M.search.commodity=false
            finishSearch(M.search.itemKey, false, event == "ITEM_SEARCH_RESULTS_ADDED")
        else
            observeNativeSearch(updatedKey,false)
        end
    elseif event == "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED" or event == "AUCTION_HOUSE_BROWSE_RESULTS_ADDED" then
        readBrowse(event == "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
    elseif event == "COMMODITY_PRICE_UPDATED" then
        local unit,total=...
        local buy=M.buy
        if buy.state=="awaiting_quote" then
            if not buySourceValid(buy) then
                failBuy(L["购物清单已修改，请重新发起补货"])
            elseif buy.entry.restockEntry and M.Restock(buy.entry.restockEntry).missing<buy.quantity then
                failBuy(L["当前缺口已变化，已停止后续购买"])
            elseif not validInteger(unit) or not validInteger(total) or total>buy.expectedTotal
                or (buy.unitCeiling and unit>buy.unitCeiling)
                or buy.spent+total>buy.budget or AH.GetQuoteDurationRemaining()<=0 or GetMoney()<total then
                failBuy(L["报价已变化、过期或超过预算；请重新获取报价"])
            else
                buy.actualTotal,buy.state=total,"submitting"
                M.unresolved=buy
                if not transactionCall("buy",AH.ConfirmCommoditiesPurchase,buy.itemID,buy.quantity)
                    and buy.state=="submitting" then failBuy(L["服务器拒绝购买确认"]) end
                emit("market:buy",buy)
            end
        end
    elseif event == "COMMODITY_PURCHASE_SUCCEEDED" then
        -- Retail's terminal success notification has no payload. Attribute it
        -- only to our confirmed commodity request, including a late receipt.
        local buy=M.buy
        if M.unresolved==buy and buy.entry and buy.entry.isCommodity and buy.actualTotal
            and not buy.receiptMismatch
            and (buy.state=="submitting" or buy.state=="uncertain") then
            finishBuy(buy.quantity,buy.actualTotal)
        end
    elseif event == "COMMODITY_PURCHASED" then
        local itemID,quantity=...
        if M.unresolved==M.buy and M.buy.entry and M.buy.entry.isCommodity and itemID==M.buy.itemID then
            -- Details can precede the payload-free SUCCEEDED notification.
            -- Keep ownership until that terminal event so its late arrival
            -- cannot be mistaken for a subsequent purchase's success.
            if quantity==M.buy.quantity then M.buy.receiptQuantity=quantity
            else
                M.buy.receiptMismatch=true
                M.buy.state,M.buy.message="uncertain",L["回执数量不一致；请核对邮箱与金币，禁止再次购买"]
                M.buy.cancelRequested=true
                emit("market:buy",M.buy)
            end
        end
    elseif event == "COMMODITY_PURCHASE_FAILED" or event == "COMMODITY_PRICE_UNAVAILABLE" then
        local buy=M.buy
        if buy.entry and buy.entry.isCommodity
            and (buy.state=="awaiting_quote" or buy.state=="submitting" or buy.state=="uncertain") then
            if event=="COMMODITY_PURCHASE_FAILED" and not buy.receiptQuantity and not buy.receiptMismatch then
                M.unresolved=nil
            end
            if not M.unresolved then failBuy(L["商品购买失败或报价不可用"]) end
        end
    elseif event == "AUCTION_HOUSE_PURCHASE_COMPLETED" then
        local auctionID=...
        if M.unresolved==M.buy and not M.buy.entry.isCommodity and auctionID==M.buy.auctionID then
            finishBuy(M.buy.quantity,M.buy.expectedTotal)
        end
    elseif event == "REPLICATE_ITEM_LIST_UPDATE" and M.scan.active and M.scan.sent and not M.scan.processing then
        local ok,total=safeCall(AH.GetNumReplicateItems)
        if not ok or (total~=0 and not validInteger(total)) then
            failScan(M.scan,L["拍卖行暂时无法返回全量扫描数据，请稍后重试"])
            return
        end
        if total>SCAN_ROW_LIMIT then
            failScan(M.scan,L[SCAN_CAPACITY_MESSAGE])
            return
        end
        M.scan.processing=true
        M.scan.state="processing"
        M.scan.total=total
        if ns.AuctionDeals and ns.AuctionDeals.IsEnabled() then
            M.scan.dealSnapshot=ns.AuctionDeals.NewSnapshot(M.scan.timestamp)
            M.scan.dealBidOnly,M.scan.dealSkipped=0,0
            M.scan.playerName=UnitName and UnitName("player")
        end
        processScanBatch()
    elseif event == "AUCTION_HOUSE_AUCTION_CREATED" then
        if M.postActive==M.post and M.post then
            if not M.post.commodity and M.post.quantity>1 then M.post.auctionID=...
            else postCompleted(M.post,...) end
        end
    elseif event == "AUCTION_MULTISELL_UPDATE" then
        local posted,total=...
        local post=M.postActive
        if post and not post.commodity and total==post.quantity then
            post.posted=posted
            if posted==total then postCompleted(post) end
        end
    elseif event == "AUCTION_HOUSE_POST_ERROR" then
        if M.postActive==M.post and M.post then
            M.post.state="failed"; M.postActive=nil; emit("market:post",M.post)
            if M.post.clear==M.clear then clearChanged(M.clear,"failed",L["上架失败，已停止后续"]) end
        end
    elseif event == "AUCTION_MULTISELL_FAILURE" then
        local post=M.postActive
        if post and not post.commodity then
            post.state="failed"; M.postActive=nil; emit("market:post",post)
            if post.clear==M.clear then clearChanged(M.clear,"failed",L["批量上架中断，请核对已上架数量"]) end
        end
    elseif event == "ADDON_ACTION_BLOCKED" or event == "ADDON_ACTION_FORBIDDEN" then
        local source,action=...
        local post=M.postActive
        local buy=M.buy
        if source==addonName and type(action)=="string"
            and ((action:find("CommoditiesPurchase",1,true)
                and (buy.state=="awaiting_quote" or buy.state=="submitting"))
                or (action:find("PlaceBid",1,true) and buy.state=="submitted")
                or (action=="UNKNOWN()" and activeTransaction=="buy"
                    and (buy.state=="awaiting_quote" or buy.state=="submitting" or buy.state=="submitted"))) then
            M.unresolved=nil
            resetBuy()
            buy.state,buy.message="needs-click",L["客户端要求再次点击，请继续购买"]
            emit("market:buy",buy)
        end
        if source==addonName and type(action)=="string"
            and (action:find("Post",1,true) or (action=="UNKNOWN()" and activeTransaction=="post"))
            and post and post.state=="submitted" then
            post.state="needs-click"; M.postActive=nil
            if post.clear==M.clear then clearChanged(M.clear,"needs-click",L["请点击继续上架"]) end
            emit("market:post",post)
        end
    elseif event == "AUCTION_HOUSE_BROWSE_FAILURE" then
        failBrowse(M.browseState,L["浏览失败，请重试"])
    elseif event == "AUCTION_HOUSE_SHOW_ERROR"
        or (event=="AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED" and activeTransaction=="buy") then
        if not activeTransaction and M.scan.active and M.scan.sent and not M.scan.processing then
            local errors=Enum and Enum.AuctionHouseError
            local reason=...
            if errors and reason~=nil and (reason==errors.IsBusy or reason==errors.Unavailable or reason==errors.DatabaseError) then
                failScan(M.scan,L["拍卖行暂时无法返回全量扫描数据，请稍后重试"])
                return
            end
        end
        local buy=M.buy
        local errors=Enum and Enum.AuctionHouseError
        local missingItem=event=="AUCTION_HOUSE_SHOW_ERROR" and errors and errors.ItemNotFound~=nil
            and (...)==errors.ItemNotFound
        -- Server rejection arrives after the purchase API has returned. Only
        -- this specific error may resolve our outstanding request; generic AH
        -- errors and contradictory purchase receipts must keep their lock.
        local rejectedPending=not activeTransaction and missingItem and buy.entry and not M.postActive
            and not (M.search and not M.search.done) and not buy.receiptQuantity and not buy.receiptMismatch
            and (buy.state=="awaiting_quote" or (M.unresolved==buy
                and (buy.state=="submitting" or buy.state=="submitted" or buy.state=="uncertain")))
        if activeTransaction=="post" then
            rejectPost(M.postActive,L["上架被拒绝，请重新选择物品"])
        elseif activeTransaction=="buy" or rejectedPending then
            if rejectedPending or buy.state=="awaiting_quote" or buy.state=="submitting" or buy.state=="submitted" then
                M.unresolved=nil
                cancelTimer(buy)
                buy.state,buy.message="failed",L["购买失败"]
                if buy.entry then
                    M.quotes[keyString(buy.entry.itemKey)]=nil
                    -- Mark failed before cancellation, which can emit events.
                    if buy.entry.isCommodity then safeCall(AH.CancelCommoditiesPurchase) end
                end
                pruneIncoming()
                emit("market:buy",buy)
            end
        end
    elseif event == "AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED" then
        if M.scan.active then
            if M.scan.summary then
                failBrowse(M.browseState,L["服务器丢弃了请求，请重试"])
            elseif M.scan.sent and not M.scan.processing then
                failScan(M.scan,L["服务器丢弃了请求，请重试"])
            end
            return
        end
        if activeTransaction=="post" then
            rejectPost(M.postActive,L["服务器丢弃了请求，请重试"])
            return
        end
        local pending=M.search
        if pending and not pending.done then
            failSearch(pending, L["服务器丢弃了请求，请重试"], L["清单报价失败"])
            return
        end
        local browse = M.browseState
        if browse and not browse.done and (browse.active or browse.pending) then
            failBrowse(browse, L["服务器丢弃了请求，请重试"])
            return
        end
        M.Cancel()
        emit("market:error",L["服务器丢弃了请求，请重试"])
    elseif event == AUCTION_HOUSE_CLOSED then
        M.open=false
        if M.post then
            if M.post.timer then M.post.timer:Cancel() end
            if M.post.state=="submitted" then M.post.state="uncertain" end
        end
        M.ReleaseTransient()
    end
end

function M.CancelScan()
    local scan=M.scan
    if not scan or not scan.active then return false end
    scan.state="cancelled"
    scan.elapsed=(GetTime and GetTime() or scan.startedAt or 0)-(scan.startedAt or 0)
    scan.active=false
    releaseScanData(scan)
    emit("market:scan_cancelled",scan)
    return true
end

function M.Cancel()
    M.CancelRelatedScan()
    M.CancelClearBags()
    if M.listRefresh.state=="quoting" then M.listRefresh.state="cancelled"; emit("market:list",M.listRefresh) end
    if M.post and M.post.state=="warning" then
        if M.post.lowPrice then cancelLowPricePost(M.post,true)
        else M.post.state="cancelled"; cancelTimer(M.post) end
    end
    M.CancelBrowse(M.browseState)
    if M.browseState.timer then M.browseState.timer:Cancel() end
    if M.search and M.search.timer then M.search.timer:Cancel() end
    M.CancelScan()
    M.browseState.pending,M.browseState.active,M.search,M.pending=nil,nil,nil,nil
    M.browseState.done=true
    M.CancelBuy()
    pruneIncoming()
    return true
end

-- Releases data owned by the visible auction window. A submitted transaction
-- still needs its receipt handler, so retain only the current item and timer
-- until Blizzard reports the outcome.
function M.ReleaseTransient()
    local unresolvedBuy = M.unresolved
    local activePost = M.postActive
    M.Cancel()

    if unresolvedBuy then
        local current = unresolvedBuy.tasks and unresolvedBuy.tasks[unresolvedBuy.index]
            or unresolvedBuy.entry
        clearTable(unresolvedBuy.entries)
        clearTable(unresolvedBuy.tasks)
        unresolvedBuy.entries = nil
        unresolvedBuy.tasks = current and { current } or {}
        unresolvedBuy.index = 1
        unresolvedBuy.quoteIndex = nil
        unresolvedBuy.source = nil
        if current then current.restockEntry = nil end
        unresolvedBuy.entry = current
        M.buy = unresolvedBuy
    else
        M.buy = {}
    end

    if activePost then
        activePost.clear = nil
        activePost.clearIndex = nil
        activePost.clearEntry = nil
        M.post = activePost
        M.postActive = activePost
    else
        M.post = {}
        M.postActive = nil
    end

    clearTable(M.results)
    clearTable(M.browse)
    clearTable(M.quotes)
    clearTable(itemDataRequests)
    M.search = nil
    M.pending = nil
    cancelTimer(M.browseState)
    clearTable(M.browseState)
    M.browseState.done = true
    clearTable(M.listRefresh)
    clearTable(M.clear)
    clearTable(M.scan)
    pruneIncoming()
    observations, observationOrder = {}, {}
    return true
end

function M.Snapshot()
    local labels={quoting=L["正在逐项获取清单报价"],ready=L["清单报价就绪，请确认总额"],["needs-click"]=L["请点击继续购买下一项"],
        awaiting_quote=L["等待服务器确认商品价格"],submitting=L["等待商品购买回执"],submitted=L["等待购买回执"],
        complete=L["本次清单购买完成"],cancelled=L["已取消"],failed=L["购买失败"]}
    if M.scan.active and M.scan.startedAt then
        M.scan.elapsed=(GetTime and GetTime() or M.scan.startedAt)-M.scan.startedAt
    end
    local message=M.buy.message or labels[M.buy.state] or L["就绪"]
    if M.scan.active then
        message=M.scan.summary and L["正在分页收集拍卖摘要…"]
            or format(L["全量扫描中：%d / %d"],M.scan.index,M.scan.total)
    end
    return {open=M.open,results=M.results,browse=M.browse,buy=M.buy,scan=M.scan,relatedScan=M.relatedScan,post=M.post,message=message}
end

return M

