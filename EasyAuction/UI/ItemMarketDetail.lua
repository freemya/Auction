-- luacheck: read globals CreateFrame GameTooltip GetMoneyString date
local _, ns=...
local W,L=ns.Widgets,ns.L
local C=W.color
local floor,min,max=math.floor,math.min,math.max
local format=string.format
local ROWS=3
local EMPTY={}
local COIN="|TInterface\\MoneyFrame\\UI-%sIcon:8:8:0:0|t"

local function Money(price)
    return price and GetMoneyString(floor(price+.5),true) or "—"
end

local function ShortMoney(price)
    if not price then return "—" end
    if price>=10000 then return format("%.1f",price/10000)..format(COIN,"Gold") end
    if price>=100 then return format("%.1f",price/100)..format(COIN,"Silver") end
    return tostring(floor(price+.5))..format(COIN,"Copper")
end

local function Range(low,high,short)
    if not low and not high then return "—" end
    local money=short and ShortMoney or Money
    return money(low).." – "..money(high)
end

local function Count(value,short)
    if not value then return "—" end
    if short and value>=1000 then return format("%.1fk",value/1000) end
    return tostring(value)
end

local function Volume(lots,stock,short)
    if not lots and not stock then return "—" end
    return Count(lots,short).." / "..Count(stock,short)
end

local function Change(price,base)
    if price and base and base>0 then return format("%+.1f%%",(price/base-1)*100) end
end

local function Cell(parent,text,x,y,width,align,role,size)
    local label=W.Text(parent,text,x,y,size or 10,C[role or "text"],width)
    label:SetJustifyH(align or "LEFT")
    label:SetWordWrap(false)
    return label
end

local function ShowSample(owner,point,market)
    GameTooltip:SetOwner(owner,"ANCHOR_RIGHT")
    local title=date(market and not point.listingCount and "%m/%d" or "%m/%d %H:%M",point.time)
    GameTooltip:SetText(title)
    if market then
        GameTooltip:AddDoubleLine(L["指导价"],Money(point.price))
        if point.q1 and point.q3 then GameTooltip:AddDoubleLine("Q1–Q3",Range(point.q1,point.q3)) end
        if point.minUnit or point.maxUnit then
            GameTooltip:AddDoubleLine(L["最低 / 最高"],Range(point.minUnit,point.maxUnit))
        end
        if point.listingCount and point.quantity then
            GameTooltip:AddDoubleLine(L["挂单 / 数量"],Volume(point.listingCount,point.quantity))
        end
        if point.outliers then GameTooltip:AddDoubleLine(L["离群挂单"],tostring(point.outliers)) end
    else
        GameTooltip:AddDoubleLine(L[point.period=="hour" and "小时末次最低价" or "当日末次最低价"],Money(point.price))
        if point.quantity then GameTooltip:AddDoubleLine(L["在售"],tostring(point.quantity)) end
    end
    GameTooltip:Show()
end

function W.ItemMarketDetail(parent,x,y,onClose,onRange)
    local panel=W.Surface(parent,x,y,272,476)
    panel:SetFrameLevel(parent:GetFrameLevel()+15)
    panel:EnableMouse(true)
    local icon=W.Icon(panel,12,-12,34)
    local title=Cell(panel,"",56,-12,176,nil,"text",13)
    local stamp=Cell(panel,"",56,-32,179,nil,"muted")
    W.Button(panel,"×",238,-8,24,onClose,false,22)

    local primary=Cell(panel,L["指导价"],12,-58,91,nil,"muted",11)
    local headline=Cell(panel,"",107,-55,153,"RIGHT","gold",14)
    local labels={["quartiles"]="Q1–Q3",["extremes"]=L["最低 / 最高"],
        ["volume"]=L["挂单 / 数量"],["previous"]=L["较上次扫描"],["reference"]=L["历史参考价"]}
    local values={}
    for index,key in ipairs({"quartiles","extremes","volume","previous","reference"}) do
        local top=-80-(index-1)*17
        local label=Cell(panel,labels[key],12,top,93,nil,"muted")
        if key=="reference" then panel.referenceLabel=label end
        values[key]=Cell(panel,"",105,top,155,"RIGHT")
    end

    local activeDays=1
    local buttons={}
    for index,choice in ipairs({{1,"24H"},{7,L["7天"]},{30,L["30天"]}}) do
        local button=W.Tab(panel,choice[2],12+(index-1)*84,-170,80,function() onRange(choice[1]) end)
        local line=button:CreateTexture(nil,"OVERLAY")
        line:SetSize(80,2); line:SetPoint("BOTTOMLEFT")
        button.active=line
        buttons[choice[1]]=button
    end
    local chartTitle=Cell(panel,"",12,-200,168,nil,"gold",11)
    local count=Cell(panel,"",181,-201,79,"RIGHT","muted")
    local high=Cell(panel,"",12,-219,122,nil,"muted",9)
    local plot=CreateFrame("Frame",nil,panel)
    plot:SetPoint("TOPLEFT",14,-234); plot:SetSize(244,75)
    local grid={}
    for index=0,2 do
        local line=plot:CreateTexture(nil,"BACKGROUND")
        line:SetSize(244,1); line:SetPoint("BOTTOMLEFT",0,index*37.5); line:SetAlpha(.55)
        grid[#grid+1]=line
    end
    local low=Cell(panel,"",12,-312,122,nil,"muted",9)
    local start=Cell(panel,"",12,-328,121,nil,"muted",9)
    local ending=Cell(panel,"",138,-328,122,"RIGHT","muted",9)
    local empty=Cell(panel,L["暂无采样"],12,-260,248,"CENTER","muted",11)

    local tableTitle=Cell(panel,L["样本明细"],12,-351,150,nil,"gold",11)
    local columns={{L["日期"],12,44},{L["指导价"],57,61},{"Q1–Q3",122,86},{L["挂单 / 数量"],212,48}}
    local headings={}
    for index,column in ipairs(columns) do
        headings[index]=Cell(panel,column[1],column[2],-368,column[3],index==1 and "LEFT" or "RIGHT","muted",9)
    end
    local rows={}
    local samples,market,hourly,samplePage=EMPTY,false,false,1
    local back,forward
    local counter=Cell(panel,"",42,-451,188,"CENTER","muted",10)
    local function FillRows()
        local from=(samplePage-1)*ROWS
        for n,row in ipairs(rows) do
            local point=samples[#samples-from-n+1]
            row.point=point
            row:SetShown(point~=nil)
            if point then
                row.cells[1]:SetText(date(hourly and "%H:%M" or "%m/%d",point.time))
                row.cells[2]:SetText(ShortMoney(point.price))
                row.cells[3]:SetText(market and Range(point.q1,point.q3,true) or "")
                row.cells[4]:SetText(market and Volume(point.listingCount,point.quantity,true)
                    or Count(point.quantity,true))
            end
        end
        local many=#samples>ROWS
        counter:SetText(many and format(L["%d–%d / %d"],from+1,min(from+ROWS,#samples),#samples) or "")
        back:SetShown(many); forward:SetShown(many)
        W.Enabled(back,samplePage>1); W.Enabled(forward,from+ROWS<#samples)
    end
    for index=1,ROWS do
        local row=W.ListRow(panel,8,-380-(index-1)*20,256,20)
        row.cells={}
        for n,column in ipairs(columns) do
            row.cells[n]=Cell(row,"",column[2]-8,-4,column[3],n==1 and "LEFT" or "RIGHT",nil,9)
        end
        row:SetScript("OnEnter",function(button) if button.point then ShowSample(button,button.point,market) end end)
        row:SetScript("OnLeave",function() GameTooltip:Hide() end)
        rows[index]=row
    end
    back=W.Button(panel,"‹",12,-444,26,function() samplePage=samplePage-1; FillRows() end,false,22)
    forward=W.Button(panel,"›",234,-444,26,function() samplePage=samplePage+1; FillRows() end,false,22)
    plot.ShowTrendTooltip=function(owner,point) ShowSample(owner,point,market) end

    function panel.ApplyTheme()
        for days,button in pairs(buttons) do
            W.SetButtonState(button,days==activeDays,false)
            button.active:SetColorTexture(unpack(C.accent))
            button.active:SetShown(days==activeDays and not W.IsBlizzardTheme())
        end
        for _,line in ipairs(grid) do line:SetColorTexture(unpack(C.grid)) end
    end

    function panel:Refresh(entry,name,days)
        local key=entry.itemKey
        local identity=ns.Store.Key(key)
        local _,first,last=ns.Prices.ChartTrend(nil,days)
        local deals=ns.AuctionDeals
        local history=deals and deals.IsEnabled() and deals.GetItemHistory(key,first,last) or EMPTY
        local latest,previous,reference=history.latest,history.previous,history.reference
        local prices=not latest and ns.Prices.Get(key)
        local price=latest and latest.price or prices and prices.last
        local observed=latest and latest.time or prices and prices.updated
        icon:SetEntry(entry)
        title:SetText(name)
        primary:SetText(L[latest and "指导价" or "观测最低价"])
        headline:SetText(Money(price))
        stamp:SetText(observed and format(L[latest and "完整扫描 %s" or "报价采样 %s"],
            date("%m/%d %H:%M",observed)) or "")
        values.quartiles:SetText(latest and Range(latest.q1,latest.q3) or "—")
        values.extremes:SetText(latest and Range(latest.minUnit,latest.maxUnit) or "—")
        values.volume:SetText(latest and Volume(latest.listingCount,latest.quantity) or "—")
        local delta=latest and previous and Change(latest.price,previous.price)
        values.previous:SetText(delta or "—")
        W.SetTextRole(values.previous,delta and (latest.price>previous.price and "bull"
            or latest.price<previous.price and "bear") or "muted")
        local relative=latest and reference and Change(latest.price,reference.price)
        values.reference:SetText(relative and Money(reference.price).."  "..relative or "—")
        self.reference=reference

        local daily=history.points or EMPTY
        samples,market=daily,days~=1 and #daily>0
        if not market then
            samples=ns.Prices.ChartTrend(key,days)
            if #samples==0 and #daily>0 then samples,market=daily,true end
        end
        hourly=days==1 and not market
        if identity~=self.identity or days~=activeDays or market~=self.market then samplePage=1 end
        self.identity,self.market,activeDays=identity,market,days
        samplePage=min(samplePage,max(1,math.ceil(#samples/ROWS)))
        self.ApplyTheme()
        chartTitle:SetText(L[market and "日指导价与价格分布" or hourly and "小时末次最低价" or "当日末次最低价"])
        count:SetText(format(L[hourly and "样本 %d 小时" or "样本 %d 天"],#samples))
        local draw=market and ns.TrendPlot.RenderDistribution or ns.TrendPlot.Render
        local bottom,top=draw(plot,samples,first,last)
        high:SetText(top and Money(top) or ""); low:SetText(bottom and Money(bottom) or "")
        local axis=hourly and "%m/%d %H:%M" or "%m/%d"
        start:SetText(date(axis,first)); ending:SetText(date(axis,last))
        local hasSamples=#samples>0
        empty:SetShown(not hasSamples)
        tableTitle:SetShown(hasSamples)
        for _,heading in ipairs(headings) do heading:SetShown(hasSamples) end
        headings[1]:SetText(L[hourly and "时间" or "日期"])
        headings[2]:SetText(L[market and "指导价" or "最低"])
        headings[3]:SetShown(hasSamples and market)
        headings[4]:SetText(L[market and "挂单 / 数量" or "在售"])
        FillRows()
    end

    local referenceHint=CreateFrame("Frame",nil,panel)
    referenceHint:SetPoint("TOPLEFT",panel.referenceLabel,"TOPLEFT",0,2)
    referenceHint:SetSize(248,16); referenceHint:EnableMouse(true)
    referenceHint:SetScript("OnEnter",function(owner)
        GameTooltip:SetOwner(owner,"ANCHOR_RIGHT")
        GameTooltip:SetText(L["历史参考价"])
        local reference=panel.reference
        if reference then
            GameTooltip:AddDoubleLine("95%",Range(reference.low,reference.high))
            GameTooltip:AddLine(format(L["样本 %d 天"],reference.count))
        else
            GameTooltip:AddLine(L["至少需要 5 个完整日的可比指导价。"],1,1,1,true)
        end
        GameTooltip:Show()
    end)
    referenceHint:SetScript("OnLeave",function() GameTooltip:Hide() end)
    function panel:Clear()
        icon.entry=nil
        self.identity,self.reference=nil,nil
        samples,samplePage=EMPTY,1
        for _,row in ipairs(rows) do row.point=nil end
        ns.TrendPlot.Render(plot,EMPTY,0,0)
    end
    panel:Hide()
    return panel
end
