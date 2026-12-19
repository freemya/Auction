local addonName, ns = ... -- luacheck: ignore addonName
-- luacheck: read globals CreateFrame C_Item GameTooltip
local CreateFrame, C_Item, GameTooltip = CreateFrame, C_Item, GameTooltip
local ipairs, pairs, tostring = ipairs, pairs, tostring
local floor, min, max, huge = math.floor, math.min, math.max, math.huge
local sort, concat = table.sort, table.concat
local format = string.format
local W, L, A = ns.Widgets, ns.L, ns.ProfessionAssistant
local C = W.color

local state={data={},selected=nil,lastView=nil,days=1}
local P={}
ns.AuctionDealsPrices=P

local function scanReport()
    local deals=ns.AuctionDeals
    local getSnapshot=deals and (deals.GetPriceSnapshot or deals.GetReport)
    if not state.page or not getSnapshot then return end
    local report=getSnapshot()
    if report==state.report then return report end
    state.report,state.changes,state.recent=report,{},{}
    if not report then return end
    if report.changes then state.changes=report.changes
    else
        for _,row in ipairs(report.trends or {}) do state.changes[row.key]=row.priceChange end
    end
    local daily=report.daily
    if not daily then
        local saved=ns.Store.GetAuctionDeals and ns.Store.GetAuctionDeals()
        daily=saved and saved.daily
    end
    local days={}
    local newest=floor((report.time+8*3600)/86400)
    for day,prices in pairs(daily or {}) do
        if type(day)=="number" and day>=newest-6 and day<=newest and type(prices)=="table" then
            days[#days+1]={day=day,prices=prices}
        end
    end
    sort(days,function(a,b) return a.day<b.day end)
    state.recent=days
    return report
end

local function updateFilters(options)
    local categories=ns.ViewModel.AuctionCategories()
    if #categories==0 then categories=ns.ViewModel.Categories end
    local categoryValues={{id="all",name=L["全部分类"],icon="Interface\\Icons\\INV_Misc_Bag_10"}}
    local category,child,list
    for index,entry in ipairs(categories) do -- luacheck: ignore index
        categoryValues[#categoryValues+1]=entry
        if entry.id==options.categoryID then category=entry end
    end
    for index,entry in ipairs(category and category.children or {}) do -- luacheck: ignore index
        if entry.id==options.subcategoryID then child=entry end
    end
    local listValues={{value="all",text=L["全部物品"]}}
    for index,entry in ipairs(ns.Store.GetLists()) do -- luacheck: ignore index
        listValues[#listValues+1]={value=entry.id,text=entry.name}
        if entry.id==options.listID then list=entry end
    end
    options.categoryID=category and category.id or "all"
    options.subcategoryID=child and child.id or "all"
    options.listID=list and list.id or "all"
    state.category:SetCategories(categoryValues,category,child)
    state.list:SetOptions(listValues); state.list:SetValue(options.listID)
    -- Lists are edited in place without a price revision; include membership in the cache key.
    local keys={}
    for key in pairs(list and list.items or {}) do keys[#keys+1]=key end
    sort(keys)
    local selected=child or category
    local signature=concat({tostring(options.categoryID),tostring(options.subcategoryID),
        tostring(options.listID),concat(keys,",")},"/")
    return selected and (selected.filters and selected or selected.id),list,signature
end

local function priceRow(key, itemKey, name, record, report)
    record=record or {}
    local snapshot=report and report.items and report.items[key]
    local entry={
        key=key,itemKey=itemKey,itemID=itemKey and itemKey.itemID,name=name,record=record,
        link=snapshot and snapshot.link or record.link,
        classID=snapshot and snapshot.classID or record.classID,
        subclassID=snapshot and snapshot.subclassID or record.subClassID,
        updated=snapshot and report.time or record.bookUpdated or record.updated,
    }
    if snapshot then
        entry.guide,entry.q1,entry.q3=snapshot.median,snapshot.q1,snapshot.q3
        if entry.q1 and entry.q3 then entry.range=entry.q3-entry.q1 end
        entry.min,entry.listings,entry.quantity=snapshot.minUnit,snapshot.listingCount,snapshot.quantity
    else
        entry.min=ns.Prices.GetValue(itemKey,"min")
        entry.quantity=record.bookQuantity or record.quantity
    end
    if state.page then
        entry.change=state.changes and state.changes[key]
    else
        entry.market=record.market or record.last
        entry.quantity=entry.quantity or 0
        entry.liquidity=ns.Prices.GetLiquidity(itemKey)
        entry.age=ns.Prices.GetAge(itemKey) or huge
    end
    return entry
end

local function buildRows(options,category,list,report)
    local reagents
    if options.reagentsOnly then reagents=ns.Professions.GetReagentIDs() end
    local items=ns.Prices.GetItems()
    local merged
    -- Saved price records can age out or be invalidated independently of the full scan.
    for key,snapshot in pairs(report and report.items or {}) do
        if not items[key] and snapshot.itemKey then
            if not merged then
                merged={}
                for itemKey,record in pairs(items) do merged[itemKey]=record end
            end
            merged[key]={itemKey=snapshot.itemKey,name=snapshot.name,link=snapshot.link,
                classID=snapshot.classID,subClassID=snapshot.subclassID}
        end
    end
    local rows=ns.ViewModel.PriceRows(merged or items,{category=category,list=list,resolveMetadata=category~=nil,
        project=function(record,key,name)
            local itemKey=record.itemKey
            local itemID=itemKey and itemKey.itemID
            if (not state.page or itemKey) and (not reagents or reagents[itemID]) then
                local row=priceRow(key,itemKey,name,record,report)
                if not state.page or not options.inStockOnly or (row.quantity or 0)>0 then return row end
            end
        end})
    if state.page then return rows end
    sort(rows,function(left,right)
        local by=options.sortBy or "market"
        if by=="name" then return A.Title(left)<A.Title(right) end
        local a,b=left[by],right[by]
        if by=="age" then a,b=a or huge,b or huge; if a~=b then return a<b end
        else a,b=a or 0,b or 0; if a~=b then return a>b end end
        return A.Title(left)<A.Title(right)
    end)
    return rows
end

local function setDetailValue(key,value,color)
    local label=state.detail.values[key]; label:SetText(value or "—")
    if color then label:SetTextColor(color[1],color[2],color[3]) end
end

local function updateChart(row)
    local points,first,ending=ns.Prices.ChartTrend(row and row.itemKey,state.days)
    if ns.TrendPlot then ns.TrendPlot.Render(state.detail.chart,points,first,ending) end
    state.detail.chartEmpty:SetShown(#points==0)
    state.detail.range:SetValue(state.days)
end

local function updateDetail()
    local row=state.selected; local detail=state.detail
    detail.empty:SetShown(row==nil); detail.content:SetShown(row~=nil)
    if not row then updateChart(nil); return end
    local record=ns.Prices.Get(row.itemKey) or row.record
    detail.title:SetText(A.Title(row))
    if state.page then
        setDetailValue("market",A.Money(row.guide),C.gold)
        setDetailValue("min",A.Money(row.min))
    else
        setDetailValue("market",A.Money(record.market or record.last),C.gold)
        setDetailValue("min",A.Money(ns.Prices.GetValue(row.itemKey,"min")))
    end
    setDetailValue("rival",A.Money(record.rivalMin))
    setDetailValue("own",A.Money(record.ownMin),ns.Prices.HoldsLowest(row.itemKey) and C.accent or C.text)
    local quantity=row.quantity
    if not state.page then quantity=record.bookQuantity or record.quantity or 0 end
    setDetailValue("quantity",quantity and tostring(quantity) or "—")
    setDetailValue("scans",tostring(record.scans or 0))
    local confidence,reason=ns.Prices.GetConfidence(row.itemKey)
    setDetailValue("confidence",format("%d%%%s",floor(confidence*100),reason and (" · "..reason) or ""))
    local liquidity=ns.Prices.GetLiquidity(row.itemKey)
    setDetailValue("liquidity",liquidity and format("%d%%",floor(liquidity*100)) or L["扫描次数不足"])
    updateChart(row)
    W.Enabled(detail.search,ns.open==true)
end

local function refresh(force)
    if not state.table then return end
    local options=A.Options("prices")
    local category,list,filterSignature=updateFilters(options)
    local report=scanReport()
    local signature=A.Signature(concat({tostring(options.reagentsOnly),tostring(options.sortBy or "market"),
        tostring(options.inStockOnly),tostring(report and report.time),filterSignature},":"))
    local base,changed=A.Cached("prices:model",signature,function() return buildRows(options,category,list,report) end)
    local rows,viewChanged=A.FilterCached("prices:view",signature,base,options.search)
    local view=signature..":"..tostring(options.search or "")
    state.data=rows
    if force or changed or viewChanged or state.lastView~=view then state.table:SetData(rows,force); state.lastView=view
    else state.table:Render() end
    if changed or viewChanged then
        local selected=A.Reconcile(rows,state.selected or state.selectedKey)
        if not selected and state.page and state.detailOpen and state.selected then
            local old=state.selected
            selected=priceRow(old.key,old.itemKey,old.name,ns.Prices.Get(old.itemKey),report)
        end
        state.selected,state.selectedKey=selected,nil
    end
    local selectedKey=state.selected and A.RowKey(state.selected)
    if state.table.selectedKey~=selectedKey then state.table:SetSelected(state.selected) end
    if not state.page or state.detailOpen then updateDetail() end
    if state.page then
        state.reagents:SetChecked(options.reagentsOnly==true)
        state.inStock:SetChecked(options.inStockOnly==true)
    else
        state.reagents:Update()
        state.sort:Update()
        state.count:SetText(format(L["已定价 %d 种物品"],#rows))
    end
end

local function isVisible()
    return state.page and state.page:IsVisible()
end

function P.Close()
    state.detailOpen=false
    if state.page and state.detail then state.detail:Hide() end
    if state.page and state.searchBox then state.searchBox:ClearFocus() end
end

function P.Release()
    P.Close()
    state.selectedKey=A.RowKey(state.selected) or state.selectedKey
    state.selected,state.lastView,state.report,state.changes,state.recent=nil,nil,nil,nil,nil
    state.data={}
    A.CancelScheduled("prices")
    A.Invalidate("prices:model")
    A.Invalidate("prices:view")
    if state.table then state.table:ReleaseData() end
end

function P.Layout()
    if isVisible() and state.detailOpen and ns.UI.LayoutExternalDrawer then
        ns.UI.LayoutExternalDrawer(state.detail,1,1)
    end
end

local function showDetail(row)
    state.selected,state.detailOpen=row,true
    state.table:SetSelected(row)
    updateDetail()
    P.Layout()
    state.detail:Show()
end

local function searchSelected()
    local row=state.selected
    if not row or not ns.open then return end
    ns.UI.SearchAuctionItem(row)
end

local function createDetail(parent)
    local detail
    if state.page then
        detail=W.Surface(parent,0,0,272,476)
        detail:SetFrameStrata("DIALOG"); detail:SetFrameLevel(parent:GetFrameLevel()+15); detail:EnableMouse(true)
        detail.close=W.Button(detail,"×",238,-8,24,P.Close,false,22)
        detail:Hide()
    else detail=A.CreateDrawer("prices") end
    state.detail=detail
    detail.empty=W.Text(detail,L["选择物品查看市场详情和历史走势。"],20,-130,11,C.muted,224)
    detail.empty:SetJustifyH("CENTER"); detail.empty:SetWordWrap(true)
    detail.content=CreateFrame("Frame",nil,detail); detail.content:SetAllPoints()
    detail.title=W.Text(detail.content,"",12,-12,13,C.gold,214)
    detail.values={}
    local rows={{"market",L[state.page and "指导价" or "市场价"]},{"min",L["最低价"]},
        {"rival",L["竞争者最低价"]},{"own",L["我的最低价"]},
        {"quantity",L["在售数量"]},{"scans",L["扫描次数"]},{"confidence",L["置信度"]},{"liquidity",L["流通度"]}}
    for index,row in ipairs(rows) do
        W.Text(detail.content,row[2],12,-40-(index-1)*22,10,C.muted,108)
        local value=W.Text(detail.content,"—",112,-40-(index-1)*22,10,C.text,136)
        value:SetJustifyH("RIGHT"); detail.values[row[1]]=value
    end
    local historyLabel=state.page and (L["最低价"].." · "..L["历史走势"]) or L["历史走势"]
    W.Text(detail.content,historyLabel,12,-220,10,C.muted,224)
    detail.chart=W.Surface(detail.content,12,-238,248,58)
    detail.chartEmpty=W.Text(detail.chart,L["暂无历史样本"],0,-22,10,C.muted,248); detail.chartEmpty:SetJustifyH("CENTER")
    local ranges={}
    for index,days in ipairs({1,7,30}) do
        ranges[index]={value=days,text=format(L["最近 %d 天"],days)}
    end
    detail.range=W.Dropdown(detail.content,12,-306,110,ranges,function(days)
        state.days=days; updateChart(state.selected)
    end)
    detail.range:SetValue(state.days)
    detail.search=W.Button(detail.content,L["搜索拍卖行"],130,-306,130,searchSelected,true)
    detail.search:SetSize(130,22)
    return detail
end

local function categoryName(row)
    if row.categoryName then return row.categoryName end
    if not C_Item then return "—" end
    local classID,subclassID=row.classID,row.subclassID
    if (classID==nil or subclassID==nil) and C_Item.GetItemInfoInstant and row.itemID then
        local _,_,_,_,_,class,subclass=C_Item.GetItemInfoInstant(row.itemID)
        classID,subclassID=classID or class,subclassID or subclass
    end
    local class=classID and C_Item.GetItemClassInfo and C_Item.GetItemClassInfo(classID)
    local subclass=classID and subclassID and C_Item.GetItemSubClassInfo
        and C_Item.GetItemSubClassInfo(classID,subclassID)
    row.categoryName=class and subclass and class~=subclass and (class.." · "..subclass) or subclass or class
    return row.categoryName or "—"
end

local function drawSparkline(widget,key)
    local lines=widget.sparkLines
    for _,line in ipairs(lines) do line:Hide() end
    local points,lowest,highest={},huge,0
    for _,day in ipairs(state.recent or {}) do
        local price=day.prices[key]
        if type(price)=="number" and price>0 then
            points[#points+1]={day=day.day,price=price}
            lowest,highest=min(lowest,price),max(highest,price)
        end
    end
    if #points<2 or not widget.CreateLine then widget.cells.trend:SetText("—"); return end
    widget.cells.trend:SetText("")
    local first,last=points[1],points[#points]
    local span=highest-lowest
    local tone=last.price>first.price and C.bull or (last.price<first.price and C.bear) or C.muted
    local function coordinates(point)
        return 298+(point.day-first.day)/(last.day-first.day)*50,
            span>0 and (-24+(point.price-lowest)/span*16) or -16
    end
    local x,y=coordinates(first)
    for index=2,#points do
        local nextX,nextY=coordinates(points[index])
        local line=lines[index-1]
        if not line then
            line=widget:CreateLine(nil,"ARTWORK"); line:SetThickness(1.8); lines[index-1]=line
        end
        line:SetStartPoint("TOPLEFT",widget,x,y); line:SetEndPoint("TOPLEFT",widget,nextX,nextY)
        line:SetColorTexture(tone[1],tone[2],tone[3],1); line:Show()
        x,y=nextX,nextY
    end
end

local function countText(value)
    return value and tostring(value) or "—"
end

local function updateQuoteRow(widget,row)
    local cells=widget.cells
    cells.name:SetText(A.Title(row))
    widget.category:SetText(categoryName(row))
    cells.guide:SetText(A.Money(row.guide,true))
    cells.range:SetText(row.q1 and row.q3 and (A.Money(row.q1,true).." – "..A.Money(row.q3,true)) or "—")
    cells.min:SetText(A.Money(row.min,true))
    cells.listings:SetText(countText(row.listings).." / "..countText(row.quantity))
    local change=row.change
    cells.change:SetText(change and format(change==0 and "%.1f%%" or "%+.1f%%",change*100) or "—")
    W.SetTextRole(cells.change,change and change>0 and "bull" or change and change<0 and "bear" or "muted")
    drawSparkline(widget,row.key)
end

local function buildMarketPrices(parent,options)
    local sortValues={
        {value="name",text=L["名称"]},
        {value="guide",text=L["指导价"]},
        {value="range",text=L["价格区间（Q1–Q3）"]},
        {value="min",text=L["最低价"]},
        {value="listings",text=L["挂单数"]},
        {value="quantity",text=L["在售数量"]},
        {value="change",text=L["比上次"]},
    }
    for _,option in ipairs(sortValues) do option.text=L["排序"].." · "..option.text end
    state.searchBox=W.Edit(parent,12,-4,500,options.search or "")
    state.searchBox:SetSize(500,24)
    A.BindSearch(state.searchBox,"prices",options,function() refresh(true) end,isVisible)
    state.sort=W.Dropdown(parent,524,-4,254,sortValues,function(value) state.table:SetSort(value) end)
    state.category=W.CategoryDropdown(parent,12,-34,204,function(categoryID,subcategoryID)
        options.categoryID=categoryID; options.subcategoryID=subcategoryID; refresh(true)
    end)
    state.list=W.Dropdown(parent,228,-34,224,{},function(value) options.listID=value; refresh(true) end)
    W.Hint(state.list,L["自定义物品表"],L["选择购物清单，仅查看清单中的物品；与分类、搜索条件同时生效。"])
    state.reagents=W.Checkbox(parent,L["仅显示我的制作材料"],468,-35,196,options.reagentsOnly,function(value)
        options.reagentsOnly=value; refresh(true)
    end)
    state.inStock=W.Checkbox(parent,L["仅在售"],680,-35,98,options.inStockOnly,function(value)
        options.inStockOnly=value; refresh(true)
    end)

    state.table=A.CreateTable(parent,{x=12,y=-62,width=766,height=326,visible=8,rowHeight=34,itemColumn="name",
        columns={{key="name",label=L["物品"],x=8,width=201,sort=A.Title},
            {key="guide",label=L["指导价"],x=215,width=78,align="RIGHT",color=C.gold,defaultDescending=true},
            {key="trend",label=L["历史走势"],x=302,width=62,align="CENTER",sortable=false},
            {key="range",label=L["价格区间（Q1–Q3）"],x=370,width=136,align="RIGHT",defaultDescending=true},
            {key="min",label=L["最低价"],x=511,width=75,align="RIGHT"},
            {key="listings",label=L["挂单 / 数量"],x=592,width=87,align="RIGHT",defaultDescending=true},
            {key="change",label=L["比上次"],x=685,width=69,align="RIGHT",defaultDescending=true}},
        createRow=function(widget)
            widget.category=W.Text(widget,"",29,-19,9,C.muted,172)
            W.SetTextRole(widget.category,"muted")
            for key,cell in pairs(widget.cells) do
                local column=widget.table.columns[key]
                cell:ClearAllPoints()
                cell:SetPoint("TOPLEFT",column.x-widget.tableInset+(key=="name" and 29 or 0),key=="name" and -4 or -11)
            end
            widget.sparkLines={}
        end,
        update=updateQuoteRow,
        onSort=function(key,descending)
            options.dealsSort,options.dealsDescending=key,descending
            state.sort:SetValue(key)
        end,
        onEnter=function(_,row)
            if row.updated and ns.Now and GameTooltip then
                GameTooltip:AddDoubleLine(L["更新时间"],A.Age(ns.Now()-row.updated))
                GameTooltip:Show()
            end
        end,
        onClick=function(row,button)
            if button=="RightButton" then
                if ns.open then ns.UI.SearchAuctionItem(row) end
            else showDetail(row) end
        end})
    state.table.columns.quantity={key="quantity",defaultDescending=true}
    W.Hint(state.table.headers.trend,L["指导价"].." · "..L["最近 7 天"])
    local sortKey=options.dealsSort or options.sortBy
    local descending=options.dealsDescending
    if not sortKey or not state.table.columns[sortKey] or sortKey=="trend" then sortKey,descending="guide",true end
    state.table:SetSort(sortKey,descending)
    createDetail(parent)
end

local function build(parent)
    local options=A.Options("prices")
    local days=ns.Store.GetDB().settings.historyDays
    state.days=(days==7 or days==30) and days or 1
    if state.page then
        buildMarketPrices(parent,options)
        return
    end
    state.searchBox=W.Edit(parent,12,-6,510,options.search or ""); state.searchBox:SetSize(510,22)
    A.BindSearch(state.searchBox,"prices",options,function() refresh(true) end)
    state.reagents=A.Toggle(parent,L["仅显示我的制作材料"],542,-36,236,
        function() return options.reagentsOnly==true end,function(value) options.reagentsOnly=value end)
    state.sort=A.Dropdown(parent,L["排序"],534,-6,244,{{"market",L["市场价"]},{"min",L["最低价"]},{"quantity",L["在售数量"]},
        {"age",L["更新时间"]},{"name",L["名称"]}},
        function() return options.sortBy or "market" end,function(value) options.sortBy=value end)
    state.category=W.CategoryDropdown(parent,12,-36,249,function(categoryID,subcategoryID)
        options.categoryID=categoryID; options.subcategoryID=subcategoryID; refresh(true)
    end)
    state.list=W.Dropdown(parent,273,-36,249,{},function(value)
        options.listID=value; refresh(true)
    end,{fontSize=12})
    W.Hint(state.list,L["自定义物品表"],L["选择购物清单，仅查看清单中的物品；与分类、搜索条件同时生效。"])
    state.table=A.CreateTable(parent,{x=12,y=-64,width=766,height=334,visible=11,rowHeight=25,itemColumn="name",
        columns={{key="name",label=L["物品"],x=8,width=286,sort=A.Title},
            {key="market",label=L["市场价"],x=300,width=96,align="RIGHT",color=C.gold,defaultDescending=true},
            {key="min",label=L["最低价"],x=402,width=92,align="RIGHT",defaultDescending=true},
            {key="quantity",label=L["在售"],x=500,width=54,align="RIGHT",defaultDescending=true},
            {key="liquidity",label=L["流通"],x=560,width=62,align="RIGHT",defaultDescending=true},
            {key="age",label=L["时间"],x=628,width=126,align="RIGHT"}},
        update=function(widget,row)
            widget.cells.name:SetText(A.Title(row)); widget.cells.market:SetText(A.Money(row.market,true))
            widget.cells.min:SetText(A.Money(row.min,true)); widget.cells.quantity:SetText(tostring(row.quantity or 0))
            widget.cells.liquidity:SetText(row.liquidity and format("%d%%",floor(row.liquidity*100)) or "—")
            widget.cells.age:SetText(A.Age(row.age))
        end,
        onClick=function(row)
            state.selected=row; state.table:SetSelected(row); A.OpenDrawer("prices"); updateDetail()
        end})
    createDetail(parent)
    state.count=W.Text(parent,"",12,-405,10,C.muted,766)
end

function P.Create(parent)
    if state.page then return state.page end
    local page=CreateFrame("Frame",nil,parent)
    page:SetAllPoints(parent)
    state.page=page
    build(page)
    page:SetScript("OnHide",P.Release)
    return page
end

function P.Refresh()
    if isVisible() then refresh() end
end

function P.SelectItem(entry)
    if not isVisible() or not entry or not entry.itemKey then return false end
    local key=ns.Store.Key(entry.itemKey)
    if not key then return false end
    local row=A.Reconcile(state.data,{key=key})
        or priceRow(key,entry.itemKey,A.Title(entry),ns.Prices.Get(entry.itemKey),scanReport())
    showDetail(row)
    return true
end

function P.InsertSearchLink(name)
    if not isVisible() then return false end
    state.searchBox:SetText(name)
    state.searchBox:SetFocus()
    state.searchBox:HighlightText()
    return true
end

function P.Snapshot()
    if not isVisible() then return {rows=0} end
    return {rows=#state.data,pooledRows=#state.table.rows,detailShown=state.detailOpen,
        key=state.selected and state.selected.key}
end

A.RegisterPage({key="prices",build=build,refresh=refresh,release=P.Release,
    setSearch=function(text) if state.searchBox then state.searchBox:SetText(text); state.searchBox:SetFocus() end end,
    snapshot=function() return {rows=#state.data,pooledRows=state.table and #state.table.rows or 0} end,
    layout={kind="table-drawer",toolbar="price-filters",tableWidth=766,drawerWidth=272,
        columns={"item","market","min","quantity","liquidity","age"},drawer="market-history"}})
