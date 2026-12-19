-- Auction history uses server purchase receipts and buyer/seller invoices.
-- Owned listings help identify items and quantities from seller invoices.
local _, ns = ...
local E, L = ns.ProfessionEngine, ns.L
local S = {}
E.Sales = S

local C_Item, C_AuctionHouse, C_Map = C_Item, C_AuctionHouse, C_Map
local GetInboxInvoiceInfo, GetInboxHeaderInfo = GetInboxInvoiceInfo, GetInboxHeaderInfo
local GetInboxItem, GetInboxItemLink = GetInboxItem, GetInboxItemLink
local UnitFactionGroup = UnitFactionGroup
local DAY, MAIL_LIFETIME, EXPIRY_SLACK = 86400, 30 * 86400, 3600
local SESSION_EXPIRY_SLACK = 5
local MAX_TRADES = 2000
local NEUTRAL_MAPS = {[1434] = true, [1446] = true, [1452] = true}
local requested = {}
local mailboxExpiries = {}

local function allocateSaleID(row)
    row.transactionID = "sale:" .. string.format("%.0f", E.db.nextSaleTransactionID)
    E.db.nextSaleTransactionID = E.db.nextSaleTransactionID + 1
end

-- Identity metadata is persisted once; exporting never exposes the saved tables.
function S.PrepareLedger()
    local db = E.db
    if type(db.sourceLedgerID) ~= "string" or db.sourceLedgerID == "" then
        db.sourceLedgerID = string.format("ea-sales:%.0f:%08x:%08x", E.Now(),
            math.random(1, 2147483647), math.random(1, 2147483647))
    end
    db.nextSaleTransactionID = E.Integer(db.nextSaleTransactionID, 1) or 1
    local used = {}
    for _, row in ipairs(db.sales) do
        if type(row) == "table" then
            local id = row.transactionID
            if type(id) == "string" and id ~= "" and not used[id] then
                used[id] = true
                local sequence = E.Integer(id:match("^sale:(%d+)$"), 1)
                if sequence then db.nextSaleTransactionID = math.max(db.nextSaleTransactionID, sequence + 1) end
            else
                row.transactionID = nil
            end
        end
    end
    for _, row in ipairs(db.sales) do
        if type(row) == "table" and not row.transactionID then allocateSaleID(row) end
    end
    return db
end

local function invoiceKey(name, counterparty, gross, deposit, cut)
    return table.concat({name, tostring(counterparty), tostring(gross), tostring(deposit), tostring(cut)}, "\031")
end

local function itemData(reference)
    if not reference or not C_Item or not C_Item.GetItemInfoInstant then return end
    local ok, id, name, _, _, _, classID = pcall(C_Item.GetItemInfoInstant, reference)
    if ok and E.Integer(id, 1) then return id, name, E.Integer(classID, 0) end
end

local function itemIdentity(key, itemID)
    if key then return table.concat({key.itemID, key.itemSuffix or 0, key.itemLevel or 0,
        key.battlePetSpeciesID or 0}, ":") end
    if itemID then return itemID .. ":0:0:0" end
end

local function factionHouse()
    local faction = E.Call(UnitFactionGroup, "player")
    if faction == "Alliance" or faction == "Horde" then return faction end
    return "Faction"
end

local function saleHouse(gross, cut, commodity)
    if ns.clientVersion ~= "1.60.1" then return commodity == true and "Regional" or "Shared" end
    if not gross or not cut or cut <= 0 then return "Unknown" end
    -- Allow for the copper rounding of the faction and neutral cuts.
    local factionRate = math.abs(cut - gross * 0.05) < 1
    local neutralRate = math.abs(cut - gross * 0.15) < 1
    if factionRate == neutralRate then return "Unknown" end
    if neutralRate then return "Neutral" end
    return factionHouse()
end

local function purchaseHouse(commodity)
    if ns.clientVersion ~= "1.60.1" then return commodity and "Regional" or "Shared" end
    local map = C_Map and E.Call(C_Map.GetBestMapForUnit, "player")
    if not map then return "Unknown" end
    for _ = 1, 10 do
        if NEUTRAL_MAPS[map] then return "Neutral" end
        local info = E.Call(C_Map.GetMapInfo, map)
        map = info and info.parentMapID
        if not map or map == 0 then break end
    end
    return factionHouse()
end

local function trimHistory(rows)
    while #rows > MAX_TRADES do table.remove(rows, 1) end
end

local function samePurchaseItem(receipt, invoice)
    if receipt.itemID and invoice.itemID and receipt.itemID ~= invoice.itemID then return false end
    if receipt.itemKey and (receipt.itemKey.itemSuffix or 0) ~= 0 then return receipt.name == invoice.name end
    return receipt.itemID ~= nil and receipt.itemID == invoice.itemID or receipt.name == invoice.name
end

local function coveredByReceipt(rows, invoice)
    local best, bestDistance, exactMatch
    for index = #rows, 1, -1 do
        local receipt = rows[index]
        if receipt.character == E.character and receipt.source == "purchase-confirmation"
            and samePurchaseItem(receipt, invoice) then
            local distance = math.abs(receipt.at - invoice.at)
            local paid = receipt.total - (receipt.mailTotal or 0)
            local quantity = receipt.quantity - (receipt.mailQuantity or 0)
            local exact = invoice.total == paid and (not invoice.quantity or invoice.quantity == quantity)
            local part = receipt.commodity and invoice.quantity and invoice.quantity < quantity and invoice.total < paid
            if distance <= EXPIRY_SLACK and (exact or part) and
                (not best or (exact and not exactMatch) or (exact == exactMatch and distance < bestDistance)) then
                best, bestDistance, exactMatch = receipt, distance, exact
            end
        end
    end
    if not best then return false end
    best.mailTotal = (best.mailTotal or 0) + invoice.total
    best.mailQuantity = exactMatch and best.quantity or (best.mailQuantity or 0) + invoice.quantity
    return true
end

function S.RecordPurchase(entry, quantity, total)
    local key = type(entry) == "table" and entry.itemKey
    local id = type(key) == "table" and E.Integer(key.itemID, 1)
    if not id or not E.Integer(quantity, 1) or not E.Integer(total, 1) then return end
    local link = type(entry.link) == "string" and entry.link or nil
    local info = C_AuctionHouse and E.Call(C_AuctionHouse.GetItemKeyInfo, key)
    local name = link and link:match("|h%[(.-)%]|h") or (info and info.itemName) or entry.name or E.ItemName(id)
    local now, rows = E.Now(), E.db.purchases
    local row, distance
    -- The mailbox can update before a delayed purchase receipt. Replace an
    -- exact, just-observed invoice in place to keep it at one transaction.
    for index = #rows, 1, -1 do
        local mail = rows[index]
        if mail.character == E.character and mail.source == "mail-invoice" and mail.observedAt >= now - 120
            and mail.total == total and (not mail.quantity or mail.quantity == quantity)
            and samePurchaseItem({itemID = id, itemKey = key, name = name}, mail) then
            local delta = math.abs(mail.at - now)
            if delta <= 120 and (not distance or delta < distance) then row, distance = mail, delta end
        end
    end
    if row then row.mailTotal, row.mailQuantity = total, quantity
    else row = {}; rows[#rows + 1] = row end
    row.kind, row.source, row.character = "bought", "purchase-confirmation", E.character
    row.at, row.timeEstimated, row.observedAt = now, nil, nil
    row.name, row.itemID, row.link = name, id, link or row.link
    row.itemKey = {itemID = id, itemLevel = key.itemLevel, itemSuffix = key.itemSuffix,
        battlePetSpeciesID = key.battlePetSpeciesID}
    row.quantity, row.total, row.commodity = quantity, total, entry.isCommodity == true
    row.house = purchaseHouse(row.commodity)
    trimHistory(rows)
    E.Changed()
end

function S.ObserveListing(row, now, sold)
    local id, key = E.Integer(row.auctionID, 1), row.itemKey
    local quantity = E.Integer(row.quantity, 1)
    local price = E.Integer(sold and row.bidAmount or row.buyoutAmount, 1)
    if not (id and type(key) == "table" and E.Integer(key.itemID, 1) and quantity and price) then return end
    local listings = E.current.saleListings or {}
    E.current.saleListings = listings
    local previous = listings[id]
    local link = type(row.itemLink) == "string" and row.itemLink or (previous and previous.link)
    local info = C_AuctionHouse and E.Call(C_AuctionHouse.GetItemKeyInfo, key)
    local name = link and link:match("|h%[(.-)%]|h") or (previous and previous.name)
        or (info and info.itemName) or (C_Item and E.Call(C_Item.GetItemNameByID, key.itemID))
    if type(name) ~= "string" or name == "" then return end
    local commodity = info and info.isCommodity
    if commodity == nil and previous then commodity = previous.commodity end
    listings[id] = { key = {itemID = key.itemID, itemLevel = key.itemLevel, itemSuffix = key.itemSuffix,
            battlePetSpeciesID = key.battlePetSpeciesID}, link = link, name = name, quantity = quantity,
        price = price, commodity = commodity, firstSeen = previous and previous.firstSeen or now, seen = now, sold = sold }
end

function S.PruneListings(now)
    for id, listing in pairs(E.current.saleListings or {}) do
        if listing.seen < now - MAIL_LIFETIME - 3 * DAY then E.current.saleListings[id] = nil end
    end
end

local function findListing(name, gross, quantity, deliveredAt)
    if not gross then return end
    local first, signature, inferred, firstID, matches
    for auctionID, listing in pairs(E.current.saleListings or {}) do
        if listing.name == name and listing.firstSeen <= deliveredAt + EXPIRY_SLACK
            and listing.seen >= deliveredAt - 3 * DAY then
            local possible
            if listing.sold or listing.commodity == false or listing.quantity == 1 then
                if gross == listing.price then possible = listing.quantity end
            elseif listing.commodity == true and gross % listing.price == 0 then
                local count = gross / listing.price
                if count <= listing.quantity then possible = count end
            end
            if possible and (not quantity or quantity == possible) then
                matches = (matches or 0) + 1
                local identity = itemIdentity(listing.key)
                if first and signature ~= identity then return end
                if not first then
                    first, signature, inferred = listing, identity, possible
                    firstID = E.Integer(auctionID, 1)
                elseif inferred ~= possible then
                    inferred = false
                end
            end
        end
    end
    return first, inferred or nil, matches == 1 and firstID or nil
end

local function buyerAttachment(index, attachmentCount)
    if not GetInboxItem then return end
    local itemID, quantity, link
    for slot = 1, 16 do
        local ok, _, id, _, count, _, _, currency = pcall(GetInboxItem, index, slot)
        if ok and not currency and E.Integer(id, 1) then
            if itemID and itemID ~= id then return end
            itemID = id
            link = link or E.Call(GetInboxItemLink, index, slot)
            quantity = (quantity or 0) + (E.Integer(count, 1) or 0)
            attachmentCount = attachmentCount and attachmentCount - 1
            if attachmentCount == 0 then break end
        end
    end
    return itemID, E.Integer(quantity, 1), link
end

local function readInvoice(index, now)
    -- Blizzard's mail frame uses bid as the amount paid, including buyouts.
    -- Quantity is the eleventh result. The twelfth is a commerce flag.
    local ok, kind, name, counterparty, bid, buyout, deposit, cut, _, _, _, count = pcall(GetInboxInvoiceInfo, index)
    if not ok or (kind ~= "seller" and kind ~= "buyer") or type(name) ~= "string" or name == "" then return end
    local header, _, _, _, _, money, _, daysLeft, attachments = pcall(GetInboxHeaderInfo, index)
    if not header or type(daysLeft) ~= "number" or not (daysLeft > 0 and daysLeft <= 31) then return end
    local gross, amount = E.Integer(bid, 1), E.Integer(money, 1)
    local expires = math.floor(now + daysLeft * DAY + 0.5)
    local at = math.min(now, expires - MAIL_LIFETIME)
    local invoiceQuantity = E.Integer(count, 1)
    if kind == "buyer" then
        if not gross then return end
        local itemID, quantity, link = buyerAttachment(index, E.Integer(attachments, 1))
        return {kind = "bought", name = name, total = gross, quantity = invoiceQuantity or quantity,
            invoiceQuantity = invoiceQuantity,
            itemID = itemID or itemData(link or name), link = link, at = at, expires = expires,
            fingerprint = "\030buyer\031" .. invoiceKey(name, counterparty, gross)}
    end
    local paidDeposit, fee = E.Integer(deposit, 0), E.Integer(cut, 0)
    if not gross and amount and paidDeposit and fee then gross = E.Integer(amount - paidDeposit + fee, 1) end
    if not gross and not amount then return end
    if gross and fee and fee > gross then fee = nil end
    local net = gross and fee and gross - fee or nil
    return {
        fingerprint = invoiceKey(name, counterparty, gross, paidDeposit, fee),
        legacyKey = table.concat({name, tostring(counterparty), tostring(bid), tostring(buyout), tostring(deposit)}, "|"),
        legacyGross = tonumber(buyout) or tonumber(bid),
        expires = expires, at = at, name = name,
        quantity = invoiceQuantity, invoiceQuantity = invoiceQuantity, gross = gross, net = net,
        cut = fee, deposit = paidDeposit,
        amount = amount or (net and paidDeposit and net + paidDeposit), estimated = amount == nil,
    }
end

local function writeInvoice(invoice, row)
    local listing, inferred, auctionID = findListing(invoice.name, invoice.gross, invoice.quantity, invoice.at)
    local itemID = listing and listing.key.itemID or row.itemID or itemData(invoice.name)
    local single = itemID and C_Item and E.Call(C_Item.GetItemMaxStackSizeByID, itemID) == 1
    local quantity = invoice.quantity or inferred or (single and 1) or row.quantity
    if not row.transactionID then allocateSaleID(row) end
    row.kind, row.source, row.invoiceVersion = "sold", "mail-invoice", 2
    row.name, row.itemName, row.character = invoice.name, invoice.name, E.character
    row.at, row.timeEstimated = invoice.at, true
    row.itemID = itemID or row.itemID
    row.itemKey, row.link = listing and listing.key or row.itemKey, listing and listing.link or row.link
    if listing then row.auctionID = auctionID end
    row.quantity, row.quantityEstimated = quantity,
        quantity ~= nil and invoice.quantity == nil and (row.quantity == nil or row.quantityEstimated == true)
    row.gross, row.net, row.cut, row.deposit = invoice.gross, invoice.net, invoice.cut, invoice.deposit
    row.amount, row.estimated = invoice.amount, invoice.estimated
    row.house = saleHouse(invoice.gross, invoice.cut, listing and listing.commodity)
end

local function pruneSeen(seen, now)
    for key, anchors in pairs(seen) do
        local last = 0
        for _, anchor in ipairs(anchors) do
            if anchor[1] >= now - EXPIRY_SLACK then
                last = last + 1
                anchors[last] = anchor
            end
        end
        for index = #anchors, last + 1, -1 do anchors[index] = nil end
        if last == 0 then seen[key] = nil end
    end
end

local function matchOccurrences(invoices, anchors)
    local used = {}
    -- Reserve one anchor for one message. Match exact expiries first so a
    -- nearby older message cannot take a newer message's known occurrence.
    for _, slack in ipairs({0, EXPIRY_SLACK}) do
        for _, invoice in ipairs(invoices) do
            if not invoice.matched then
                local best, nearest
                for index, anchor in ipairs(anchors) do
                    local current = mailboxExpiries[anchor]
                    local distance = math.abs((current or anchor[1]) - invoice.expires)
                    local allowance = current and math.min(slack, SESSION_EXPIRY_SLACK) or slack
                    if not used[index] and distance <= allowance and (not nearest or distance < nearest)
                        and (not anchor[2] or not invoice.invoiceQuantity or anchor[2] == invoice.invoiceQuantity) then
                        best, nearest = index, distance
                    end
                end
                if best then
                    used[best], invoice.matched, invoice.anchor = true, true, anchors[best]
                    mailboxExpiries[anchors[best]] = invoice.expires
                end
            end
        end
    end
end

local function legacyMatch(invoice, legacy, legacyAt)
    local count = legacy and legacy[invoice.legacyKey]
    if not count or count < 1 or not invoice.amount or invoice.at > legacyAt + EXPIRY_SLACK then return end
    local candidates = E.db.sales
    for index = #candidates, 1, -1 do
        local row = candidates[index]
        if not row.invoiceVersion and row.character == E.character and (row.name or row.itemName) == invoice.name
            and row.amount == invoice.amount and row.gross == invoice.legacyGross
            and row.at and row.at >= invoice.at - EXPIRY_SLACK
            and row.at <= legacyAt then
            legacy[invoice.legacyKey] = count > 1 and count - 1 or nil
            return row
        end
    end
end

function S.OpenMailbox()
    -- The countdown may jump between visits. Within an uninterrupted visit
    -- a distinct expiry can identify a later identical sale even after loot.
    mailboxExpiries = {}
end

function S.ReadInbox(count, now)
    if not GetInboxInvoiceInfo or not GetInboxHeaderInfo then return end
    S.PrepareLedger()
    local current = E.current
    local seen, legacy = current.saleMailSeen or {}, current.mailSeen
    local legacyAt = current.saleLegacyAt or current.mailAt or now
    if legacy and now > legacyAt + MAIL_LIFETIME + EXPIRY_SLACK then legacy = nil end
    local byKey, ordered = {}, {}
    pruneSeen(seen, now)
    for index = 1, count do
        local invoice = readInvoice(index, now)
        if invoice then
            local group = byKey[invoice.fingerprint] or {}
            group[#group + 1], byKey[invoice.fingerprint] = invoice, group
            ordered[#ordered + 1] = invoice
        end
    end
    for key, invoices in pairs(byKey) do
        if seen[key] then matchOccurrences(invoices, seen[key]) end
    end
    local sales, purchases = E.db.sales, E.db.purchases
    local salesByID = {}
    for _, row in ipairs(sales) do salesByID[row.transactionID] = row end
    -- The inbox is newest first. Append in the opposite order so retention
    -- keeps the newest entries even when an entire inbox is first captured.
    for index = #ordered, 1, -1 do
        local invoice = ordered[index]
        if not invoice.matched then
            local anchors = seen[invoice.fingerprint] or {}
            -- Remaining buyer attachments can shrink as the mail is looted.
            local anchor = {invoice.expires, invoice.invoiceQuantity}
            anchors[#anchors + 1], seen[invoice.fingerprint] = anchor, anchors
            mailboxExpiries[anchor] = invoice.expires
            if invoice.kind == "bought" then
                if not coveredByReceipt(purchases, invoice) then
                    purchases[#purchases + 1] = {kind = "bought", source = "mail-invoice", character = E.character,
                        name = invoice.name, itemID = invoice.itemID, link = invoice.link, quantity = invoice.quantity,
                        total = invoice.total, at = invoice.at, timeEstimated = true, observedAt = now, house = "Unknown"}
                end
            else
                local row = legacyMatch(invoice, legacy, legacyAt)
                if not row then row = {}; sales[#sales + 1] = row end
                writeInvoice(invoice, row)
                anchor.transactionID = row.transactionID
            end
        elseif invoice.kind ~= "bought" and invoice.anchor.transactionID then
            local row = salesByID[invoice.anchor.transactionID]
            if row then
                writeInvoice(invoice, row)
                invoice.anchor[2] = invoice.invoiceQuantity or invoice.anchor[2]
            end
        end
    end
    trimHistory(sales)
    trimHistory(purchases)
    current.saleMailSeen = seen
    current.mailSeen = legacy and next(legacy) and legacy or nil
    current.saleLegacyAt = current.mailSeen and legacyAt or nil
end

local houseLabels = { Alliance = "联盟拍卖行", Horde = "部落拍卖行", Faction = "阵营拍卖行",
    Neutral = "中立拍卖行", Regional = "区域拍卖行", Shared = "共享拍卖行", Unknown = "未知拍卖行" }

local function itemMetadata(reference, itemID)
    local id, name, category = itemData(reference)
    if not id and itemID and reference ~= itemID then id, name, category = itemData(itemID) end
    id = id or itemID
    local quality
    if id and C_Item then
        name = (category and E.Call(C_Item.GetItemClassInfo, category)) or name
        local link = type(reference) == "string" and reference:find("|H", 1, true) and reference
        quality = E.Integer(E.Call(C_Item.GetItemQualityByID, link or id), 0)
        if quality == nil and not requested[id] and C_Item.RequestLoadItemDataByID then
            requested[id] = true
            E.Call(C_Item.RequestLoadItemDataByID, id)
        end
    end
    return { itemID = id, category = category, categoryName = name or L["未分类"], quality = quality }
end

local function itemReference(row)
    local id = row.itemID or (type(row.itemKey) == "table" and row.itemKey.itemID) or nil
    return row.link or id or row.name or row.itemName, id
end

local function historyMetadata(sales)
    local metadata, missing = {}, {}
    for _, row in ipairs(sales) do
        local reference, itemID = itemReference(row)
        if reference and not metadata[reference] then
            local entry = itemMetadata(reference, itemID)
            metadata[reference] = entry
            if not entry.itemID and not row.link and type(reference) == "string" then missing[reference] = true end
        end
    end
    if not next(missing) or not ns.Store.GetItems then return metadata end

    -- Seller invoices often contain only a localized name. Match the names
    -- from saved auction results once per history query, with no live search.
    local matches = {}
    for _, item in pairs(ns.Store.GetItems()) do
        local name = type(item) == "table" and item.name
        if missing[name] and type(item.itemKey) == "table" then
            local id = E.Integer(item.itemKey.itemID, 1)
            local prior = matches[name]
            if id and prior == nil then
                matches[name] = {id = id, key = item.itemKey}
            elseif id and prior then
                if id ~= prior.id then matches[name] = false
                elseif prior.key and itemIdentity(prior.key) ~= itemIdentity(item.itemKey) then prior.key = nil end
            end
        end
    end
    for name, match in pairs(matches) do
        if match then
            local entry = itemMetadata(match.id, match.id)
            entry.itemKey = match.key
            metadata[name] = entry
        end
    end
    return metadata
end

function S.ItemDataLoaded(itemID)
    if requested[itemID] ~= true then return false end
    requested[itemID] = "loaded"
    return true
end

local function startOfToday(now)
    local clock = date or (os and os.date)
    local localTime = clock and clock("*t", now)
    if localTime then return now - localTime.hour * 3600 - localTime.min * 60 - localTime.sec end
    return now - now % DAY
end

local function optionsList(values)
    local list = {}
    for value, label in pairs(values) do list[#list + 1] = {value = value, text = label} end
    table.sort(list, function(a, b)
        if a.text == b.text then return tostring(a.value) < tostring(b.value) end
        return a.text < b.text
    end)
    return list
end

local function matches(filter, value)
    return filter == nil or filter == "all" or filter == value
end

local function matchesSearch(row, words, id)
    if id then return row.itemID == id end
    local text = (row.name .. " " .. (row.characterName or "")):lower()
    for _, word in ipairs(words) do
        if not text:find(word, 1, true) then return false end
    end
    return true
end

local function addMoney(target, key, value)
    if value ~= nil then target[key] = (target[key] or 0) + value end
end

local function addKnownMoney(target, key, unknown, value)
    if value ~= nil then addMoney(target, key, value)
    else target[unknown] = (target[unknown] or 0) + 1 end
end

local function addTradeAmounts(summary, row, suffix)
    if row.kind == "bought" then
        addKnownMoney(summary, "total" .. suffix, "unknownTotal" .. suffix, row.total)
    else
        addKnownMoney(summary, "net" .. suffix, "unknownNet" .. suffix, row.net)
        addKnownMoney(summary, "amount" .. suffix, "unknownAmount" .. suffix, row.amount)
        if row.amount ~= nil and row.estimated then summary["estimatedAmount" .. suffix] = true end
    end
end

local function addTotals(target, row)
    target.count = target.count + 1
    if row.quantity then
        target.quantity = (target.quantity or 0) + row.quantity
        target.quantityEstimated = target.quantityEstimated or row.quantityEstimated
    else target.unknownQuantity = target.unknownQuantity + 1 end
end

local aggregateFields = {gross = "unknownGross", amount = "unknownAmount", cut = "unknownCut", deposit = "unknownDeposit"}

local function newestFirst(a, b)
    if a.at == b.at then
        if a.name == b.name then return a.key < b.key end
        return a.name < b.name
    end
    return (a.at or 0) > (b.at or 0)
end

local function addItem(groups, rows, row)
    local key = row.itemKey
    local id = itemIdentity(key, row.itemID) or row.name:lower()
    if row.kind == "bought" and row.itemID then
        -- Buyer mail may identify an item by ID and its exact name only.
        -- Group it with receipts for that item and keep named variants apart.
        id = row.itemID .. ":" .. row.name:lower()
    end
    local group = groups[id]
    if not group then
        group = {key = "item:" .. id, kind = row.kind, name = row.name, itemID = row.itemID, itemKey = key, link = row.link,
            category = row.category, categoryName = row.categoryName, quality = row.quality,
            count = 0, unknownQuantity = 0, sales = {}}
        group[row.kind == "bought" and "unknownTotal" or "unknownNet"] = 0
        groups[id], rows[#rows + 1] = group, group
    end
    group.sales[#group.sales + 1] = row
    if not group.at or (row.at and row.at > group.at) then group.at, group.timeEstimated = row.at, row.timeEstimated end
    addTotals(group, row)
    if row.kind == "bought" then
        addKnownMoney(group, "total", "unknownTotal", row.total)
    else
        addKnownMoney(group, "net", "unknownNet", row.net)
        for field, unknown in pairs(aggregateFields) do
            addKnownMoney(group, field, unknown, row[field])
        end
        group.estimated = group.estimated or row.estimated
    end
end

function S.GetHistory(options, buying)
    options = options or {}
    local now, rows, groups = E.Now(), {}, {}
    local periods = {today = startOfToday(now), ["7"] = now - 7 * DAY, ["30"] = now - 30 * DAY}
    local cutoff = periods[tostring(options.period)]
    local search = type(options.search) == "string" and options.search:lower() or ""
    local searchID = tonumber(search:match("^%s*(%d+)%s*$") or search:match("item:(%d+)"))
    local words = {}
    if not searchID then for word in search:gmatch("%S+") do words[#words + 1] = word end end
    local summary = buying and {
        count = 0, unknownQuantity = 0, unknownTotal = 0, unknownTotal7 = 0, unknownTotal30 = 0,
    } or {
        count = 0, unknownQuantity = 0, unknownNet = 0, unknownNet7 = 0, unknownNet30 = 0,
        unknownAmount = 0, unknownAmount7 = 0, unknownAmount30 = 0,
    }
    local characters, categories, houses, qualities = {}, {}, {}, {}
    local kind = buying and "bought" or "sold"
    local records = E.db and E.db[buying and "purchases" or "sales"] or {}
    local metaCache = historyMetadata(records)
    for index = #records, 1, -1 do
        local record = records[index]
        local name = record.name or record.itemName
        if type(name) == "string" and name ~= "" then
            local meta = metaCache[itemReference(record)]
            local character = record.character
            local owner = E.db.characters and E.db.characters[character]
            local characterName = owner and owner.name or character
            local house = record.house or "Unknown"
            local houseLabel = L[houseLabels[house] or houseLabels.Unknown]
            local category, quality = meta.category or "unknown", meta.quality or "unknown"
            if character then characters[character] = characterName end
            categories[category], houses[house] = meta.categoryName, houseLabel
            qualities[quality] = meta.quality and (_G["ITEM_QUALITY" .. quality .. "_DESC"] or tostring(quality))
                or L["未知品质"]
            local quantity = E.Integer(record.quantity, 1)
            -- Older rows used the buyout field for gross and only saved the
            -- mail payout. The cut, deposit and actual sale price are unknown.
            local gross = record.invoiceVersion and record.gross or nil
            local total = buying and record.total or nil
            local price = total or gross
            local row = {key = (buying and "purchase:" or "sale:") .. tostring(record),
                kind = kind, source = record.source, name = name, itemID = meta.itemID,
                itemKey = record.itemKey or meta.itemKey, link = record.link, character = character, characterName = characterName,
                house = house, houseLabel = houseLabel, category = meta.category, categoryName = meta.categoryName,
                quality = meta.quality, at = record.at, timeEstimated = record.timeEstimated or (not buying and not record.invoiceVersion),
                quantity = quantity, quantityEstimated = record.quantityEstimated, unitPrice = price and quantity and price / quantity,
                total = total, gross = gross, net = record.net, amount = record.amount, cut = record.cut, deposit = record.deposit,
                estimated = record.estimated}
            if matches(options.character, character) and matches(options.category, category)
                and matches(options.house, house) and matches(options.quality, quality) and matchesSearch(row, words, searchID) then
                local at = row.at or 0
                if at >= periods["30"] then
                    addTradeAmounts(summary, row, "30")
                    if at >= periods["7"] then addTradeAmounts(summary, row, "7") end
                end
                if not cutoff or at >= cutoff then
                    addTotals(summary, row)
                    addTradeAmounts(summary, row, "")
                    if options.view == "items" then addItem(groups, rows, row)
                    else rows[#rows + 1] = row end
                end
            end
        end
    end
    for _, group in pairs(groups) do
        table.sort(group.sales, newestFirst)
        local price, unknown = group.total or group.gross, group.unknownTotal or group.unknownGross
        if price and group.quantity and group.unknownQuantity == 0 and (unknown or 0) == 0 then
            group.unitPrice = price / group.quantity
        end
    end
    table.sort(rows, newestFirst)
    return {rows = rows, summary = summary, characters = optionsList(characters), categories = optionsList(categories),
        houses = optionsList(houses), qualities = optionsList(qualities)}
end
