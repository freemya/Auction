-- 商机快照只使用无限服的全量扫描。
-- luacheck: read globals C_Item
local _, ns = ...
local Deals = {}
local Analysis = ns.AuctionDealsAnalysis
local Store = ns.Store
local L = ns.L
local cache, priceCache

ns.AuctionDeals = Deals

function Deals.IsEnabled()
    return ns.clientVersion == "1.60.1"
end

function Deals.NewSnapshot(timestamp)
    return { time = timestamp, items = {}, vendorUnknown = 0, cutPercent = 5 }
end

function Deals.AddListing(aggregate, key, quantity, price, commodity, own, link)
    local item = aggregate.deals
    if not item then
        item = { itemKey = aggregate.itemKey, key = key, name = aggregate.name, link = link, isCommodity = commodity }
        aggregate.deals = item
    end
    return Analysis.AddListing(item, quantity, price, commodity, own, nil, link)
end

local function Metadata(name, link, ...)
    return name, link, select(9, ...)
end

local function FillClass(row)
    if (row.classID==nil or row.subclassID==nil) and C_Item and C_Item.GetItemInfoInstant then
        local _, _, _, _, _, classID, subclassID=C_Item.GetItemInfoInstant(row.link or row.itemKey.itemID)
        local oldClass, oldSubclass = row.classID, row.subclassID
        row.classID,row.subclassID=classID or row.classID,subclassID or row.subclassID
        return row.classID ~= oldClass or row.subclassID ~= oldSubclass
    end
end

local function MarkDirty(field)
    if Store.MarkAuctionDealsDirty then Store.MarkAuctionDealsDirty(field) end
end

local function FillSnapshotClasses(snapshot)
    local changed
    for _, row in pairs(snapshot.items) do
        if FillClass(row) then changed = true end
    end
    if changed then MarkDirty("current") end
end

function Deals.ReleaseReport()
    cache, priceCache = nil, nil
    if Store.ReleaseAuctionDeals then Store.ReleaseAuctionDeals() end
end

function Deals.Summarize(snapshot, key, aggregate)
    local item = aggregate.deals
    if not item or not item.listingCount then return end
    local api = C_Item and C_Item.GetItemInfo
    local name, link, vendor, classID, subclassID
    if api then name, link, vendor, classID, subclassID = Metadata(api(item.link or item.itemKey.itemID)) end
    item.link = item.link or link
    local linkName = item.link and item.link:match("|h%[(.-)%]|h")
    item.name = linkName or item.name or name or tostring(item.itemKey.itemID)
    if vendor == nil then snapshot.vendorUnknown = snapshot.vendorUnknown + 1 end
    local row = Analysis.Summarize(item, vendor, snapshot.cutPercent)
    row.classID, row.subclassID = classID, subclassID
    FillClass(row)
    snapshot.items[key] = row
    aggregate.deals = nil
end

local function DailyHistory(data)
    if not data.daily then
        data.daily = {}
        Analysis.RecordDaily(data.daily, data.previous)
        Analysis.RecordDaily(data.daily, data.current)
        MarkDirty("daily")
    end
    return data.daily
end

local function DistributionHistory(data)
    if not data.distributions then
        data.distributions = {}
        Analysis.RecordDistribution(data.distributions, data.previous)
        Analysis.RecordDistribution(data.distributions, data.current)
        MarkDirty("distributions")
    end
    return data.distributions
end

function Deals.Commit(snapshot, skipped)
    if not snapshot or (skipped > 0 and not next(snapshot.items)) then return end
    local data = Store.GetAuctionDeals()
    if not data or (data.current and data.current.time >= snapshot.time) then return end
    snapshot.skipped = skipped
    snapshot.missing = skipped
    snapshot.complete = skipped == 0
    Analysis.RecordDaily(DailyHistory(data), snapshot)
    Analysis.RecordDistribution(DistributionHistory(data), snapshot)
    if data.current and data.current.complete then data.previous = data.current end
    data.current = snapshot
    cache, priceCache = nil, nil
    MarkDirty()
end

local function snapshotField(field)
    if Store.GetAuctionDealsField then return Store.GetAuctionDealsField(field) end
    local data = Store.GetAuctionDeals()
    return data and data[field]
end

function Deals.GetPriceSnapshot()
    local current = snapshotField("current")
    if not current then priceCache = nil; return nil end
    if not priceCache or priceCache.snapshot ~= current then
        local previous = snapshotField("previous")
        local daily = snapshotField("daily")
        if not daily then
            daily = {}
            Analysis.RecordDaily(daily, previous)
            Analysis.RecordDaily(daily, current)
        end
        FillSnapshotClasses(current)
        local changes, previousTime, overview = Analysis.PriceChanges(current, previous)
        priceCache = {snapshot=current, view={time=current.time, items=current.items,
            changes=changes, daily=daily, previousTime=previousTime, overview=overview,
            partial=not current.complete, skipped=current.skipped}}
    end
    return priceCache.view
end

function Deals.GetItemHistory(itemKey, first, ending)
    local data = Store.GetAuctionDeals()
    local key = itemKey and Store.Key(itemKey)
    if not data or not key then return {points={}} end
    DailyHistory(data)
    DistributionHistory(data)
    return Analysis.ItemHistory(data, key, first, ending)
end

function Deals.GetReport()
    local data = Store.GetAuctionDeals()
    local current = data and data.current
    if not current then cache = nil; return nil end
    if not cache or cache.snapshot ~= current then
        local daily = DailyHistory(data)
        local report = Analysis.BuildReport(current, data.previous, daily, DistributionHistory(data))
        report.skipped, report.partial = current.skipped, not current.complete
        report.vendorUnknown = current.vendorUnknown
        if ns.AuctionDealsTrends then
            FillSnapshotClasses(current)
            report.insights=ns.AuctionDealsTrends.Build(report,current,data.previous,daily)
        end
        cache = { snapshot = current, report = report }
    end
    local costs,engine=ns.AuctionDealsProfessionCosts,ns.ProfessionEngine
    if costs then
        local route=costs.GetRouteMode()
        local revision=engine and engine.revision
        if not cache.report.professionCosts or cache.costsEngine~=engine
            or cache.costsRevision~=revision or cache.costsRoute~=route then
            cache.report.professionCosts=costs.Build(cache.report,current,data.previous)
            cache.costsEngine,cache.costsRevision,cache.costsRoute=engine,revision,route
        end
    end
    return cache.report
end

function Deals.GetStatus()
    local current = snapshotField("current")
    if current and (current.vendorUnknown or 0) > 0 then
        return string.format(L["%d 种物品的卖店价尚未载入"], current.vendorUnknown)
    end
end
