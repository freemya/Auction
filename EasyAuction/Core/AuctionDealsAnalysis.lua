local _, ns = ...
local A = {}
ns.AuctionDealsAnalysis = A

local abs, ceil, exp, floor, log, max, min, sqrt =
    math.abs, math.ceil, math.exp, math.floor, math.log, math.max, math.min, math.sqrt
local MIN_LISTINGS, MIN_RESALE_PER_ITEM = 5, 100
local TRADEGOODS_CLASS, MIN_SECTOR_ITEMS = 7, 3
local MIN_HISTORY_DAYS, MAX_HISTORY_DAYS, HISTORY_AGE = 5, 14, 28
local ITEM_HISTORY_DAYS = 30
local DAILY_ROW_LIMIT, DISTRIBUTION_ROW_LIMIT = 131072, 262144
local rowCounts = setmetatable({}, {__mode="k"})
local SECONDS_PER_DAY, CHINA_UTC_OFFSET = 86400, 8 * 3600
local DISTRIBUTION_FIELDS = {
    "price", "q1", "q3", "minUnit", "maxUnit", "lowWhisker", "highWhisker", "listingCount", "quantity", "outliers",
}
-- 双侧 95% Student t 分位数，覆盖 5 至 14 个历史样本。
local T_95 = { 2.776445, 2.570582, 2.446912, 2.364624, 2.306004,
    2.262157, 2.228139, 2.200985, 2.178813, 2.160369 }

local function validInteger(n)
    return type(n) == "number" and n > 0 and n < math.huge and n == floor(n)
end

local function copper(n)
    return floor(n + 0.5)
end

function A.AddListing(item, quantity, totalPrice, isCommodity, isOwn, auctionID, itemLink)
    if not validInteger(quantity) or not validInteger(totalPrice) then return false end
    local unit = totalPrice / quantity
    if isCommodity and unit ~= floor(unit) then return false end
    item.isCommodity = isCommodity
    item.link = item.link or itemLink
    local levels = item.levels
    if not levels then levels = {}; item.levels = levels end
    local level = levels[unit]
    local alternateLink = itemLink ~= item.link and itemLink or nil
    item.quantity = (item.quantity or 0) + quantity
    item.listingCount = (item.listingCount or 0) + 1
    -- 普通单条价位仅保存数量；同价多条或有额外身份时才用表。
    if not level and not isOwn and not auctionID and not alternateLink then
        levels[unit] = quantity
        return true
    end
    if type(level) ~= "table" then
        level = {quantity=level or 0, count=level and 1 or 0, ownQuantity=0, ownCount=0, bestQuantity=level}
        levels[unit] = level
    end
    level.quantity = level.quantity + quantity
    level.count = level.count + 1
    if isOwn then
        level.ownQuantity = level.ownQuantity + quantity
        level.ownCount = level.ownCount + 1
    elseif not level.bestQuantity or quantity > level.bestQuantity then
        level.bestQuantity, level.bestCost = quantity, totalPrice
        level.bestAuctionID, level.bestLink = auctionID, alternateLink
    end
    return true
end

local function levelQuantity(level)
    return type(level) == "number" and level or level.quantity
end

local function weightedPrice(levels, prices, first, last, target)
    local cumulative = 0
    for i = first, last do
        local unit = prices[i]
        cumulative = cumulative + levelQuantity(levels[unit])
        if cumulative >= target then return unit end
    end
end

local function bestStack(item, unit, level)
    if type(level) == "number" then
        return { quantity=level, unit=unit, cost=copper(level * unit), link=item.link }
    end
    local quantity = level.bestQuantity
    if not quantity then return end
    return {
        quantity=quantity, unit=unit, cost=level.bestCost or copper(quantity * unit),
        link=level.bestLink or item.link, auctionID=level.bestAuctionID,
    }
end

local function vendorDeal(item, prices, vendorPrice)
    if not validInteger(vendorPrice) then return end
    local deal
    for _, unit in ipairs(prices) do
        if unit >= vendorPrice then break end
        local level = item.levels[unit]
        local quantity, count = level, 1
        if type(level) == "table" then
            quantity, count = level.quantity - level.ownQuantity, level.count - level.ownCount
        end
        if count > 0 then
            local cost = copper(unit * quantity)
            deal = deal or {quantity=0, listingCount=0, cost=0, profit=0, sellUnit=vendorPrice, lowestUnit=unit}
            deal.quantity = deal.quantity + quantity
            deal.listingCount = deal.listingCount + count
            deal.cost = deal.cost + cost
            deal.profit = deal.profit + vendorPrice * quantity - cost
            local best = deal.best
            local candidate = bestStack(item, unit, level)
            candidate.profit = vendorPrice * candidate.quantity - candidate.cost
            if not best or candidate.profit > best.profit
                or (candidate.profit == best.profit and candidate.cost < best.cost) then
                deal.best = candidate
            end
        end
    end
    return deal
end

local function resaleProfit(sellUnit, quantity, cost, cutPercent)
    return floor(sellUnit * quantity * (100 - cutPercent) / 100) - cost
end

local function resaleItem(item, prices, median, cutPercent)
    local unit = prices[1]
    local level = item.levels[unit]
    if type(level) == "table" and level.count ~= 1 then return end
    local best = bestStack(item, unit, level)
    if not best then return end
    -- 只买一组；剩余最低挂单继续参与竞争。
    local sellUnit = floor(min(prices[2], median))
    local profit = resaleProfit(sellUnit, best.quantity, best.cost, cutPercent)
    if profit < max(MIN_RESALE_PER_ITEM * best.quantity, ceil(best.cost / 5)) then return end
    best.profit = profit
    return {quantity=best.quantity, listingCount=1, cost=best.cost, profit=profit, sellUnit=sellUnit,
        lowestUnit=unit, best=best}
end

local function resaleCommodity(item, prices, firstInlier, median, cutPercent)
    local quantity, count, cost = 0, 0, 0
    local deal
    for i = 1, firstInlier - 1 do
        local unit = prices[i]
        local level = item.levels[unit]
        if type(level) == "table" and level.ownCount > 0 then break end
        local stock, listings = level, 1
        if type(level) == "table" then stock, listings = level.quantity, level.count end
        quantity, count, cost = quantity + stock, count + listings, cost + unit * stock
        local sellUnit = floor(min(prices[i + 1], median))
        -- 同一次商品购买可以吃完几个低价档位；最高买价也必须达到收益门槛。
        local netUnit = resaleProfit(sellUnit, 1, unit, cutPercent)
        if netUnit >= max(MIN_RESALE_PER_ITEM, ceil(unit / 5)) then
            local profit = resaleProfit(sellUnit, quantity, cost, cutPercent)
            deal = {quantity=quantity, listingCount=count, cost=cost, profit=profit, sellUnit=sellUnit,
                lowestUnit=prices[1], best={quantity=quantity, cost=cost, profit=profit, unit=unit, link=item.link}}
        end
    end
    return deal
end

function A.Summarize(item, vendorPrice, cutPercent)
    if not item or not item.listingCount then return end
    local levels, prices = item.levels, {}
    for unit in pairs(levels) do prices[#prices + 1] = unit end
    table.sort(prices)
    local q1 = weightedPrice(levels, prices, 1, #prices, item.quantity / 4)
    local q3 = weightedPrice(levels, prices, 1, #prices, item.quantity * 3 / 4)
    local width = q3 - q1
    local lowFence, highFence = q1 - 1.5 * width, q3 + 1.5 * width
    local first, last, inlierQuantity, outliers = nil, nil, 0, 0
    for i, unit in ipairs(prices) do
        local level = levels[unit]
        if unit >= lowFence and unit <= highFence then
            first, last = first or i, i
            inlierQuantity = inlierQuantity + levelQuantity(level)
        else
            outliers = outliers + (type(level) == "number" and 1 or level.count)
        end
    end
    local median = weightedPrice(levels, prices, first, last, inlierQuantity / 2)
    local row = {
        key=item.key, itemKey=item.itemKey, name=item.name, link=item.link, isCommodity=item.isCommodity,
        quantity=item.quantity, listingCount=item.listingCount, q1=q1, median=median, q3=q3, minUnit=prices[1],
        maxUnit=prices[#prices], lowWhisker=prices[first], highWhisker=prices[last], outliers=outliers,
        lowFence=lowFence, highFence=highFence, spread=width / median, vendor=vendorDeal(item, prices, vendorPrice),
    }
    if first > 1 and item.listingCount >= MIN_LISTINGS then
        local fee = cutPercent or 5
        if item.isCommodity then row.resale = resaleCommodity(item, prices, first, median, fee)
        else row.resale = resaleItem(item, prices, median, fee) end
    end
    return row
end

local function totals(snapshot)
    local itemCount, listingCount, quantity = 0, 0, 0
    for _, row in pairs(snapshot.items) do
        itemCount, listingCount, quantity = itemCount + 1, listingCount + row.listingCount, quantity + row.quantity
    end
    return quantity, listingCount, itemCount
end

local function median(values)
    table.sort(values)
    return (values[floor((#values + 1) / 2)] + values[ceil((#values + 1) / 2)]) / 2
end

local function standardDeviation(rows, field)
    local average, squared = 0, 0
    for i, row in ipairs(rows) do
        local diff = row[field] - average
        average = average + diff / i
        squared = squared + diff * (row[field] - average)
    end
    return sqrt(max(0, squared / #rows))
end

local function compare(field, descending)
    return function(a, b)
        if a[field] == b[field] then return a.key < b.key end
        if descending then return a[field] > b[field] end
        return a[field] < b[field]
    end
end

local function comparable(current, previous)
    return previous and current.complete ~= false and previous.complete ~= false
        and previous.time < current.time and previous.market == current.market
end

local function enoughListings(row, old)
    return old and row.listingCount >= MIN_LISTINGS and old.listingCount >= MIN_LISTINGS
end

function A.PriceChanges(current, previous)
    local changes = {}
    local itemCount, listingCount = 0, 0
    local compared = comparable(current, previous)
    for key, row in pairs(current.items) do
        itemCount, listingCount = itemCount + 1, listingCount + row.listingCount
        if compared then
            local old = previous.items[key]
            if enoughListings(row, old) then changes[key] = row.median / old.median - 1 end
        end
    end
    return changes, compared and previous.time or nil, {itemCount=itemCount, listingCount=listingCount}
end

local function buildTrends(report, current, previous)
    if not comparable(current, previous) then return {} end
    report.previousTime = previous.time
    local overview = report.overview
    local quantity, oldQuantity = overview.quantity, totals(previous)
    local changes, signals, trends = {}, {}, report.trends
    local sectors = {}
    for key, row in pairs(current.items) do
        local old = previous.items[key]
        if enoughListings(row, old) then
            local share, oldShare = row.quantity / quantity, old.quantity / oldQuantity
            local shareRatio = (row.quantity * oldQuantity) / (old.quantity * quantity)
            local ratio = row.median / old.median
            local move = log(ratio)
            local signal
            if shareRatio <= 0.7 and ratio > 1 then signal = "sweep"
            elseif shareRatio >= 1.5 and ratio < 1 then signal = "dump" end
            signals[key] = signal
            changes[#changes + 1] = move
            if row.classID == TRADEGOODS_CLASS and row.subclassID ~= nil then
                local moves = sectors[row.subclassID]
                if not moves then
                    moves = {}
                    sectors[row.subclassID] = moves
                end
                moves[#moves + 1] = move
            end
            trends[#trends + 1] = {
                key=key, itemKey=row.itemKey, name=row.name, link=row.link, isCommodity=row.isCommodity,
                quantity=row.quantity, listingCount=row.listingCount, median=row.median, previousMedian=old.median,
                priceChange=ratio - 1, logChange=move, share=share, previousShare=oldShare,
                shareChange=shareRatio - 1, shareDelta=share - oldShare, signal=signal,
            }
            if ratio > 1 then overview.priceUp = overview.priceUp + 1
            elseif ratio < 1 then overview.priceDown = overview.priceDown + 1
            else overview.priceFlat = overview.priceFlat + 1 end
        end
    end
    overview.matched = #changes
    if #changes == 0 then return signals end
    local marketMove = median(changes)
    local priceSD, shareSD = standardDeviation(trends, "logChange"), standardDeviation(trends, "shareDelta")
    overview.marketChange = exp(marketMove) - 1
    for _, row in ipairs(trends) do
        local adjusted = row.logChange - marketMove
        row.priceAdjusted = exp(adjusted) - 1
        row.priceZ = priceSD > 1e-12 and adjusted / priceSD or 0
        row.shareZ = shareSD > 1e-12 and row.shareDelta / shareSD or 0
        row.logChange = nil
        if row.priceZ > 1e-9 then report.priceUp[#report.priceUp + 1] = row
        elseif row.priceZ < -1e-9 then report.priceDown[#report.priceDown + 1] = row end
        if row.shareChange > 0 then report.supplyUp[#report.supplyUp + 1] = row
        elseif row.shareChange < 0 then report.supplyDown[#report.supplyDown + 1] = row end
        if row.signal then
            local board = report[row.signal]
            board[#board + 1] = row
        end
    end
    table.sort(trends, function(a, b)
        if abs(a.priceZ) ~= abs(b.priceZ) then return abs(a.priceZ) > abs(b.priceZ) end
        return a.key < b.key
    end)
    table.sort(report.priceUp, compare("priceZ", true))
    table.sort(report.priceDown, compare("priceZ", false))
    table.sort(report.supplyUp, compare("shareChange", true))
    table.sort(report.supplyDown, compare("shareChange", false))
    table.sort(report.sweep, compare("priceChange", true))
    table.sort(report.dump, compare("priceChange", false))
    overview.sweepCount, overview.dumpCount = #report.sweep, #report.dump
    for subclassID, moves in pairs(sectors) do
        if #moves >= MIN_SECTOR_ITEMS then
            local priceChange = exp(median(moves)) - 1
            report.sectors[#report.sectors + 1] = {
                classID=TRADEGOODS_CLASS, subclassID=subclassID, priceChange=priceChange, count=#moves,
            }
        end
    end
    table.sort(report.sectors, function(a, b)
        if abs(a.priceChange) ~= abs(b.priceChange) then return abs(a.priceChange) > abs(b.priceChange) end
        return a.subclassID < b.subclassID
    end)
    return signals
end

local function marketDay(timestamp)
    return floor((timestamp + CHINA_UTC_OFFSET) / SECONDS_PER_DAY)
end

local function rowCount(items)
    if type(items) ~= "table" then return 0 end
    local count = rowCounts[items]
    if count then return count end
    count = 0
    for _ in pairs(items) do count = count + 1 end
    rowCounts[items] = count
    return count
end

local function trimHistoryRows(history, limit, distributions)
    local dates, counts, total = {}, {}, 0
    for day, bucket in pairs(history) do
        if type(day) == "number" and type(bucket) == "table" then
            local count = rowCount(distributions and bucket.items or bucket)
            dates[#dates + 1], counts[day], total = day, count, total + count
        end
    end
    if total <= limit then return end
    -- Drop whole days so a retained bucket never misreports an omitted item.
    table.sort(dates)
    for _, day in ipairs(dates) do
        total, history[day] = total - counts[day], nil
        if total <= limit then break end
    end
end

function A.RecordDaily(history, snapshot)
    if not snapshot or snapshot.complete ~= true then return end
    local day = marketDay(snapshot.time)
    local prices, count = {}, 0
    for key, row in pairs(snapshot.items) do
        if row.listingCount >= MIN_LISTINGS and row.median ~= nil then
            prices[key], count = row.median, count + 1
        end
    end
    rowCounts[prices] = count
    -- 同一市场日只取最后一次完整扫描，保存指导价而非挂单或完整摘要。
    history[day] = prices
    local dates = {}
    for date in pairs(history) do
        if date < day - HISTORY_AGE then history[date] = nil
        else dates[#dates + 1] = date end
    end
    table.sort(dates)
    for index = 1, #dates - MAX_HISTORY_DAYS - 1 do history[dates[index]] = nil end
    trimHistoryRows(history, DAILY_ROW_LIMIT)
end

function A.RecordDistribution(history, snapshot)
    if not snapshot or snapshot.complete ~= true then return end
    local day = marketDay(snapshot.time)
    local existing = history[day]
    if existing and existing.time >= snapshot.time then return end

    local items, count = {}, 0
    for key, row in pairs(snapshot.items) do
        if row.median and row.median > 0 then
            -- 每物品一个字符串，保留按件统计的价格和旧快照的缺项。
            items[key] = table.concat({row.median, row.q1 or "", row.q3 or "", row.minUnit or "",
                row.maxUnit or "", row.lowWhisker or "", row.highWhisker or "",
                row.listingCount or "", row.quantity or "", row.outliers or ""}, ",")
            count = count + 1
        end
    end
    rowCounts[items] = count
    history[day] = {time=snapshot.time, items=items}
    for date in pairs(history) do
        if date <= day - ITEM_HISTORY_DAYS then history[date] = nil end
    end
    trimHistoryRows(history, DISTRIBUTION_ROW_LIMIT, true)
end

local function priceInterval(days, key)
    local count, mean, squared = 0, 0, 0
    for _, day in ipairs(days) do
        local price = day[key]
        if price and price > 0 then
            local observation = log(price)
            count = count + 1
            local delta = observation - mean
            mean = mean + delta / count
            squared = squared + delta * (observation - mean)
        end
    end
    if count < MIN_HISTORY_DAYS then return end
    -- 在对数价格上用样本标准差估计下一次观测的区间，至少保留一铜的分辨率。
    local radius = T_95[count - MIN_HISTORY_DAYS + 1] * sqrt(max(0, squared / (count - 1)) * (1 + 1 / count))
    local guide = exp(mean)
    return guide, min(floor(guide + 0.5) - 1, exp(mean - radius)),
        max(floor(guide + 0.5) + 1, exp(mean + radius)), count
end

local function referenceDays(history, today)
    local dates = {}
    for date, prices in pairs(history or {}) do
        if date < today and date >= today - HISTORY_AGE and next(prices) then dates[#dates + 1] = date end
    end
    table.sort(dates)
    local days = {}
    for index = max(1, #dates - MAX_HISTORY_DAYS + 1), #dates do
        days[#days + 1] = history[dates[index]]
    end
    return days
end

local function buildAnomalies(report, current, history)
    local days = referenceDays(history, marketDay(current.time))
    report.anomalyDays = #days
    if current.complete ~= true or #days < MIN_HISTORY_DAYS then return end
    for key, row in pairs(current.items) do
        if row.listingCount >= MIN_LISTINGS then
            local guide, lower, upper, count = priceInterval(days, key)
            if guide then
                report.anomalyCompared = report.anomalyCompared + 1
                local board
                if row.median < lower then board = report.lowBuy
                elseif row.median > upper then board = report.highSell end
                if board then
                    board[#board + 1] = {
                        key=key, itemKey=row.itemKey, name=row.name, link=row.link, isCommodity=row.isCommodity,
                        median=row.median, quantity=row.quantity, listingCount=row.listingCount,
                        referencePrice=guide, lowerPrice=max(0, lower), upperPrice=upper,
                        priceVsReference=row.median / guide - 1, referenceDays=count,
                    }
                end
            end
        end
    end
    table.sort(report.lowBuy, compare("priceVsReference", false))
    table.sort(report.highSell, compare("priceVsReference", true))
end

local function distributionPoint(bucket, day, key)
    local encoded = bucket.items[key]
    if type(encoded) ~= "string" then return end
    local point = {time=bucket.time, day=day}
    local index = 1
    for value in (encoded .. ","):gmatch("(.-),") do
        local field = DISTRIBUTION_FIELDS[index]
        if not field then break end
        point[field] = tonumber(value)
        index = index + 1
    end
    if point.price and point.price > 0 then return point end
end

local function snapshotPoint(snapshot, key, ending)
    if not snapshot or snapshot.complete ~= true or snapshot.time > ending then return end
    local row = snapshot.items[key]
    if not row or not row.median or row.median <= 0 then return end
    local point = {time=snapshot.time, day=marketDay(snapshot.time), price=row.median}
    for index = 2, #DISTRIBUTION_FIELDS do
        local field = DISTRIBUTION_FIELDS[index]
        point[field] = row[field]
    end
    return point
end

function A.ItemHistory(data, key, first, ending)
    local result = {points={}}
    if not key or type(first) ~= "number" or type(ending) ~= "number" or ending < first then return result end
    local byDay = {}
    local function addSnapshot(point)
        if not point then return end
        local latest, previous = result.latest, result.previous
        if not latest or point.time > latest.time then
            result.latest, result.previous = point, latest
        elseif point.time < latest.time and (not previous or point.time > previous.time) then
            result.previous = point
        end
    end
    local function recordDay(point)
        if not point then return end
        local sameDay = byDay[point.day]
        if not sameDay or point.time > sameDay.time then byDay[point.day] = point end
        addSnapshot(point)
    end
    local distributions = data.distributions or {}
    local oldestDay = marketDay(ending) - ITEM_HISTORY_DAYS + 1
    for day, bucket in pairs(distributions) do
        if day >= oldestDay and bucket.time <= ending then recordDay(distributionPoint(bucket, day, key)) end
    end
    for _, snapshot in pairs({data.previous, data.current}) do
        local point = snapshotPoint(snapshot, key, ending)
        local bucket = point and distributions[point.day]
        if point and (not bucket or bucket.time > ending) then
            recordDay(point)
        else
            addSnapshot(point)
        end
    end
    for day, prices in pairs(data.daily or {}) do
        local price = prices[key]
        -- A real retained bucket with no item means this scan did not see it.
        if not byDay[day] and not distributions[day] and price and price > 0 then
            byDay[day] = {time=day * SECONDS_PER_DAY - CHINA_UTC_OFFSET, day=day, price=price, medianOnly=true}
        end
    end
    for _, point in pairs(byDay) do
        if point.time >= first and point.time <= ending and point.day >= oldestDay then
            result.points[#result.points + 1] = point
        end
    end
    table.sort(result.points, function(a, b) return a.time < b.time end)
    if result.latest then
        local price, low, high, count = priceInterval(referenceDays(data.daily, result.latest.day), key)
        if price then result.reference = {price=price, low=max(0, low), high=high, count=count} end
    end
    return result
end

local function sortDeals(rows, kind)
    table.sort(rows, function(a, b)
        if a[kind].profit ~= b[kind].profit then return a[kind].profit > b[kind].profit end
        return a.key < b.key
    end)
end

local function resaleAtReference(row, days, distributions, cutPercent)
    local deal = row.resale
    local reference, _, _, count = priceInterval(days, row.key)
    if not reference then return end
    local lows = {}
    for _, bucket in ipairs(distributions) do
        local point = distributionPoint(bucket, 0, row.key)
        if point and point.minUnit and (point.listingCount or 0)>=MIN_LISTINGS then
            lows[#lows+1] = {[row.key]=point.minUnit}
        end
    end
    local minimum, _, _, lowCount = priceInterval(lows, row.key)
    if not minimum then return end
    -- 历史最低挂牌共同约束假定售价，防止长期少量低价、其余高挂单抬高指导价。
    local sellUnit = floor(min(deal.sellUnit, row.q1 or row.median, reference, minimum) + 1e-8)
    local best = deal.best
    local profit = resaleProfit(sellUnit, best.quantity, best.cost, cutPercent)
    if row.isCommodity then
        local marginalProfit = resaleProfit(sellUnit, 1, best.unit, cutPercent)
        if marginalProfit < max(MIN_RESALE_PER_ITEM, ceil(best.unit / 5)) then return end
    elseif profit < max(MIN_RESALE_PER_ITEM * best.quantity, ceil(best.cost / 5)) then
        return
    end
    local display = {}
    for key, value in pairs(row) do display[key] = value end
    display.resale = {
        best={quantity=best.quantity, cost=best.cost, unit=best.unit, auctionID=best.auctionID,
            link=best.link, profit=profit},
        quantity=deal.quantity, listingCount=deal.listingCount, cost=deal.cost,
        profit=profit, sellUnit=sellUnit, lowestUnit=deal.lowestUnit,
        historyPrice=reference, historyMinPrice=minimum, referenceDays=min(count,lowCount),
        bookPrice=deal.sellUnit, currentQ1=row.q1 or row.median,
    }
    return display
end

function A.BuildReport(current, previous, history, distributions)
    local overview = {itemCount=0, listingCount=0, quantity=0, matched=0, priceUp=0, priceDown=0,
        priceFlat=0, vendorProfit=0, resaleProfit=0, sweepCount=0, dumpCount=0}
    local report = {
        overview=overview, vendor={}, resale={}, spread={}, trends={},
        priceUp={}, priceDown={}, supplyUp={}, supplyDown={}, sweep={}, dump={}, lowBuy={}, highSell={}, sectors={},
        anomalyDays=0, anomalyRequiredDays=MIN_HISTORY_DAYS, anomalyCompared=0,
    }
    if not current then return report end
    report.items = current.items
    overview.quantity, overview.listingCount, overview.itemCount = totals(current)
    report.time, report.complete, report.missing = current.time, current.complete, current.missing
    report.cutPercent = current.cutPercent or 5
    local signals = buildTrends(report, current, previous)
    buildAnomalies(report, current, history)
    local days = referenceDays(history, marketDay(current.time))
    local distributionDays = referenceDays(distributions, marketDay(current.time))
    for key, row in pairs(current.items) do
        if row.vendor then
            report.vendor[#report.vendor + 1] = row
            overview.vendorProfit = overview.vendorProfit + row.vendor.profit
        end
        if current.complete==true and row.resale and signals[key] ~= "dump" then
            local candidate = resaleAtReference(row, days, distributionDays, report.cutPercent)
            if candidate then
                report.resale[#report.resale + 1] = candidate
                overview.resaleProfit = overview.resaleProfit + candidate.resale.profit
            end
        end
        if row.listingCount >= MIN_LISTINGS and row.spread > 0 then report.spread[#report.spread + 1] = row end
    end
    sortDeals(report.vendor, "vendor")
    sortDeals(report.resale, "resale")
    table.sort(report.spread, function(a, b)
        if a.spread ~= b.spread then return a.spread > b.spread end
        return a.key < b.key
    end)
    return report
end

return A
