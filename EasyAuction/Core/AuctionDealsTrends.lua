local _, ns = ...
local Trends = {}
ns.AuctionDealsTrends = Trends

Trends.Definitions = {
    {key="metal",label="金属和矿石"},
    {key="herb",label="草药"},
    {key="leather",label="皮革"},
    {key="cloth",label="布料"},
    {key="enchant",label="附魔"},
    {key="cooking",label="烹饪"},
    {key="element",label="元素与其它"},
    {key="parts",label="零件"},
}

-- ItemSubClass.db2 1.60.1.70938。忽略废弃分类和未确认的子类。
local TRADEGOODS, REAGENT, MISCELLANEOUS = 7, 5, 15
local TRADE_SUBCLASS = {
    [1]="parts", [5]="cloth", [6]="leather", [7]="metal", [8]="cooking", [9]="herb",
    [10]="element", [11]="element", [12]="enchant",
}
local MIN_LISTINGS, MIN_ITEMS = 5, 3
local DAY, CHINA_OFFSET = 86400, 8*3600
local WEEK, MAX_AGE = 7, 10
local floor, log, exp, abs = math.floor, math.log, math.exp, math.abs
local EMPTY = {}

function Trends.Classify(row)
    if row.classID==TRADEGOODS then return TRADE_SUBCLASS[row.subclassID] end
    if (row.classID==REAGENT and row.subclassID==0) or (row.classID==MISCELLANEOUS and row.subclassID==1) then
        return "element"
    end
end

local function marketDay(time)
    return floor((time+CHINA_OFFSET)/DAY)
end

local function dayTime(day)
    return day*DAY-CHINA_OFFSET
end

local function positive(price)
    return type(price)=="number" and price>0 and price<math.huge
end

local function eligible(row)
    return row and type(row.listingCount)=="number" and row.listingCount>=MIN_LISTINGS and positive(row.median)
end

local function difference(current, previous)
    if current and positive(previous) then return current/previous-1 end
end

local function historicDays(daily, today)
    local days={}
    local weekDay
    for day,prices in pairs(daily or EMPTY) do
        if type(day)=="number" and day==floor(day) and day<today and day>=today-MAX_AGE
            and type(prices)=="table" and next(prices) then
            days[#days+1]=day
            if day<=today-WEEK and (not weekDay or day>weekDay) then weekDay=day end
        end
    end
    table.sort(days)
    local window={}
    for _,day in ipairs(days) do
        if day>=(weekDay or today-WEEK) then window[#window+1]=day end
    end
    return window,weekDay
end

local function comparable(left,right)
    return left and right and left.complete==true and right.complete==true
        and left.market==right.market and right.time<left.time
end

local function marketStats(report,current,previous)
    local stats=report and report.overview or EMPTY
    local market={listingCount=stats.listingCount or 0,quantity=stats.quantity or 0,
        itemCount=stats.itemCount or 0,compared=stats.matched or 0}
    if not previous then return market end
    market.lastTime=previous.time
    market.lastDays=marketDay(current.time)-marketDay(previous.time)
    local listingCount,quantity=0,0
    for _,row in pairs(previous.items) do
        listingCount=listingCount+row.listingCount
        quantity=quantity+row.quantity
    end
    market.listingChange=difference(market.listingCount,listingCount)
    market.quantityChange=difference(market.quantity,quantity)
    local moves={}
    for _,row in ipairs(report and report.trends or EMPTY) do
        moves[#moves+1]=abs(row.priceChange)
    end
    if #moves>0 then
        table.sort(moves)
        market.typicalMove=(moves[floor((#moves+1)/2)]+moves[floor((#moves+2)/2)])/2
    end
    return market
end

local function sharedLogPrice(row,days,daily,sums)
    for _,day in ipairs(days) do
        if not positive(daily[day][row.key]) then return false end
    end
    local base=log(daily[days[1]][row.key])
    for index,day in ipairs(days) do
        sums[index]=sums[index]+log(daily[day][row.key])-base
    end
    sums[#days+1]=sums[#days+1]+log(row.median)-base
    return true
end

local function finishSector(sector,sums,days,today,time)
    if sector.lastCount>=MIN_ITEMS then sector.lastChange=exp(sums.last/sector.lastCount)-1 end
    if sector.weekCount>=MIN_ITEMS then sector.weekChange=exp(sums.week/sector.weekCount)-1 end
    if sector.indexCount>=MIN_ITEMS and #days>0 then
        sector.baseTime=dayTime(days[1])
        for index,day in ipairs(days) do
            sector.series[index]={day=day,time=dayTime(day),index=100*exp(sums[index]/sector.indexCount),
                count=sector.indexCount}
        end
        sector.index=100*exp(sums[#days+1]/sector.indexCount)
        sector.series[#days+1]={day=today,time=time,index=sector.index,count=sector.indexCount}
    end
    table.sort(sector.items,function(a,b)
        if a.listingCount~=b.listingCount then return a.listingCount>b.listingCount end
        return a.key<b.key
    end)
end

function Trends.Build(report,current,previous,daily)
    if not comparable(current,previous) then previous=nil end
    local result={sectors={},materialMoves={low={},high={}},market=marketStats(report,current,previous)}
    local today=current and marketDay(current.time)
    local days,weekDay={},nil
    if current and current.complete==true then days,weekDay=historicDays(daily,today) end
    local byKey,sums={},{}
    for index,definition in ipairs(Trends.Definitions) do
        local sector={key=definition.key,label=definition.label,count=0,lastCount=0,weekCount=0,
            indexCount=0,series={},items={}}
        if weekDay then sector.weekDays=today-weekDay; sector.weekTime=dayTime(weekDay) end
        result.sectors[index],byKey[sector.key]=sector,sector
        local values={last=0,week=0}
        for i=1,#days+1 do values[i]=0 end
        sums[sector.key]=values
    end
    if not current then return result end

    for key,row in pairs(current.items) do
        local sectorKey=Trends.Classify(row)
        local sector=byKey[sectorKey]
        if sector then
            sector.count=sector.count+1
            local detail={key=key,itemKey=row.itemKey,link=row.link,name=row.name,isCommodity=row.isCommodity,
                classID=row.classID,subclassID=row.subclassID,median=row.median,q1=row.q1,q3=row.q3,
                quantity=row.quantity,listingCount=row.listingCount}
            sector.items[#sector.items+1]=detail
            if eligible(row) then
                local values=sums[sectorKey]
                local old=previous and previous.items[key]
                local oldSector=old and Trends.Classify(old)
                if eligible(old) and (not oldSector or oldSector==sectorKey) then
                    sector.lastCount=sector.lastCount+1
                    detail.lastChange=difference(row.median,old.median)
                    values.last=values.last+log(row.median)-log(old.median)
                end
                local weekPrice=weekDay and daily[weekDay][key]
                if positive(weekPrice) then
                    sector.weekCount=sector.weekCount+1
                    detail.weekChange=difference(row.median,weekPrice)
                    values.week=values.week+log(row.median)-log(weekPrice)
                end
                -- 一条指数序列只用在窗口所有采集日均有报价的同一篮子，各商品等权。
                if #days>0 and sharedLogPrice(detail,days,daily,values) then
                    sector.indexCount=sector.indexCount+1
                end
            end
        end
    end
    for _,sector in ipairs(result.sectors) do finishSector(sector,sums[sector.key],days,today,current.time) end
    for _,direction in ipairs({"low","high"}) do
        local movers=report and (direction=="low" and report.lowBuy or direction=="high" and report.highSell)
        for _,row in ipairs(movers or EMPTY) do
            local original=current.items[row.key]
            if original and Trends.Classify(original) then
                local selected=result.materialMoves[direction]
                selected[#selected+1]=row
            end
        end
    end
    return result
end
