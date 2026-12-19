local addonName, ns = ... -- luacheck: ignore addonName
-- luacheck: read globals CreateFrame GameTooltip GetMoneyString date
local CreateFrame, GameTooltip, GetMoneyString, date = CreateFrame, GameTooltip, GetMoneyString, date
local ipairs, pairs, tostring, unpack = ipairs, pairs, tostring, unpack
local min, max, floor, huge = math.min, math.max, math.floor, math.huge
local L = ns.L
local Trend = {}; ns.TrendPlot = Trend
local C = ns.Widgets and ns.Widgets.color or {accent={0.39,0.85,0.70},gold={0.96,0.79,0.35}}

local function Tooltip(node)
    local point=node.point
    if not point then return end
    local plot=node:GetParent()
    if plot.ShowTrendTooltip then plot.ShowTrendTooltip(node,point); return end
    GameTooltip:SetOwner(node,"ANCHOR_RIGHT")
    local daily=point.period=="day"
    GameTooltip:SetText(date(daily and "%m/%d" or "%m/%d %H:%M",point.time)..(node.latest and L[" · 最新"] or ""))
    GameTooltip:AddDoubleLine(daily and L["当日末次最低价"] or L["小时末次最低价"],
        GetMoneyString(floor(point.price),true),0.65,0.72,0.72,1,1,1)
    GameTooltip:AddDoubleLine(L["在售"],tostring(point.quantity or 0),0.65,0.72,0.72,1,1,1)
    GameTooltip:Show()
end

local function AcquireNode(plot,index)
    local node=plot.trendNodes[index]
    if node then return node end
    node=CreateFrame("Button",nil,plot)
    node:SetSize(10,10)
    node.dot=node:CreateTexture(nil,"OVERLAY")
    node.dot:SetPoint("CENTER")
    node:SetScript("OnEnter",Tooltip)
    node:SetScript("OnLeave",function() GameTooltip:Hide() end)
    node:SetScript("OnHide",function(self)
        if GameTooltip:IsOwned(self) then GameTooltip:Hide() end
    end)
    plot.trendNodes[index]=node
    return node
end

local function ClearPlot(plot)
    plot.trendNodes=plot.trendNodes or {}
    plot.trendLines=plot.trendLines or {}
    for _,node in ipairs(plot.trendNodes) do node:Hide(); node.point=nil end
    for _,line in pairs(plot.trendLines) do line:Hide() end
    if plot.distributionMarks then
        for _,marks in pairs(plot.distributionMarks) do
            for _,mark in pairs(marks) do mark:Hide() end
        end
    end
end

local function PlacePoint(plot,index,point,x,y,latest)
    local node=AcquireNode(plot,index)
    node.point=point; node.latest=latest
    node:ClearAllPoints(); node:SetPoint("CENTER",plot,"BOTTOMLEFT",x,y)
    node:SetFrameLevel(plot:GetFrameLevel()+(latest and 3 or 2))
    node.dot:SetSize(latest and 8 or 4,latest and 8 or 4)
    node.dot:SetColorTexture(unpack(latest and C.gold or C.accent)); node:Show()
end

local function PlaceSegment(plot,index,x1,y1,x2,y2)
    local line=plot.trendLines[index]
    if not line and plot.CreateLine then
        line=plot:CreateLine(nil,"ARTWORK")
        plot.trendLines[index]=line
    end
    if not line then return end
    line:SetColorTexture(unpack(C.accent)); line:SetThickness(1.5)
    line:SetStartPoint("BOTTOMLEFT",plot,x1,y1)
    line:SetEndPoint("BOTTOMLEFT",plot,x2,y2); line:Show()
end

-- Points are chronological observations at the requested hour/day granularity.
function Trend.Render(plot,points,first,ending)
    ClearPlot(plot)
    if #points==0 then return nil,nil end
    local low,high=huge,-huge
    for _,point in ipairs(points) do low=min(low,point.price); high=max(high,point.price) end
    local width,height=max(0,plot:GetWidth()),max(0,plot:GetHeight())
    local duration=max(1,ending-first)
    local previousX,previousY
    for index,point in ipairs(points) do
        local x=max(0,min(width,(point.time-first)/duration*width))
        local y=high==low and height/2 or (point.price-low)/(high-low)*height
        PlacePoint(plot,index,point,x,y,index==#points)
        if previousX then PlaceSegment(plot,index-1,previousX,previousY,x,y) end
        previousX,previousY=x,y
    end
    return low,high
end

local function Price(value)
    return type(value)=="number" and value>0 and value<huge
end

local function Quartiles(point)
    local q1,q3=point.q1,point.q3
    if not Price(q1) or not Price(q3) or q1>point.price or point.price>q3 then return end
    local low,high=point.lowWhisker,point.highWhisker
    return q1,q3,Price(low) and low<=q1 and low or nil,Price(high) and high>=q3 and high or nil
end

local function PlaceMark(plot,marks,key,layer,x,y,width,height,alpha)
    local mark=marks[key]
    if not mark then
        mark=plot:CreateTexture(nil,layer)
        marks[key]=mark
    end
    if not mark then return end
    local color=C.accent
    mark:ClearAllPoints(); mark:SetPoint("BOTTOMLEFT",plot,"BOTTOMLEFT",x,y)
    mark:SetSize(width,height)
    mark:SetColorTexture(color[1],color[2],color[3],alpha)
    mark:Show()
end

local function PlaceBox(plot,index,x,width,bottom,top,lower,upper)
    if not plot.CreateTexture then return end
    local marks=plot.distributionMarks[index]
    if not marks then marks={}; plot.distributionMarks[index]=marks end
    local cap=min(width,6)
    PlaceMark(plot,marks,"box","BORDER",x-width/2,bottom,width,max(1,top-bottom),.34)
    if lower then
        PlaceMark(plot,marks,"lowerStem","ARTWORK",x-.5,lower,1,max(1,bottom-lower),.7)
        PlaceMark(plot,marks,"lowerCap","ARTWORK",x-cap/2,lower,cap,1,.7)
    end
    if upper then
        PlaceMark(plot,marks,"upperStem","ARTWORK",x-.5,top,1,max(1,upper-top),.7)
        PlaceMark(plot,marks,"upperCap","ARTWORK",x-cap/2,upper,cap,1,.7)
    end
end

-- Daily snapshots have one median per market day. Actual extremes stay in the tooltip.
function Trend.RenderDistribution(plot,points,first,ending)
    ClearPlot(plot)
    if #points==0 then return nil,nil end
    local low,high=huge,-huge
    for _,point in ipairs(points) do
        local q1,q3,lower,upper=Quartiles(point)
        low=min(low,lower or q1 or point.price)
        high=max(high,upper or q3 or point.price)
    end
    plot.distributionMarks=plot.distributionMarks or {}
    local width,height=max(0,plot:GetWidth()),max(0,plot:GetHeight())
    local duration=max(1,ending-first)
    local boxWidth=max(1,min(12,width*86400/duration*.52))
    local inset=min(width/2,boxWidth/2)
    local function Y(value)
        if value then return high==low and height/2 or (value-low)/(high-low)*height end
    end
    local previousX,previousY,previousDay
    for index,point in ipairs(points) do
        local x=inset+max(0,min(1,(point.time-first)/duration))*(width-2*inset)
        local y=Y(point.price)
        local q1,q3,lower,upper=Quartiles(point)
        if q1 then PlaceBox(plot,index,x,boxWidth,Y(q1),Y(q3),Y(lower),Y(upper)) end
        PlacePoint(plot,index,point,x,y,index==#points)
        local day=type(point.day)=="number" and point.day or nil
        if previousDay and day==previousDay+1 then
            PlaceSegment(plot,index-1,previousX,previousY,x,y)
        end
        previousX,previousY,previousDay=x,y,day
    end
    return low,high
end
