-- Blackthornes pricing algorithms adapted for exact retail auction identities.
-- One persisted table serves both analytics and the unchanged price API v1.
-- luacheck: ignore addonName
local addonName, ns = ...
local type, tonumber, pairs, ipairs = type, tonumber, pairs, ipairs
local floor, min, max, huge = math.floor, math.min, math.max, math.huge
local sort, remove = table.sort, table.remove
local match = string.match
local time, date = time, date
local Prices = {}; ns.Prices = Prices
local root, market, marketScope
local marketUpdatedAt
local depthTarget, depthSnapshot
local DEPTH_LEVEL_LIMIT = 200
local DEPTH_KEY_LIMIT, DEPTH_BYTES_LIMIT = 8192, 4 * 1024 * 1024
local revision = 0
local CHANGE_WINDOW, changes = 64, {}
local RETENTION_HOURS, HISTORY_LIMIT, MAX_INTEGER = 720, 12, 9007199254740991
local PRICE_KEY_LIMIT, PRICE_SWEEP_INTERVAL, PRICE_SWEEP_BATCH = 98304, 10, 512
local priceKeyCount, maintenanceTicker = 0, nil
local L = ns.L
local pendingLegacyIdentities = {}

local function revise(key)
    revision = revision + 1
    changes[revision % CHANGE_WINDOW] = key or false
end

local function now() return (ns.Now or time)() end
local function integer(value, minimum)
    value = tonumber(value)
    if not value or value ~= value or value == huge or value == -huge
        or value < minimum or value > MAX_INTEGER or floor(value) ~= value then return nil end
    return value
end

local function lastPositiveAt(item)
    -- "updated" belongs to the last positive quote. Empty books only update
    -- "seen" and "bookUpdated", so scans cannot extend an old quote's lifetime.
    return integer(item.last, 1) and integer(item.updated, 0)
end

local function keyOf(itemKey)
    return ns.Store and ns.Store.Key(itemKey)
end

local function itemKeyFromKey(key)
    local id, level, suffix, species = match(key, "^(%d+):(%d+):(%d+):(%d+)$")
    if not id then return nil end
    return {itemID=tonumber(id),itemLevel=tonumber(level),itemSuffix=tonumber(suffix),
        battlePetSpeciesID=tonumber(species)}
end

-- SavedVariables are loaded as Lua objects before the addon runs. Keep each
-- item's time series in a string and decode only the row a consumer needs.
local function encodeNumber(value)
    if value == nil then return "" end
    if type(value) ~= "number" or value ~= value or value == huge or value == -huge then return nil end
    return string.format("%.17g", value)
end

local function encodeHour(hour, bucket)
    local fields = {string.format("%.0f", hour)}
    for index = 1, 6 do
        local field = encodeNumber(bucket[index])
        if not field then return nil end
        fields[index + 1] = field
    end
    return table.concat(fields, ",") .. ";"
end

local function decodeHour(row)
    local low, high, last, sum, count, quantity = row:match("^([^,]*),([^,]*),([^,]*),([^,]*),([^,]*),([^,]*)$")
    return {tonumber(low), tonumber(high), tonumber(last), tonumber(sum), tonumber(count), tonumber(quantity)}
end

function Prices.Hours(item)
    local hours = item and item.h
    if type(hours) == "table" then return next, hours, nil end
    if type(hours) ~= "string" then return function() end end
    local records = hours:gmatch("(%d+),([^;]*);")
    return function()
        local hour, row = records()
        if hour then return tonumber(hour), decodeHour(row) end
    end
end

local function hourRange(hours, hour)
    local start, content = hours:find(";" .. string.format("%.0f", hour) .. ",", 1, true)
    if not start then return end
    local ending = hours:find(";", content + 1, true)
    if ending then return start, content, ending end
end

function Prices.GetHour(item, hour)
    local hours = item and item.h
    if type(hours) == "table" then return hours[hour] end
    if type(hours) ~= "string" then return end
    local _, content, ending = hourRange(hours, hour)
    if ending then return decodeHour(hours:sub(content + 1, ending - 1)) end
end

local function pruneHours(item, currentHour)
    local hours, oldest = item.h, currentHour - RETENTION_HOURS + 1
    local removed = 0
    if type(hours) == "table" then
        for hour in pairs(hours) do
            if type(hour) == "number" and hour < oldest then
                hours[hour], removed = nil, removed + 1
            end
        end
    elseif type(hours) == "string" then
        local start = 1
        while true do
            local hour, position = hours:match("^;(%d+),()", start)
            if not hour or tonumber(hour) >= oldest then break end
            local ending = hours:find(";", position, true)
            if not ending then break end
            removed, start = removed + 1, ending
        end
        if removed > 0 then item.h = hours:sub(start) end
    end
    return removed
end

local function setHour(item, hour, bucket, previousHour)
    if type(item.h) == "table" then item.h[hour] = bucket; return end
    local row = encodeHour(hour, bucket)
    if not row then return end
    local hours = item.h
    local start, _, ending = hourRange(hours, hour)
    if start then
        item.h = hours:sub(1, start) .. row .. hours:sub(ending + 1)
        return
    end
    -- Most observations append; late responses are inserted in order so
    -- pruning can stop at the first hour inside the retention window.
    if not previousHour or hour < previousHour then
        for position, existing in hours:gmatch("();(%d+),[^;]*") do
            if tonumber(existing) > hour then
                item.h = hours:sub(1, position) .. row .. hours:sub(position + 1)
                return
            end
        end
    end
    item.h = hours .. row
end

local function encodeHistoryPoint(timestamp, value, quantity)
    local t, m, q = encodeNumber(timestamp), encodeNumber(value), encodeNumber(quantity)
    if not t or t == "" or not m or not q then return nil end
    return t .. "," .. m .. "," .. q .. ";"
end

-- Preserve malformed legacy rows and extension fields by leaving their
-- containing series in the legacy format.
local function compactItem(item)
    if type(item) ~= "table" then return end
    if type(item.h) == "table" then
        local hours, encoded = {}, {";"}
        local valid = true
        for hour, bucket in pairs(item.h) do
            if type(hour) ~= "number" or integer(hour, 0) ~= hour or type(bucket) ~= "table" then valid = false; break end
            for index in pairs(bucket) do
                if type(index) ~= "number" or integer(index, 1) ~= index or index > 6 then valid = false; break end
            end
            if not valid then break end
            hours[#hours + 1] = hour
        end
        if valid then
            sort(hours)
            for _, hour in ipairs(hours) do
                local row = encodeHour(hour, item.h[hour])
                if not row then valid = false; break end
                encoded[#encoded + 1] = row
            end
            if valid then item.h = table.concat(encoded) end
        end
    end
    if type(item.history) == "table" then
        local encoded, count, valid = {}, #item.history, true
        for index in pairs(item.history) do
            if type(index) ~= "number" or integer(index, 1) ~= index or index > count then valid = false; break end
        end
        for index = 1, valid and count or 0 do
            local point = item.history[index]
            if type(point) ~= "table" then valid = false; break end
            for key in pairs(point) do
                if key ~= "t" and key ~= "m" and key ~= "q" then valid = false; break end
            end
            local row = encodeHistoryPoint(point.t, point.m, point.q)
            if not valid or not row then valid = false; break end
            encoded[index] = row
        end
        if valid then item.history = table.concat(encoded) end
    end
end

-- One migration per saved database. A batch can be interrupted by /reload;
-- partially converted databases remain readable in either representation.
function Prices.ScheduleCompaction()
    if not root or not C_Timer or not C_Timer.After or root.priceSeriesFormat == 2 then return end
    local db, collections = root, {}
    local function add(items)
        local storage = ns.SavedMarkets
        if type(items) == "table" and not (storage and storage.IsPacked and storage.IsPacked(items)) then
            collections[#collections + 1] = items
        end
    end
    for _, scope in pairs(db.scopes) do
        if type(scope) == "table" then
            add(scope.items)
            add(type(scope.identityArchive) == "table" and scope.identityArchive.items)
        end
    end
    add(type(db.diagnosticScanBackup20261108) == "table" and db.diagnosticScanBackup20261108.items)
    local index, key = 1, nil
    local function step()
        if root ~= db or ns.resetting then return end
        local start = debugprofilestop and debugprofilestop()
        for _ = 1, 64 do
            local items = collections[index]
            if not items then db.priceSeriesFormat = 2; return end
            if key and items[key] == nil then key = nil end
            local item
            key, item = next(items, key)
            if key then compactItem(item) else index = index + 1 end
            if start and debugprofilestop() - start >= 3 then break end
        end
        C_Timer.After(0, step)
    end
    C_Timer.After(0, step)
end

local function historyPoints(history)
    if type(history) == "string" then
        local records = history:gmatch("([^,;]*),([^,;]*),([^;]*);")
        return function()
            local t, m, q = records()
            if t then return true, tonumber(t), tonumber(m), tonumber(q) end
        end
    end
    local index = 0
    return function()
        index = index + 1
        local point = type(history) == "table" and history[index]
        if type(point) == "table" then return true, point.t, point.m, point.q end
        if point ~= nil then return true end
    end
end

local function createItem(key, name)
    if priceKeyCount >= PRICE_KEY_LIMIT then return nil end
    local itemKey=itemKeyFromKey(key)
    local item = {itemKey=itemKey,
        name=name or tostring(itemKey and itemKey.itemID or key),h=";",history="",scans=0}
    market.items[key] = item
    priceKeyCount = priceKeyCount + 1
    return item
end

local function legacyScanRecord(item, stamp)
    if type(item)~="table" or item.source~="scan" or not integer(item.updated,0)
        or item.updated>stamp
        then return false end
    local absenceOnly = item.legacyIdentityScanAt==item.updated
        and item.bookStatus=="empty" and item.bookQuantity==0
    if not absenceOnly and (item.seen~=item.updated or (tonumber(item.bookUpdated) or 0)>stamp) then return false end
    local hasHistory = false
    for _, timestamp, _, quantity in historyPoints(item.history) do
        if not integer(timestamp,0)
            or (timestamp>item.updated and not (absenceOnly and quantity==0)) then return false end
        hasHistory = true
    end
    return hasHistory
end

-- The retained diagnostic archive identifies one faulty scan, not all old data.
-- Validate every item class against the same auction identity rules. Never merge
-- by name: newer exact observations, commodity status and client levels must agree.
function Prices.RepairLegacyScanItem(itemID)
    local pending = pendingLegacyIdentities[itemID]
    local api = C_Item
    if not pending or not api or not api.GetItemInfo then return false end
    local name, link, _, level, required, _, _, _, _, _, _, classID = api.GetItemInfo(itemID)
    if not name then return false end
    local detailed = link and api.GetDetailedItemLevelInfo and api.GetDetailedItemLevelInfo(link)
    if not detailed then return false end
    if classID == 17 or itemID == 82800 then
        pendingLegacyIdentities[itemID] = nil
        return false
    end
    if not integer(level,0) or level ~= detailed then return false end
    local auction = C_AuctionHouse
    local baseKey = {itemID=itemID,itemLevel=0,itemSuffix=0,battlePetSpeciesID=0}
    local info = auction and auction.GetItemKeyInfo and auction.GetItemKeyInfo(baseKey)
    if not info or type(info.isCommodity)~="boolean" then return false end
    local replacementKey = keyOf({itemID=itemID,itemLevel=info.isCommodity and 0 or level,
        itemSuffix=0,battlePetSpeciesID=0})
    local replacement = market.items[replacementKey]
    if not replacement or (replacement.seen or replacement.updated or 0) <= pending.timestamp then return false end
    local auctionRequired = auction.GetItemKeyRequiredLevel and auction.GetItemKeyRequiredLevel(replacement.itemKey)
    pendingLegacyIdentities[itemID] = nil
    local changed = false
    for key in pairs(pending.keys) do
        local item = market.items[key]
        local identity = type(item)=="table" and item.itemKey
        local oldLevel = type(identity)=="table" and identity.itemLevel
        local obsolete = oldLevel==0 or oldLevel==required
            or (integer(auctionRequired,0) and oldLevel==auctionRequired)
            or (info.isCommodity and oldLevel==level)
        if key~=replacementKey and obsolete and keyOf(identity)==key and identity.itemID==itemID
            and identity.itemSuffix==0 and identity.battlePetSpeciesID==0
            and legacyScanRecord(item,pending.timestamp) then
            local saved = ns.SavedMarkets
            local identityArchive = market.identityArchive
            if saved and saved.GetField then
                identityArchive = saved.GetField(market, "identityArchive")
            end
            if identityArchive == nil then identityArchive = {
                reason="legacy diagnostic scan used incorrect item level", items={}} end
            market.identityArchive = identityArchive
            if type(identityArchive)~="table" then return changed end
            local archive = identityArchive.items
            if type(archive)=="table" and not archive[key] then
                archive[key] = item
                market.items[key] = nil
                priceKeyCount = priceKeyCount - 1
                revise(key)
                changed = true
            end
        end
    end
    return changed
end

local priceFields = {
    key=true, itemKey=true, name=true, h=true, history=true, scans=true, last=true, updated=true,
    source=true, quantity=true, seen=true, market=true, min=true, rivalMin=true, ownMin=true,
    ignoredLow=true, ownershipKnown=true, bookStatus=true, bookUpdated=true, bookQuantity=true,
    bookComplete=true, legacyIdentityScanAt=true, emptySince=true,
}

local function isPinned(key, item)
    local locked = type(root.settings) == "table" and root.settings.lockedItems
    if type(locked) == "table" and locked[key] then return true end
    local identity = item.itemKey
    if type(identity) == "table" and pendingLegacyIdentities[identity.itemID] then return true end
    for _, list in pairs(market.lists or {}) do
        if type(list) == "table" and type(list.items) == "table" and list.items[key] then return true end
    end
    return false
end

local function emptyAge(item)
    if item.last ~= nil or item.updated ~= nil or item.bookStatus ~= "empty" then
        return nil
    end
    return integer(item.emptySince, 0) or integer(item.bookUpdated, 0)
end

local function expireItem(key, item, hour)
    if type(item) ~= "table" then return 0, false end
    local removed = pruneHours(item, hour)
    local activity = lastPositiveAt(item) or emptyAge(item)
    if not activity or floor(activity / 3600) >= hour - RETENTION_HOURS + 1
        or (item.h ~= ";" and not (type(item.h) == "table" and next(item.h) == nil))
        or keyOf(key) ~= key or isPinned(key, item) then
        return removed, false
    end
    for field in pairs(item) do
        if not priceFields[field] then return removed, false end
    end
    market.items[key] = nil
    priceKeyCount = max(0, priceKeyCount - 1)
    return removed, true
end

local function maintainPrices()
    if maintenanceTicker then maintenanceTicker:Cancel(); maintenanceTicker = nil end
    if not C_Timer or not C_Timer.NewTicker then return end
    local key, ticker
    ticker = C_Timer.NewTicker(PRICE_SWEEP_INTERVAL, function()
        if maintenanceTicker ~= ticker or ns.resetting or (ns.Market and ns.Market.scan and ns.Market.scan.active) then
            return
        end
        local items, changed = market.items, false
        local hour = floor(now() / 3600)
        local deadline = debugprofilestop and (debugprofilestop() + 2)
        if key and items[key] == nil then key = nil end
        for _ = 1, PRICE_SWEEP_BATCH do
            local nextKey, item = next(items, key)
            if not nextKey then key = nil; break end
            local removed, expired = expireItem(nextKey, item, hour)
            changed = changed or removed > 0 or expired
            key = nextKey
            if deadline and debugprofilestop() >= deadline then break end
        end
        if changed then revise(true) end
    end)
    maintenanceTicker = ticker
end

-- Auction metadata can become available after item data, when the AH opens.
function Prices.RepairLegacyScanItems()
    for itemID in pairs(pendingLegacyIdentities) do Prices.RepairLegacyScanItem(itemID) end
end

local function repairLegacyScanIdentities()
    pendingLegacyIdentities = {}
    local diagnostic = root.diagnosticScanBackup20261108
    if ns.clientVersion ~= "1.60.1" or type(diagnostic) ~= "table"
        or diagnostic.reason ~= "Intermediate verification scan used display requirement as item level" then return end
    local stamp = integer(diagnostic.timestamp, 0)
    if not stamp then return end
    for key, item in pairs(market.items) do
        local identity = type(item)=="table" and item.itemKey
        if type(identity)=="table" and keyOf(key)==key and keyOf(identity)==key
            and identity.itemSuffix==0 and identity.battlePetSpeciesID==0
            and legacyScanRecord(item,stamp) then
            local pending = pendingLegacyIdentities[identity.itemID] or {timestamp=stamp,keys={}}
            pending.keys[key]=true
            pendingLegacyIdentities[identity.itemID]=pending
        end
    end
    for itemID in pairs(pendingLegacyIdentities) do
        Prices.RepairLegacyScanItem(itemID)
        if pendingLegacyIdentities[itemID] and C_Item and C_Item.RequestLoadItemDataByID then
            C_Item.RequestLoadItemDataByID(itemID)
        end
    end
end

---Bind existing histories and scopes without inventing a scan or ownership observation.
---Proven faulty diagnostic keys are archived separately, preserving their history.
function Prices.Bind(db, scope)
    root = db
    market = db.scopes[scope]
    marketScope = scope
    depthTarget, depthSnapshot = {}, nil
    market.items = type(market.items) == "table" and market.items or {}
    priceKeyCount = 0
    marketUpdatedAt = integer(market.lastFullScanAt, 0)
    for key, item in pairs(market.items) do
        priceKeyCount = priceKeyCount + 1
        local canonical=keyOf(key)
        if type(item) == "table" and canonical then
            if keyOf(item.itemKey) ~= canonical then item.itemKey=itemKeyFromKey(canonical) end
            if item.h == nil then item.h = ";" end
            if item.history == nil then item.history = "" end
            if item.scans == nil then item.scans = 0 end
            if item.market == nil then item.market = integer(item.last, 1) end
            if item.seen == nil then item.seen = integer(item.updated, 0) end
            if item.bookStatus == nil then item.bookStatus = "legacy" end
            pruneHours(item, floor(now() / 3600))
            local observed = max(integer(item.bookUpdated, 0) or 0,
                integer(item.seen, 0) or 0, integer(item.updated, 0) or 0)
            if observed > 0 and (not marketUpdatedAt or observed > marketUpdatedAt) then marketUpdatedAt = observed end
        end
    end
    repairLegacyScanIdentities()
    market.priceVersion = 1
    revise()
    maintainPrices()
    return market.items
end

function Prices.GetItems() return market and market.items or {} end
function Prices.GetMarketUpdatedAt() return marketUpdatedAt end
function Prices.GetMarketInfo()
    if not market then return nil end
    local fullScanAt = integer(market.lastFullScanFinishedAt, 0)
    return {
        scope = marketScope,
        updatedAt = marketUpdatedAt,
        fullScanAt = fullScanAt,
        scanObservedAt = integer(market.lastFullScanAt, 0),
        exhaustive = fullScanAt ~= nil and market.lastFullScanExhaustive == true,
        itemCount = Prices.Count(),
        revision = revision,
    }
end
function Prices.Get(itemKey)
    local key = keyOf(itemKey)
    local item = market and key and market.items[key]
    return type(item) == "table" and item or nil
end
function Prices.Revision() return revision end

function Prices.GetDepthTarget() return depthTarget end

function Prices.NewDepthStage()
    local absent = {}
    if depthSnapshot then
        for key in pairs(depthSnapshot.books) do absent[key] = true end
        for key in pairs(depthSnapshot.absent) do absent[key] = true end
    end
    return { books = {}, absent = absent, count = 0, bytes = 0 }
end

function Prices.StageDepth(stage, key, levels, unavailableLevels, incomplete)
    -- An observed book must never look absent, even if it exceeds the budget.
    stage.absent[key] = nil
    if stage.count >= DEPTH_KEY_LIMIT or stage.bytes >= DEPTH_BYTES_LIMIT then return end

    local prices, totalQuantity = {}, 0
    for price, quantity in pairs(levels) do
        local available = quantity - (unavailableLevels and unavailableLevels[price] or 0)
        if available > 0 then
            prices[#prices + 1] = price
            totalQuantity = totalQuantity + available
        end
    end
    sort(prices)

    -- Keep full precision without a numeric table for every commodity.
    local retained = { string.format("%.17g,%d,%d;", totalQuantity, #prices, incomplete and 0 or 1) }
    for index = 1, min(#prices, DEPTH_LEVEL_LIMIT) do
        local price = prices[index]
        local quantity = levels[price] - (unavailableLevels and unavailableLevels[price] or 0)
        retained[#retained + 1] = string.format("%.17g,%.17g;", price, quantity)
    end
    local book = table.concat(retained)
    local bytes = #book + #key
    if stage.bytes + bytes > DEPTH_BYTES_LIMIT then return end
    stage.books[key], stage.count, stage.bytes = book, stage.count + 1, stage.bytes + bytes
end

function Prices.CommitDepth(stage, timestamp, exhaustive, target)
    if not market or target ~= depthTarget or (depthSnapshot and timestamp < depthSnapshot.observedAt) then return end

    -- Keep exact presence evidence for as many prior identities as the budget allows.
    local absent, available = {}, DEPTH_KEY_LIMIT - stage.count
    for key in pairs(stage.absent) do
        if available == 0 then break end
        absent[key], available = true, available - 1
    end
    depthSnapshot = {books=stage.books, absent=absent, observedAt=timestamp, exhaustive=exhaustive == true}
end

function Prices.GetDepth(key, limit)
    local snapshot = depthSnapshot
    if not snapshot then return nil end
    local book = snapshot.books[key]
    if not book then
        if snapshot.exhaustive and snapshot.absent[key] then
            return { levels = {}, totalQuantity = 0, coveredQuantity = 0,
                observedAt = snapshot.observedAt, complete = true, truncated = false }
        end
        return nil
    end

    local total, count, complete, position = book:match("^([^,]+),(%d+),([01]);()")
    count = tonumber(count)
    local levels, covered = {}, 0
    for index = 1, min(limit, count, DEPTH_LEVEL_LIMIT) do
        local price, quantity, ending = book:match("^([^,]+),([^;]+);()", position)
        price, quantity, position = tonumber(price), tonumber(quantity), ending
        levels[index] = {price, quantity}
        covered = covered + quantity
    end
    return {levels=levels, totalQuantity=tonumber(total), coveredQuantity=covered,
        observedAt=snapshot.observedAt, complete=snapshot.exhaustive and complete=="1",
        truncated=#levels < count}
end

-- A bounded journal for consumers that depend on individual current quotes.
-- nil requires a full refresh. true entries record metadata-only revisions.
function Prices.ChangesSince(previous)
    if type(previous) ~= "number" or previous < 0 or previous > revision
        or floor(previous) ~= previous or revision - previous > CHANGE_WINDOW then return nil end
    local keys = {}
    for index = previous + 1, revision do
        local key = changes[index % CHANGE_WINDOW]
        if not key then return nil end
        if key ~= true then keys[key] = true end
    end
    return keys
end

local function recordObservation(itemKey, name, price, quantity, timestamp, source)
    local key = keyOf(itemKey)
    price, quantity = integer(price, 1), integer(quantity or 0, 0)
    timestamp = integer(timestamp or now(), 0)
    if not market or not key or not price or not quantity or not timestamp then return nil end
    local currentHour, hour = floor(now() / 3600), floor(timestamp / 3600)
    if hour < currentHour - RETENTION_HOURS + 1 then return nil end
    local item = market.items[key]
    if item ~= nil and type(item) ~= "table" then return nil end
    item = item or createItem(key, name)
    if not item then return nil end
    if type(item.h) ~= "table" and type(item.h) ~= "string" then return nil end
    item.legacyIdentityScanAt = nil -- Any positive observation invalidates absence-only repair evidence.
    if name and name ~= "" then item.name = name end
    pruneHours(item, currentHour)
    local bucket = Prices.GetHour(item, hour)
    if bucket then
        bucket[1], bucket[2] = min(bucket[1], price), max(bucket[2], price)
        bucket[3], bucket[4], bucket[5], bucket[6] = price, bucket[4] + price, bucket[5] + 1, quantity
    else
        bucket = {price, price, price, price, 1, quantity}
    end
    setHour(item, hour, bucket, item.updated and floor(item.updated / 3600))
    if not item.updated or timestamp >= item.updated then
        item.last, item.updated, item.source, item.quantity = price, timestamp, source, quantity
        item.emptySince = nil
    end
    if not marketUpdatedAt or timestamp > marketUpdatedAt then marketUpdatedAt = timestamp end
    revise(key)
    return item, timestamp
end

local function analytics(item, value, quantity, timestamp)
    -- Late responses may add history, but must not rewind the current book/EMA.
    if item.seen and timestamp < item.seen then return false end
    if value then
        item.market = item.market and min(MAX_INTEGER, floor(item.market * 0.7 + value * 0.3 + 0.5)) or value
    end
    item.seen, item.scans = timestamp, (item.scans or 0) + 1
    local history = item.history or ""
    if type(history) == "string" then
        local point = encodeHistoryPoint(timestamp, item.market, quantity)
        if point then
            local count = 0
            for _ in history:gmatch(";") do count = count + 1 end
            local first = 1
            for _ = HISTORY_LIMIT, count do first = history:find(";", first, true) + 1 end
            history = history:sub(first)
            item.history = history .. point
        end
    else
        history[#history + 1] = {t=timestamp,m=item.market,q=quantity}
        while #history > HISTORY_LIMIT do remove(history, 1) end
        item.history = history
    end
    return true
end

---Compatibility input: a minimum observation, not a full order book.
function Prices.Observe(itemKey, name, price, quantity, timestamp, source)
    local item, observedAt = recordObservation(itemKey, name, price, quantity, timestamp, source)
    if not item then return false end
    if analytics(item, integer(price, 1), integer(quantity or 0, 0), observedAt) then
        -- A summary cannot settle ownership; never reuse a previous rival quote.
        item.min, item.rivalMin, item.ownMin, item.ignoredLow = integer(price, 1), nil, nil, nil
        item.ownershipKnown = false
        item.bookStatus, item.bookUpdated, item.bookQuantity = "summary", observedAt, integer(quantity or 0, 0)
        item.bookComplete = false
    end
    return true
end

local function ownQuantity(row, quantity)
    local available = integer(row.available, 0)
    if available then return quantity - min(quantity, available), true end
    local own = integer(row.ownQuantity or row.numOwnerItems, 0)
    if own then return min(quantity, own), true end
    if type(row.owned) == "boolean" then return row.owned and quantity or 0, true end
    if type(row.isOwn) == "boolean" then return row.isOwn and quantity or 0, true end
    return 0, false
end

---Returns marketValue,minBuyout,totalQuantity,rivalMin,ownMin,ignoredLow.
---Input is never sorted/mutated. Price tiers are aggregated before outlier checks.
function Prices.Summarise(rows, reference)
    if type(rows) ~= "table" or #rows == 0 then return nil, nil, 0 end
    local byPrice, levels, totalQuantity, ownershipKnown = {}, {}, 0, true
    for index = 1, #rows do
        local row = rows[index]
        local price = type(row) == "table" and integer(row.unitPrice, 1)
        local quantity = type(row) == "table" and integer(row.quantity, 1)
        if price and quantity then
            local level = byPrice[price]
            if not level then
                level = {price=price,quantity=0,own=0,rival=0,unknown=0}
                byPrice[price], levels[#levels+1] = level, level
            end
            local own, known = ownQuantity(row, quantity)
            if not known then ownershipKnown = false end
            level.quantity = level.quantity + quantity
            level.own = level.own + own
            if known then level.rival = level.rival + quantity - own
            else level.unknown = level.unknown + quantity end
            totalQuantity = totalQuantity + quantity
        end
    end
    if #levels == 0 then return nil, nil, 0 end
    sort(levels, function(a,b) return a.price < b.price end)
    local minimum, ignoredLow, firstIndex = levels[1].price, nil, 1
    local first, second = levels[1], levels[2]
    -- Only one known rival unit can be dismissed as a lone low listing.
    if second and first.quantity == 1 and first.rival == 1 and first.price < second.price / 3
        and (not reference or reference <= 0 or first.price < reference / 3) then
        ignoredLow, firstIndex = first.price, 2
    end
    local rivalMin, ownMin
    for index = firstIndex, #levels do
        local level = levels[index]
        if not rivalMin and level.rival > 0 then rivalMin = level.price end
        if not ownMin and level.own > 0 then ownMin = level.price end
    end
    local eligibleQuantity = totalQuantity - (ignoredLow and first.quantity or 0)
    local target = max(1, floor(eligibleQuantity * 0.25 + 0.5))
    -- Incremental weighted means avoid overflowing intermediate copper*quantity.
    local taken, mean = 0, 0
    for index = firstIndex, #levels do
        local level = levels[index]
        local take = min(level.quantity, target - taken)
        if take <= 0 then break end
        mean = mean + (level.price - mean) * (take / (taken + take))
        taken = taken + take
    end
    local kept, value = 0, 0
    for index = firstIndex, #levels do
        local level = levels[index]
        if level.price >= mean * 0.3 and level.price <= mean * 3 then
            local take = min(level.quantity, target - kept)
            if take > 0 then
                value = value + (level.price - value) * (take / (kept + take))
                kept = kept + take
            end
        end
        if kept >= target then break end
    end
    return min(MAX_INTEGER, floor((kept > 0 and value or mean) + 0.5)), minimum, totalQuantity,
        rivalMin, ownMin, ignoredLow, ownershipKnown
end

---rows MUST be a complete successful response. Failed/partial books are not empty.
---Each row: {unitPrice,quantity,available?}; available is non-owned supply.
---Alternative ownership: ownQuantity/numOwnerItems or explicit owned/isOwn boolean.
function Prices.PrepareBook(itemKey, name, rows, timestamp, source)
    local key = keyOf(itemKey)
    timestamp = integer(timestamp or now(), 0)
    if not market or not key or type(rows) ~= "table" or not timestamp then return nil, "invalid-book" end
    local item = Prices.Get(itemKey)
    local prepared = {key=key,name=name,timestamp=timestamp,source=source,empty=#rows==0,target=market.items}
    if prepared.empty then return prepared end
    prepared.value, prepared.minimum, prepared.quantity, prepared.rival, prepared.own, prepared.ignored, prepared.ownershipKnown =
        Prices.Summarise(rows, item and item.market)
    if not prepared.value then return nil, "invalid-book" end
    return prepared
end

---Publish a precomputed summary; no order-book iteration/sorting occurs here.
---Callers may discard prepared summaries on cancellation without touching saves.
function Prices.ObservePrepared(prepared, bookComplete)
    if type(prepared) ~= "table" or not market or prepared.target ~= market.items then
        return false, "different-market"
    end
    local key, timestamp = prepared.key, prepared.timestamp
    local item = Prices.Get(key)
    if prepared.empty then
        item = item or createItem(key, prepared.name)
        if not item then return false, "price-capacity" end
        if item.seen and timestamp < item.seen then return false, "older-book" end
        if not lastPositiveAt(item) and item.emptySince == nil then
            item.emptySince = emptyAge(item) or timestamp
        end
        analytics(item, nil, 0, timestamp)
        item.min, item.rivalMin, item.ownMin, item.ignoredLow = nil, nil, nil, nil
        item.ownershipKnown = true
        item.bookStatus, item.bookUpdated, item.bookQuantity = "empty", timestamp, 0
        item.bookComplete = bookComplete
        if not marketUpdatedAt or timestamp > marketUpdatedAt then marketUpdatedAt = timestamp end
        revise(key)
        return true, item
    end
    local recorded, observedAt = recordObservation(key, prepared.name, prepared.minimum,
        prepared.quantity, timestamp, prepared.source)
    if not recorded then return false, "invalid-observation" end
    if analytics(recorded, prepared.value, prepared.quantity, observedAt) then
        recorded.min, recorded.rivalMin, recorded.ownMin, recorded.ignoredLow =
            prepared.minimum, prepared.rival, prepared.own, prepared.ignored
        recorded.ownershipKnown = prepared.ownershipKnown
        recorded.bookStatus, recorded.bookUpdated, recorded.bookQuantity = "fresh", observedAt, prepared.quantity
        recorded.bookComplete = bookComplete
    end
    if recorded.itemKey then Prices.RepairLegacyScanItem(recorded.itemKey.itemID) end
    return true, recorded
end

function Prices.ObserveBook(itemKey, name, rows, timestamp, source)
    local prepared, reason = Prices.PrepareBook(itemKey, name, rows, timestamp, source)
    if not prepared then return false, reason end
    return Prices.ObservePrepared(prepared)
end

function Prices.GetValue(itemKey, kind)
    local item = Prices.Get(itemKey)
    if not item then return nil end
    if kind == "min" then return item.min or (item.bookStatus == "legacy" and item.last or nil) end
    if kind == "rival" then return item.rivalMin end
    if kind == "own" then return item.ownMin end
    return item.market or item.last
end
function Prices.GetAge(itemKey)
    local item = Prices.Get(itemKey)
    return item and item.seen and now() - item.seen or nil
end
local function staleAfter()
    local settings = root and root.settings and root.settings.professions
    return max(1, tonumber(settings and settings.staleAfterSeconds) or 172800)
end
function Prices.IsStale(itemKey)
    local age = Prices.GetAge(itemKey)
    return not age or age > staleAfter()
end
function Prices.MarkScanComplete(timestamp, observedItems, exhaustive, completedAt)
    timestamp = integer(timestamp or now(), 0)
    if not market or not timestamp then return false end
    if not market.lastFullScanAt or timestamp >= market.lastFullScanAt then
        -- Absence is evidence only in a fully decoded snapshot. A failed or
        -- partial scan must not erase supply, nor may it rewind newer searches.
        if exhaustive == true and type(observedItems) == "table" then
            for key, item in pairs(market.items) do
                local latest = type(item)=="table" and max(tonumber(item.seen) or 0,
                    tonumber(item.bookUpdated) or 0, tonumber(item.updated) or 0)
                if latest and latest < timestamp and keyOf(key)==key and not observedItems[key] then
                    local identity = item.itemKey
                    local pending = type(identity)=="table" and pendingLegacyIdentities[identity.itemID]
                    local legacy = pending and pending.keys[key] and legacyScanRecord(item,pending.timestamp)
                    local cleared = Prices.ObservePrepared({key=key,name=item.name,timestamp=timestamp,
                        source="scan",empty=true,target=market.items}, true)
                    -- A scan reporting absence is not a new positive identity observation.
                    if cleared and legacy then item.legacyIdentityScanAt=item.updated end
                end
            end
        end
        market.lastFullScanAt = timestamp
        market.lastFullScanFinishedAt = integer(completedAt, 0)
        market.lastFullScanExhaustive = market.lastFullScanFinishedAt ~= nil and exhaustive == true
        if not marketUpdatedAt or timestamp > marketUpdatedAt then marketUpdatedAt = timestamp end
        revise(true)
    end
    return true
end
function Prices.NeedsScan(maxAge)
    if not market then return false end
    maxAge = max(1, tonumber(maxAge) or staleAfter())
    local current = now()
    local completed = integer(market.lastFullScanAt, 0)
    if completed and current >= completed and current - completed <= maxAge then return false end
    for key, item in pairs(market.items) do -- luacheck: ignore key
        if type(item) == "table" then
            local observed = integer(item.bookUpdated, 0) or integer(item.seen, 0) or integer(item.updated, 0)
            if observed and current >= observed and current - observed <= maxAge then return false end
        end
    end
    return true
end
function Prices.HoldsLowest(itemKey)
    local item = Prices.Get(itemKey)
    return item and item.ownershipKnown == true and item.ownMin ~= nil
        and (item.rivalMin == nil or item.ownMin < item.rivalMin) or false
end
function Prices.GetConfidence(itemKey)
    local item = Prices.Get(itemKey)
    if not item then return 0, L["从未见过"] end
    local scans = min(1, max(0, (item.scans or 0) / 5))
    local depth = min(1, max(0, (item.bookQuantity or item.quantity or 0) / 20))
    local age = min(1, max(0, 1 - (Prices.GetAge(itemKey) or huge) / staleAfter()))
    local score, weakest = scans * 0.3 + depth * 0.3 + age * 0.4, min(scans, depth, age)
    if weakest >= 0.8 then return score end
    return score, age == weakest and L["数据过期"] or (depth == weakest and L["上架量较少"] or L["扫描次数较少"])
end
function Prices.GetLiquidity(itemKey)
    local item = Prices.Get(itemKey)
    local history = item and item.history
    local drops, total, previous = 0, 0, 0
    for _, _, _, quantity in historyPoints(history) do
        local current = quantity or 0
        if previous > 0 then drops, total = drops + max(0, previous-current), total + previous end
    end
    if total == 0 then return nil end
    return min(1, drops / total)
end
function Prices.Count()
    local count = 0
    for key in pairs(Prices.GetItems()) do if key then count = count + 1 end end
    return count
end

function Prices.RemainingCapacity()
    return max(0, PRICE_KEY_LIMIT - priceKeyCount)
end
function Prices.Clear()
    if not market then return false end
    for key in pairs(market.items) do market.items[key] = nil end
    priceKeyCount = 0
    depthTarget, depthSnapshot = {}, nil
    marketUpdatedAt = integer(market.lastFullScanAt, 0)
    revise()
    return true
end
function Prices.Prune()
    local currentHour = floor(now() / 3600)
    local removed, expired = 0, 0
    for key, item in pairs(Prices.GetItems()) do
        local hours, didExpire = expireItem(key, item, currentHour)
        removed = removed + hours
        if didExpire then expired = expired + 1 end
    end
    if removed > 0 or expired > 0 then revise(true) end
    return removed, expired
end

---Sparse, original observations; analytics never overwrite the API v1 buckets.
function Prices.Trend(itemKey, days)
    local item = Prices.Get(itemKey)
    local result = {}
    if not item then return result end
    local hours = min(RETENTION_HOURS, max(1, floor((tonumber(days) or 30) * 24)))
    local currentHour = floor(now() / 3600)
    local oldest = currentHour - hours + 1
    for hour, bucket in Prices.Hours(item) do
        if integer(hour, 0) and hour >= oldest and hour <= currentHour and type(bucket) == "table"
            and integer(bucket[1], 1) and integer(bucket[2], 1) and integer(bucket[3], 1)
            and integer(bucket[4], 1) and integer(bucket[5], 1) then
            result[#result + 1] = {time=hour*3600,price=bucket[3],min=bucket[1],max=bucket[2],
                average=bucket[4]/bucket[5],count=bucket[5],quantity=integer(bucket[6], 0)}
        end
    end
    sort(result, function(left,right) return left.time < right.time end)
    return result
end

---Both UI charts use real minimum observations, never the market-value EMA.
---Daily points retain the last observed hour; missing days remain absent.
function Prices.ChartTrend(itemKey, days)
    if days ~= 7 and days ~= 30 then days = 1 end
    local ending = now()
    local first = ending - 86400
    local calendar = ns.Date or date
    if days > 1 then
        local function midnight(timestamp)
            local parts = calendar("*t", timestamp)
            parts.hour, parts.min, parts.sec, parts.isdst = 0, 0, 0, nil
            return (ns.Time or time)(parts)
        end
        first = midnight(ending)
        for day = 2, days do first = midnight(first - 1) end -- luacheck: ignore day
    end
    local result, lastDay = {}, nil
    -- Read the retained hours before applying the calendar window. A local
    -- daylight-saving transition need not contain exactly 24 hours.
    for index, point in ipairs(Prices.Trend(itemKey, days == 1 and 1 or 30)) do -- luacheck: ignore index
        if point.time >= first and point.time <= ending then
            point.period = days == 1 and "hour" or "day"
            local day = days > 1 and calendar("%Y-%m-%d", point.time) or nil
            if day and day == lastDay then result[#result] = point
            else result[#result + 1] = point end
            lastDay = day
        end
    end
    return result, first, ending
end

function Prices.BestHours(itemKey)
    local days, hours, result = {}, {}, {}
    local calendar = ns.Date or date
    for index, point in ipairs(Prices.Trend(itemKey, 30)) do -- luacheck: ignore index
        local dayKey = calendar("%Y-%m-%d", point.time)
        local day = days[dayKey]
        if not day then day = {sum=0,count=0,points={}}; days[dayKey] = day end
        day.sum, day.count = day.sum + point.average, day.count + 1
        day.points[#day.points+1] = {hour=tonumber(calendar("%H", point.time)),price=point.average}
    end
    for dayKey, day in pairs(days) do
        local baseline = day.sum / day.count
        for index, point in ipairs(day.points) do -- luacheck: ignore index
            local hour = hours[point.hour]
            if not hour then hour = {sum=0,ratioSum=0,count=0,dates={}}; hours[point.hour] = hour end
            hour.sum, hour.ratioSum = hour.sum + point.price, hour.ratioSum + point.price / baseline
            hour.count = hour.count + 1
            hour.dates[dayKey] = true
        end
    end
    for clockHour, hour in pairs(hours) do
        local observedDays = 0
        for dayKey in pairs(hour.dates) do if dayKey then observedDays = observedDays + 1 end end
        result[#result+1] = {hour=clockHour,ratio=hour.ratioSum/hour.count,
            price=hour.sum/hour.count,days=observedDays}
    end
    sort(result, function(left,right)
        if left.ratio == right.ratio then return left.hour < right.hour end
        return left.ratio < right.ratio
    end)
    return result
end
