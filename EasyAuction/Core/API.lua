-- luacheck: ignore addonName
local addonName, ns = ...
local type, rawget, tonumber, pairs, ipairs = type, rawget, tonumber, pairs, ipairs
local floor, sort, match = math.floor, table.sort, string.match
local issecretvalue, canaccesstable, time = issecretvalue, canaccesstable, time
local API = { version = 1 }
local MAX_INTEGER = 9007199254740991
_G.EasyAuctionAPI = API

local function readable(value)
    return not issecretvalue or not issecretvalue(value)
end

local function readableTable(value)
    return readable(value) and type(value) == "table" and (not canaccesstable or canaccesstable(value))
end

local function integer(value, minimum)
    if not readable(value) or type(value) ~= "number" then return nil end
    if value ~= value or value < minimum or value > MAX_INTEGER or floor(value) ~= value then return nil end
    return value
end

local function text(value)
    if readable(value) and type(value) == "string" then return value end
end

local function optionalInteger(value)
    if not readable(value) then return nil end
    if value == nil then return 0 end
    return integer(value, 0)
end

local function identity(item)
    if not readable(item) then return nil end
    if type(item) == "number" then
        item = { itemID = item }
    elseif type(item) == "string" then
        if #item > 80 then return nil end
        local id, level, suffix, species = match(item, "^(%d+):(%d+):(%d+):(%d+)$")
        if not id then return nil end
        item = { itemID = tonumber(id), itemLevel = tonumber(level), itemSuffix = tonumber(suffix),
            battlePetSpeciesID = tonumber(species) }
    end
    if not readableTable(item) then return nil end
    local id = integer(rawget(item, "itemID"), 1)
    local level = optionalInteger(rawget(item, "itemLevel"))
    local suffix = optionalInteger(rawget(item, "itemSuffix"))
    local species = optionalInteger(rawget(item, "battlePetSpeciesID"))
    if not id or not level or not suffix or not species then return nil end
    return { itemID = id, itemLevel = level, itemSuffix = suffix, battlePetSpeciesID = species }
end

---True when the current market's saved database is initialized.
function API.IsReady()
    return ns.resetting ~= true and ns.Store ~= nil and ns.Store.GetDB() ~= nil
end

local function lookup(item)
    if not API.IsReady() then return nil, "not-ready" end
    local itemKey = identity(item)
    if not itemKey then return nil, "invalid-item" end
    local key = ns.Store.Key(itemKey)
    return { key = key, itemKey = itemKey }, ns.Store.GetItems()[key]
end

local function copyQuote(result, entry, price, updated)
    local quantity = integer(entry.quantity, 0)
    if quantity == nil and price and updated and readable(entry.h)
        and (type(entry.h) == "string" or readableTable(entry.h)) then
        local bucket = ns.Prices.GetHour(entry, floor(updated / 3600))
        if readableTable(bucket) and integer(bucket[3], 1) == price then quantity = integer(bucket[6], 0) end
    end
    result.name, result.price, result.quantity = text(entry.name), price, quantity
    result.updated, result.source = updated, text(entry.source)
    return result
end

---@param item number|string|table Exact auction item identity; not an item link.
---@return table|nil snapshot
---@return string|nil errorCode
function API.GetLatest(item)
    local result, entry = lookup(item)
    if not result then return nil, entry end
    if not readableTable(entry) then return nil, "no-data" end
    local price, updated = integer(entry.last, 1), integer(entry.updated, 0)
    if not price or not updated then return nil, "no-data" end
    return copyQuote(result, entry, price, updated)
end

function API.GetRecord(item)
    local result, entry = lookup(item)
    if not result then return nil, entry end
    if not readableTable(entry) then return nil, "no-data" end
    copyQuote(result, entry, integer(entry.last, 1), integer(entry.updated, 0))
    result.min, result.market = integer(entry.min, 1), integer(entry.market, 1)
    result.rivalMin, result.ownMin = integer(entry.rivalMin, 1), integer(entry.ownMin, 1)
    result.seen, result.scans = integer(entry.seen, 0), integer(entry.scans, 0)

    local status = text(entry.bookStatus)
    if status == "fresh" or status == "empty" then
        result.bookStatus = status
        result.bookQuantity, result.bookUpdated = integer(entry.bookQuantity, 0), integer(entry.bookUpdated, 0)
        local complete = entry.bookComplete
        if readable(complete) and type(complete) == "boolean" then result.bookComplete = complete end
    elseif status == "summary" then
        result.bookStatus, result.bookComplete = status, false
    else
        result.bookStatus = "legacy"
    end
    return result
end

function API.GetDepth(item, limit)
    local identitySnapshot, entry = lookup(item)
    if not identitySnapshot then return nil, entry end
    if not readable(limit) then return nil, "invalid-limit" end
    if limit == nil then limit = 20 end
    limit = integer(limit, 1)
    if not limit then return nil, "invalid-limit" end

    local depth = ns.Prices.GetDepth(identitySnapshot.key, limit)
    if not depth then return nil, "no-data" end
    depth.key, depth.itemKey = identitySnapshot.key, identitySnapshot.itemKey
    return depth
end

function API.GetMarketInfo()
    if not API.IsReady() then return nil, "not-ready" end
    return ns.Prices.GetMarketInfo()
end

function API.GetRevision()
    if not API.IsReady() then return nil, "not-ready" end
    return ns.Prices.Revision()
end

local resolvedRevision, resolvedKeys
local function resolveKeys(items)
    local keys = {}
    for key, entry in pairs(items) do
        local itemKey = text(key) and readableTable(entry) and identity(key)
        if itemKey and ns.Store.Key(itemKey) == key then
            local best = keys[itemKey.itemID]
            local updated = integer(entry.updated, 0) or integer(entry.seen, 0) or 0
            local previous = best and items[best]
            local bestTime = previous and (integer(previous.updated, 0) or integer(previous.seen, 0) or 0)
            if not bestTime or updated > bestTime or (updated == bestTime and key < best) then
                keys[itemKey.itemID] = key
            end
        end
    end
    return keys
end

function API.ResolveItemKey(itemID)
    if not API.IsReady() then return nil, "not-ready" end
    itemID = integer(itemID, 1)
    if not itemID then return nil, "invalid-item" end
    local revision = ns.Prices.Revision()
    if revision ~= resolvedRevision then
        resolvedKeys = resolveKeys(ns.Store.GetItems())
        resolvedRevision = revision
    end
    local key = resolvedKeys[itemID]
    if not key then return nil, "no-data" end
    return identity(key)
end

function API.GetSettings()
    if not API.IsReady() then return nil, "not-ready" end
    local settings = ns.ProfessionSettings
    return { auctionCut = settings.Get("auctionCut"), staleAfterSeconds = settings.Get("staleAfterSeconds") }
end

---Returns detached sale facts with identities that survive reloads and invoice enrichment.
function API.GetSalesLedger()
    if not API.IsReady() then return nil, "not-ready" end
    local engine = ns.ProfessionEngine
    if not engine or not engine.db or engine.db ~= ns.Store.GetDB().professions or not engine.Sales then
        return nil, "not-ready"
    end
    local db = engine.Sales.PrepareLedger()
    local records = {}
    for _, record in ipairs(db.sales) do
        if readableTable(record) then
            local itemKey = identity(record.itemKey)
            records[#records + 1] = {
                transactionID = text(record.transactionID), character = text(record.character),
                name = text(record.name) or text(record.itemName), source = text(record.source),
                itemID = integer(record.itemID, 1) or (itemKey and itemKey.itemID), itemKey = itemKey,
                quantity = integer(record.quantity, 1), at = integer(record.at, 0),
                gross = record.invoiceVersion and integer(record.gross, 1) or nil,
                net = integer(record.net, 0), amount = integer(record.amount, 0),
                cut = integer(record.cut, 0), deposit = integer(record.deposit, 0),
                auctionID = integer(record.auctionID, 1), house = text(record.house),
                quantityEstimated = readable(record.quantityEstimated) and record.quantityEstimated == true,
                timeEstimated = not record.invoiceVersion or (readable(record.timeEstimated) and record.timeEstimated == true),
                estimated = readable(record.estimated) and record.estimated == true,
            }
        end
    end
    return {sourceLedgerID = db.sourceLedgerID, records = records, observedAt = (ns.Now or time)()}
end

function API.GetAge(item)
    local result, entry = lookup(item)
    if not result then return nil, entry end
    if not readableTable(entry) then return nil, "no-data" end
    local seen = integer(entry.seen, 0) or integer(entry.updated, 0)
    if not seen then return nil, "no-data" end
    return math.max(0, (ns.Now or time)() - seen)
end

function API.IsStale(item)
    local age, reason = API.GetAge(item)
    if reason == "no-data" then return true end
    if not age then return nil, reason end
    return age > ns.ProfessionSettings.Get("staleAfterSeconds")
end

local function historyPoint(hour, bucket)
    if not readableTable(bucket) then return nil end
    local minimum, maximum, price = integer(bucket[1], 1), integer(bucket[2], 1), integer(bucket[3], 1)
    local sum, count = integer(bucket[4], 1), integer(bucket[5], 1)
    if not minimum or not maximum or not price or not sum or not count then return nil end
    return { time = hour * 3600, price = price, min = minimum, max = maximum,
        average = sum / count, count = count, quantity = integer(bucket[6], 0) }
end

---@param item number|string|table Exact auction item identity.
---@param days number|nil Integer 1..30; omitted means 30.
---@return table|nil history
---@return string|nil errorCode
function API.GetHistory(item, days)
    local result, entry = lookup(item)
    if not result then return nil, entry end
    if not readable(days) then return nil, "invalid-days" end
    if days == nil then days = 30 end
    days = integer(days, 1)
    if not days or days > 30 then return nil, "invalid-days" end
    if not readableTable(entry) or not readable(entry.h)
        or (type(entry.h) ~= "string" and not readableTable(entry.h)) then return nil, "no-data" end
    local currentHour = floor((ns.Now or time)() / 3600)
    local oldest, points = currentHour - days * 24 + 1, {}
    for hour, bucket in ns.Prices.Hours(entry) do
        if integer(hour, 0) and hour >= oldest and hour <= currentHour then
            local point = historyPoint(hour, bucket)
            if point then points[#points + 1] = point end
        end
    end
    if #points == 0 then return nil, "no-data" end
    sort(points, function(left, right) return left.time < right.time end)
    result.name, result.days, result.points = text(entry.name), days, points
    return result
end

local function refreshShoppingLists()
    if ns.UI and ns.UI.Refresh then ns.UI.Refresh() end
end

---Returns detached snapshots of the current market's shopping lists, ordered by ID.
---@return table[]|nil lists
---@return string|nil errorCode
function API.GetShoppingLists()
    if not API.IsReady() then return nil, "not-ready" end
    local lists = {}
    for _, list in ipairs(ns.Store.GetLists()) do
        local items = {}
        for _, entry in pairs(list.items or {}) do
            if readableTable(entry) then
                local itemKey = identity(entry.itemKey)
                local quantity = integer(entry.quantity, 0)
                if itemKey and quantity then
                    local key = ns.Store.Key(itemKey)
                    items[key] = {
                        key = key, itemKey = itemKey, name = text(entry.name), quantity = quantity,
                        maxUnitPrice = integer(entry.maxUnitPrice, 1),
                        quantityMode = entry.quantityMode == "required" and "required" or "target",
                        includeInRestock = entry.includeInRestock ~= false,
                    }
                end
            end
        end
        lists[#lists + 1] = { id = list.id, name = list.name, temporary = list.temporary == true, items = items }
    end
    return lists
end

---Creates a shopping list and returns its numeric ID.
---@param name string
---@param temporary boolean|nil True for a list cleared when the market database is reinitialized.
---@return number|nil listID
---@return string|nil errorCode
function API.CreateShoppingList(name, temporary)
    if not API.IsReady() then return nil, "not-ready" end
    if not readable(temporary) or (temporary ~= nil and type(temporary) ~= "boolean") then
        return nil, "invalid-temporary"
    end
    local list = ns.Store.CreateList(text(name), temporary)
    if not list then return nil, "invalid-name" end
    refreshShoppingLists()
    return list.id
end

---@param listID number
---@param item number|string|table Exact auction item identity.
---@param quantity number Sets the total quantity; zero removes the entry.
---@param maxUnitPrice number|nil Copper; nil preserves the cap, zero clears it.
---@param name string|nil Display name; nil preserves the stored name.
---@return true|nil success
---@return string|nil errorCode
function API.SetShoppingListItem(listID, item, quantity, maxUnitPrice, name)
    if not API.IsReady() then return nil, "not-ready" end
    listID = integer(listID, 1)
    if not listID then return nil, "invalid-list-id" end
    local list = ns.Store.GetList(listID)
    if not list then return nil, "list-not-found" end
    local itemKey = identity(item)
    if not itemKey then return nil, "invalid-item" end
    quantity = integer(quantity, 0)
    if not quantity then return nil, "invalid-quantity" end
    if not readable(maxUnitPrice) or (maxUnitPrice ~= nil and not integer(maxUnitPrice, 0)) then
        return nil, "invalid-max-unit-price"
    end
    if not readable(name) or (name ~= nil and (not text(name) or not match(name, "%S"))) then
        return nil, "invalid-name"
    end

    local key = ns.Store.Key(itemKey)
    local current = list.items[key]
    if ns.Market and ns.Market.IsShoppingListPurchaseActive(list, key) then
        return nil, "list-busy"
    end
    if maxUnitPrice == nil and current then maxUnitPrice = current.maxUnitPrice end
    if maxUnitPrice == 0 then maxUnitPrice = nil end
    if not ns.Store.SetListItem(listID, itemKey, name, quantity, maxUnitPrice) then
        return nil, "write-failed"
    end
    refreshShoppingLists()
    return true
end

---Opens the shopping tab at the requested list while the auction house is open.
---@param listID number
---@return true|nil success
---@return string|nil errorCode
function API.OpenShoppingList(listID)
    if not API.IsReady() then return nil, "not-ready" end
    if ns.open ~= true then return nil, "auction-house-closed" end
    listID = integer(listID, 1)
    if not listID then return nil, "invalid-list-id" end
    local list = ns.Store.GetList(listID)
    if not list then return nil, "list-not-found" end
    if not ns.UI or not ns.UI.Open or not ns.UI.Open("buy", list) then
        return nil, "ui-unavailable"
    end
    return true
end

---Deletes a temporary list from the current market.
---@param listID number
---@return true|nil success
---@return string|nil errorCode
function API.DeleteTemporaryShoppingList(listID)
    if not API.IsReady() then return nil, "not-ready" end
    listID = integer(listID, 1)
    if not listID then return nil, "invalid-list-id" end
    local list = ns.Store.GetList(listID)
    if not list then return nil, "list-not-found" end
    if list.temporary ~= true then return nil, "list-not-temporary" end
    if ns.Market and ns.Market.IsShoppingListPurchaseActive(list) then return nil, "list-busy" end
    if not ns.Store.DeleteList(listID) then return nil, "list-not-found" end
    if ns.Market then ns.Market.CancelShoppingListRefresh(listID) end
    if ns.UI and ns.UI.OnShoppingListDeleted then ns.UI.OnShoppingListDeleted(list) end
    return true
end
