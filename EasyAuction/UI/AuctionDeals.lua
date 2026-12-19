-- luacheck: read globals CreateFrame GameTooltip GetMoneyString C_Item BreakUpLargeNumbers date
local _, ns = ...
local W, L = ns.Widgets, ns.L
local C = W.color
local View = {}
ns.AuctionDealsView = View

local WIDTH, CARD, GAP, ROW, PAGE_ROWS = 754, 371, 12, 34, 4
local TABS = {{"overview","今日洞察"},{"advice","投资建议"},{"market","涨跌排行"},{"prices","行情"}}
local GROUPS = {
    advice={{"deals","recipes"},{"lowBuy","highSell"}},
    market={{"priceUp","priceDown"},{"supplyUp","supplyDown"},{"spread"}},
}
local CARDS = {
    deals={"捡漏", "卖店价高于买入价 · 右键核价"},
    recipes={"做了卖赚钱的配方", "按已缓存配方和同一快照估价。"},
    lowBuy={"低吸 · 比预期低", "本地完整日快照的 95% 参考区间。"},
    highSell={"高抛 · 比预期高", "本地完整日快照的 95% 参考区间。"},
    spread={"价格区间最宽", "按 (Q3 − Q1) / 指导价排序，至少 5 单。"},
    priceUp={"相对市场涨幅", "按偏离整体市场涨跌的程度排序，两次扫描各至少 5 单。"},
    priceDown={"相对市场跌幅", "按偏离整体市场涨跌的程度排序，两次扫描各至少 5 单。"},
    supplyUp={"供应增加最多", "按在售份额相对变化排序。"},
    supplyDown={"供应减少最多", "按在售份额相对变化排序。"},
}
local SUPPLY_SIGNALS = {sweep="扫货",dump="压价"}
local EMPTY = {}
local format, floor, min, max = string.format, math.floor, math.min, math.max

local function Money(value)
    return GetMoneyString(floor((value or 0)+0.5),true)
end

local function Percent(value)
    return format("%+.1f%%",(value or 0)*100)
end

local function Number(value)
    return BreakUpLargeNumbers and BreakUpLargeNumbers(value or 0) or tostring(value or 0)
end

local function ItemName(row, meta)
    local name=row.name or meta and meta.name or tostring(row.itemKey.itemID)
    if not meta or not meta.qualityKnown or not C_Item or not C_Item.GetItemQualityColor then return name end
    local r,g,b=C_Item.GetItemQualityColor(meta.quality)
    if not (r and g and b) then return name end
    return format("|cff%02x%02x%02x%s|r",floor(r*255+.5),floor(g*255+.5),floor(b*255+.5),name)
end

local function Rule(parent, x, y, width)
    local line=parent:CreateTexture(nil,"BORDER")
    line:SetPoint("TOPLEFT",x,y)
    line:SetSize(width,1)
    W.ThemeTexture(line,"line",.24)
end

local function Detail(kind, row)
    if kind=="vendor" or kind=="resale" then
        local deal=row[kind]
        local quantity,cost=deal.quantity or deal.best.quantity,deal.cost or deal.best.cost
        local note=kind=="vendor" and format(L["%s 件 · 花 %s · 卖店 %s"],
            Number(quantity),Money(cost),Money(quantity*deal.sellUnit))
            or format(L["%s 件 · 花 %s · 估售 %s / 件"],Number(quantity),Money(cost),Money(deal.sellUnit))
        return note,"+"..Money(deal.profit or deal.best.profit),"bull"
    end
    if kind=="recipes" then
        return format(L["材料 %s · 预计售价 %s"],Money(row.cost),Money(row.sellUnit*(row.quantity or 1))),
            "+"..Money(row.profit),"bull"
    end
    if kind=="spread" then
        return format("%s – %s  ·  %s %s",Money(row.q1),Money(row.q3),L["指导价"],Money(row.median)),
            format("%.1f%%",row.spread*100),"gold"
    end
    if kind=="lowBuy" or kind=="highSell" then
        local change=kind=="lowBuy" and row.referencePrice/row.median-1 or row.priceVsReference
        return format(L["指导价 %s · 参考 %s"],Money(row.median),Money(row.referencePrice)),
            Percent(change),kind=="lowBuy" and "bull" or "bear"
    end
    if kind=="supplyUp" or kind=="supplyDown" then
        local signal=SUPPLY_SIGNALS[row.signal]
        local value=Percent(row.shareChange)
        if signal then value=L[signal].."  "..value end
        return format(L["份额 %.3f%% → %.3f%% · 指导价 %s"],
            row.previousShare*100,row.share*100,Money(row.median)),value,"text"
    end
    return format(L["%s / 件 · %s 件 · %+.1fσ"],Money(row.median),Number(row.quantity),row.priceZ),
        Percent(row.priceAdjusted),row.priceAdjusted<0 and "bear" or "bull"
end

function View.Create(parent)
    if View.page then return View.page end
    local deals,purchase,recipeService=ns.AuctionDeals,ns.AuctionDealsPurchase,ns.AuctionDealsRecipes
    local priceService=ns.AuctionDealsPrices
    local page=CreateFrame("Frame",nil,parent)
    page:SetAllPoints(parent); page:Hide()
    View.page=page

    W.Text(page,L["拍卖行商机"],12,-9,20,C.gold,168)
    local statsLabel=W.Text(page,"",182,-14,11,C.muted,174)
    local stamp=W.Surface(page,12,-37,766,24,"input")
    local mark=stamp:CreateTexture(nil,"ARTWORK")
    mark:SetPoint("TOPLEFT"); mark:SetSize(2,24)
    W.ThemeTexture(mark,"gold",1)
    local snapshot=W.Text(stamp,"",9,-6,11,C.gold,748)
    local status=W.Text(page,"",12,-70,11,C.muted,612)
    local actionStatus, displayedReport
    local confirm=W.Button(page,L["确认购买"],638,-64,140,function()
        local ok,reason=purchase.Confirm()
        actionStatus=not ok and reason or nil
        page:Refresh()
    end,true,24)
    confirm:Hide()

    local scroll=CreateFrame("ScrollFrame",nil,page)
    scroll:SetPoint("TOPLEFT",12,-92)
    scroll:SetPoint("BOTTOMRIGHT",page,"BOTTOMRIGHT",-24,9)
    scroll:EnableMouseWheel(true)
    local body=CreateFrame("Frame",nil,scroll)
    body:SetSize(WIDTH,1); scroll:SetScrollChild(body)

    local scrollbar=CreateFrame("Slider",nil,page)
    scrollbar:SetPoint("TOPLEFT",scroll,"TOPRIGHT",5,0)
    scrollbar:SetPoint("BOTTOMRIGHT",scroll,"BOTTOMRIGHT",12,0)
    scrollbar:SetOrientation("VERTICAL")
    scrollbar:EnableMouse(true)
    scrollbar:SetMinMaxValues(0,1); scrollbar:SetValueStep(1)
    scrollbar:SetThumbTexture("Interface\\Buttons\\WHITE8X8")
    local thumb=scrollbar:GetThumbTexture()
    thumb:SetSize(7,30); W.ThemeTexture(thumb,"gold",.66)
    local track=scrollbar:CreateTexture(nil,"BACKGROUND")
    track:SetAllPoints(); W.ThemeTexture(track,"line",.42)

    local cards,sections,nav,scrollPositions={},{},{},{}
    local activeSection=View.requestedTab or "overview"
    if activeSection=="prices" and not priceService then activeSection="overview" end
    local pricePage
    local function ScrollRange()
        return max(0,body:GetHeight()-scroll:GetHeight())
    end
    local function ApplyScroll(value)
        scroll:SetVerticalScroll(min(value,ScrollRange()))
    end
    scrollbar:SetScript("OnValueChanged",function(_,value) ApplyScroll(value) end)
    local function SetScroll(value,interactive)
        value=max(0,min(ScrollRange(),value))
        if scrollbar:GetValue()~=value then scrollbar:SetValue(value)
        else ApplyScroll(value) end
        if interactive then GameTooltip:Hide() end
    end
    local function Wheel(_,delta)
        SetScroll(scrollbar:GetValue()-delta*76,true)
    end
    scroll:SetScript("OnMouseWheel",Wheel)
    function page:SelectTab(key)
        if not sections[key] then return false end
        if activeSection==key then return true end
        if activeSection=="prices" and pricePage then
            local release = priceService.Release or priceService.Close
            if release then release() end
        end
        if key=="prices" and deals.GetPriceSnapshot and deals.ReleaseReport then deals.ReleaseReport() end
        scrollPositions[activeSection]=scrollbar:GetValue()
        activeSection=key
        GameTooltip:Hide()
        if self:IsVisible() then self:Refresh(scrollPositions[key] or 0) end
        return true
    end
    for index,spec in ipairs(TABS) do
        local key,title=spec[1],L[spec[2]]
        if key~="prices" or priceService then
            local section=CreateFrame("Frame",nil,key=="prices" and page or body)
            sections[key]=section
            if key=="prices" then
                section:SetPoint("TOPLEFT",page,"TOPLEFT",0,-63)
                section:SetPoint("BOTTOMRIGHT",page,"BOTTOMRIGHT",0,0)
            else
                section:SetAllPoints(body)
                W.Text(section,title,0,-1,15,C.gold,WIDTH)
                Rule(section,0,-21,WIDTH)
            end
            local start=priceService and 366 or 462
            nav[key]=W.Button(page,title,start+(index-1)*104,-5,100,function()
                page:SelectTab(key)
            end,key==activeSection,25)
        end
    end

    local function OpenInsightItem(item)
        GameTooltip:Hide()
        if priceService and priceService.SelectItem then
            page:SelectTab("prices")
            priceService.SelectItem(item)
        else
            ns.UI.SearchAuctionItem(item)
        end
    end
    local insights=ns.AuctionDealsInsights.Create(sections.overview,Wheel,OpenInsightItem)
    local marketNotice=W.Text(sections.market,"",0,-28,11,C.muted,WIDTH)
    local anomalyNotice=W.Text(sections.advice,"",0,0,11,C.muted,WIDTH)

    local function OpenRecipe(row)
        if recipeService and recipeService.Open then recipeService.Open(row)
        else
            ns.ProfessionAssistant.SelectTab("profit")
            ns.UI.Open("assistant")
        end
    end

    local function Choose(row,mouse)
        if not row.data then return end
        GameTooltip:Hide()
        if mouse=="RightButton" and activeSection=="advice" and (row.kind=="vendor" or row.kind=="resale") then
            local ok,reason=purchase.Buy(row.data,row.kind)
            actionStatus=not ok and reason or nil
            page:Refresh()
        elseif mouse=="LeftButton" then
            if row.kind=="recipes" then OpenRecipe(row.data)
            else ns.UI.SearchAuctionItem(row.data) end
        end
    end

    local function Hover(owner,row)
        if not row.data then return end
        W.Tooltip(owner,row.data)
        local note,value=Detail(row.kind,row.data)
        GameTooltip:AddLine(value.."  ·  "..note,1,.87,.6,true)
        if row.kind=="vendor" or row.kind=="resale" then
            local deal=row.data[row.kind]
            local best=deal.best
            if row.kind=="resale" then
                GameTooltip:AddDoubleLine(L["历史中心价"],Money(deal.historyPrice))
                GameTooltip:AddDoubleLine(L["历史最低挂牌中心价"],Money(deal.historyMinPrice))
                GameTooltip:AddDoubleLine(L["完整历史日"],tostring(deal.referenceDays or 0))
                GameTooltip:AddDoubleLine(L["当前低四分位价"],Money(deal.currentQ1))
                GameTooltip:AddDoubleLine(L["买走后的最低挂牌"],Money(deal.bookPrice))
                GameTooltip:AddLine(L["估售取以上四价的最低值，收益扣除手续费。"],1,1,1,true)
                GameTooltip:AddLine(L["挂牌价差不代表成交收益，售出时间未知。"],1,.82,.0,true)
            end
            GameTooltip:AddLine(format(L["核价目标 · %s 件 · 快照买入价 %s"],Number(best.quantity),Money(best.cost)),
                1,1,1,true)
            GameTooltip:AddLine(L["右键核价，再右键确认购买。"],1,.82,.0,true)
        elseif row.kind=="lowBuy" then
            GameTooltip:AddLine(L["涨幅按回到参考价估算。"],1,1,1,true)
        elseif (row.kind=="supplyUp" or row.kind=="supplyDown") and row.data.signal then
            local description=row.data.signal=="sweep" and "份额下降至少 30%，且指导价上涨。"
                or "份额增加至少 50%，且指导价下跌。"
            GameTooltip:AddLine(L[description],1,1,1,true)
        end
        GameTooltip:Show()
    end

    local function Card(key,parentFrame)
        local spec=CARDS[key]
        local frame=W.Surface(parentFrame,0,0,CARD,1,"button")
        local card={frame=frame, rows={}, number=1}
        cards[key]=card
        card.title=W.Text(frame,L[spec[1]],9,-8,13,C.gold,CARD-110)
        card.count=W.Text(frame,"",CARD-92,-9,11,C.muted,82)
        card.count:SetJustifyH("RIGHT")
        card.note=W.Text(frame,L[spec[2]],9,key=="deals" and -57 or -29,11,C.muted,CARD-18)
        card.note:SetWordWrap(true)
        card.bodyY=key=="deals" and 78 or 58
        Rule(frame,9,1-card.bodyY,CARD-18)
        card.empty=W.Text(frame,"",9,-card.bodyY-8,11,C.muted,CARD-18)
        card.empty:SetWordWrap(true)
        for index=1,PAGE_ROWS do
            local row=W.ListRow(frame,7,-card.bodyY-(index-1)*ROW,CARD-14,ROW,Choose)
            row:RegisterForClicks("LeftButtonUp","RightButtonUp")
            row.icon=W.Icon(row,3,-5,22,function(_,mouse) Choose(row,mouse) end)
            row.name=W.Text(row,"",30,-4,12,C.text,198)
            row.value=W.Text(row,"",231,-3,12,C.gold,122)
            row.value:SetJustifyH("RIGHT")
            row.note=W.Text(row,"",30,-20,10,C.muted,322)
            Rule(row,2,-ROW+1,CARD-18)
            row:SetScript("OnEnter",function(self) Hover(self,self) end)
            row:SetScript("OnLeave",function() GameTooltip:Hide() end)
            row.icon:SetScript("OnEnter",function(self) Hover(self,row) end)
            row:EnableMouseWheel(true); row:SetScript("OnMouseWheel",Wheel)
            row.icon:EnableMouseWheel(true); row.icon:SetScript("OnMouseWheel",Wheel)
            card.rows[index]=row
        end
        local function Move(delta)
            card.number=card.number+delta
            GameTooltip:Hide()
            page:Refresh()
        end
        card.back=W.Button(frame,"‹",CARD-71,0,27,function() Move(-1) end,false,22)
        card.next=W.Button(frame,"›",CARD-40,0,27,function() Move(1) end,false,22)
        card.index=W.Text(frame,"",9,0,10,C.muted,CARD-100)
        return card
    end

    for group,pairsOfCards in pairs(GROUPS) do
        for _,pair in ipairs(pairsOfCards) do
            for _,key in ipairs(pair) do Card(key,sections[group]) end
        end
    end
    if ns.Style then
        ns.Style:OnTheme(function(palette)
            if palette.key~="blizzard" then return end
            stamp:SetBackdropColor(.17,.145,.105,1)
            stamp:SetBackdropBorderColor(.24,.205,.15,1)
            for _,card in pairs(cards) do
                card.frame:SetBackdropColor(.104,.112,.13,1)
                card.frame:SetBackdropBorderColor(.20,.208,.23,1)
            end
        end)
    end
    local dealKind="vendor"
    local function DealKind(kind)
        if dealKind~=kind then cards.deals.number=1 end
        dealKind=kind
        page:Refresh()
    end
    local vendor=W.Button(cards.deals.frame,"",9,-29,100,function() DealKind("vendor") end,true,22)
    local resale=W.Button(cards.deals.frame,"",113,-29,100,function() DealKind("resale") end,false,22)
    local recipeButton=W.Button(cards.recipes.frame,L["全部配方利润"],9,0,142,function() OpenRecipe() end,false,22)

    local function AnomalyEmpty(report)
        local days,required=report.anomalyDays or 0,report.anomalyRequiredDays or 5
        if days<required then return format(L["需要至少 %d 个完整历史日，当前覆盖 %d 日。"],required,days) end
        if not report.anomalyCompared or report.anomalyCompared==0 then
            return L["已有历史日快照，同一物品还需足够的有效挂单。"]
        end
    end

    local function Populate(key,rows,empty,quoteKey,buyKind)
        local card=cards[key]
        local kind=key=="deals" and dealKind or key
        local count=#rows
        local pages=max(1,math.ceil(count/PAGE_ROWS))
        card.number=max(1,min(card.number,pages))
        local first=(card.number-1)*PAGE_ROWS+1
        local rowCount=min(PAGE_ROWS,max(0,count-first+1))
        for index,row in ipairs(card.rows) do
            local entry=rows[first+index-1]
            if entry and (entry~=row.data or kind~=row.kind) then
                local meta=row.icon:SetEntry(entry)
                local note,value,role=Detail(kind,entry)
                row.name:SetText(ItemName(entry,meta))
                row.note:SetText(note); row.value:SetText(value)
                W.SetTextRole(row.value,role)
            elseif not entry then row.icon.entry=nil end
            row.data,row.kind=entry,kind
            row:SetShown(entry~=nil)
            if entry then
                local selected=key=="deals" and buyKind==kind and quoteKey~=nil and entry.key==quoteKey
                if selected~=row.selected then
                    row.selected=selected
                    W.StyleListRow(row,selected,index%2==0)
                end
            end
        end
        if key~="deals" then card.count:SetText(count>0 and Number(count) or "") end
        card.empty:SetText(empty or L["暂无符合条件的数据"])
        card.empty:SetShown(count==0)
        local pager=pages>1
        local footerY=card.bodyY+max(rowCount*ROW,36)+4
        for index,button in ipairs({card.back,card.next}) do
            button:ClearAllPoints()
            button:SetPoint("TOPLEFT",CARD-(index==1 and 71 or 40),-footerY)
            button:SetShown(pager)
            W.Enabled(button,index==1 and card.number>1 or index==2 and card.number<pages)
        end
        card.index:ClearAllPoints(); card.index:SetPoint("TOPLEFT",9,-footerY-5)
        card.index:SetText(format(L["%d–%d / %d"],first,first+rowCount-1,count))
        card.index:SetShown(pager and key~="recipes")
        if key=="recipes" then
            recipeButton:ClearAllPoints(); recipeButton:SetPoint("TOPLEFT",9,-footerY)
        end
        card.height=footerY+((pager or key=="recipes") and 29 or 3)
    end

    local function releaseRows()
        insights:Clear()
        for _,card in pairs(cards) do
            for _,row in ipairs(card.rows) do row.data,row.icon.entry=nil,nil end
        end
    end

    function page.Refresh(_,requestedScroll)
        local prior=requestedScroll or scrollbar:GetValue()
        local getReport=activeSection=="prices" and deals.GetPriceSnapshot or deals.GetReport
        local report=getReport()
        if report and not report.time then report=nil end
        if report~=displayedReport then
            releaseRows()
            displayedReport=report
            for _,card in pairs(cards) do card.number=1 end
        end

        for key,section in pairs(sections) do
            local active=key==activeSection
            section:SetShown(active)
            W.SetButtonState(nav[key],active)
        end
        local advice=activeSection=="advice"
        scroll:SetPoint("TOPLEFT",page,"TOPLEFT",12,advice and -92 or -68)
        status:SetShown(advice)
        local quoteKey,buyKind
        if advice then
            local buy,kind=purchase.GetStatus()
            buyKind=kind
            local task=buy and buy.tasks and buy.tasks[buy.index or 1]
            local canConfirm=task and (buy.state=="ready" or buy.state=="needs-click")
            confirm:SetShown(canConfirm==true and ns.open==true)
            confirm.label:SetText(buy and buy.state=="needs-click" and L["继续"] or L["确认购买"])
            local purchaseNote
            if canConfirm then
                quoteKey=ns.Store.Key(task.itemKey)
                purchaseNote=format(L["%s × %d · 待确认总价 %s"],task.name,task.quantity,Money(task.totalPrice))
            elseif buy and buy.state~="cancelled" then
                purchaseNote=buy.message or ns.Market.Snapshot().message
            end
            local statusText=actionStatus or purchaseNote or deals.GetStatus()
            status:SetText(statusText and statusText~="" and statusText or L["右键核价，再右键确认购买。"])
        else
            confirm:Hide()
        end

        local stampText=L["暂无全量行情，请先全量扫描。"]
        statsLabel:SetText("")
        if report then
            local stats=report.overview
            stampText=format(L["采集于 %s · 以拍卖行实时挂单为准"],date("%m-%d %H:%M",report.time))
            if report.previousTime then
                stampText=stampText.."  ·  "..format(L["上次扫描 %s"],date("%m-%d %H:%M",report.previousTime))
            end
            if report.partial then
                stampText=stampText.."  ·  "..format(L["快照缺少 %d 条挂单资料"],report.skipped or 0)
            end
            if stats then
                statsLabel:SetText(format(L["%s 种 · %s 单"],Number(stats.itemCount),Number(stats.listingCount)))
            end
        end
        snapshot:SetText(stampText)

        scroll:SetShown(activeSection~="prices")
        if activeSection=="prices" then
            scrollbar:Hide()
            if not pricePage then pricePage=priceService.Create(sections.prices) end
            priceService.Refresh()
            return
        end
        local y=31
        if activeSection=="overview" then
            y=insights:Refresh(report)
        else
            local recipes,recipeNote,vendorRows,resaleRows
            local anomalyNote
            local noComparison=report and not report.previousTime
            if advice then
                if report and recipeService then recipes,recipeNote=recipeService.GetRows(report) end
                vendorRows,resaleRows=report and report.vendor or EMPTY,report and report.resale or EMPTY
                cards.deals.count:SetText(report and Number(#vendorRows+#resaleRows) or "")
                vendor.label:SetText(format(L["卖店 %d"],#vendorRows)); W.SetButtonState(vendor,dealKind=="vendor")
                resale.label:SetText(format(L["转手 %d"],#resaleRows)); W.SetButtonState(resale,dealKind=="resale")
                cards.deals.note:SetText(dealKind=="vendor" and L[CARDS.deals[2]]
                    or L["历史校验后的价差估算 · 右键核价"])
                anomalyNote=report and AnomalyEmpty(report)
                anomalyNotice:SetText(anomalyNote or "")
                anomalyNotice:SetShown(anomalyNote~=nil and anomalyNote~=false)
            else
                marketNotice:SetText(noComparison and L["累计两次完整扫描后查看涨跌。"] or "")
                marketNotice:SetShown(noComparison==true)
                if noComparison then y=y+19 end
            end
            for index,pair in ipairs(GROUPS[activeSection]) do
                if advice and index==2 and anomalyNote then
                    anomalyNotice:ClearAllPoints(); anomalyNotice:SetPoint("TOPLEFT",0,-y)
                    y=y+19
                end
                local height=0
                for column,key in ipairs(pair) do
                    local rows=report and report[key] or EMPTY
                    local empty=not report and "" or nil
                    if key=="deals" then
                        rows=dealKind=="vendor" and vendorRows or resaleRows
                        if dealKind=="resale" and report then
                            empty=L["暂无转手建议：需 5 个完整日的指导价与最低挂牌记录，并通过扣费价差校验。"]
                        end
                    elseif key=="recipes" then rows,empty=recipes or EMPTY,recipeNote or empty
                    elseif (advice and anomalyNote) or (noComparison and key~="spread") then
                        empty=""
                    end
                    Populate(key,rows,empty,quoteKey,buyKind)
                    local card=cards[key]
                    card.frame:ClearAllPoints(); card.frame:SetPoint("TOPLEFT",(column-1)*(CARD+GAP),-y)
                    height=max(height,card.height)
                end
                for _,key in ipairs(pair) do cards[key].frame:SetHeight(height) end
                y=y+height+9
            end
        end
        body:SetHeight(y)
        local range=ScrollRange()
        scrollbar:SetMinMaxValues(0,max(1,range)); scrollbar:SetShown(range>0)
        SetScroll(prior)
    end

    page:SetScript("OnShow",page.Refresh)
    page:SetScript("OnHide",function()
        GameTooltip:Hide()
        if pricePage then
            local release = priceService.Release or priceService.Close
            if release then release() end
        end
        local buy=purchase.GetStatus()
        if buy and (buy.state=="quoting" or buy.state=="ready" or buy.state=="needs-click") then purchase.Cancel() end
        actionStatus,displayedReport=nil,nil
        releaseRows()
        if deals.ReleaseReport then deals.ReleaseReport() end
    end)
    return page
end

function View.Refresh()
    local page=View.page
    if page and page:IsVisible() then page:Refresh() end
end

function View.SelectTab(key)
    for _,tab in ipairs(TABS) do
        if tab[1]==key then
            if key=="prices" and not ns.AuctionDealsPrices then return false end
            View.requestedTab=key
            return not View.page or View.page:SelectTab(key)
        end
    end
    return false
end
