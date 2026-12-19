-- A selected route owns its quote sequence and explicit purchases.
-- It never creates a saved shopping list or submits a purchase from a callback.
-- luacheck: read globals C_Timer GetMoneyString C_Item UIParent GameTooltip date
local _, ns = ...
local W, L = ns.Widgets, ns.L
local Purchase = {}
ns.MerchantFavorPurchase = Purchase
local panel, selected, ownedSearch, ownedBuy, revision = nil, nil, nil, nil, 0
local RefreshQuotes, commitCount, rebuildTicketItems
local PANEL_HEIGHT = 580

local function money(amount)
    return type(amount)=="number" and amount >= 0 and GetMoneyString(math.ceil(amount), true) or "—"
end

-- Display the remaining basket, including higher price levels. Only complete,
-- fresh exact books earn the "checked" label; references remain estimates.
local function remainingCost(row, stock)
    if stock.missing == 0 then return 0, true end
    if row.entry.vendor then
        local price=row.entry.estimateUnit
        return type(price)=="number" and price>0 and price*stock.missing or nil,false
    end
    local key=row.entry.itemKey
    if not key then return nil, false end
    local total,fresh=ns.Market.EstimatePurchase(key,stock.missing)
    if fresh then return total,total~=nil end
    local price=stock.unitPrice or row.estimateUnit
    if type(price)=="number" and price>0 then return price*stock.missing,false end
    return nil,false
end

local function activeBuy()
    local buy = ns.Market.buy
    return ownedBuy and buy == ownedBuy and buy.singleRequest
        and selected and buy.singleRequest.restockEntry == selected.buyEntry and buy or nil
end

local function submitted(buy)
    return buy and (ns.Market.unresolved == buy or buy.state == "awaiting_quote"
        or buy.state == "submitting" or buy.state == "submitted" or buy.state == "uncertain")
end

local function stopSearch()
    revision = revision + 1
    if ownedSearch then ns.Market.CancelSearch(ownedSearch); ownedSearch = nil end
    if panel then panel.quoting = false end
end

local function releaseQuote()
    local buy = activeBuy()
    if buy and not submitted(buy) and (buy.state == "quoting" or buy.state == "ready" or buy.state == "needs-click") then
        ns.Market.CancelBuy()
    end
end

local function queryBusy()
    local market = ns.Market
    return not ns.open or (market.IsBusy and market.IsBusy())
        or (market.search and not market.search.done and market.search ~= ownedSearch)
end

local function itemName(label, metadata)
    if metadata and metadata.qualityKnown and C_Item and C_Item.GetItemQualityColor then
        local r, g, b = C_Item.GetItemQualityColor(metadata.quality)
        if r and g and b then
            return string.format("|cff%02x%02x%02x%s|r", math.floor(r*255+0.5), math.floor(g*255+0.5), math.floor(b*255+0.5), label)
        end
    end
    return label
end

function Purchase.Layout()
    if panel and panel:IsShown() then
        local function position(control,x,y)
            control:ClearAllPoints(); control:SetPoint("TOPLEFT",panel,"TOPLEFT",x,-y)
        end
        local height=PANEL_HEIGHT
        if selected and selected.mode=="tickets" then
            local count=math.min(2,math.max(0,#panel.items-(panel.itemPage-1)*2))
            local top=86+count*106
            position(panel.totalLabel,12,top); position(panel.total,12,top+20); position(panel.status,12,top+44)
            local statusHeight=panel.status:GetText()~="" and 30 or 0
            local nextTop=top+44+statusHeight+10
            if #panel.items>2 then
                position(panel.itemPrevious,12,nextTop); position(panel.itemNext,188,nextTop)
                position(panel.itemPagination,94,nextTop+8); nextTop=nextTop+40
            end
            position(panel.exchangeInfo,12,nextTop)
            -- The previous fixed height can truncate measurement after text grows.
            panel.exchangeInfo:SetHeight(0)
            local infoHeight=panel.exchangeInfo.GetStringHeight and panel.exchangeInfo:GetStringHeight()
                or (panel.infoLines or 1)*16
            infoHeight=math.max((panel.infoLines or 1)*16,infoHeight)
            panel.exchangeInfo:SetHeight(infoHeight)
            height=nextTop+infoHeight+16
        else
            position(panel.totalLabel,12,298); position(panel.total,12,318); position(panel.status,12,342)
        end
        panel.layoutHeight=height; panel:SetHeight(height)
        if ns.UI.LayoutExternalDrawer then ns.UI.LayoutExternalDrawer(panel, 1, 1) end
        -- Normal screens keep the existing text size. Only fit unusually short
        -- viewports; clamping then keeps both the header and chart on screen.
        if UIParent then
            local available=UIParent:GetHeight()*UIParent:GetEffectiveScale()
            panel:SetScale(math.min(1,(available-16)/(height*panel:GetParent():GetEffectiveScale())))
        end
    end
end

local function pointMoney(value)
    if value < 0.01 then return L["<0.01 铜"] end
    if value < 1 then return string.format(L["%.2f 铜"],value) end
    return (value ~= math.floor(value) and "≈ " or "") .. money(value)
end

local function refreshTrend()
    local tickets=selected.mode=="tickets"
    local function shown(control,value) if value then control:Show() else control:Hide() end end
    for _,control in ipairs({panel.trendTitle,panel.high,panel.plot,panel.low,panel.first,panel.ending}) do shown(control,not tickets) end
    for _,control in ipairs(panel.ranges) do shown(control,not tickets) end
    for _,control in ipairs({panel.itemPrevious,panel.itemNext,panel.itemPagination}) do shown(control,tickets and #panel.items>2) end
    shown(panel.exchangeInfo,tickets)
    if tickets then return end
    local prices,runtime=ns.Prices,ns.MerchantFavor.Runtime
    local stamp=math.floor((ns.Now and ns.Now() or 0)/60)
    local version=prices and prices.Revision and prices.Revision() or 0
    local identity=panel.rows[1].entry.itemKey and panel.rows[2].entry.itemKey
    if panel.trendSelection==selected and panel.trendVersion==version and panel.trendStamp==stamp
        and panel.trendIdentity==identity and panel.trendRange==panel.days then return end
    panel.trendSelection,panel.trendVersion,panel.trendStamp=selected,version,stamp
    panel.trendIdentity,panel.trendRange=identity,panel.days
    local points,first,ending=runtime.CostTrend(selected.route,panel.days)
    panel.trendTitle:SetText(selected.mode=="rep" and L["每声望价格走势"] or L["每青睐价格走势"])
    local low,high=ns.TrendPlot.Render(panel.plot,points,first,ending)
    panel.high:SetText(high and pointMoney(high) or "")
    panel.low:SetText(low and high~=low and pointMoney(low) or "")
    panel.empty:SetText(#points==0 and L["暂无完整历史报价"] or "")
    local fmt=panel.days==1 and "%m/%d %H:%M" or "%m/%d"
    panel.first:SetText(first and date(fmt,first) or ""); panel.ending:SetText(ending and date(fmt,ending) or "")
    for index,days in ipairs({1,7,30}) do W.SetButtonState(panel.ranges[index],days==panel.days) end
end

function Purchase.Hide()
    stopSearch()
    releaseQuote()
    if panel then
        panel.countRevision=(panel.countRevision or 0)+1; panel.countPending=false
        panel.count:ClearFocus(); panel:Hide()
    end
end

local function setCount(count)
    if not selected then return false end
    local tickets=selected.mode=="tickets"
    local maximum = tickets and 42000 or selected.limit == 1 and 1 or 42000
    if not count or count ~= math.floor(count) or count < 1 or count > maximum then return false end
    if tickets then
        if submitted(activeBuy()) then return false end
        stopSearch(); releaseQuote()
        if queryBusy() then return false end
        ownedBuy=nil; selected.buyEntry=nil; selected.outputQuantity=count
        rebuildTicketItems()
    else
        if queryBusy() then return false end
        selected.quantity=count
        for _, row in ipairs(panel.rows) do row.entry.quantity = count * row.each end
    end
    return true
end

local function restoreCount()
    panel.settingCount=true
    panel.count:SetText(tostring(selected.mode=="tickets" and selected.outputQuantity or selected.quantity))
    panel.settingCount=false
    panel.countPending=false
end

commitCount = function(final)
    if not panel or not selected or not panel.countPending then return true end
    local count=tonumber(panel.count:GetText())
    local tickets=selected.mode=="tickets"
    local maximum=tickets and 42000 or selected.limit==1 and 1 or 42000
    local valid=count and count==math.floor(count) and count>=1 and count<=maximum
    local applied=valid and setCount(count)
    if applied then
        panel.countPending=false; panel.message=nil
    elseif valid then
        if tickets then panel.message=L["拍卖操作未完成，输入已保留；完成后请回车更新。"]
        else restoreCount(); panel.message=L["当前拍卖操作未完成，暂不能调整份数。"] end
    else
        panel.message=string.format(tickets and L["准备数量需为 1–%d 个。"] or L["交付份数需为 1–%d。"],maximum)
        if final and not tickets then restoreCount() end
    end
    Purchase.Refresh()
    return applied == true
end

local function buyRow(row)
    if not selected or not row.entry or row.entry.vendor or not ns.open or panel.quoting then return end
    if panel.countPending and not commitCount(true) then return end
    local market, buy = ns.Market, activeBuy()
    if buy and selected.buyEntry == row.entry and (buy.state == "ready" or buy.state == "needs-click") then
        local ok, reason = market.Confirm()
        panel.message = not ok and (reason or buy.message or L["无法购买，请重新核价。"] ) or nil
        Purchase.Refresh(); return
    end
    if queryBusy() or not row.entry.itemKey then return end
    local stock = market.Restock(row.entry)
    if stock.missing <= 0 then Purchase.Refresh(); return end
    selected.buyEntry = row.entry
    local ok, reason = market.BuyOne({itemKey=row.entry.itemKey, name=row.entry.name,
        quantity=stock.missing, restockEntry=row.entry, forceQuote=true, allowPriceDepth=true})
    if ok then ownedBuy=market.buy end
    panel.message = not ok and (reason or L["无法购买，请重新核价。"] ) or nil
    Purchase.Refresh()
end

local function create(page)
    panel = W.Surface(page, 798, 0, 272, PANEL_HEIGHT, "panel")
    panel:SetClampedToScreen(true)
    panel:SetFrameLevel(page:GetFrameLevel()+20); panel:EnableMouse(true)
    panel.title=W.Text(panel, L["方案采购"], 12, -12, 16, W.color.gold, 220)
    W.Button(panel, "×", 236, -6, 26, Purchase.Hide)
    panel.countLabel=W.Text(panel, L["交付份数"], 12, -51, 12, W.color.text, 80)
    panel.count = W.Edit(panel, 96, -42, 60, "1")
    panel.count:SetNumeric(true); panel.count:SetMaxLetters(5)
    panel.refresh = W.Button(panel, L["刷新报价"], 166, -42, 94, function()
        if commitCount(true) then RefreshQuotes() end
    end, true)
    panel.count:SetScript("OnTextChanged",function(_,userInput)
        if panel.settingCount or userInput==false or not selected then return end
        panel.countPending=true
        panel.countRevision=(panel.countRevision or 0)+1
        local token, selection=panel.countRevision,selected
        Purchase.Refresh()
        if selected.mode=="tickets" then return end
        C_Timer.After(0.2,function()
            if panel:IsShown() and selected==selection and panel.countRevision==token then commitCount(false) end
        end)
    end)
    panel.count:SetScript("OnEnterPressed", function()
        if commitCount(true) or selected.mode~="tickets" then panel.count:ClearFocus() end
    end)
    panel.count:SetScript("OnEditFocusLost",function() commitCount(true) end)
    panel.count:SetScript("OnEscapePressed", function()
        panel.countRevision=(panel.countRevision or 0)+1; restoreCount(); panel.message=nil
        panel.count:ClearFocus(); Purchase.Refresh()
    end)
    panel.rows = {}
    for index = 1, 2 do
        local row = W.Surface(panel, 8, -80-(index-1)*106, 256, 100, "bg")
        row.icon = W.Icon(row, 8, -8, 30)
        row.name = W.Text(row, "", 46, -8, 13, W.color.text, 202)
        row.name:SetWordWrap(true); row.name:SetHeight(30)
        row.need = W.Text(row, "", 8, -42, 12, W.color.warning, 240)
        row.owned = W.Text(row, "", 8, -66, 11, W.color.tip, 138)
        row.owned:SetWordWrap(true); row.owned:SetHeight(28)
        row.buy = W.Button(row, L["核价购买"], 150, -66, 98, function() buyRow(row) end, true)
        panel.rows[index] = row
    end
    panel.totalLabel=W.Text(panel,L["还需采购合计"],12,-298,12,W.color.text,248)
    panel.total = W.Text(panel,"",12,-318,15,W.color.gold,248)
    panel.status = W.Text(panel, "", 12, -342,12,W.color.warning,248)
    panel.status:SetWordWrap(true); panel.status:SetHeight(30)
    panel.trendTitle=W.Text(panel,"",12,-380,13,W.color.gold,248)
    panel.days=1; panel.ranges={}
    for index,days in ipairs({1,7,30}) do
        panel.ranges[index]=W.Tab(panel,L[days==1 and "24H" or days==7 and "7天" or "30天"],
            12+(index-1)*84,-402,80,function() panel.days=days; refreshTrend() end,false,26)
    end
    panel.high=W.Text(panel,"",20,-436,11,W.color.text,224)
    panel.plot=W.Surface(panel,20,-456,232,88,"plot")
    panel.plot.ShowTrendTooltip=function(node,point)
        GameTooltip:SetOwner(node,"ANCHOR_RIGHT")
        GameTooltip:SetText(date(point.period=="day" and "%m/%d" or "%m/%d %H:%M",point.time))
        GameTooltip:AddDoubleLine(selected.mode=="rep" and L["每声望"] or L["每青睐"],pointMoney(point.price),1,1,1,1,1,1)
        GameTooltip:Show()
    end
    panel.empty=W.Text(panel.plot,"",8,-34,12,W.color.muted,216)
    panel.low=W.Text(panel,"",20,-546,11,W.color.text,224)
    panel.first=W.Text(panel,"",20,-564,10,W.color.muted,114)
    panel.ending=W.Text(panel,"",138,-564,10,W.color.muted,114)
    panel.ending:SetJustifyH("RIGHT")
    panel.itemPage=1
    panel.itemPrevious=W.Button(panel,L["上一页"],12,-396,72,function()
        panel.itemPage=math.max(1,panel.itemPage-1); Purchase.Refresh()
    end)
    panel.itemNext=W.Button(panel,L["下一页"],188,-396,72,function()
        panel.itemPage=panel.itemPage+1; Purchase.Refresh()
    end)
    panel.itemPagination=W.Text(panel,"",94,-404,11,W.color.text,84)
    panel.itemPagination:SetJustifyH("CENTER")
    panel.exchangeInfo=W.Text(panel,"",12,-438,12,W.color.tip,248)
    panel.exchangeInfo:SetWordWrap(true); panel.exchangeInfo:SetHeight(120)
    if panel.EnableMouseWheel then
        panel:EnableMouseWheel(true)
        panel:SetScript("OnMouseWheel",function(_,delta)
            if selected and selected.mode=="tickets" and delta~=0 then
                panel.itemPage=panel.itemPage+(delta>0 and -1 or 1); Purchase.Refresh()
            end
        end)
    end
    panel:SetScript("OnHide", function() stopSearch(); releaseQuote() end)
    return panel
end

-- Keep entry identities stable while a quote refers to them. Only the selected
-- method is rebuilt; buying materials must never silently switch to buying the output.
rebuildTicketItems = function()
    local entries,info=selected.route.BuildPurchase(selected.quantity,selected.outputQuantity)
    local previous={}
    for _,row in ipairs(panel.items or {}) do previous[row.entry.itemID]=row end
    local items={}
    for _,entry in ipairs(entries or {}) do
        local row=previous[entry.itemID] or {entry={}}
        row.entry.vendor=nil; row.entry.source=nil
        for key,value in pairs(entry) do row.entry[key]=value end
        row.estimateUnit=entry.estimateUnit
        items[#items+1]=row
    end
    panel.items,selected.info=items,info or {}
    if info and info.maxGroups~=nil then selected.limit=info.maxGroups end
end

function Purchase.Refresh()
    if not panel or not selected or not panel:IsShown() then return end
    -- A scan or another owner can replace Search without invoking our callback.
    -- Retire only our local chain; the replacement request belongs to its caller.
    if ownedSearch and ns.Market.search ~= ownedSearch then
        ownedSearch = nil
        stopSearch()
    end
    local market, buy = ns.Market, activeBuy()
    local busy = queryBusy()
    local tickets=selected.mode=="tickets"
    if tickets and not panel.quoting and not (market.IsBusy and market.IsBusy())
        and not (market.search and not market.search.done) then rebuildTicketItems() end
    local invalid=tickets and selected.info and selected.info.invalid
    local canCommit=tickets and panel.countPending and ns.open and not submitted(buy)
    W.Enabled(panel.refresh, canCommit or (not busy and not panel.quoting and not invalid))
    local bank,total,checked,missingCost,needed,vendorMissing=0,0,true,false,false,false
    local items=panel.items or panel.rows
    for _, row in ipairs(items) do
        local entry = row.entry
        if not entry.itemKey then entry.itemKey = ns.MerchantFavor.Runtime.Identity(entry.itemID) end
        local stock = entry.itemKey and market.Restock(entry) or {owned=0, pending=0, bank=0, missing=entry.quantity}
        bank = bank + (stock.bank or 0)
        needed=needed or stock.missing>0
        vendorMissing=vendorMissing or entry.vendor and stock.missing>0
        local cost,verified=remainingCost(row,stock)
        if cost==nil then missingCost=true else total=total+cost end
        checked=checked and verified
        row.stock=stock
    end
    local pages=math.max(1,math.ceil(#items/2))
    panel.itemPage=math.max(1,math.min(panel.itemPage or 1,pages))
    panel.itemPagination:SetText(panel.itemPage.." / "..pages)
    W.Enabled(panel.itemPrevious,panel.itemPage>1); W.Enabled(panel.itemNext,panel.itemPage<pages)
    for index,row in ipairs(panel.rows) do
        local model=items[(tickets and (panel.itemPage-1)*2 or 0)+index]
        if model then
        row:Show()
        local entry,stock=model.entry,model.stock
        row.entry,row.estimateUnit=entry,model.estimateUnit
        local meta = row.icon:SetEntry({itemKey=entry.itemKey or {itemID=entry.itemID}, name=entry.name})
        row.name:SetText(itemName(entry.name, meta))
        row.need:SetText(string.format(L["需要 %d · 还需购买 %d"], entry.quantity, stock.missing))
        row.owned:SetText(string.format(tickets and L["随身 %d · 银行 %d · 待收 %d"] or L["背包 %d · 银行 %d · 待收 %d"], stock.owned or 0, stock.bank or 0, stock.pending or 0))
        local own = buy and selected.buyEntry == entry
        local ready = own and (buy.state == "ready" or buy.state == "needs-click") and not buy.refreshPending
        row.buy.label:SetText(ready and L["确认购买"] or own and submitted(buy) and L["等待回执"]
            or own and buy.state == "quoting" and L["核价中…"] or stock.missing == 0 and L["已备齐"]
            or entry.vendor and L["商店购买"] or L["核价购买"])
        W.Enabled(row.buy, ns.open and not entry.vendor and not panel.quoting and not panel.countPending and entry.itemKey ~= nil and stock.missing > 0
            and (ready or not busy) and not (market.relatedScan and market.relatedScan.active))
        else row.entry=nil; row:Hide() end
    end
    panel.total:SetText(invalid and L["方案暂不可用"] or panel.countPending and (tickets and L["数量待更新"] or L["份数待更新"]) or missingCost and L["待核价／库存不足"]
        or string.format(not needed and L["无需采购 %s"] or checked and L["已核价 %s"] or L["预计 %s"],money(total)))
    if buy and (buy.state == "ready" or buy.state == "needs-click") then
        panel.status:SetText(string.format(L["待确认总价 %s；点击对应物品确认。"], money(math.max(0,(buy.total or 0)-(buy.spent or 0)))))
    elseif buy and buy.message then panel.status:SetText(buy.message)
    elseif invalid then panel.status:SetText(selected.info.message or selected.info.reason or L["方案暂不可用"])
    elseif panel.message then panel.status:SetText(panel.message)
    elseif panel.quoting then panel.status:SetText(tickets and L["正在查询采购物品…"] or L["正在查询所选方案的两种物品…"])
    elseif market.relatedScan and market.relatedScan.active then panel.status:SetText(L["相关扫描中，请稍候。"])
    elseif bank > 0 then panel.status:SetText(L["银行物品已抵扣；交付前请取出。"])
    else panel.status:SetText("") end
    if tickets then
        local info=selected.info or {}
        local group=info.groupQuantity or selected.route.entry and selected.route.entry.quantity or 0
        local reward=info.reward or (selected.route.reward or 0)*selected.quantity
        local perGroup=selected.route.reward or reward/selected.quantity
        panel.totalLabel:SetText(string.format(L["本次 %d 票 · 采购总费用"],reward))
        local lines={string.format(L["每组 %d 件换 %d 张奖券"],group,perGroup),string.format(L["本次获得 %d 张奖券"],reward)}
        if (info.crafts or 0)>0 then
            lines[#lines+1]=string.format(L["需制作 %d 次 · 制成后交付"],info.crafts)
        elseif selected.route.method=="craft" and info.outputNeeded==0 and not info.invalid then
            lines[#lines+1]=L["成品已备齐，无需制作。"]
        end
        if (info.surplus or 0)>0 then lines[#lines+1]=string.format(L["制作后剩余 %d 件"],info.surplus) end
        if (info.extraOutput or 0)>0 then lines[#lines+1]=string.format(L["额外备货 %d 个"],info.extraOutput) end
        if vendorMissing then lines[#lines+1]=L["标注商店购买的材料请到商人处购买。"] end
        if selected.route.recipe and selected.route.recipe.variableYield then lines[#lines+1]=L["按最低产量备料。"] end
        if info.maxGroups then
            local limitText=info.reputationEstimated and "声望限额：约可换 %d 票" or "声望限额：可换 %d 票"
            lines[#lines+1]=string.format(L[limitText],info.maxGroups*perGroup)
        end
        panel.infoLines=#lines
        panel.exchangeInfo:SetText(table.concat(lines,"\n"))
    end
    refreshTrend()
    Purchase.Layout()
end

RefreshQuotes = function()
    if not selected or queryBusy() or panel.quoting then return false end
    if selected.mode=="tickets" and selected.info and selected.info.invalid then return false end
    stopSearch()
    panel.quoting, panel.message = true, nil
    local token, index = revision, 0
    local function nextItem()
        if token ~= revision or not panel:IsShown() then return end
        if queryBusy() then panel.quoting=false; Purchase.Refresh(); return end
        index = index + 1
        local row = (panel.items or panel.rows)[index]
        if not row then panel.quoting=false; Purchase.Refresh(); return end
        local entry = row.entry
        if entry.vendor then C_Timer.After(0,nextItem); return end
        entry.itemKey = entry.itemKey or ns.MerchantFavor.Runtime.Identity(entry.itemID)
        if not entry.itemKey then
            panel.message=L["物品资料尚未加载，请稍后刷新。"]
            C_Timer.After(0, nextItem); return
        end
        local function done(reason)
            if token ~= revision then return end
            ownedSearch=nil
            if reason then panel.message=reason end
            Purchase.Refresh()
            C_Timer.After(0, nextItem)
        end
        local ok = ns.Market.Search(entry.itemKey, function() done() end, done)
        if ok then ownedSearch=ns.Market.search
        else panel.quoting=false; panel.message=L["拍卖行繁忙，请稍后刷新。"] end
        Purchase.Refresh()
    end
    nextItem()
    return true
end

function Purchase.Select(page, item)
    if not item or not item.route or (not item.route.material and type(item.route.BuildPurchase)~="function") then return false end
    local previous = activeBuy()
    if submitted(previous) then return false end
    stopSearch(); releaseQuote()
    if not panel then create(page) end
    local route, runtime = item.route, ns.MerchantFavor.Runtime
    local count = route.limit == 1 and 1 or math.max(1, math.floor(item.quantity or 1))
    if page.mode=="tickets" then count=math.min(count,route.limit or 42000,42000) end
    selected = {id=route.id, quantity=count, limit=route.limit, route=route, mode=page.mode or "favor"}
    if selected.mode=="tickets" then
        selected.outputQuantity=math.min(42000,count*(route.entry and route.entry.quantity or 1))
    end
    ownedBuy=nil
    panel.itemPage=1
    panel.countLabel:SetText(selected.mode=="tickets" and L["准备数量"] or L["交付份数"])
    panel.totalLabel:SetText(L["还需采购合计"])
    panel.title:SetText(selected.mode=="tickets" and (route.method=="craft" and L["材料自制"] or L["成品直购"]) or L["方案采购"])
    if selected.mode=="tickets" then
        panel.items={}; rebuildTicketItems()
    else
    panel.items=panel.rows
    panel.rows[1].each = 1
    panel.rows[1].estimateUnit = route.baseCost
    panel.rows[1].entry = {itemID=route.id, itemKey=route.itemKey or runtime.Identity(route.id),
        name=route.name or runtime.Name(route.id), quantity=count, merchantFavorBank=true}
    local material=route.material
    panel.rows[2].each = material.quantity
    panel.rows[2].estimateUnit = route.materialCost and route.materialCost/material.quantity
    panel.rows[2].entry = {itemID=material.itemID, itemKey=runtime.Identity(material.itemID),
        name=runtime.Name(material.itemID, material.itemName), quantity=material.quantity*count}
    end
    panel.message=nil; panel.countRevision=(panel.countRevision or 0)+1; restoreCount(); panel:Show()
    Purchase.Refresh(); RefreshQuotes()
    return true
end

-- Exposed state is the visible control surface, not a second purchase queue.
function Purchase.Panel() return panel end
