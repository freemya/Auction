local _, ns = ...
local L = ns.L
local Purchase = {}
ns.AuctionDealsPurchase = Purchase

local active

local function positiveInteger(value)
    return type(value) == "number" and value > 0 and value < 9007199254740991 and value == math.floor(value)
end

local function itemFingerprint(fields)
    for index = 2, math.min(8, #fields) do
        if fields[index] == "0" then fields[index] = "" end
    end
    if #fields >= 9 then fields[9] = "" end
    if #fields >= 10 then fields[10] = "" end
    while fields[#fields] == "" do fields[#fields] = nil end
    return "item:" .. table.concat(fields, ":")
end

local function fingerprint(link)
    if type(link) ~= "string" then return nil end
    local kind, payload = link:match("|H(%a+):([^|]+)|h")
    if not kind then kind, payload = link:match("^(%a+):([^|]+)$") end
    if not payload then return nil end
    if kind == "battlepet" and payload:match("^%d+:%d+:%d+:") then return kind .. ":" .. payload end
    if kind ~= "item" or (not payload:match("^%d+:") and not payload:match("^%d+$")) then return nil end
    local fields = {}
    for field in (payload .. ":"):gmatch("([^:]*):") do fields[#fields + 1] = field end
    -- 链接级别与专精随查看者变化，装备附魔、后缀和其他物品字段仍参与核对。
    return itemFingerprint(fields)
end

Purchase.Fingerprint = fingerprint

-- Equipment identity for ratings/result filtering. This intentionally differs
-- from the final purchase fingerprint, which keeps the exact searched copy.
function Purchase.EquipmentFingerprint(link)
    if type(link) ~= "string" then return nil end
    local payload = link:match("|Hitem:([^|]+)|h") or link:match("^item:([^|]+)$")
    if not payload then return nil end
    local fields = {}
    for field in (payload .. ":"):gmatch("([^:]*):") do fields[#fields + 1] = field end
    if not fields[1]:match("^%d+$") then return nil end
    if #fields >= 8 then
        fields[8] = (tonumber(fields[7]) or 0) < 0
            and tostring((tonumber(fields[8]) or 0) % 65536) or ""
    end
    -- Forever rewrites instance context between replicate and exact results;
    -- upgrade type and every bonus ID still participate in gear identity.
    if #fields >= 12 then fields[12] = "" end
    return itemFingerprint(fields)
end

function Purchase.MatchItem(entry, row)
    local deal = entry.deal
    local price = row.totalPrice
    local quantity = row.purchaseQuantity or row.quantity
    local key = ns.Store.Key(entry.itemKey)
    return deal ~= nil and deal.commodity == false and row.isCommodity == false and key ~= nil
        and ns.Store.Key(row.itemKey) == key and quantity == entry.quantity and (row.available or 0) >= quantity
        and not row.owned and positiveInteger(row.auctionID) and positiveInteger(price) and price <= deal.total
        and (not row.bidAmount or row.bidAmount < price)
        and (not deal.auctionID or row.auctionID == deal.auctionID)
        and deal.fingerprint ~= nil and fingerprint(row.itemLink) == deal.fingerprint
end

function Purchase.MatchCommodity(entry, row)
    local deal = entry.deal
    return deal ~= nil and deal.commodity == true and row.isCommodity == true
        and row.itemKey ~= nil and row.itemKey.itemID == entry.itemKey.itemID
        and positiveInteger(row.available) and positiveInteger(row.unitPrice) and row.unitPrice <= deal.unit
end

function Purchase.GetStatus()
    local buy = ns.Market.buy
    if active and active.buy == buy then return buy, active.kind end
    active = nil
end

function Purchase.Confirm()
    local buy = Purchase.GetStatus()
    if not buy or buy.state ~= "ready" and buy.state ~= "needs-click" then
        return false, L["当前购买尚未准备好"]
    end
    local post = ns.Market.post
    if post and post.state == "warning" then return false, L["其他拍卖操作进行中，请稍后购买"] end
    return ns.Market.Confirm()
end

function Purchase.Cancel()
    if not Purchase.GetStatus() then return false end
    return ns.Market.CancelBuy()
end

function Purchase.Buy(row, kind)
    if type(row) ~= "table" or kind ~= "vendor" and kind ~= "resale" then
        return false, L["购买数据无效，请重新搜索"]
    end
    local opportunity = row[kind]
    local best = opportunity and opportunity.best
    local key = row.itemKey and ns.Store.Key(row.itemKey)
    if not key or not best or not positiveInteger(best.quantity) or not positiveInteger(best.cost)
        or type(row.isCommodity) ~= "boolean" then
        return false, L["购买数据无效，请重新搜索"]
    end

    local deal = { commodity = row.isCommodity, total = best.cost }
    if deal.commodity then
        if not positiveInteger(best.unit) or best.cost > best.quantity * best.unit then
            return false, L["购买数据无效，请重新搜索"]
        end
        deal.unit = best.unit
    else
        deal.fingerprint = fingerprint(best.link or row.link)
        if not deal.fingerprint or best.auctionID and not positiveInteger(best.auctionID) then
            return false, L["购买数据无效，请重新搜索"]
        end
        deal.auctionID = best.auctionID
    end

    local buy = Purchase.GetStatus()
    if buy and active.kind == kind and active.key == key and active.quantity == best.quantity then
        local target = active.deal
        if target.total == deal.total and target.unit == deal.unit and target.commodity == deal.commodity
            and target.fingerprint == deal.fingerprint and target.auctionID == deal.auctionID then
            if buy.state == "ready" or buy.state == "needs-click" then return Purchase.Confirm() end
            if buy.state == "quoting" then return true end
        end
    end

    local ok, reason = ns.Market.BuyOne({
        itemKey = row.itemKey, name = row.name, quantity = best.quantity,
        maxUnitPrice = deal.unit or deal.total, forceQuote = true, deal = deal,
    })
    if ok then
        active = { buy = ns.Market.buy, kind = kind, key = key, quantity = best.quantity, deal = deal }
    end
    return ok, reason
end
