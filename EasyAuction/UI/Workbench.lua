local addonName, ns = ... -- luacheck: ignore addonName

local CreateFrame, UIParent, C_Timer = CreateFrame, UIParent, C_Timer
local ReloadUI = ReloadUI -- luacheck: read globals ReloadUI
local C_Item, C_AuctionHouse, GetMoneyString = C_Item, C_AuctionHouse, GetMoneyString
-- luacheck: read globals GetAHFilterName GetAHFilterCategoryName
local C_Cursor, Enum = C_Cursor, Enum -- luacheck: read globals C_Cursor
local GetCursorInfo, ClearCursor, IsShiftKeyDown = GetCursorInfo, ClearCursor, IsShiftKeyDown
local GetCursorPosition = GetCursorPosition
local hooksecurefunc, UISpecialFrames = hooksecurefunc, UISpecialFrames
local date, tonumber, tostring, pairs, ipairs, type, unpack = date, tonumber, tostring, pairs, ipairs, type, unpack
local min, max, floor = math.min, math.max, math.floor
local ceil=math.ceil
local format, sort = string.format, table.sort
local remove=table.remove
local L=ns.L
local UI={tab="buy",sellTab="post",days=1,view="list",detailOpen=false,searchQuantities={}}; ns.UI=UI
local W,H,DW=790,476,272
local windowScale={min=70,max=180,step=5}
UI.AuctionWindowScale=windowScale
local OFFLINE_NAV_HEIGHT=34
local OFFLINE_TABS={{"assistant","专业助手"},{"gear","装备助手"},{"merchant","贸易局"},{"deals","小钱钱"},{"sell","标签：闪卖"}}
local offlineTab="assistant"
local searchRowSizes={compact={28,11},normal={38,14},large={46,16}}
local K=ns.Widgets; local C=K.color
local frame,detail,controls,selected,selectedBag,selectedList,dialog,picker,recentPicker
local assistantPending=false
local assistantPriceEntry,priceDetailContext,assistantPriceTab,scanFooter
local bagIcons,bagHeaders,bars={},{},{}
local rows,shortRows,bagScroll,bagContent,distribution,trade
local groupOffset,barOffset=0,0
local selectedSaleLevel
local RefreshTrend,Search,ShowDialog,AddItem,SelectList
local settingsPage,restockTable,restockFooter,clearDialog
local scaleHost,baseAuctionScale,appliedAuctionScale
local RefreshClearDialog
local menus={}
local function CloseMenus(except)
    for index,menu in ipairs(menus) do if menu~=except then menu:Hide() end end
end
local function RegisterMenu(menu,owner)
    menu.owner=owner; menus[#menus+1]=menu
    menu:EnableMouse(true)
end

local function clearTable(target)
    if type(target) ~= "table" then return end
    for key in pairs(target) do target[key] = nil end
end

local function clearWidgetData(list)
    if not list then return end
    list.data = {}
    list.offset = 0
    list.click, list.action, list.change, list.buy = nil, nil, nil, nil
    list.remove, list.priceChange, list.includeChange = nil, nil, nil
    for index, row in ipairs(list.rows or {}) do
        row.entry = nil
        if row.icon then row.icon.entry = nil end
        if row.qty then row.qty.editEntry, row.qty.editChange = nil, nil end
        if row.cap then row.cap.editEntry, row.cap.editChange = nil, nil end
    end
end

local function clearSaleRows()
    for index, icon in ipairs(bagIcons) do icon.entry = nil; icon:Hide() end
    for index, header in ipairs(bagHeaders) do header:SetText(""); header:Hide() end
    for index, bar in ipairs(bars) do bar.entry, bar.bag = nil, nil; bar:Hide() end
    if controls and controls.saleIcon then controls.saleIcon.entry=nil end
    if distribution then distribution.levels = {} end
end

local function clearTransientState()
    selected, selectedBag, selectedSaleLevel = nil, nil, nil
    assistantPriceEntry,priceDetailContext,assistantPriceTab=nil,nil,nil
    UI.directResult, UI.catalogID = nil, nil
    UI.detailOpen, UI.searchQuantities = false, {}
    UI.actionError = nil
    CloseMenus()
    if picker then
        for index, button in ipairs(picker.buttons or {}) do button.list = nil end
    end
    if recentPicker then
        recentPicker.owner = nil
        for index, button in ipairs(recentPicker.buttons or {}) do button.query = nil end
    end
    clearWidgetData(rows)
    clearWidgetData(shortRows)
    clearWidgetData(restockTable)
    if controls and controls.catalog then
        local catalog = controls.catalog
        catalog.entries, catalog.owner, catalog.definition, catalog.targetList = nil, nil, nil, nil
        for index, icon in ipairs(catalog.icons or {}) do icon.entry = nil; icon:Hide() end
    end
    if controls and controls.catalogTabs then
        for index, button in ipairs(controls.catalogTabs.buttons or {}) do button.catalog = nil end
    end
    if controls and controls.deleteDialog then controls.deleteDialog.list = nil end
    if controls and controls.scanDialog then
        controls.scanDialog.requested, controls.scanDialog._refresh = false, 0
        controls.scanDialog:Hide()
    end
    clearSaleRows()
    if detail then detail:Clear() end
    if ns.ViewModel and ns.ViewModel.ClearCache then ns.ViewModel.ClearCache() end
    if K.ReleaseMetadata then K.ReleaseMetadata() end
    if dialog then
        dialog.mode = nil
        dialog.name:SetText(""); dialog.editor:SetText(""); dialog.message:SetText("")
    end
    if clearDialog then clearWidgetData(clearDialog.rows) end
end

local function OfflineEscape(enabled)
    for i=#UISpecialFrames,1,-1 do
        if UISpecialFrames[i]=="EasyAuctionWorkbench" then remove(UISpecialFrames,i) end
    end
    if enabled then UISpecialFrames[#UISpecialFrames+1]="EasyAuctionWorkbench" end
end

local function OpenAuction()
    local auction=_G.AuctionHouseFrame
    if ns.open and auction and auction:IsShown() then return auction end
end

local function OfflinePosition(saved, screenWidth, screenHeight, scale)
    local horizontal=(screenWidth/scale-W)/2
    local vertical=(screenHeight/scale-H)/2
    local x=saved and saved.x or 0
    local y=saved and saved.y or OFFLINE_NAV_HEIGHT/2
    return max(-horizontal,min(horizontal,x)),max(OFFLINE_NAV_HEIGHT-vertical,min(vertical,y))
end

local function HasOfflineTab(key)
    if key=="sell" then return ns.AuctionSalesHistory~=nil end
    if key=="gear" then return ns.GearAssistant~=nil end
    if key=="deals" then return ns.AuctionDealsView and ns.AuctionDeals and ns.AuctionDeals.IsEnabled() end
    if key=="merchant" then return ns.MerchantFavorView~=nil end
    return key=="assistant"
end

local function RefreshOfflineNavigation()
    if not controls.offlineNavigation then return end
    controls.offlineNavigation:SetShown(UI.nativeMode==false)
    for key,button in pairs(controls.offlineTabs) do K.SetButtonState(button,key==UI.tab,false) end
end

local function BuildOfflineNavigation()
    local nav=K.Surface(frame,0,-H-3,W,OFFLINE_NAV_HEIGHT-3,"button")
    controls.offlineNavigation=nav
    controls.offlineTabs={}
    local x=8
    for _,spec in ipairs(OFFLINE_TABS) do
        local key,label=spec[1],spec[2]
        if HasOfflineTab(key) then
            controls.offlineTabs[key]=K.Button(nav,L[label],x,-3,132,function() UI.SelectTab(key) end,false,24)
            x=x+140
        end
    end
    K.Button(nav,"×",W-33,-3,24,UI.Close,false,24)
    nav:Hide()
end
local function Settings()
    local db=ns.Store.GetDB()
    if not db.settings then db.settings={autoDetails=true,historyDays=1,duration=1} end
    if db.settings.flashBuy==nil then db.settings.flashBuy=false end
    if db.settings.undercut==nil then db.settings.undercut=false end
    db.settings.undercutAmount=ns.Market.NormalizeUndercutAmount(db.settings.undercutAmount)
    return db.settings
end

local function normalizeAuctionScale(percent)
    percent=tonumber(percent)
    if not percent or percent~=percent then return nil end
    return max(windowScale.min,min(windowScale.max,floor(percent+0.5)))
end

function UI.GetAuctionWindowScale()
    return normalizeAuctionScale(Settings().auctionWindowScale) or 100
end

local function ApplyAuctionWindowScale(auction)
    local current=auction:GetScale()
    -- Use the host's original scale as 100%, including scale set by other add-ons.
    if scaleHost~=auction or math.abs(current-appliedAuctionScale)>0.0001 then
        scaleHost,baseAuctionScale=auction,current
    end
    appliedAuctionScale=baseAuctionScale*UI.GetAuctionWindowScale()/100
    if math.abs(current-appliedAuctionScale)>0.0001 then auction:SetScale(appliedAuctionScale) end
end

function UI.SetAuctionWindowScale(percent)
    percent=normalizeAuctionScale(percent)
    if not percent or percent==UI.GetAuctionWindowScale() then return end
    Settings().auctionWindowScale=percent
    local auction=OpenAuction()
    if auction then
        ApplyAuctionWindowScale(auction)
        UI.Layout()
    end
end

function UI.SetSearchRowSize(size)
    if not searchRowSizes[size] then size="normal" end
    Settings().searchRowSize=size
    shortRows:SetRowSize(unpack(searchRowSizes[size]))
end

local moneyMemo={}
local function Money(price)
    if not price or price<=0 then return "—" end
    local copper=floor(price)
    local text=moneyMemo[copper]
    if not text then text=GetMoneyString(copper,true); moneyMemo[copper]=text end
    return text
end

local function PriceDetailEntry()
    if priceDetailContext=="assistant" then return assistantPriceEntry end
    return selected
end

local function NormalizedAssistantEntry(row)
    if type(row)~="table" then return nil end
    local key=row.itemKey or row.outputItemID or row.itemID
    if type(key)=="number" then
        key={itemID=key,itemLevel=0,itemSuffix=0,battlePetSpeciesID=0}
    end
    if type(key)~="table" or not tonumber(key.itemID) then return nil end
    return {itemKey={itemID=tonumber(key.itemID),itemLevel=tonumber(key.itemLevel) or 0,
        itemSuffix=tonumber(key.itemSuffix) or 0,battlePetSpeciesID=tonumber(key.battlePetSpeciesID) or 0},
        name=row.name or row.itemName or row.label,link=row.link,icon=row.icon,quality=row.quality}
end

function UI.DrawerOffset(room,count,slot,scale)
    room=max(0,tonumber(room) or 0); count=max(1,floor(tonumber(count) or 1))
    slot=min(count,max(1,floor(tonumber(slot) or 1))); scale=tonumber(scale) or 1
    local unit=DW+8; local base
    if room>=count*unit*scale then base=8
    elseif room>=unit*scale then base=-DW
    else base=-(count*DW+(count-1)*8) end
    return base+(slot-1)*unit
end

function UI.LayoutExternalDrawer(target,slot,count)
    if not target or not frame then return false end
    target:ClearAllPoints(); target:SetScale(1)
    local offset=UI.DrawerOffset(UI.drawerRoom,count,slot,UI.drawerScale)
    target:SetPoint("TOPLEFT",frame,"TOPRIGHT",offset,UI.docked and 32 or 0)
    return true
end
function UI.SalePrice(price)
    return ns.Market.SalePrice and ns.Market.SalePrice(price) or price
end
function UI.CommitUndercut()
    local value=controls.undercutAmount:GetCopper()
    Settings().undercutAmount=ns.Market.NormalizeUndercutAmount(value)
    controls.undercutAmount:SetCopper(Settings().undercutAmount); UI.Refresh()
end
local function Say(message) if frame then frame.status:SetText(message or "") end end

-- 闪购搜索过滤：二级分类 + 与官方一致的筛选组（等级范围/稀有程度/内容标记）。
local browseCategories
local function BrowseCategoryOptions()
    if browseCategories then return browseCategories end
    browseCategories={{text=L["全部分类"],value=-1}}
    if C_Item and C_Item.GetItemClassInfo then
        for classID=0,20 do
            local ok,name=pcall(C_Item.GetItemClassInfo,classID)
            if ok and type(name)=="string" and name~="" then
                local subs={{text=L["全部子类"],value=-1}}
                if C_Item.GetItemSubClassInfo then
                    for subClassID=0,20 do
                        local okSub,subName=pcall(C_Item.GetItemSubClassInfo,classID,subClassID)
                        if okSub and type(subName)=="string" and subName~="" then
                            subs[#subs+1]={text=subName,value=subClassID}
                        end
                    end
                end
                browseCategories[#browseCategories+1]={text=name,value=classID,subs=subs}
            end
        end
    end
    return browseCategories
end
local function SubCategoryOptions(classID)
    for _,category in ipairs(BrowseCategoryOptions()) do
        if category.value==classID then return category.subs end
    end
    return {{text=L["全部子类"],value=-1}}
end

local function BrowseFilterState()
    local settings=Settings()
    local state=settings.browseFilter
    if type(state)~="table" then state={}; settings.browseFilter=state end
    if type(state.flags)~="table" then
        -- 默认值只在 flags 首次创建时补齐：此后 nil 表示用户明确取消的稀有度。
        local q=Enum.AuctionHouseFilter or {}
        state.flags={}
        for value=q.PoorQuality or 6,q.ArtifactQuality or 12 do state.flags[value]=true end
    end
    if state.minLevel==nil then state.minLevel="" end
    if state.maxLevel==nil then state.maxLevel="" end
    return state
end
local function ResetBrowseFilterState(state)
    local q=Enum.AuctionHouseFilter or {}
    clearTable(state.flags)
    for value=q.PoorQuality or 6,q.ArtifactQuality or 12 do state.flags[value]=true end
    state.minLevel,state.maxLevel="",""
    state.classID,state.subClassID=nil,nil
end

local QUALITY_LABELS={L["粗糙"],L["普通"],L["优秀"],L["精良"],L["史诗"],L["传说"],L["神器"]}
local function QualityColorHex(value)
    local q=Enum.AuctionHouseFilter or {}
    if value<(q.PoorQuality or 6) or value>(q.ArtifactQuality or 12) then return nil end
    if not (C_Item and C_Item.GetItemQualityColor) then return nil end
    local ok,r,g,b=pcall(C_Item.GetItemQualityColor,value-(q.PoorQuality or 6))
    if not ok or not r then return nil end
    return format("|cff%02x%02x%02x",floor(r*255+0.5),floor(g*255+0.5),floor(b*255+0.5))
end
local function FilterLabel(value)
    if type(GetAHFilterName)=="function" then
        local ok,name=pcall(GetAHFilterName,value)
        if ok and type(name)=="string" and name~="" then return name end
    end
    local q=Enum.AuctionHouseFilter or {}
    if value==q.UncollectedOnly then return L["只显示未获得的"] end
    if value==q.UsableOnly then return L["只显示可用种类"] end
    if value==q.CurrentExpansionOnly then return L["仅限当前内容更新"] end
    if value==q.UpgradesOnly then return L["只显示对我有提升的"] end
    if value>=(q.PoorQuality or 6) and value<=(q.ArtifactQuality or 12) then
        return QUALITY_LABELS[value-(q.PoorQuality or 6)+1] or tostring(value)
    end
    return tostring(value)
end
local function FilterGroupsData()
    if C_AuctionHouse and C_AuctionHouse.GetFilterGroups then
        local ok,groups=pcall(C_AuctionHouse.GetFilterGroups)
        if ok and type(groups)=="table" and #groups>0 then return groups end
    end
    -- 枚举值是客户端稳定常量；Enum 缺失（旧客户端/离线桩）时按字面量兜底。
    local q=Enum.AuctionHouseFilter or {}
    return {{title=L["其他筛选"],filters={q.UncollectedOnly or 1,q.UsableOnly or 2,
            q.CurrentExpansionOnly or 3,q.UpgradesOnly or 4}},
        {title=L["稀有程度"],filters={q.PoorQuality or 6,q.CommonQuality or 7,q.UncommonQuality or 8,
            q.RareQuality or 9,q.EpicQuality or 10,q.LegendaryQuality or 11,q.ArtifactQuality or 12}}}
end
local function FilterGroupTitle(group)
    if group.title then return group.title end
    if type(GetAHFilterCategoryName)=="function" then
        local ok,name=pcall(GetAHFilterCategoryName,group.category)
        if ok and type(name)=="string" and name~="" then return name end
    end
    return L["其他筛选"]
end

local function BrowseFilterOptions()
    local state=BrowseFilterState()
    local q=Enum.AuctionHouseFilter or {}
    local low,high=q.PoorQuality or 6,q.ArtifactQuality or 12
    local filters,hasQuality={},false
    for value=1,13 do
        if state.flags[value] then
            filters[#filters+1]=value
            if value>=low and value<=high then hasQuality=true end
        end
    end
    -- 稀有程度是包含标志：全部取消时服务器不返回任何结果，等价回退为全选。
    if not hasQuality then
        for value=low,high do filters[#filters+1]=value end
    end
    local minLevel=floor(tonumber(state.minLevel) or 0)
    local maxLevel=floor(tonumber(state.maxLevel) or 0)
    if minLevel<0 then minLevel=0 end
    if maxLevel<0 then maxLevel=0 end
    if maxLevel>0 and maxLevel<minLevel then maxLevel=minLevel end
    local isDefault=#filters==(high-low+1)
    if isDefault then
        for index,value in ipairs(filters) do
            if value~=low+index-1 then isDefault=false; break end
        end
    end
    if isDefault and (minLevel~=0 or maxLevel~=0 or state.classID~=nil) then isDefault=false end
    if isDefault then return nil end
    local itemClassFilters
    if state.classID~=nil then
        itemClassFilters={{classID=state.classID,subClassID=state.subClassID}}
    end
    return {minLevel=minLevel,maxLevel=maxLevel,filters=filters,itemClassFilters=itemClassFilters}
end

local function SyncFilterCheck(check,checked,value)
    local name=FilterLabel(value)
    local hex=checked and QualityColorHex(value)
    if hex then name=hex..name.."|r" end
    check.label:SetText((checked and "|cff39d9b3☑|r " or "|cff788a8d☐|r ")..name)
    check:SetChecked(checked)
end
local function SyncFilterPanel()
    local panel=controls.filterPanel
    if not panel then return end
    local state=BrowseFilterState()
    panel.minLevel:SetText(tostring(state.minLevel))
    panel.maxLevel:SetText(tostring(state.maxLevel))
    panel.classDropdown:SetValue(state.classID or -1)
    panel.subDropdown:SetOptions(SubCategoryOptions(state.classID))
    panel.subDropdown:SetValue(state.subClassID or -1)
    for _,check in ipairs(panel.checks) do
        SyncFilterCheck(check,state.flags[check.filterValue]==true,check.filterValue)
    end
end
local function BuildFilterPanel()
    local panel=K.Surface(frame,0,0,330,120)
    controls.filterPanel=panel
    panel:SetFrameLevel(frame:GetFrameLevel()+60); panel:EnableMouse(true)
    panel:ClearAllPoints(); panel:SetPoint("TOPRIGHT",controls.filter,"BOTTOMRIGHT",0,-4)
    K.Text(panel,L["过滤器"],12,-10,13,C.gold)
    K.Button(panel,L["清除"],246,-8,72,function()
        ResetBrowseFilterState(BrowseFilterState()); SyncFilterPanel()
    end)
    local y=30
    K.Text(panel,L["分类"],12,-y,11,C.muted); y=y+16
    panel.classDropdown=K.Dropdown(panel,12,-y,148,BrowseCategoryOptions(),function(value)
        local state=BrowseFilterState()
        state.classID=value~=nil and value>-1 and value or nil
        state.subClassID=nil
        panel.subDropdown:SetOptions(SubCategoryOptions(state.classID))
        panel.subDropdown:SetValue(-1)
    end)
    panel.subDropdown=K.Dropdown(panel,170,-y,148,SubCategoryOptions(nil),function(value)
        BrowseFilterState().subClassID=value~=nil and value>-1 and value or nil
    end)
    y=y+34
    K.Text(panel,L["等级范围"],12,-y,11,C.muted); y=y+16
    panel.minLevel=K.Edit(panel,12,-y,64); panel.minLevel:SetNumeric(true); panel.minLevel:SetMaxLetters(3)
    K.Text(panel,"-",84,-y+8,12,C.muted)
    panel.maxLevel=K.Edit(panel,100,-y,64); panel.maxLevel:SetNumeric(true); panel.maxLevel:SetMaxLetters(3)
    panel.minLevel:HookScript("OnTextChanged",function(self) BrowseFilterState().minLevel=self:GetText() end)
    panel.maxLevel:HookScript("OnTextChanged",function(self) BrowseFilterState().maxLevel=self:GetText() end)
    y=y+36
    panel.checks={}
    for _,group in ipairs(FilterGroupsData()) do
        K.Text(panel,FilterGroupTitle(group),12,-y,11,C.gold); y=y+17
        for _,filterValue in ipairs(group.filters) do
            -- 20px 勾选行必须用 Button 基底：普通 Frame 不支持 OnClick 脚本。
            local check
            check=K.Check(panel,12,-y,306,20)
            check:SetScript("OnClick",function()
                local state=BrowseFilterState()
                if state.flags[filterValue] then state.flags[filterValue]=nil else state.flags[filterValue]=true end
                check:SetChecked(state.flags[filterValue]==true)
                SyncFilterCheck(check,state.flags[filterValue]==true,filterValue)
            end)
            check.filterValue=filterValue
            panel.checks[#panel.checks+1]=check
            y=y+21
        end
        y=y+2
    end
    K.Button(panel,L["搜索"],12,-y,150,function()
        panel:Hide(); Search()
    end)
    K.Button(panel,L["重置"],170,-y,148,function()
        ResetBrowseFilterState(BrowseFilterState()); SyncFilterPanel()
    end)
    panel:SetHeight(y+40)
    return panel
end
function UI.ToggleFilterPanel()
    if not frame or not controls.filter then return end
    local panel=controls.filterPanel
    local wasShown=panel and panel:IsShown()
    if not panel then panel=BuildFilterPanel(); controls.filterPanel=panel end
    if wasShown then
        panel:Hide()
    else
        CloseMenus(panel)
        SyncFilterPanel(); panel:Show()
    end
end
-- 离线探针与集成测试读取当前过滤状态组装结果的出口。
function UI.BrowseFilterOptions() return BrowseFilterOptions() end

local function Invoke(method,...)
    ns.lastError=nil; UI.actionError=nil
    local ok,message=ns.Market[method](...)
    if ok==false then
        UI.actionError=type(message)=="string" and message or ns.lastError or L["当前操作不可用"]
        Say(UI.actionError)
    end
    return ok
end
local function ItemName(entry)
    return K.Metadata(entry).name
end

local function EditListItem(listID,itemKey,name,quantity,price)
    -- A queued purchase must not keep using a replaced target or price cap.
    ns.Market.CancelBuy()
    return ns.Store.SetListItem(listID,itemKey,name,quantity,price)
end

local function BuyActive()
    local state=ns.Market.buy and ns.Market.buy.state
    return ns.Market.unresolved~=nil or state=="quoting" or state=="ready" or state=="needs-click"
        or state=="awaiting_quote" or state=="submitting" or state=="submitted" or state=="uncertain"
end

local function SubmitRestockEdits()
    if restockTable:SubmitEdits() then return true end
    UI.actionError=L["请填写单价"]
    Say(UI.actionError)
    return false
end

local function BuyRestockList()
    if BuyActive() then
        if not (ns.Market.unresolved and ns.Market.buy.cancelRequested) then Invoke("CancelBuy") end
    elseif selectedList and SubmitRestockEdits() then
        Invoke("BuyRestockList",selectedList)
    end
    UI.Refresh()
end

local function RefreshListPrices()
    if selectedList and ns.open then Invoke("RefreshList",selectedList) end
end

function UI.IsShown()
    return frame ~= nil and frame:IsShown()
end

function UI.GetSettingsPage()
    return settingsPage
end

function UI.ApplyTheme()
    if not frame then return end
    if K.ApplyTheme then K.ApplyTheme() end
    if controls and controls.sellDividers then
        controls.sellDividers.vertical:SetColorTexture(unpack(C.line))
        controls.sellDividers.horizontal:SetColorTexture(unpack(C.line))
        controls.sellDividers:SetShown(UI.tab=="sell" and UI.sellTab=="post" and not K.IsBlizzardTheme())
    end
    if detail then detail.ApplyTheme() end
    if controls and controls.flashBuy and controls.flashBuy.knob then
        K.ToggleIndicator(controls.flashBuy,Settings().flashBuy==true)
    end
    if controls and controls.deleteList then
        controls.deleteList.label:SetTextColor(unpack(C.danger))
        controls.deleteList:SetBackdropColor(unpack(C.dangerBg))
        controls.deleteList:SetBackdropBorderColor(unpack(C.danger))
    end
    if controls and (controls.assistantPage or controls.salesHistoryPage) and ns.ProfessionAssistant and ns.ProfessionAssistant.ApplyTheme then
        ns.ProfessionAssistant.ApplyTheme()
    end
    if settingsPage and ns.InfoPages and ns.InfoPages.ApplyTheme then ns.InfoPages.ApplyTheme() end
end

function UI.Layout()
    if not frame then return end
    local auction=OpenAuction()
    local screenWidth,screenHeight=UIParent:GetWidth(),UIParent:GetHeight()
    local scale,room
    frame:ClearAllPoints()
    if UI.nativeMode and auction then
        ApplyAuctionWindowScale(auction)
        local ratio=auction:GetEffectiveScale()/UIParent:GetEffectiveScale()
        room=max(1,screenWidth-(auction:GetRight() or 0)*ratio-16)
        scale=ratio
        frame:SetScale(1); frame:SetPoint("TOPLEFT",auction,"TOPLEFT",5,-32)
        UI.docked=true
    else
        scale=min(1,(screenWidth-32)/W,(screenHeight-32)/(H+OFFLINE_NAV_HEIGHT))
        frame:SetScale(scale)
        local x,y=OfflinePosition(Settings().assistantWindowPoint,screenWidth,screenHeight,scale)
        frame:SetPoint("CENTER",UIParent,"CENTER",x,y)
        UI.docked=false; room=(screenWidth-W*scale)/2-16
    end
    UI.drawerRoom,UI.drawerScale=room,scale
    local assistant=ns.ProfessionAssistant
    if priceDetailContext=="assistant" and assistantPriceTab and assistant and assistant.tab~=assistantPriceTab then
        assistantPriceEntry,priceDetailContext,assistantPriceTab=nil,nil,nil
        UI.detailOpen=false
    end
    local professionDrawer=priceDetailContext=="assistant" and assistant and assistant.drawerOpen
        and assistant.drawers and assistant.drawers[assistant.drawerOpen]
    local drawerCount=professionDrawer and 2 or 1
    UI.drawerOverlay=UI.DrawerOffset(room,drawerCount,1,scale)<8
    if assistant and assistant.LayoutDrawer then assistant.LayoutDrawer() end
    if ns.MerchantFavorPurchase and ns.MerchantFavorPurchase.Layout then ns.MerchantFavorPurchase.Layout() end
    if ns.AuctionDealsPrices then ns.AuctionDealsPrices.Layout() end
    if ns.GearAssistant then ns.GearAssistant.Layout() end
    if ns.GearAssistantPurchase then ns.GearAssistantPurchase.Layout() end
    if controls and controls.salesHistoryPage then controls.salesHistoryPage:Layout() end
    if professionDrawer then UI.LayoutExternalDrawer(professionDrawer,1,2) end
    UI.LayoutExternalDrawer(detail,professionDrawer and 2 or 1,drawerCount)
    local entry=PriceDetailEntry()
    local assistantDetail=priceDetailContext=="assistant" and UI.tab=="assistant"
    local regularDetail=priceDetailContext~="assistant" and UI.tab~="settings" and UI.tab~="about"
        and UI.tab~="assistant" and UI.tab~="merchant" and UI.tab~="deals" and UI.tab~="gear"
        and not (UI.tab=="sell" and UI.sellTab~="post")
    detail:SetShown(UI.detailOpen and entry~=nil and (assistantDetail or regularDetail)
        and (frame:IsShown() or (auction and auction:IsShown())))
    if UI.AttachScanFooter then UI.AttachScanFooter() end
end

function UI.OpenAssistantPriceDetail(row,sourceTab)
    local entry=NormalizedAssistantEntry(row)
    if not entry then return false end
    assistantPriceEntry=entry
    priceDetailContext="assistant"
    assistantPriceTab=sourceTab or (ns.ProfessionAssistant and ns.ProfessionAssistant.tab)
    UI.detailOpen=true
    if detail and RefreshTrend then RefreshTrend() end
    UI.Layout()
    return true
end

function UI.CloseAssistantPriceDetail()
    if priceDetailContext~="assistant" then return false end
    assistantPriceEntry,priceDetailContext,assistantPriceTab=nil,nil,nil
    UI.detailOpen=false
    UI.Layout()
    return true
end

local function ClearItemQuote(entry,pending,reason)
    entry.unitPrice,entry.availableQuantity,entry.quoted=nil,nil,nil
    entry.queryPending,entry.queryError=pending,reason
end

local function ApplyItemQuote(entry,found,commodity)
    local minimum,total=nil,0
    for _,offer in ipairs(found or {}) do
        local quantity=offer.quantity or 0
        if UI.tab=="buy" and offer.available~=nil then quantity=offer.available end
        if quantity>0 and offer.unitPrice and offer.unitPrice>0 then
            minimum=minimum and min(minimum,offer.unitPrice) or offer.unitPrice
            total=total+quantity
        end
    end
    entry.unitPrice,entry.availableQuantity,entry.quoted=minimum,total,true
    entry.queryPending,entry.queryError=false,nil
    if not entry.saleKey then entry.isCommodity=commodity==true end
    if selected==entry and UI.tab=="sell" and not selectedSaleLevel then
        controls.sellPrice:SetCopper(ns.Market.NormalizePostPrice(minimum))
    end
    if selected==entry and commodity and not entry.saleKey then
        local oldKey=ns.Store.Key(entry.itemKey)
        local itemKey={itemID=entry.itemKey.itemID,itemLevel=0,itemSuffix=0,battlePetSpeciesID=0}
        if UI.view=="search" and not entry.location then
            -- Keep the row's item identity while its quantity editor has focus.
            entry.itemKey=itemKey
            local newKey=ns.Store.Key(itemKey)
            if oldKey~=newKey then
                UI.searchQuantities[newKey]=UI.searchQuantities[oldKey] or UI.searchQuantities[newKey]
                UI.searchQuantities[oldKey]=nil
            end
        else
            local copy={}; for key,value in pairs(entry) do copy[key]=value end
            copy.itemKey=itemKey
            selected=copy
        end
    end
end

-- Search events also arrive after a purchase, without a SelectItem callback.
-- Consume them here; starting another search would make refresh loop forever.
function UI.OnMarketEvent(event,data)
    if event~="market:search_started" and event~="market:search" and event~="market:search_failed" then return end
    if not data or not data.itemKey then return end
    local function update(entry)
        if not entry or not entry.itemKey then return end
        local matches=ns.Store.Key(entry.itemKey)==ns.Store.Key(data.itemKey)
        if not matches and (data.isCommodity==true or entry.isCommodity==true) then
            matches=entry.itemKey.itemID==data.itemKey.itemID
        end
        if not matches then return end
        if event=="market:search_started" then ClearItemQuote(entry,true,nil)
        elseif event=="market:search_failed" then ClearItemQuote(entry,false,data.reason or L["搜索请求失败"])
        else ApplyItemQuote(entry,data.rows,data.isCommodity) end
    end
    local current=selected
    update(current)
    if UI.directResult~=current then update(UI.directResult) end
    for _,entry in ipairs(ns.Market.browse or {}) do
        if entry~=current and entry~=UI.directResult then update(entry) end
    end
end

function UI.SelectItem(entry,passive)
    if not entry or not entry.itemKey then return end
    assistantPriceEntry,priceDetailContext,assistantPriceTab=nil,nil,nil
    selected=entry; selectedBag=entry.location and entry or nil
    UI.detailOpen=Settings().autoDetails~=false; barOffset=0; selectedSaleLevel=nil
    if controls then
        controls.quantity:SetText(tostring(UI.tab=="sell" and selectedBag and selectedBag.quantity or 1))
        if controls.sellPrice then controls.sellPrice:SetCopper(nil) end
    end
    ns.Store.Recent(entry.itemKey,entry.name)
    if ns.open and not passive then
        ClearItemQuote(entry,true,nil)
        local function failed(reason)
            ClearItemQuote(entry,false,reason or L["搜索请求失败"])
            UI.Refresh()
        end
        local ok=Invoke("Search",entry.itemKey,function(found,commodity)
            ApplyItemQuote(entry,found,commodity)
            UI.Refresh()
        end,failed)
        if ok==false then failed(UI.actionError) end
    end
    UI.Refresh(); UI.Layout()
    -- 原生浏览页点击物品时主窗体处于隐藏状态，UI.Refresh 会因 frame:IsShown() 早退，
    -- 抽屉已由 Layout 显示却无人渲染；这里针对该状态单独刷新一次。
    if RefreshTrend and detail and detail:IsShown() and frame and not frame:IsShown() then RefreshTrend() end
end

SelectList=function(list,deferRefresh)
    if controls and controls.listContext then
        controls.listContext:Hide(); controls.addItemDialog:Hide()
    end
    if BuyActive() and (UI.view~="list" or selectedList~=list) then ns.Market.CancelBuy() end
    selectedList=list; UI.view="list"; rows.offset=0
    UI.catalogID=nil
    if list and ns.RecipeTracker and ns.RecipeTracker.UpdateRecipeList then ns.RecipeTracker.UpdateRecipeList(list) end
    if picker then picker:Hide() end
    if not deferRefresh then
        UI.Refresh()
        RefreshListPrices()
    end
end

-- Shared by the selector and bounded in-game UI probes.
function UI.SelectList(list) SelectList(list) end

function UI.SelectCatalog(id)
    CloseMenus()
    if dialog then dialog:Hide() end
    if controls.deleteDialog then controls.deleteDialog:Hide() end
    if BuyActive() and (UI.view~="catalog" or UI.catalogID~=id) then ns.Market.CancelBuy() end
    UI.catalogID=id; UI.view="catalog"; UI.detailOpen=false
    UI.Refresh(); UI.Layout()
end

function UI.QuickBuyItem(entry)
    if not entry or not entry.itemKey then return end
    if BuyActive() then ns.Market.CancelBuy() end
    if picker and picker.addEntry then picker:Hide() end
    local copy={itemKey=entry.itemKey,name=entry.name,link=entry.link}
    UI.view="search"; UI.directResult=copy; shortRows.offset=0
    UI.searchQuantities[ns.Store.Key(copy.itemKey)]=1
    controls.search:SetText(ItemName(copy))
    UI.SelectItem(copy)
end

local function OwnsPurchase(buy)
    local list=UI.tab=="buy" and UI.view=="list" and selectedList
    if buy.restockBatch and buy.source then return list==buy.source.list end
    local request=buy.singleRequest
    if not request then return true end
    if request.deal then return false end
    if request.restockEntry then
        return list and list.items[ns.Store.Key(request.restockEntry.itemKey)]==request.restockEntry
    end
    return UI.tab=="buy" and UI.view=="search"
end

function UI.ConfirmPurchase()
    local buy=ns.Market.buy or {}
    local request=buy.singleRequest
    local post=ns.Market.post or {}
    if post.state~="warning" and not OwnsPurchase(buy) then return false end
    if UI.tab=="buy" and UI.view=="list" and (buy.state=="ready" or buy.state=="needs-click")
        and post.state~="warning" then
        local state=buy.state
        if not SubmitRestockEdits() or ns.Market.buy~=buy or buy.state~=state then return false end
    end
    if UI.tab=="buy" and UI.view=="search" and (buy.state=="ready" or buy.state=="needs-click") and request
        and not request.restockEntry and not buy.restockBatch and post.state~="warning" then
        for _,row in ipairs(rows and rows.rows or {}) do
            local entry=row.entry and row.entry.item
            if row:IsShown() and entry and entry.itemKey then
                local key=entry.itemKey
                if entry.isCommodity then key={itemID=key.itemID,itemLevel=0,itemSuffix=0,battlePetSpeciesID=0} end
                if ns.Store.Key(key)==request.key then
                    if entry.queryPending or entry.queryError then return false end
                    local quantity=rows:SubmitQuantity(row)
                    -- A changed edit needs a new total preview even with flash
                    -- buying enabled; an unchanged request confirms as usual.
                    local changed=quantity~=request.quantity
                    if buy.state=="needs-click" then
                        if changed then Invoke("CancelBuy"); return false end
                        return Invoke("Confirm")
                    end
                    local priceCap=request.maxUnitPrice
                    if changed then priceCap=quantity==1 and entry.unitPrice or nil end
                    return Invoke("BuyOne",{itemKey=key,name=ItemName(entry),quantity=quantity,
                        maxUnitPrice=priceCap,flashUnitPrice=entry.unitPrice,forceQuote=changed})
                end
            end
        end
        local quantity=UI.searchQuantities[request.key]
        if quantity and quantity~=request.quantity then Invoke("CancelBuy"); return false end
    end
    return Invoke("Confirm")
end

AddItem=function(entry,quantity,targetList)
    if not entry or not entry.itemKey then return end
    targetList=targetList or selectedList
    if not targetList then targetList=ns.Store.CreateList(L["购物清单"]); selectedList=targetList end
    local old=targetList.items[ns.Store.Key(entry.itemKey)]
    local count=(old and old.quantity or 0)+(quantity or 1)
    local ok=EditListItem(targetList.id,entry.itemKey,ItemName(entry),count,old and old.maxUnitPrice)
    if ok and entry.tag then
        local saved=targetList.items[ns.Store.Key(entry.itemKey)]
        for index,key in ipairs({"tag","groupID","groupName","groupOrder","itemOrder","variantOrder"}) do
            saved[key]=entry[key]
        end
    end
    UI.Refresh(); Say(ok and format(L["已加入 %s · %s ×%d"],targetList.name,ItemName(entry),count) or L["无法添加物品"])
    return ok
end

function UI.DropListItem()
    if UI.tab~="buy" or UI.view~="list" then return end
    local kind,id,link=GetCursorInfo()
    if kind~="item" or not id then return end
    local location=C_Cursor.GetCursorItem()
    if not location then Say(L["无法添加物品"]); return end
    local key=C_AuctionHouse.GetItemKeyFromItem(location)
    local status=C_AuctionHouse.GetItemCommodityStatus(location)
    if not key or not status or status==Enum.ItemCommodityStatus.Unknown then Say(L["无法添加物品"]); return end
    if status==Enum.ItemCommodityStatus.Commodity then
        key={itemID=key.itemID,itemLevel=0,itemSuffix=0,battlePetSpeciesID=0}
    end
    if AddItem({itemKey=key,link=link},1) then ClearCursor() end
end

local function DroppedItem()
    if UI.tab=="sell" and UI.sellTab~="post" then return end
    local kind,id,link=GetCursorInfo()
    if kind~="item" or not id then return end
    controls.search:SetText(link or tostring(id))
    ClearCursor(); Search()
end

local function RenderListPicker()
    local lists=ns.Store.GetLists()
    local adding=picker.addEntry~=nil
    local visible=min(8,#lists)
    local top=adding and 28 or 8
    local offset=picker.offset or 0
    offset=min(offset,max(0,#lists-8)); picker.offset=offset
    picker:SetHeight(adding and top+visible*32+36 or max(48,visible*32+16))
    for i,button in ipairs(picker.buttons) do
        local list=lists[offset+i]; button.list=list; button:SetShown(list~=nil)
        if list then
            button:ClearAllPoints(); button:SetPoint("TOPLEFT",8,-top-(i-1)*32)
            button.label:SetText(list.name)
        end
    end
    picker.newList:SetShown(adding)
    if adding then
        picker.newList:ClearAllPoints(); picker.newList:SetPoint("TOPLEFT",8,-top-visible*32)
    end
    picker.empty:SetText(adding and format(L["加入购物清单：%s"],ItemName(picker.addEntry))
        or UI.view=="catalog" and L["请在购物清单标签中新建清单"] or L["先点 + 新建清单"])
    picker.empty:SetShown(adding or #lists==0)
end

local function TogglePicker()
    if picker:IsShown() then picker:Hide(); return end
    CloseMenus(picker)
    picker.owner=UI.view=="catalog" and controls.catalogTarget or controls.listPicker
    picker:ClearAllPoints(); picker:SetPoint("TOPLEFT",picker.owner,"BOTTOMLEFT",0,-4)
    RenderListPicker(); picker:Show()
end

local function ShowAddPicker(entry,anchor)
    if UI.tab~="buy" or UI.view~="search" or not entry.itemKey or dialog:IsShown() then return end
    CloseMenus(picker); picker.addEntry=entry; picker.offset=0
    picker.owner=anchor
    picker:ClearAllPoints()
    if anchor then
        picker:SetPoint("TOPRIGHT",anchor,"BOTTOMRIGHT",0,-4)
    else
        local x,y=GetCursorPosition()
        local scale=picker:GetEffectiveScale()
        picker:SetPoint("TOPLEFT",UIParent,"BOTTOMLEFT",x/scale,y/scale)
    end
    GameTooltip:Hide()
    RenderListPicker(); picker:Show()
end

local function InitListPicker()
    picker=K.Surface(frame,12,-90,250,272); picker:SetFrameLevel(frame:GetFrameLevel()+30)
    picker:SetClampedToScreen(true)
    picker.buttons={}; picker.empty=K.Text(picker,"",12,-9,12,C.muted,226)
    for i=1,8 do
        picker.buttons[i]=K.Button(picker,"",8,-8-(i-1)*32,234,function(self)
            local target=self.list
            if not target or ns.Store.GetList(target.id)~=target then RenderListPicker(); return end
            local entry=picker.addEntry
            picker:Hide()
            if entry then AddItem(entry,1,target)
            elseif UI.view=="catalog" then selectedList=target; UI.Refresh()
            else SelectList(target) end
        end)
    end
    picker.newList=K.Button(picker,L["新建清单并加入"],8,-28,234,function()
        if picker.addEntry then ShowDialog("new",picker.addEntry) end
    end,true)
    RegisterMenu(picker)
    picker:EnableMouseWheel(true)
    picker:SetScript("OnMouseWheel",function(self,delta)
        self.offset=(self.offset or 0)-delta*3
        RenderListPicker()
    end)
    picker:SetScript("OnHide",function(self) self.addEntry,self.owner=nil,nil end)
    picker:Hide()
end

local function BindSearchRowActions(list)
    for _,row in ipairs(list.rows) do
        local function rightClick(_,button)
            if button=="RightButton" and row.entry then ShowAddPicker(row.entry.item) end
        end
        row.icon:RegisterForClicks("LeftButtonUp")
        row:HookScript("OnMouseUp",rightClick)
        row.icon:HookScript("OnMouseUp",rightClick)
    end
    list:HookScript("OnHide",function()
        if picker and picker.addEntry then picker:Hide() end
        if dialog and dialog.addEntry then dialog:Hide() end
    end)
end

local function BuildRows()
    local data={}
    local listOwner=selectedList
    if UI.view=="list" then
        local totalMissing,totalCost,pending,unknown,kinds,bank=0,0,0,0,0,0
        if selectedList then
            for key,entry in pairs(selectedList.items) do
                local state=ns.Market.Restock(entry,true)
                if key then
                    local isSelected=selected and ns.Store.Key(selected.itemKey)==ns.Store.Key(entry.itemKey)
                    local capped=entry.maxUnitPrice and entry.maxUnitPrice>0
                    local canBuy=(state.purchaseTotal or 0)>0 or (not capped and state.unitPrice~=nil)
                    data[#data+1]={item=entry,binding=listOwner,label=ItemName(entry),selected=isSelected,target=entry.quantity,
                        owned=state.owned+(state.bank or 0),bank=state.bank,missing=state.missing,pending=state.pending,quoted=state.quoted,
                        unitPrice=state.unitPrice,maxUnitPrice=entry.maxUnitPrice,
                        canBuy=ns.open==true and state.quoted and state.missing>0 and canBuy}
                    if entry.includeInRestock~=false then
                        totalMissing=totalMissing+state.missing; pending=pending+(state.pending or 0)
                        bank=bank+min(state.bank or 0,state.target)
                    end
                    if entry.includeInRestock~=false and state.missing>0 then
                        kinds=kinds+1
                        if state.purchaseTotal then totalCost=totalCost+state.purchaseTotal
                        elseif not capped and state.unitPrice and state.quoted then totalCost=totalCost+state.missing*state.unitPrice
                        else unknown=unknown+1 end
                    end
                end
            end
            sort(data,function(a,b)
                local ag,bg=a.item.groupOrder or 999,b.item.groupOrder or 999
                if ag~=bg then return ag<bg end
                local ai,bi=a.item.itemOrder or 999,b.item.itemOrder or 999
                if ai~=bi then return ai<bi end
                if a.label~=b.label then return a.label<b.label end
                return a.item.itemKey.itemID<b.item.itemKey.itemID
            end)
        end
        controls.restockSummary:SetText(format(L["待补 %d 种 · 缺口 %d · 预计 %s%s"],kinds,totalMissing,
            totalCost>0 and Money(totalCost) or (unknown==0 and L["0 金"] or "—"),unknown>0 and format(L["  / %d 种待报价"],unknown) or ""))
        controls.pendingSummary:SetText(pending>0 and format(L["已购待收取 %d 件"],pending) or
            selectedList and selectedList.recipe and L["勾选参与一键补货的品质 · 未勾选行仍可单独购买"]
            or L["拥有：随身背包 · 有单价上限时，先买限价内的库存"])
        if bank>0 then
            controls.pendingSummary:SetText(format(L["银行已有 %d 件交付物，请取出 · 已购待收取 %d 件"],bank,pending))
        end
        local active=BuyActive()
        controls.restockBuy.label:SetText(active and L["停止"] or L["一键补货"])
        K.Enabled(controls.restockBuy,active and not (ns.Market.unresolved and ns.Market.buy.cancelRequested)
            or (not active and ns.open==true and totalMissing>0))
        controls.emptyAddItem:SetShown(#data==0)
        restockTable:Set(data,function(row) UI.SelectItem(row.item) end,function(row,quantity)
            if listOwner and quantity~=row.item.quantity then
                EditListItem(listOwner.id,row.item.itemKey,row.item.name,quantity,row.item.maxUnitPrice)
                UI.Refresh()
            end
        end,function(row)
            if SubmitRestockEdits() then Invoke("BuyMissing",row.item) end
        end,function(row)
            if listOwner then EditListItem(listOwner.id,row.item.itemKey,row.item.name,0); UI.Refresh() end
        end,function(row,price)
            if listOwner and price~=row.item.maxUnitPrice then
                EditListItem(listOwner.id,row.item.itemKey,row.item.name,row.item.quantity,price)
                UI.Refresh()
            end
        end,function(row,included)
            if listOwner then
                ns.Market.CancelBuy()
                ns.Store.SetRestockIncluded(listOwner.id,row.item.itemKey,included)
                UI.Refresh()
            end
        end)
        return
    else
        -- 空名称搜索会得到全拍卖行列表：selectedKey 提出循环、每行只算一次
        -- Store.Key，名称与图标由 K.Metadata 的缓存兜住，避免逐行重复解析。
        local selectedKey=selected and ns.Store.Key(selected.itemKey)
        local entries=UI.directResult and {UI.directResult} or ns.Market.browse or {}
        -- 表头点击排序：仅在整表浏览（非单品直查）时生效。
        if not UI.directResult and UI.searchSort and UI.searchSort.key then
            entries={}
            for _,entry in ipairs(ns.Market.browse or {}) do entries[#entries+1]=entry end
            local sortKey,sortDesc=UI.searchSort.key,UI.searchSort.desc
            sort(entries,function(a,b)
                local av,bv
                if sortKey=="quantity" then av,bv=a.quantity or 0,b.quantity or 0
                elseif sortKey=="unitPrice" then av,bv=a.unitPrice or 1e15,b.unitPrice or 1e15
                else av,bv=a.name or "",b.name or "" end
                if av==bv then return false end
                if sortDesc then return bv<av end
                return av<bv
            end)
        end
        for index,entry in ipairs(entries) do
            local entryKey=ns.Store.Key(entry.itemKey)
            local isSelected=selected and selectedKey==entryKey
            local buyQuantity=UI.searchQuantities[entryKey] or 1
            local canBuy=ns.open==true and not entry.queryPending and not entry.queryError and entry.unitPrice~=nil and entry.unitPrice>0
            local buyReason
            if canBuy and ns.Market.CanBuyOne then
                canBuy,buyReason=ns.Market.CanBuyOne({itemKey=entry.itemKey,quantity=buyQuantity})
            end
            data[#data+1]={item=entry,selected=isSelected,value=Money(entry.unitPrice),
                quantity=not entry.queryPending and not entry.queryError and (entry.quoted and entry.availableQuantity or entry.quantity) or nil,
                unitPrice=entry.unitPrice,
                buyQuantity=buyQuantity,canBuy=canBuy,action=L["添加"],
                sub=entry.queryError or buyReason or (entry.quoted and ((entry.availableQuantity or 0)>0
                and format(L["在售 %d"],entry.availableQuantity) or L["暂无在售"]))
                or (UI.directResult and (entry.queryPending and L["查询中…"] or L["打开拍卖行查询实时价格"])
                or "")}
        end
    end
    local browsing=ns.Market.browseState or {}
    local waiting=browsing.pending or (browsing.active and not browsing.done)
    rows.empty:SetText(waiting and L["搜索中…"] or L["没有搜索结果"])
    rows:Set(data,function(row)
        UI.SelectItem(row.item,false)
    end,function(row,anchor)
        ShowAddPicker(row.item,anchor)
    end,function(row,quantity)
        if row.buyQuantity then
            row.buyQuantity=quantity
            UI.searchQuantities[ns.Store.Key(row.item.itemKey)]=quantity
        end
    end,function(row,quantity)
        if row.item.queryPending or row.item.queryError or not row.item.unitPrice then return end
        -- Larger quantities can span several price levels in the preview.
        Invoke("BuyOne",{itemKey=row.item.itemKey,name=ItemName(row.item),quantity=quantity,
            maxUnitPrice=quantity==1 and row.item.unitPrice or nil,flashUnitPrice=row.item.unitPrice})
    end)
end

local function RefreshSaleQuantity(field,previous,quantity)
    local value=tonumber(field:GetText())
    if value==previous or (value and value>quantity) then field:SetText(tostring(quantity)) end
end

local function SaleQuantity(field)
    local quantity=tonumber(field:GetText())
    if not selectedBag or not quantity or quantity<1 or quantity>selectedBag.quantity
        or quantity~=floor(quantity) then return end
    return quantity
end

local function SaleMoney(amount)
    return amount and GetMoneyString(amount,true) or "—"
end

local function SaleProceeds(quantity,price)
    if quantity and price and price>0 then return ns.Market.EstimateSaleProceeds(quantity*price) end
end

local function RefreshSaleSummary(row)
    if not controls.saleSummary:IsShown() then return end
    local quantity,price,deposit
    local duration=controls.durationValue
    if Settings().flashSell==true then
        if row then quantity,price,deposit=row.saleQuantity,row.salePrice,row.depositCopper end
    else
        quantity=SaleQuantity(controls.quantity)
        price=ns.Market.NormalizePostPrice(controls.sellPrice:GetCopper())
        deposit=ns.Market.EstimatePostDeposit(selectedBag,quantity,duration)
    end
    controls.saleUnitProceeds:SetText(SaleMoney(SaleProceeds(1,selectedBag and price)))
    controls.saleTotalProceeds:SetText(SaleMoney(SaleProceeds(quantity,price)))
    controls.saleDeposit:SetText(SaleMoney(deposit))
    local reminder=""
    if duration>1 then
        reminder=L["未售出不退保管费"]
        if deposit and quantity and price and price>0 then
            reminder=format(L["占挂牌总价 %.2f%% · 未售出不退保管费"],100*deposit/(quantity*price))
        end
    end
    controls.saleDepositReminder:SetText(reminder)
end

local function RefreshManualSaleSummary()
    if Settings().flashSell~=true then RefreshSaleSummary() end
end

local function RefreshSaleRowAmounts(row)
    if row.entry and row.proceeds:IsShown() then
        row.saleQuantity=SaleQuantity(row.amount)
        row.salePrice=UI.SalePrice(row.entry.unitPrice)
        row.depositCopper=ns.Market.EstimatePostDeposit(selectedBag,row.saleQuantity,controls.durationValue)
        row.proceeds:SetText(SaleMoney(SaleProceeds(row.saleQuantity,row.salePrice)))
        row.deposit:SetText(format(L["保管费 %s"],SaleMoney(row.depositCopper)))
    end
end

local function Bags()
    local bags,bySaleKey=ns.Market.Bags(true)
    if selectedBag and selectedBag.saleKey then
        local current=bySaleKey[selectedBag.saleKey]
        if current then
            if current.quantity~=selectedBag.quantity then
                RefreshSaleQuantity(controls.quantity,selectedBag.quantity,current.quantity)
            end
            for key,value in pairs(current) do selectedBag[key]=value end
        else
            selected,selectedBag,selectedSaleLevel=nil,nil,nil
            controls.quantity:SetText("1")
        end
    end
    local groups=ns.ViewModel.GroupBags(bags)
    local total,priced,missing=ns.ViewModel.BagValue(bags,ns.Store.GetItems())
    controls.bagValue:SetText(format(L["估值 %s%s"],priced>0 and Money(total) or "—",""))
    controls.bagValue:ClearAllPoints(); controls.bagValue:SetPoint("TOPLEFT",0,missing>0 and -2 or -8)
    controls.bagUnpriced:SetText(missing>0 and format(L[" · %d 项待报价"],missing) or "")
    local iconIndex,headerIndex,y=0,0,0
    for index,group in ipairs(groups) do
        headerIndex=headerIndex+1
        local header=bagHeaders[headerIndex]
        if not header then header=K.Text(bagContent,"",0,0,11,C.muted,274); bagHeaders[headerIndex]=header end
        header:ClearAllPoints(); header:SetPoint("TOPLEFT",0,-y); header:SetText(group.name); header:Show(); y=y+22
        for itemIndex,entry in ipairs(group.items) do
            iconIndex=iconIndex+1
            local icon=bagIcons[iconIndex]
            if not icon then
                icon=K.Icon(bagContent,0,0,32,function(item,button)
                    if button=="RightButton" then
                        Invoke("SetLocked",item.itemKey,not ns.Market.IsLocked(item.itemKey)); UI.Refresh()
                    else UI.SelectItem(item) end
                end)
                icon.lock=K.Text(icon,L["锁"],2,-2,10,C.gold)
                bagIcons[iconIndex]=icon
            end
            icon:ClearAllPoints(); icon:SetPoint("TOPLEFT",((itemIndex-1)%7)*38,-y-floor((itemIndex-1)/7)*38)
            icon:SetEntry(entry,entry.quantity,selectedBag and selectedBag.saleKey==entry.saleKey)
            icon.lock:SetShown(ns.Market.IsLocked(entry.itemKey))
            icon:Show()
        end
        y=y+ceil(#group.items/7)*38+12
    end
    for i=iconIndex+1,#bagIcons do bagIcons[i]:Hide() end
    for i=headerIndex+1,#bagHeaders do bagHeaders[i]:Hide() end
    bagContent:SetHeight(max(208,y)); groupOffset=min(groupOffset,max(0,y-208)); bagScroll:SetVerticalScroll(groupOffset)
    controls.bagEmpty:SetShown(iconIndex==0)
end

local function RefreshSaleLevelSelection()
    local lowest=distribution.levels[1]
    local price=selectedSaleLevel or (lowest and lowest.unitPrice)
    local selectedRow
    for _,row in ipairs(bars) do
        local chosen=row.entry~=nil and row.entry.unitPrice==price
        row.selectionFill:SetShown(chosen)
        if chosen then selectedRow=row end
        if row.entry then
            row.bar:SetColorTexture(unpack(chosen and C.accent or C.buttonHover))
        end
    end
    RefreshSaleSummary(selectedRow)
end

local function SelectSaleLevel(row)
    if not row.entry then return end
    selectedSaleLevel=row.entry.unitPrice
    controls.sellPrice:SetCopper(UI.SalePrice(selectedSaleLevel))
    RefreshSaleLevelSelection()
end

local function Bars()
    local sameSearch=selectedBag and ns.Market.search and ns.Market.search.itemKey
        and ns.Store.Key(selectedBag.itemKey)==ns.Store.Key(ns.Market.search.itemKey)
    local levels,maximum,total=ns.ViewModel.Distribution(sameSearch and ns.Market.results or {})
    distribution.levels=levels
    barOffset=min(max(0,barOffset),max(0,#levels-#bars))
    local pending=selectedBag and (selectedBag.queryPending or (sameSearch and not ns.Market.search.done))
    distribution.empty:SetText(selectedBag and selectedBag.queryError
        or pending and L["查询中…"] or selectedBag and L["暂无在售"] or L["选择左侧物品"])
    distribution.empty:SetShown(#levels==0)
    distribution.total:SetText(total>0 and format(L["在售 %d"],total) or "")
    local quick=Settings().flashSell==true
    distribution.proceeds:SetShown(quick and #levels>0)
    for i,row in ipairs(bars) do
        local entry=levels[barOffset+i]; row.entry=entry; row:SetShown(entry~=nil)
        if entry then
            row.price:SetText(Money(entry.unitPrice)); row.qty:SetText(tostring(entry.quantity))
            row.sell:SetShown(quick); row.amount:SetShown(quick)
            row.proceeds:SetShown(quick); row.deposit:SetShown(quick)
            row.price:ClearAllPoints(); row.price:SetPoint("TOPLEFT",quick and 104 or 0,-8)
            row.bar:ClearAllPoints(); row.bar:SetPoint("TOPLEFT",quick and 218 or 112,-4)
            row.bar:SetWidth(max(2,(quick and 102 or 264)*entry.quantity/max(1,maximum)))
            row.qty:SetWidth(quick and 40 or 82)
            local quantity=selectedBag and selectedBag.quantity or 1
            if row.bag~=selectedBag then
                row.bag=selectedBag; row.amount:SetText(tostring(quantity))
            elseif row.bagQuantity~=quantity then
                RefreshSaleQuantity(row.amount,row.bagQuantity,quantity)
            end
            row.bagQuantity=quantity
            RefreshSaleRowAmounts(row)
            K.Enabled(row.sell,ns.open==true and selectedBag~=nil and not ns.Market.IsLocked(selectedBag.itemKey))
        end
    end
    RefreshSaleLevelSelection()
    distribution.page:SetText(#levels>0 and format(L["%d–%d / %d 档"],barOffset+1,min(barOffset+#bars,#levels),#levels) or "")
end

RefreshTrend=function()
    local entry=PriceDetailEntry()
    if not detail or not entry then return end
    detail:Refresh(entry,ItemName(entry),UI.days)
end

Search=function()
    local query=controls.search:GetText():match("^%s*(.-)%s*$")
    controls.search:ClearFocus()
    CloseMenus()
    if dialog and dialog.addEntry then dialog:Hide() end
    if BuyActive() then ns.Market.CancelBuy() end
    UI.tab="buy"; UI.view="search"; rows.offset=0; ns.Store.RecentQuery(query); UI.directResult=nil
    UI.searchQuantities={}; UI.catalogID=nil
    local id=tonumber(query) or tonumber(query:match("item:(%d+)"))
    if id and id>0 and id==floor(id) then
        local entry={itemKey={itemID=id,itemLevel=0,itemSuffix=0,battlePetSpeciesID=0}}
        entry.name=ItemName(entry)
        local info=C_AuctionHouse.GetItemKeyInfo(entry.itemKey)
        if info and info.isCommodity then UI.directResult=entry; UI.SelectItem(entry)
        else
            local name=C_Item.GetItemInfo(id)
            UI.detailOpen=false
            if name then Invoke("Browse",name,BrowseFilterOptions()) else Say(L["物品尚未缓存，请使用名称搜索"]); return end
        end
    else
        UI.detailOpen=false; Invoke("Browse",query,BrowseFilterOptions())
    end
    UI.Refresh(); UI.Layout()
end

-- Historical non-commodity keys may be synthetic; resolve live variants through browse first.
function UI.SearchAuctionItem(entry)
    if not ns.open or not entry or not entry.itemKey then return false end
    UI.Open("buy")
    local info=C_AuctionHouse.GetItemKeyInfo(entry.itemKey)
    if info and info.isCommodity then
        UI.QuickBuyItem(entry)
    else
        controls.search:SetText("item:"..entry.itemKey.itemID)
        Search()
    end
    return true
end

function UI.InsertSearchLink(link)
    local history=UI.tab=="sell" and UI.sellTab=="history" and controls and controls.salesHistoryPage
    if not frame or not frame:IsShown() or (UI.tab~="buy" and UI.tab~="assistant" and UI.tab~="deals" and not history)
        or dialog:IsShown() or not IsShiftKeyDown() or type(link)~="string" then return end
    local id=link:match("item:(%d+)")
    if not id then return end
    if history then return history:SetSearch(link) end
    local name=C_Item.GetItemInfo(link) or link:match("%[([^%]]+)%]")
    if not name then return end
    if UI.tab=="assistant" and ns.ProfessionAssistant then return ns.ProfessionAssistant.InsertSearchLink(name) end
    if UI.tab=="deals" then
        return ns.AuctionDealsPrices and ns.AuctionDealsPrices.InsertSearchLink(name)
    end
    controls.search:SetText(C_Item.GetItemInfo(tonumber(id)) or ("item:"..id)); controls.search:SetFocus(); controls.search:HighlightText()
end

local function InitDialog()
    dialog=K.Surface(frame,10,-12,W-20,426); dialog:SetFrameLevel(frame:GetFrameLevel()+40)
    dialog:EnableMouse(true)
    dialog.title=K.Text(dialog,"",16,-16,16,C.text,440)
    K.Button(dialog,"×",W-60,-10,26,function() dialog:Hide() end)
    dialog.name=K.Edit(dialog,16,-50,W-52)
    dialog.help=K.Text(dialog,"",16,-90,11,C.muted,W-52)
    dialog.editorBorder=K.Surface(dialog,16,-114,W-52,248)
    local viewport=CreateFrame("ScrollFrame",nil,dialog.editorBorder)
    viewport:SetPoint("TOPLEFT",8,-8); viewport:SetSize(W-68,232)
    dialog.viewport=viewport
    local editor=CreateFrame("EditBox",nil,viewport)
    editor:SetMultiLine(true); editor:SetAutoFocus(false); editor:SetMaxLetters(ns.Store.TRANSFER_INPUT_LIMIT)
    editor:SetFontObject("ChatFontNormal"); editor:SetWidth(W-84); editor:SetHeight(232)
    editor:SetTextInsets(4,4,4,4)
    viewport:SetScrollChild(editor); dialog.editor=editor
    local example=L["例如：物品ID  数量  单价上限(金)\n\n241322  20  450\n191393  10  2.5\n\n也可粘贴导出的 EA12 清单分享码"]
    dialog.example=K.Text(dialog.editorBorder,example,12,-14,12,C.muted,W-80)
    dialog.example:SetWordWrap(true); dialog.example:SetAlpha(0.45)
    dialog.editorBorder:EnableMouse(true)
    dialog.editorBorder:SetScript("OnMouseDown",function() editor:SetFocus() end)
    editor:SetScript("OnEditFocusGained",function() dialog.editorBorder:SetBackdropBorderColor(unpack(C.accent)) end)
    editor:SetScript("OnEditFocusLost",function() dialog.editorBorder:SetBackdropBorderColor(unpack(C.line)) end)
    editor:SetScript("OnEscapePressed",function(self) self:ClearFocus(); dialog:Hide() end)
    editor:SetScript("OnTextChanged",function(self)
        local text=self:GetText() or ""; local lines=1
        dialog.example:SetShown(dialog.mode=="import" and text=="")
        for line in text:gmatch("\n") do if line then lines=lines+1 end end
        self:SetHeight(max(232,lines*18+40))
    end)
    viewport:EnableMouseWheel(true); viewport:SetScript("OnMouseWheel",function(self,delta)
        self:SetVerticalScroll(max(0,min(editor:GetHeight()-232,(self:GetVerticalScroll() or 0)-delta*36)))
    end)
    editor:SetScript("OnCursorChanged",function(self,x,y,width,height)
        local scroll=viewport:GetVerticalScroll() or 0; local offset=-y
        if offset<scroll then viewport:SetVerticalScroll(max(0,offset))
        elseif offset+height>scroll+232 then viewport:SetVerticalScroll(offset+height-232) end
    end)
    dialog.message=K.Text(dialog,"",16,-367,11,C.gold,W-180)
    local function submit()
        if dialog.mode=="import" then
            local list,errorText=ns.Store.ImportList(editor:GetText())
            if not list then dialog.message:SetText(errorText or L["导入失败"]); return end
            SelectList(list)
        elseif dialog.mode=="new" then
            local list=ns.Store.CreateList(dialog.name:GetText())
            if not list then dialog.message:SetText(L["请输入清单名称"]); return end
            if dialog.addEntry then
                if not AddItem(dialog.addEntry,1,list) then
                    ns.Store.DeleteList(list.id)
                    if selectedList==list then selectedList=nil end
                    dialog.message:SetText(L["无法添加物品"])
                    return
                end
                dialog:Hide()
                return
            end
            SelectList(list)
        elseif dialog.mode=="rename" and selectedList then
            if not ns.Store.RenameList(selectedList.id,dialog.name:GetText()) then dialog.message:SetText(L["请输入清单名称"]); return end
        end
        dialog:Hide(); UI.Refresh()
    end
    dialog.ok=K.Button(dialog,L["确定"],W-160,-384,124,submit,true)
    dialog.name:SetScript("OnEnterPressed",submit)
    dialog.name:SetScript("OnEscapePressed",function() dialog:Hide() end)
    dialog:SetScript("OnHide",function(self) self.addEntry=nil; self.name:ClearFocus() end)
    dialog:Hide()
end

ShowDialog=function(mode,entry)
    if mode=="export" and not selectedList then Say(L["先创建清单"]); return end
    controls.addItemDialog:Hide()
    CloseMenus(); dialog.mode,dialog.addEntry=mode,entry
    dialog.message:SetText(""); dialog.viewport:SetVerticalScroll(0)
    local textMode=mode=="import" or mode=="export"
    dialog.name:SetShown(not textMode); dialog.editorBorder:SetShown(textMode); dialog.viewport:SetShown(textMode)
    dialog.example:SetShown(mode=="import")
    dialog.help:SetText(mode=="import" and L["粘贴分享码，或每行：物品ID 数量 [最高单价金]"]
        or mode=="export" and L["Ctrl+A 全选 · Ctrl+C 复制"] or L["清单名称"])
    dialog.title:SetText(({new=entry and L["新建清单并加入"] or L["新建清单"],rename=L["重命名"],
        import=L["导入清单"],export=L["导出清单"]})[mode])
    dialog.ok.label:SetText(mode=="import" and L["导入为新清单"] or mode=="export" and L["完成"]
        or entry and L["创建并加入"] or L["保存"])
    dialog.name:SetText(mode=="rename" and selectedList and selectedList.name or "")
    if mode=="export" then
        local text,errorText=ns.Store.ExportList(selectedList.id)
        dialog.editor:SetText(text or "")
        dialog.message:SetText(errorText or (selectedList.recipe and L["仅导出已勾选的补货材料。"] or ""))
    else dialog.editor:SetText("") end
    dialog:Show()
    if textMode then dialog.editor:SetFocus(); dialog.editor:HighlightText() else dialog.name:SetFocus() end
end

local function InitClearDialog()
    clearDialog=K.Surface(frame,10,-12,W-20,426); clearDialog:SetFrameLevel(frame:GetFrameLevel()+45)
    clearDialog:EnableMouse(true)
    K.Text(clearDialog,L["确认清包"],16,-16,16,C.gold)
    K.Text(clearDialog,L["按当前最低价逐笔上架；锁定物品不会出售。"],16,-48,12,C.text)
    K.Text(clearDialog,L["上架会收取保管费；停止只取消后续物品，已上架物品不会撤回。"],16,-72,11,C.muted)
    K.Text(clearDialog,L["物品"],62,-100,10,C.muted,300)
    K.Text(clearDialog,L["数量"],W-340,-100,10,C.muted,110)
    K.Text(clearDialog,L["单价"],W-218,-100,10,C.muted,140)
    clearDialog.rows=K.Rows(clearDialog,16,-118,W-52,5)
    for index,row in ipairs(clearDialog.rows.rows) do
        K.Hint(row.action,L["移除"],L["移除"])
    end
    clearDialog.summary=K.Text(clearDialog,"",16,-348,12,C.gold,W-52)
    clearDialog.message=K.Text(clearDialog,"",16,-372,10,C.muted,W-210)
    local function cancel() Invoke("CancelClearBags"); clearDialog:Hide(); UI.Refresh() end
    K.Button(clearDialog,"×",W-60,-10,26,cancel)
    K.Button(clearDialog,L["取消"],W-250,-384,76,cancel)
    clearDialog.ok=K.Button(clearDialog,L["确认上架"],W-160,-384,124,function()
        for index,row in ipairs(clearDialog.rows.rows) do
            if row.qty:HasFocus() then row.qty:ClearFocus() end
        end
        if Invoke("ConfirmClearBags") then clearDialog:Hide() end
        UI.Refresh()
    end,true)
    clearDialog:Hide()
end

RefreshClearDialog=function()
    if not clearDialog or not clearDialog:IsShown() then return end
    local state=ns.Market.clear or {}; local data={}
    for index,entry in ipairs(state.entries or {}) do
        local item=entry.bagRow or entry
        data[#data+1]={item=item,clearEntry=entry,label=ItemName(item),
            editQuantity=entry.quantity,maxQuantity=item.quantity or entry.quantity,
            quantityColumn=true,editable=state.state=="ready",action="×",
            value=format(L["%s / 件"],Money(entry.unitPrice))}
    end
    clearDialog.rows.empty:SetText(state.state=="quoting" and L["正在逐项查询最低价…"] or L["没有可上架物品"])
    clearDialog.rows:Set(data,function() end,function(row)
        Invoke("RemoveClearBagsEntry",row.clearEntry); UI.Refresh()
    end,function(row,quantity)
        Invoke("SetClearBagsQuantity",row.clearEntry,quantity); UI.Refresh()
    end)
    clearDialog.summary:SetText(format(L["%d 笔 · 预计 %s · 跳过 %d 项"],#data,Money(state.total),state.skipped or 0))
    clearDialog.message:SetText(state.message or L["不含保管费与成交手续费"])
    K.Enabled(clearDialog.ok,state.state=="ready" and #data>0)
end

local function ScanElapsed(seconds)
    seconds=max(0,tonumber(seconds) or 0)
    return format("%02d:%02d",floor(seconds/60),floor(seconds%60))
end

local function ScanRatio(scan)
    local total=tonumber(scan and scan.total) or 0
    local done=tonumber(scan and scan.index) or 0
    local loaded=max(0,done-(tonumber(scan and scan.pendingCount) or 0))
    return total>0 and min(1,loaded/total) or 0,total,done
end

local function MerchantScanContext()
    return UI.tab=="merchant" and (not ns.NativeTabs or ns.NativeTabs.IsActive())
end

local function GearScanContext()
    return UI.tab=="gear" and (not ns.NativeTabs or ns.NativeTabs.IsActive())
end

function UI.RefreshScanFooter()
    local page=ns.MerchantFavorView and ns.MerchantFavorView.page
    local merchant=MerchantScanContext() and page and page.calculate
    if scanFooter then
        local auction=_G.AuctionHouseFrame
        scanFooter:SetShown(not merchant and not GearScanContext() and ns.open==true and auction and auction:IsShown()
            and not (UI.IsShown() and UI.tab=="sell" and UI.sellTab~="post"))
    end
    if GearScanContext() then return end
    local action=merchant and page.calculate or scanFooter and scanFooter.button
    local status=merchant and page.calculationStatus or scanFooter and scanFooter.status
    if not action or not status then return end
    local scan=ns.Market.Snapshot().scan or {}
    local total=tonumber(scan.total) or 0
    local done=tonumber(scan.index) or 0
    local active=scan.active==true
    local quoting=ns.Market.listRefresh and ns.Market.listRefresh.state=="quoting"
    local related=ns.Market.relatedScan or {}
    if related.active or MerchantScanContext() then
        local mode=related.active and related.mode or (ns.MerchantFavorView and ns.MerchantFavorView.page
            and ns.MerchantFavorView.page.mode) or "favor"
        action.label:SetText(related.active and L["停止计算"] or L["自动计算"])
        K.Enabled(action,related.active or (ns.open==true and not quoting and not active))
        local completed=(ns.Market.relatedScanTimes or {})[mode]
        local last=completed and format(L["上次计算 %s"],date("%H:%M:%S",completed)) or L["尚未计算"]
        if related.active then
            status:SetText(L["正在更新价格…"])
        elseif related.mode==mode and (related.state=="failed" or related.state=="partial") then
            status:SetText(L["计算未完成"].." · "..last)
        elseif related.mode==mode and related.state=="cancelled" then
            status:SetText(L["计算已停止"].." · "..last)
        else status:SetText(last) end
        return
    end
    local cooldown=ns.Market.GetFullScanCooldown()
    local label=L["全量扫描"]
    if active then label=L["停止扫描"]
    elseif cooldown>0 then label=format(L["冷却 %s"],ScanElapsed(cooldown)) end
    scanFooter.button.label:SetText(label)
    K.Enabled(scanFooter.button,active or (ns.open==true and not quoting and cooldown==0))
    if scanFooter.summary then
        K.Enabled(scanFooter.summary,ns.open==true and not active and not quoting)
    end
    local text
    if active then
        text=scan.summary and L["正在分页收集拍卖摘要…"]
            or scan.state=="loading" and format(L["已处理 %d / %d 条 · 等待资料 %d 项 · 跳过 %d 条"],
            done,total,scan.pendingCount or 0,scan.skipped or 0)
            or total>0 and format(L["已处理 %d / %d 条 · 跳过 %d 条"],done,total,scan.skipped or 0)
            or scan.state=="queued" and L["正在等待发送全量扫描请求…"]
            or L["正在等待拍卖行返回数据…"]
    elseif scan.state=="complete" then
        text=scan.summary and format(L["已更新 %d 项摘要"],total)
            or format(L["已扫描 %d 条 · 跳过 %d 条"],total,scan.skipped or 0)
    elseif scan.state=="failed" then text=scan.failureReason or L["全量扫描未完成"]
    elseif scan.state=="cancelled" then text=L["扫描已停止"]
    else text="" end
    scanFooter.status:SetText(text)
end

function UI.ToggleMarketScan(summary)
    local scan=ns.Market.Snapshot().scan or {}
    local related=ns.Market.relatedScan or {}
    if related.active or (MerchantScanContext() and not scan.active) then
        local mode=ns.MerchantFavorView and ns.MerchantFavorView.page and ns.MerchantFavorView.page.mode or "favor"
        local ok,errorText
        if related.active then ok,errorText=ns.Market.CancelRelatedScan()
        elseif ns.Market.ScanRelated then ok,errorText=ns.Market.ScanRelated(mode)
        else ok,errorText=false,L["操作未完成"] end
        if not ok then UI.actionError=errorText or L["操作未完成"] end
        UI.RefreshScanFooter(); UI.Refresh()
        return ok,errorText
    end
    local wasActive=scan.active==true
    if not wasActive and ns.Market.listRefresh and ns.Market.listRefresh.state=="quoting" then
        UI.RefreshScanFooter()
        return false
    end
    local ok,errorText
    if wasActive then ok,errorText=ns.Market.CancelScan()
    elseif summary==true then ok,errorText=ns.Market.ScanSummary()
    else ok,errorText=ns.Market.Scan() end
    if ok and not wasActive and controls and controls.scanDialog then
        controls.scanDialog.requested=true
        controls.scanDialog._refresh=0
    elseif not ok then UI.actionError=errorText or L["操作未完成"] end
    UI.RefreshScanFooter()
    UI.RefreshScanDialog()
    UI.Refresh()
    return ok,errorText
end

function UI.AttachScanFooter()
    local auction=_G.AuctionHouseFrame
    if not auction then return false end
    if not scanFooter then
        scanFooter=CreateFrame("Frame","EasyAuctionScanFooter",auction)
        scanFooter:SetSize(360,22); scanFooter:SetFrameLevel(auction:GetFrameLevel()+10)
        scanFooter.button=K.Button(scanFooter,L["全量扫描"],0,0,108,UI.ToggleMarketScan,true)
        scanFooter.button:ClearAllPoints(); scanFooter.button:SetPoint("LEFT",scanFooter,"LEFT",0,0)
        scanFooter.button:SetSize(108,22)
        scanFooter.summary=K.Button(scanFooter,L["摘要扫描"],112,0,92,function()
            UI.ToggleMarketScan(true)
        end,false,22)
        K.Hint(scanFooter.summary,L["摘要扫描"],L["分页浏览只更新最低价与在售总量。"])
        -- Keep the previous footer footprint beside the native auction controls.
        scanFooter.status=K.Text(scanFooter,"",212,-5,11,C.muted,144)
        scanFooter:SetScript("OnUpdate",function(self,elapsed)
            self._refresh=(self._refresh or 0)+elapsed
            if self._refresh>=0.25 then self._refresh=0; UI.RefreshScanFooter() end
        end)
    end
    if scanFooter:GetParent()~=auction then scanFooter:SetParent(auction) end
    scanFooter:ClearAllPoints()
    local money=auction.MoneyFrameBorder
    if money then scanFooter:SetPoint("LEFT",money,"RIGHT",10,0)
    else scanFooter:SetPoint("BOTTOMLEFT",auction,"BOTTOMLEFT",171,6) end
    scanFooter:SetShown(ns.open==true and auction:IsShown())
    UI.RefreshScanFooter()
    return true
end

UI.RefreshScanDialog=function()
    local scanDialog=controls and controls.scanDialog
    if not scanDialog then return end
    local scan=ns.Market.Snapshot().scan or {}
    local terminal=scan.state=="complete" or scan.state=="failed" or scan.state=="cancelled"
    if scan.state=="complete" and not scan.active and scanDialog.completedScan~=scan then
        scanDialog.completedScan=scan; scanDialog.requested=true
    end
    local canReload=scanDialog.requested and scan.state=="complete" and not scan.active
    scanDialog.reload:SetShown(canReload)
    K.Enabled(scanDialog.reload,canReload)
    K.SetButtonState(scanDialog.action,scan.active==true,false)
    if not scanDialog.requested or (not scan.active and not terminal) then
        scanDialog:Hide(); return
    end
    local parent=OpenAuction() or frame
    if scanDialog:GetParent()~=parent then
        scanDialog:SetParent(parent); scanDialog:ClearAllPoints()
        local auction=parent==_G.AuctionHouseFrame
        scanDialog:SetPoint("TOPLEFT",parent,"TOPLEFT",auction and 6 or 0,auction and -26 or 0)
        scanDialog:SetPoint("BOTTOMRIGHT",parent,"BOTTOMRIGHT",auction and -6 or 0,auction and 6 or 0)
        scanDialog:SetFrameLevel(parent:GetFrameLevel()+30)
    end
    scanDialog.action:ClearAllPoints(); scanDialog.reload:ClearAllPoints()
    scanDialog.action:SetPoint("CENTER",scanDialog,"CENTER",canReload and -72 or 0,-68)
    scanDialog.reload:SetPoint("CENTER",scanDialog,"CENTER",72,-68)
    scanDialog.detail:SetShown(scan.active==true)
    scanDialog.hint:SetShown(not scan.active)
    scanDialog:Show()
    local ratio,total,done=ScanRatio(scan)
    scanDialog.fill:SetWidth(max(1,scanDialog.progressWidth*ratio))
    if scan.active then
        scanDialog.title:SetText(scan.summary and L["摘要扫描进行中"] or L["全量扫描进行中"])
        local phase=scan.summary and L["正在分页收集拍卖摘要…"]
            or scan.state=="processing" and L["正在读取拍卖数据并合并价格…"]
            or scan.state=="loading" and L["正在等待物品资料加载…"]
            or scan.state=="queued" and L["正在等待发送全量扫描请求…"]
            or L["正在等待拍卖行返回数据…"]
        scanDialog.phase:SetText(phase)
        local scanDetail=scan.summary and format(L["已收到 %d 项摘要 · 已用时 %s"],done,ScanElapsed(scan.elapsed))
            or scan.state=="loading"
            and format(L["已处理 %d / %d 条 · 等待资料 %d 项 · 跳过 %d 条"],done,total,scan.pendingCount or 0,scan.skipped or 0)
            or total>0 and format(L["已处理 %d / %d 条 · 跳过 %d 条"],done,total,scan.skipped or 0)
            or format(L["已用时 %s"],ScanElapsed(scan.elapsed))
        scanDialog.detail:SetText(scanDetail)
        scanDialog.elapsed:SetText(format(L["已用时 %s"],ScanElapsed(scan.elapsed)))
        scanDialog.hint:SetText(scan.state=="loading" and L["正在补齐物品资料，资料返回后会继续合并价格。"]
            or L["扫描期间请保持拍卖行打开；数据完成后才会写入价格库。"])
        scanDialog.action.label:SetText(L["停止扫描"])
        scanDialog.fill:SetColorTexture(unpack(scanDialog.scanGold))
    elseif scan.state=="complete" then
        scanDialog.title:SetText(scan.summary and L["摘要扫描完成"] or L["全量扫描完成"])
        scanDialog.phase:SetText(scan.summary and format(L["已更新 %d 项摘要"],total)
            or L["价格数据已合并并写入当前价格库"])
        scanDialog.detail:SetText(format(L["已处理 %d 条 · 跳过 %d 条"],total,scan.skipped or 0))
        scanDialog.elapsed:SetText(format(L["总用时 %s"],ScanElapsed(scan.elapsed)))
        scanDialog.hint:SetText(L["请重载界面，将行情数据保存到本地。"])
        scanDialog.action.label:SetText(L["关闭"])
        scanDialog.fill:SetWidth(scanDialog.progressWidth); scanDialog.fill:SetColorTexture(unpack(scanDialog.scanGold))
    elseif scan.state=="failed" then
        scanDialog.title:SetText(scan.summary and L["摘要扫描未完成"] or L["全量扫描未完成"])
        scanDialog.phase:SetText(scan.failureReason or L["拍卖行未在限定时间内完成返回"])
        scanDialog.detail:SetText(format(L["已处理 %d / %d 条"],done,total))
        scanDialog.elapsed:SetText(format(L["已用时 %s"],ScanElapsed(scan.elapsed)))
        scanDialog.hint:SetText(L["本次未完成的数据不会写入价格库；已处理数据也不会部分写入，请稍后重试。"])
        scanDialog.action.label:SetText(L["关闭"])
        scanDialog.fill:SetColorTexture(0.85,0.35,0.30,1)
    else
        scanDialog.title:SetText(L["扫描已停止"])
        scanDialog.phase:SetText(L["已停止后续读取"])
        scanDialog.detail:SetText(format(L["已处理 %d / %d 条"],done,total))
        scanDialog.elapsed:SetText(format(L["已用时 %s"],ScanElapsed(scan.elapsed)))
        scanDialog.hint:SetText(L["未完成的数据不会写入价格库。"])
        scanDialog.action.label:SetText(L["关闭"])
        scanDialog.fill:SetColorTexture(unpack(C.muted))
    end
end

UI.InitScanDialog=function()
    -- Match the equipment helper's scan shield while leaving the AH title and
    -- native close button accessible. Only explicit actions cancel or reload.
    local parent=OpenAuction() or frame
    local auction=parent==_G.AuctionHouseFrame
    local scanDialog=CreateFrame("Frame",nil,parent); controls.scanDialog=scanDialog
    scanDialog:SetPoint("TOPLEFT",parent,"TOPLEFT",auction and 6 or 0,auction and -26 or 0)
    scanDialog:SetPoint("BOTTOMRIGHT",parent,"BOTTOMRIGHT",auction and -6 or 0,auction and 6 or 0)
    scanDialog:SetFrameStrata("DIALOG"); scanDialog:SetFrameLevel(parent:GetFrameLevel()+30)
    scanDialog:EnableMouse(true); scanDialog:EnableMouseWheel(true)
    scanDialog:SetScript("OnMouseWheel",function() end)
    local dim=scanDialog:CreateTexture(nil,"BACKGROUND")
    dim:SetAllPoints(); dim:SetColorTexture(0.02,0.02,0.03,0.86)
    scanDialog.dim=dim; scanDialog.requested=false
    scanDialog.scanGold={0.95,0.78,0.36,1}
    local function centered(text,size,color,y,width)
        local label=K.Text(scanDialog,text,0,0,size,color,width or 560)
        label:ClearAllPoints(); label:SetPoint("CENTER",scanDialog,"CENTER",0,y)
        label:SetJustifyH("CENTER")
        return label
    end
    scanDialog.title=centered(L["全量扫描"],18,scanDialog.scanGold,44)
    scanDialog.phase=centered("",12,C.text,16)
    scanDialog.progress=CreateFrame("Frame",nil,scanDialog,"BackdropTemplate")
    scanDialog.progress:SetSize(360,10); scanDialog.progress:SetPoint("CENTER",scanDialog,"CENTER",0,-10)
    scanDialog.progress:SetBackdrop({bgFile="Interface\\Buttons\\WHITE8X8",edgeFile="Interface\\Buttons\\WHITE8X8",edgeSize=1})
    scanDialog.progress:SetBackdropColor(0.13,0.13,0.15,1)
    scanDialog.progress:SetBackdropBorderColor(0.23,0.23,0.26,1)
    scanDialog.progressWidth=358
    scanDialog.fill=scanDialog.progress:CreateTexture(nil,"ARTWORK")
    scanDialog.fill:SetPoint("TOPLEFT",1,-1); scanDialog.fill:SetPoint("BOTTOMLEFT",1,1)
    scanDialog.fill:SetHeight(8); scanDialog.fill:SetWidth(1)
    scanDialog.detail=centered("",11,C.muted,-34)
    scanDialog.elapsed=centered("",11,C.gold,-34); scanDialog.elapsed:Hide()
    scanDialog.hint=centered("",11,C.muted,-34)
    scanDialog.hint:SetWordWrap(true); scanDialog.hint:SetHeight(30)
    scanDialog.action=K.Button(scanDialog,L["停止扫描"],0,0,120,function()
        local scan=ns.Market.Snapshot().scan or {}
        if scan.active then Invoke("CancelScan") else scanDialog.requested=false; scanDialog:Hide() end
        UI.Refresh()
    end,true,24)
    scanDialog.action:ClearAllPoints(); scanDialog.action:SetPoint("CENTER",scanDialog,"CENTER",0,-68)
    scanDialog.reload=K.Button(scanDialog,L["重载并保存"],0,0,120,function()
        local scan=ns.Market.Snapshot().scan or {}
        if scanDialog.requested and scan.state=="complete" and not scan.active then ReloadUI() end
    end,true,24)
    scanDialog.reload:ClearAllPoints(); scanDialog.reload:SetPoint("CENTER",scanDialog,"CENTER",72,-68)
    scanDialog.reload:Hide(); K.Enabled(scanDialog.reload,false)
    scanDialog:SetScript("OnUpdate",function(self,elapsed)
        if not self:IsShown() then return end
        self._refresh=(self._refresh or 0)+elapsed
        if self._refresh>=0.25 then self._refresh=0; UI.RefreshScanDialog() end
    end)
    scanDialog:Hide()
end

function UI.SelectTab(tab)
    if tab=="price" then
        if ns.AuctionDeals and ns.AuctionDeals.IsEnabled() then
            tab="deals"
            if ns.AuctionDealsView then ns.AuctionDealsView.SelectTab("prices") end
        else
            tab="assistant"
            if ns.ProfessionAssistant then ns.ProfessionAssistant.SelectTab("prices") end
        end
    end
    if tab=="gear" and not ns.GearAssistant then return end
    if tab=="deals" then
        if not ns.AuctionDeals or not ns.AuctionDeals.IsEnabled() then return end
    elseif tab~="buy" and tab~="sell" and tab~="assistant" and tab~="merchant" and tab~="gear" and tab~="settings" and tab~="about" then
        return
    end
    if UI.nativeMode==false then
        if HasOfflineTab(tab) then offlineTab=tab
        elseif tab~="settings" and tab~="about" then return end
    end
    if UI.tab=="assistant" and tab~="assistant" then
        assistantPriceEntry,priceDetailContext,assistantPriceTab=nil,nil,nil
        if ns.ProfessionPosting then ns.ProfessionPosting.Cancel() end
    end
    if UI.tab=="gear" and tab~="gear" and ns.GearAssistantPurchase then ns.GearAssistantPurchase.Hide() end
    if UI.tab~=tab then
        ns.Market.CancelBuy(); ns.Market.CancelClearBags()
        if UI.tab=="buy" then
            clearWidgetData(rows)
            clearWidgetData(shortRows)
            clearWidgetData(restockTable)
        elseif UI.tab=="sell" then clearSaleRows() end
        if detail then detail:Clear() end
    elseif tab=="buy" and UI.view~="list" and BuyActive() then ns.Market.CancelBuy() end
    if tab=="sell" then
        if UI.nativeMode==false then UI.sellTab="history"
        elseif UI.tab~=tab then UI.sellTab="post" end
    end
    UI.tab=tab; UI.view=tab=="buy" and "list" or "search"; UI.detailOpen=false; UI.catalogID=nil
    selectedBag=nil; selectedSaleLevel=nil; barOffset=0; groupOffset=0
    if rows then rows.offset=0 end
    if picker then picker:Hide() end
    if recentPicker then recentPicker:Hide() end
    if dialog then dialog:Hide() end
    if controls and controls.deleteDialog then controls.deleteDialog:Hide() end
    if clearDialog then clearDialog:Hide() end
    RefreshOfflineNavigation()
    UI.Refresh(); UI.Layout()
    if tab=="assistant" and not controls.assistantPage and ns.ProfessionAssistant then
        local function createAssistant()
            assistantPending=false
            if not frame or not frame:IsShown() or UI.tab~="assistant" or controls.assistantPage then return end
            controls.assistantPage=ns.ProfessionAssistant.Create(frame)
            controls.assistantPage:SetShown(true)
            UI.Refresh(); UI.Layout()
        end
        if assistantPending then
            createAssistant()
        elseif C_Timer and C_Timer.After then
            assistantPending=true; C_Timer.After(0,createAssistant)
        else
            createAssistant()
        end
    end
    if tab=="gear" and not controls.gearPage and ns.GearAssistant then
        controls.gearPage=ns.GearAssistant.Create(frame)
        UI.Refresh(); UI.Layout()
    end
    if tab=="merchant" and not controls.merchantPage and ns.MerchantFavorView then
        controls.merchantPage=ns.MerchantFavorView.Create(frame)
        UI.Refresh(); UI.Layout()
    end
    if tab=="deals" and not controls.dealsPage and ns.AuctionDealsView then
        controls.dealsPage=ns.AuctionDealsView.Create(frame)
        UI.Refresh(); UI.Layout()
    end
    if tab=="buy" then RefreshListPrices() end
end

function UI.SelectSellTab(tab)
    if UI.tab~="sell" or not controls or tab==UI.sellTab then return end
    if UI.nativeMode==false and tab~="history" then return end
    if tab~="post" and tab~="cancel" and tab~="history" then return end
    if tab=="history" and not ns.AuctionSalesHistory then return end
    if tab=="cancel" and not controls.cancelPage then
        controls.cancelPage=ns.AuctionCancelView.Create(frame)
    end
    if UI.sellTab=="post" then clearSaleRows() end
    UI.sellTab=tab
    UI.detailOpen=false
    UI.Refresh(); UI.Layout()
end

function UI.Refresh()
    if not frame or not frame:IsShown() or not ns.ready then return end
    if not selectedList then selectedList=ns.Store.GetLists()[1] end
    local buying=UI.tab=="buy"; local sellPage=UI.tab=="sell"
    local selling=sellPage and UI.sellTab=="post"
    local cancelling=sellPage and UI.sellTab=="cancel"
    local history=sellPage and UI.sellTab=="history"
    local settings=UI.tab=="settings"
    local dealsPage=UI.tab=="deals"
    local infoPage=settings or UI.tab=="about" or UI.tab=="assistant" or UI.tab=="merchant" or UI.tab=="gear"
        or dealsPage or cancelling or history
    local restocking=buying and UI.view=="list"
    local quick=selling and Settings().flashSell==true
    local flashBuy=Settings().flashBuy==true
    controls.flashBuy:SetShown(buying)
    controls.flashBuy.label:SetText(flashBuy and L["闪购：开"] or L["闪购：关"])
    K.SetButtonState(controls.flashBuy,flashBuy,false)
    K.ToggleIndicator(controls.flashBuy,flashBuy)
    controls.listTools:SetShown(restocking)
    controls.search:SetShown(buying); controls.searchButton:SetShown(buying)
    controls.sellTabs:SetShown(sellPage)
    if sellPage then
        local atAuction=UI.nativeMode~=false
        controls.sellTabs.post:SetShown(atAuction)
        controls.sellTabs.cancel:SetShown(atAuction)
        controls.sellTabs.history:ClearAllPoints()
        controls.sellTabs.history:SetPoint("TOPLEFT",atAuction and 224 or 0,0)
        K.SetButtonState(controls.sellTabs.post,selling,false)
        K.SetButtonState(controls.sellTabs.cancel,cancelling,false)
        K.SetButtonState(controls.sellTabs.history,history,false)
    end
    if controls.cancelPage then
        controls.cancelPage:SetShown(cancelling)
        if cancelling then controls.cancelPage:Refresh() end
    end
    if history and not controls.salesHistoryPage and ns.AuctionSalesHistory then
        controls.salesHistoryPage=ns.AuctionSalesHistory.Create(frame)
    end
    if controls.salesHistoryPage then
        controls.salesHistoryPage:SetShown(history)
        if history then controls.salesHistoryPage:Refresh() end
    end
    if selling then Bags() end
    controls.saleSelection:SetShown(selling)
    controls.saleIcon:SetShown(selling and selectedBag~=nil)
    if selling then
        controls.saleName:SetText(selectedBag and ItemName(selectedBag) or L["从下方选择待售物品"])
        if selectedBag then controls.saleIcon:SetEntry(selectedBag,selectedBag.quantity) end
    end
    controls.sellTitle:SetShown(selling)
    controls.bagFooter:SetShown(selling)
    controls.sellDividers:SetShown(selling and not K.IsBlizzardTheme())
    controls.listPicker.label:SetText(selectedList and selectedList.name.."  v" or L["选择清单  v"])
    K.Enabled(controls.export,selectedList~=nil); K.Enabled(controls.rename,selectedList~=nil)
    K.Enabled(controls.deleteList,selectedList~=nil)
    shortRows:SetShown(buying and UI.view=="search")
    restockTable:SetShown(restocking); restockFooter:SetShown(restocking)
    UI.RefreshCatalogTabs(buying)
    settingsPage:SetShown(settings)
    controls.aboutPage:SetShown(UI.tab=="about")
    if controls.gearPage then
        controls.gearPage:SetShown(UI.tab=="gear")
        if UI.tab=="gear" then
            ns.GearAssistant.Refresh()
            if ns.GearAssistantPurchase then ns.GearAssistantPurchase.Refresh() end
        end
    end
    if controls.merchantPage then
        controls.merchantPage:SetShown(UI.tab=="merchant")
        if UI.tab=="merchant" then ns.MerchantFavorView.Refresh() end
    end
    if controls.dealsPage then
        controls.dealsPage:SetShown(dealsPage)
        if dealsPage then ns.AuctionDealsView.Refresh() end
    end
    if controls.assistantPage then
        controls.assistantPage:SetShown(UI.tab=="assistant")
        if UI.tab=="assistant" then ns.ProfessionAssistant.Refresh() end
    end
    bagScroll:SetShown(selling); distribution:SetShown(selling)
    trade:SetShown(buying or selling)
    controls.sellActionBackground:SetShown(selling)
    trade:ClearAllPoints(); trade:SetPoint("TOPLEFT",12,buying and -414 or -358)
    controls.quantity:SetShown(selling and not quick); controls.quantity.caption:SetShown(selling and not quick)
    controls.sellPrice:SetShown(selling and not quick); controls.sellPrice.caption:SetShown(selling and not quick)
    controls.saleSummary:SetShown(selling)
    controls.sellActions:SetShown(selling)
    controls.post:SetShown(not quick)
    controls.quantityDivider:SetShown(not quick)
    controls.durationDivider:ClearAllPoints(); controls.durationDivider:SetPoint("TOPLEFT",quick and 384 or 258,-5)
    controls.duration:ClearAllPoints(); controls.duration:SetPoint("TOPLEFT",quick and 402 or 276,-5)
    for value,button in ipairs(controls.duration.buttons) do
        K.SetButtonState(button,value==controls.durationValue,false)
    end
    local locked=selectedBag~=nil and ns.Market.IsLocked(selectedBag.itemKey)
    controls.lock.label:SetText(locked and L["解锁物品"] or L["锁定物品"])
    controls.lock:SetEnabled(selectedBag~=nil)
    K.SetButtonState(controls.lock,locked,selectedBag==nil)
    controls.flashSell:SetShown(selling)
    controls.flashSell.label:SetText(quick and L["闪卖：开"] or L["闪卖：关"])
    K.SetButtonState(controls.flashSell,quick,false)
    controls.clearBags:SetShown(quick)
    local clearState=ns.Market.clear and ns.Market.clear.state
    local pendingPost=ns.Market.post
    local waitingForLowPrice=pendingPost and pendingPost.state=="warning" and pendingPost.lowPrice
    controls.clearContinue:SetShown(quick and clearState=="needs-click" and not waitingForLowPrice)
    controls.clearStop:SetShown(quick and (clearState=="running" or clearState=="quoting" or clearState=="needs-click"))
    K.Enabled(controls.clearBags,ns.open==true and clearState~="running" and clearState~="quoting" and clearState~="needs-click")
    controls.viewList:SetShown(buying and UI.view=="search")
    controls.filter:SetShown(buying and UI.view=="search")
    if controls.filterPanel and controls.filterPanel:IsShown() and not (buying and UI.view=="search") then
        controls.filterPanel:Hide()
    end
    controls.viewList.label:SetText(UI.catalogID and L["返回目录"] or L["返回清单"])
    controls.recent:SetShown(buying)
    controls.recent:ClearAllPoints(); controls.recent:SetPoint("TOPRIGHT",frame,"TOPRIGHT",-12,-18)
    controls.refreshList:SetShown(restocking)
    local refresh=ns.Market.listRefresh or {}
    controls.refreshList.label:SetText(refresh.state=="quoting" and L["查询中…"] or L["刷新报价"])
    K.Enabled(controls.refreshList,ns.open==true and refresh.state~="quoting")
    controls.detail:SetShown(selected~=nil and not infoPage)
    controls.detail:ClearAllPoints(); controls.detail:SetPoint("TOPRIGHT",frame,"TOPRIGHT",-12,buying and -52 or -45)
    controls.detail.label:SetText(UI.detailOpen and L["收起详情"] or L["价格详情"])
    if selling then Bars() elseif not infoPage and UI.view~="catalog" then BuildRows() end
    controls.autoDetails:SetChecked(Settings().autoDetails~=false)
    controls.itemTooltip:SetChecked(Settings().itemTooltip==true)
    if controls.theme and ns.Style then
        if controls.theme.SetValue then controls.theme:SetValue(ns.Style:Palette().key)
        else controls.theme.label:SetText(ns.Style:Palette().name) end
    end
    controls.historyDays.label:SetText(({[1]=L["24 小时"],[7]=L["7 天"],[30]=L["30 天"]})[Settings().historyDays] or L["24 小时"])
    local posting=ns.ProfessionSettings
    controls.defaultDuration.label:SetText(posting.PostDurationOptions[posting.Get("postDuration")].label)
    controls.undercut:SetChecked(Settings().undercut==true)
    for fieldName,field in pairs(controls.undercutAmount.fields) do
        field:SetAlpha(Settings().undercut and 1 or 0.45); field:SetEnabled(Settings().undercut)
    end
    local snapshot=ns.Market.Snapshot(); local buy=snapshot.buy or {}; local post=snapshot.post or {}
    K.Enabled(controls.post,ns.open==true and selectedBag~=nil and not ns.Market.IsLocked(selectedBag.itemKey))
    local confirmPost=post.state=="warning" and not post.clear and not post.lowPrice
    local ownsPurchase=OwnsPurchase(buy)
    local confirmReady=buy.state=="ready" and ownsPurchase
    local confirmNext=buy.state=="needs-click" and ownsPurchase
    K.Enabled(controls.confirm,ns.open==true and (confirmReady or confirmNext or confirmPost))
    controls.confirm.label:SetText(confirmReady and format(L["确认 %s"],Money(buy.total)) or L["继续"])
    controls.confirm:SetShown(not dealsPage and (confirmReady or confirmNext or confirmPost))
    controls.confirm:ClearAllPoints()
    if restocking then controls.confirm:SetPoint("TOPLEFT",522,12)
    elseif buying then controls.confirm:SetPoint("TOPRIGHT",trade,"TOPRIGHT",0,-4)
    else controls.confirm:SetPoint("TOPRIGHT",trade,"TOPRIGHT",0,-61) end
    controls.restockSummary:SetWidth(restocking and controls.confirm:IsShown() and W-286 or W-152)
    controls.stop:SetShown(not dealsPage and not restocking and buy.state~=nil and buy.state~="cancelled"
        and buy.state~="complete" and buy.state~="failed")
    controls.stop:ClearAllPoints()
    if buying and not restocking then controls.stop:SetPoint("RIGHT",controls.confirm,"LEFT",-8,0)
    elseif selling then controls.stop:SetPoint("TOPLEFT",quick and 252 or 542,-64)
    else controls.stop:SetPoint("TOPLEFT",restocking and 478 or 352,restocking and -18 or -58) end
    restockTable.prev:SetShown(not controls.stop:IsShown())
    restockTable.next:SetShown(not controls.stop:IsShown())
    restockTable.page:SetShown(not controls.stop:IsShown())
    frame.status:SetWidth(restocking and W-256 or W-24)
    controls.quantity.caption:SetText(selling and L["数量"] or L["购买数量"])
    local status=ns.open and "" or L["离线价格库"]
    if snapshot.scan and snapshot.scan.active then status=snapshot.message
    elseif buy.state and buy.state~="cancelled" then status=snapshot.message or ""
    elseif snapshot.scan and snapshot.scan.state=="complete" then
        status=snapshot.scan.summary and format(L["已更新 %d 项摘要"],snapshot.scan.total)
            or format(L["已扫描 %d 条 · 跳过 %d 条"],snapshot.scan.total,snapshot.scan.skipped or 0)
    end
    if selling and post.state then
        status=({submitted=L["等待上架回执"],complete=L["上架成功"],warning=L["物品需要再次确认"],failed=L["上架失败"],
            uncertain=L["回执未确定，请核对我的拍卖"],cancelled=L["已取消"]})[post.state] or status
    end
    local batch=ns.Market.clear
    if selling and batch and batch.state and batch.state~="cancelled" then
        status=batch.message or format(L["清包：已上架 %d / %d 笔"],batch.posted or 0,#(batch.entries or {}))
    end
    local actionError=UI.actionError or ns.lastError or (selling and selectedBag and selectedBag.queryError)
    if actionError then status=actionError end
    RefreshClearDialog()
    UI.RefreshScanDialog()
    UI.RefreshScanFooter()
    frame.status:SetShown(not infoPage)
    Say(status); RefreshTrend()
end

function UI.InitCatalog()
    if not K.PresetCatalog then return end
    controls.catalog=K.PresetCatalog(frame,12,-130,W-24,function(list,entry,button)
        if button=="RightButton" then UI.QuickBuyItem(entry); return end
        local existing=list and list.items[ns.Store.Key(entry.itemKey)]
        if existing then
            SelectList(list)
        else
            AddItem(entry,entry.quantity or 1,list)
        end
    end)
    controls.catalogTabs=CreateFrame("Frame",nil,frame)
    controls.catalogTabs:SetPoint("TOPLEFT",12,-52); controls.catalogTabs:SetSize(W-24,28)
    controls.catalogTabs.buttons={}
    controls.catalogTabs.shopping=K.Tab(controls.catalogTabs,L["购物清单"],0,0,120,function() SelectList(selectedList) end)
    K.ButtonIcon(controls.catalogTabs.shopping,K.CatalogIcon("shopping"))
    controls.catalogTarget=K.Button(frame,"",12,-86,280,TogglePicker)
    K.Hint(controls.catalogTarget,L["添加到购物清单"],L["选择目录物品的加入目标；切换清单不会离开当前目录。"])
    controls.catalog:Hide(); controls.catalogTarget:Hide()
end

function UI.RefreshCatalogTabs(visible)
    if not controls.catalogTabs then return end
    controls.catalogTabs:SetShown(visible)
    local catalogShown=visible and UI.view=="catalog"
    controls.catalog:SetShown(catalogShown)
    controls.catalogTarget:SetShown(catalogShown)
    controls.catalogTarget.label:SetText(selectedList and format(L["添加到：%s  v"],selectedList.name) or L["选择购物清单  v"])
    for index,catalog in ipairs(ns.Presets and ns.Presets.Catalogs() or {}) do
        local button=controls.catalogTabs.buttons[index]
        if not button then
            button=K.Tab(controls.catalogTabs,"",index*126,0,120,function(self)
                CloseMenus(); UI.SelectCatalog(self.catalog.presetID)
            end)
            controls.catalogTabs.buttons[index]=button
        end
        button.catalog=catalog; button.label:SetText(catalog.name)
        K.ButtonIcon(button,K.CatalogIcon(catalog.presetID))
        local active=UI.catalogID==catalog.presetID
        K.SetButtonState(button,active,false)
        if catalogShown and active then controls.catalog:Set(catalog,selectedList) end
    end
        K.SetButtonState(controls.catalogTabs.shopping,UI.view=="list",false)
end

function UI.OnShoppingListDeleted(list)
    local modal=controls and controls.deleteDialog
    if modal and modal.list==list then modal.list=nil; modal:Hide() end
    if picker then
        picker:Hide()
        for _,button in ipairs(picker.buttons) do
            if button.list==list then button.list=nil end
        end
    end
    local switched=selectedList==list
    if switched then
        local fallback=ns.Store.GetLists()[1]
        if UI.tab=="buy" and UI.view=="list" then SelectList(fallback,true)
        else selectedList=fallback end
    end
    UI.Refresh()
    return switched
end

function UI.ShowDeleteList()
    if not selectedList then return end
    controls.addItemDialog:Hide()
    CloseMenus()
    if not controls.deleteDialog then
        local modal=K.Surface(frame,0,0,380,156); controls.deleteDialog=modal
        modal:ClearAllPoints(); modal:SetPoint("CENTER",frame,"CENTER")
        modal:SetFrameLevel(frame:GetFrameLevel()+60); modal:EnableMouse(true)
        K.Text(modal,L["删除购物清单"],18,-16,15,C.gold)
        modal.message=K.Text(modal,"",18,-48,12,C.text,344); modal.message:SetWordWrap(true)
        modal.cancel=K.Button(modal,L["取消"],170,-112,86,function() modal:Hide() end)
        modal.confirm=K.Button(modal,L["删除"],266,-112,96,function()
            local target=modal.list
            if not target then return end
            ns.Market.CancelBuy()
            if ns.Market.listRefresh and ns.Market.listRefresh.state=="quoting" then ns.Market.Cancel() end
            if ns.Store.DeleteList(target.id) then
                if UI.OnShoppingListDeleted(target) then RefreshListPrices() end
            else
                modal.list=nil; modal:Hide(); UI.Refresh()
            end
        end,true)
    end
    controls.deleteDialog.list=selectedList
    controls.deleteDialog.message:SetText(format(L["删除“%s”及其购物目标？\n价格历史会保留。"],selectedList.name))
    controls.deleteDialog:Show()
end

local function InitShoppingListActions()
    local popup=K.Surface(restockTable,0,0,320,138)
    controls.addItemDialog=popup
    popup:ClearAllPoints(); popup:SetPoint("CENTER",frame,"CENTER")
    popup:SetFrameLevel(frame:GetFrameLevel()+45)
    popup:EnableMouse(true)
    K.Text(popup,L["输入物品 ID"],14,-14,14,C.text)
    local input=K.Edit(popup,14,-38,292)
    input:SetMaxLetters(32)
    local message=K.Text(popup,"",14,-72,11,C.danger,292)
    local function submit()
        local id=tonumber(input:GetText():match("^%s*(%d+)%s*$"))
        if not id or id<1 or id>2147483647 or C_Item.GetItemInfoInstant(id)~=id then
            message:SetText(L["请输入有效的物品 ID"])
            input:SetFocus(); input:HighlightText()
            return
        end
        local key={itemID=id,itemLevel=0,itemSuffix=0,battlePetSpeciesID=0}
        if not selectedList or not selectedList.items[ns.Store.Key(key)] then
            key=ns.Market.ShoppingListKey(key)
        end
        if AddItem({itemKey=key},1) then popup:Hide()
        else message:SetText(L["无法添加物品"]) end
    end
    input:SetScript("OnEnterPressed",submit)
    input:SetScript("OnEscapePressed",function() popup:Hide() end)
    input:SetScript("OnTextChanged",function() message:SetText("") end)
    popup:SetScript("OnHide",function() input:ClearFocus() end)
    K.Button(popup,L["取消"],122,-98,86,function() popup:Hide() end)
    K.Button(popup,L["添加"],220,-98,86,submit,true)
    popup:Hide()

    local function openAdd()
        if dialog:IsShown() or (controls.deleteDialog and controls.deleteDialog:IsShown()) then return end
        CloseMenus()
        popup:SetFrameLevel(frame:GetFrameLevel()+45)
        input:SetText(""); message:SetText("")
        popup:Show(); input:SetFocus()
    end
    local width=restockTable:GetWidth()
    local add=K.Button(restockTable,L["+ 添加物品"],width-110,0,110,openAdd,true,19)
    K.Hint(add,L["输入物品 ID"])
    local emptyAdd=K.Button(restockTable,L["+ 添加物品"],(width-156)/2,-99,156,openAdd,true)
    controls.emptyAddItem=emptyAdd
    restockTable.empty:ClearAllPoints(); restockTable.empty:SetPoint("TOP",0,-139)
    restockTable.empty:SetText(L["可拖入物品，或搜索后点 + 添加；右键打开清单菜单"])

    local menu=K.Surface(restockTable,0,0,182,8,"panel")
    controls.listContext=menu
    RegisterMenu(menu)
    menu:SetFrameLevel(frame:GetFrameLevel()+35)
    menu:SetClampedToScreen(true)
    local buttons={}
    for i=1,6 do
        local button=K.Button(menu,"",4,-4-(i-1)*24,174,function(self)
            local action=self.action
            menu:Hide()
            if action then action() end
        end,false,23)
        button.label:ClearAllPoints(); button.label:SetPoint("LEFT",8,0)
        button.label:SetJustifyH("LEFT")
        buttons[i]=button
    end
    menu:SetScript("OnHide",function()
        for _,button in ipairs(buttons) do button.action=nil end
    end)
    menu:Hide()

    local function showMenu(row)
        if popup:IsShown() or dialog:IsShown() or (controls.deleteDialog and controls.deleteDialog:IsShown()) then return end
        CloseMenus(menu); GameTooltip:Hide()
        local list=selectedList
        local item=row and row.entry and row.entry.item
        local actions={{"+ 添加物品",openAdd}}
        if item then
            local function current()
                return list and row:IsShown() and selectedList==list and row.entry
                    and row.entry.binding==list and row.entry.item==item
                    and list.items[ns.Store.Key(item.itemKey)]==item
            end
            actions[2]={"保持数量",function()
                if current() then row.qty:SetFocus(); row.qty:HighlightText() end
            end}
            actions[3]={"购买单价上限",function()
                if current() then row.cap:SetFocus() end
            end}
            actions[4]={"从清单移除",function()
                if current() then restockTable.remove(row.entry) end
            end}
        else
            actions[2]={"新建清单",function() ShowDialog("new") end}
            actions[3]={"重命名",list and function() ShowDialog("rename") end}
            actions[4]={"导入清单",function() ShowDialog("import") end}
            actions[5]={"导出清单",list and function() ShowDialog("export") end}
            actions[6]={"刷新报价",controls.refreshList:IsEnabled() and RefreshListPrices}
        end
        for i,button in ipairs(buttons) do
            local action=actions[i]
            button.action=action and action[2]
            button:SetShown(action~=nil)
            if action then button.label:SetText(L[action[1]]); K.Enabled(button,not not button.action) end
        end
        local x,y=GetCursorPosition()
        local scale=menu:GetEffectiveScale()
        menu:SetFrameLevel(frame:GetFrameLevel()+35)
        menu:SetHeight(8+#actions*24)
        menu:ClearAllPoints(); menu:SetPoint("TOPLEFT",UIParent,"BOTTOMLEFT",x/scale,y/scale)
        menu:Show()
    end

    local function bind(target,row)
        target:SetScript("OnReceiveDrag",UI.DropListItem)
        target:HookScript("OnMouseUp",function(_,button)
            if button=="RightButton" then showMenu(row) end
        end)
    end
    bind(restockTable); bind(add); bind(emptyAdd)
    for _,row in ipairs(restockTable.rows) do
        row.icon:RegisterForClicks("LeftButtonUp")
        for _,target in ipairs({row,row.icon,row.include,row.minus,row.qty,row.plus,row.cap,row.buy,row.remove}) do
            bind(target,row)
        end
    end
    restockTable:HookScript("OnMouseWheel",function() menu:Hide() end)
    restockTable:SetScript("OnHide",function() menu:Hide(); popup:Hide() end)
end

local function InitSaleControls(ContentBackground)
    controls.flashSell=K.Button(frame,L["闪卖：关"],164,-84,116,function()
        Settings().flashSell=not Settings().flashSell
        if not Settings().flashSell then ns.Market.CancelClearBags(); clearDialog:Hide() end
        UI.Refresh()
    end,false,22,true)
    K.Hint(controls.flashSell,L["闪卖"],L["开启后可在报价行直接上架。右键背包图标可锁定物品。"])

    local bagFooter=CreateFrame("Frame",nil,frame)
    bagFooter:SetPoint("TOPLEFT",12,-322); bagFooter:SetSize(274,26)
    controls.bagFooter=bagFooter
    controls.bagValue=K.Text(bagFooter,"",0,-8,11,C.gold,158)
    controls.bagUnpriced=K.Text(bagFooter,"",0,-15,9,C.muted,158)
    controls.lock=K.Button(bagFooter,L["锁定物品"],168,-1,96,function()
        if selectedBag then Invoke("SetLocked",selectedBag.itemKey,not ns.Market.IsLocked(selectedBag.itemKey)); UI.Refresh() end
    end,false,20,true)
    K.Hint(controls.lock,L["锁定物品"],L["右键图标可锁定物品 · 锁定物品不参与清包"])

    distribution=CreateFrame("Frame",nil,frame); distribution:SetPoint("TOPLEFT",304,-78); distribution:SetSize(474,270)
    controls.distributionBackground=ContentBackground(distribution,0,0)
    distribution.levels={}
    K.Text(distribution,L["在售分布"],0,-9,12,C.muted)
    distribution.total=K.Text(distribution,"",304,-9,11,C.muted,170); distribution.total:SetJustifyH("RIGHT")
    distribution.proceeds=K.Text(distribution,L["预计到手总价"],324,-9,11,C.muted,106)
    distribution.empty=K.Text(distribution,L["选择左侧物品"],0,-116,12,C.muted,474); distribution.empty:SetJustifyH("CENTER")
    for i=1,6 do
        local bar=CreateFrame("Button",nil,distribution); bar:SetPoint("TOPLEFT",0,-36-(i-1)*30); bar:SetSize(474,28)
        bar.selectionFill=bar:CreateTexture(nil,"BACKGROUND"); bar.selectionFill:SetAllPoints()
        K.ThemeTexture(bar.selectionFill,"selected",0.85); bar.selectionFill:Hide()
        bar.price=K.Text(bar,"",0,-8,11,C.text,108)
        bar.bar=bar:CreateTexture(nil,"ARTWORK"); bar.bar:SetPoint("TOPLEFT",112,-4); bar.bar:SetHeight(21)
        bar.proceeds=K.Text(bar,"",324,-3,11,C.gold,106)
        bar.deposit=K.Text(bar,"",324,-16,10,C.muted,106)
        bar.qty=K.Text(bar,"",392,-8,11,C.muted,82); bar.qty:SetJustifyH("RIGHT")
        bar.qty:ClearAllPoints(); bar.qty:SetPoint("TOPRIGHT",0,-8)
        bar.amount=K.Edit(bar,42,0,54,"1"); bar.amount:SetNumeric(true); bar.amount:SetMaxLetters(7)
        bar.amount:SetScript("OnEnterPressed",function(self) self:ClearFocus() end)
        bar.amount:HookScript("OnEditFocusGained",function() SelectSaleLevel(bar) end)
        bar.amount:HookScript("OnTextChanged",function()
            RefreshSaleRowAmounts(bar)
            if bar.entry and bar.selectionFill:IsShown() then RefreshSaleSummary(bar) end
        end)
        bar.sell=K.Button(bar,L["卖"],0,0,36,function()
            if bar.entry and selectedBag then
                bar.amount:ClearFocus()
                Invoke("Post",selectedBag,tonumber(bar.amount:GetText()),UI.SalePrice(bar.entry.unitPrice),controls.durationValue)
            end
        end,true)
        bar:SetScript("OnClick",SelectSaleLevel)
        K.Hint(bar,L["点击填入单价"],L["柱长表示在售数量；同价格合并。"])
        bars[i]=bar
    end
    local pagerY=-236
    distribution.page=K.Text(distribution,"",32,pagerY-12,10,C.muted,410); distribution.page:SetJustifyH("CENTER")
    K.Button(distribution,"‹",0,pagerY,24,function() barOffset=barOffset-#bars; Bars() end)
    K.Button(distribution,"›",450,pagerY,24,function() barOffset=barOffset+#bars; Bars() end)
    distribution:EnableMouseWheel(true); distribution:SetScript("OnMouseWheel",function(self,delta) barOffset=barOffset-delta*3; Bars() end)
    trade=CreateFrame("Frame",nil,frame); trade:SetPoint("TOPLEFT",12,-350); trade:SetSize(W-24,100)
    trade:SetFrameLevel(frame:GetFrameLevel()+5)
    controls.sellActionBackground=ContentBackground(trade)
    controls.quantity=K.Edit(trade,542,-25,82,"1"); controls.quantity:SetNumeric(true)
    controls.quantity.caption=K.Text(trade,L["数量"],542,-5,11,C.muted)
    controls.sellPrice=K.MoneyEdit(trade,10,-25,230)
    controls.sellPrice.caption=K.Text(trade,L["单价"],10,-5,11,C.muted)
    local summary=CreateFrame("Frame",nil,trade)
    summary:SetPoint("TOPLEFT",10,-61); summary:SetSize(230,36)
    controls.saleSummary=summary
    K.Text(summary,L["预计到手单价"],0,0,11,C.muted,104)
    K.Text(summary,L["预计到手总价"],0,-17,11,C.muted,104)
    controls.saleUnitProceeds=K.Text(summary,"—",106,0,12,C.gold,124)
    controls.saleTotalProceeds=K.Text(summary,"—",106,-17,12,C.gold,124)
    controls.quantity:HookScript("OnTextChanged",RefreshManualSaleSummary)
    for _,field in pairs(controls.sellPrice.fields) do field:HookScript("OnTextChanged",RefreshManualSaleSummary) end
    controls.sellActions=CreateFrame("Frame",nil,trade); controls.sellActions:SetAllPoints()
    local quantityDivider=controls.sellActions:CreateTexture(nil,"BACKGROUND")
    quantityDivider:SetPoint("TOPLEFT",520,-5); quantityDivider:SetSize(1,84)
    K.ThemeTexture(quantityDivider,"line",0.40); controls.quantityDivider=quantityDivider
    local durationDivider=controls.sellActions:CreateTexture(nil,"BACKGROUND")
    durationDivider:SetPoint("TOPLEFT",258,-5); durationDivider:SetSize(1,84)
    K.ThemeTexture(durationDivider,"line",0.40); controls.durationDivider=durationDivider
    local posting=ns.ProfessionSettings
    controls.durationValue=posting.Get("postDuration")
    local duration=CreateFrame("Frame",nil,controls.sellActions)
    duration:SetPoint("TOPLEFT",276,-5); duration:SetSize(234,94)
    duration.buttons={}; controls.duration=duration
    K.Text(duration,L["拍卖时长"],0,0,11,C.muted)
    K.Text(duration,L["保管费"],0,-56,11,C.muted,62)
    controls.saleDeposit=K.Text(duration,"—",66,-56,12,C.text,150)
    controls.saleDepositReminder=K.Text(duration,"",0,-73,10,C.warning,234)
    controls.saleDepositReminder:SetWordWrap(true)
    for _,option in ipairs(posting.PostDurationOptions) do
        local value=option.value
        duration.buttons[value]=K.Button(duration,option.label,(value-1)*68,-20,64,function()
            controls.durationValue=value
            UI.Refresh()
        end)
    end
    controls.post=K.Button(controls.sellActions,L["上架"],644,-25,122,function()
        local price=controls.sellPrice:GetCopper()
        if not price or price<=0 then Say(L["请填写单价"]); return end
        price=ns.Market.NormalizePostPrice(price)
        controls.sellPrice:SetCopper(price)
        controls.sellPrice:ClearFocus()
        Invoke("Post",selectedBag,tonumber(controls.quantity:GetText()),price,controls.durationValue)
    end,true)
    controls.clearBags=K.Button(controls.sellActions,L["一键清包"],0,-25,102,function()
        if Invoke("PrepareClearBags",controls.durationValue) then
            UI.detailOpen=false; UI.Layout(); clearDialog:Show(); RefreshClearDialog()
        end
    end,true)
    controls.clearContinue=K.Button(controls.sellActions,L["继续上架"],112,-25,102,function()
        Invoke("ContinueClearBags"); UI.Refresh()
    end,true)
    controls.clearStop=K.Button(controls.sellActions,L["停止清包"],224,-25,102,function()
        Invoke("CancelClearBags"); UI.Refresh()
    end)
end

function UI.Init()
    if frame then return end
    local function ContentBackground(host,top,bottom)
        local background=K.Surface(host,0,0,1,1,"inset")
        background:ClearAllPoints()
        background:SetPoint("TOPLEFT",host,"TOPLEFT",-4,top or 4)
        background:SetPoint("BOTTOMRIGHT",host,"BOTTOMRIGHT",4,-(bottom or 4))
        background:SetFrameLevel(max(0,host:GetFrameLevel()-1))
        if background.__EANativeInset then background.__EANativeInset:SetFrameLevel(background:GetFrameLevel()) end
        background:EnableMouse(false)
        return background
    end
    controls={}
    frame=CreateFrame("Frame","EasyAuctionWorkbench",UIParent,"BackdropTemplate")
    frame:SetSize(W,H); frame:SetFrameStrata("HIGH"); frame:EnableMouse(true)
    frame:SetMovable(true); frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart",function(self)
        if not UI.docked then self:StartMoving() end
    end)
    frame:SetScript("OnDragStop",function(self)
        self:StopMovingOrSizing()
        if UI.docked then return end
        local x,y=self:GetCenter(); local parentX,parentY=UIParent:GetCenter()
        local scale=self:GetScale() or 1
        if x and y and parentX and parentY then
            Settings().assistantWindowPoint={x=(x-parentX)/scale,y=(y-parentY)/scale}
            UI.Layout()
        end
    end)
    frame:SetBackdrop({bgFile="Interface\\Buttons\\WHITE8X8",edgeFile="Interface\\Buttons\\WHITE8X8",edgeSize=2})
    K.ThemeBackdrop(frame,"bg","line"); frame:Hide()
    controls.detail=K.Button(frame,L["价格详情"],W-150,-18,120,function()
        UI.detailOpen=not UI.detailOpen; UI.Layout()
    end)
    BuildOfflineNavigation()
    controls.search=K.Edit(frame,12,-18,W-256)
    local placeholder=K.Text(controls.search,L["搜索物品名称 / ID / 链接"],8,-8,12,C.muted)
    controls.search:SetScript("OnTextChanged",function(self) placeholder:SetShown(self:GetText()=="") end)
    K.Hint(controls.search,L["搜索物品"],L["名称、物品 ID 或链接；可将背包物品拖入此处。"])
    controls.search:SetScript("OnEnterPressed",function(self) self:ClearFocus(); Search() end)
    controls.search:SetScript("OnReceiveDrag",DroppedItem); frame:SetScript("OnReceiveDrag",DroppedItem)
    controls.searchButton=K.Button(frame,L["搜索"],W-244,-18,84,Search,true)
    controls.flashBuy=K.Button(frame,L["闪购：关"],W-140,-86,128,function()
        Settings().flashBuy=not Settings().flashBuy
        UI.Refresh()
    end)
    controls.flashBuy.label:ClearAllPoints(); controls.flashBuy.label:SetPoint("LEFT",10,0)
    controls.flashBuy.label:SetWidth(66)
    controls.flashBuy.indicator=controls.flashBuy:CreateTexture(nil,"ARTWORK")
    controls.flashBuy.indicator:SetPoint("LEFT",88,0); controls.flashBuy.indicator:SetSize(30,14)
    controls.flashBuy.knob=controls.flashBuy:CreateTexture(nil,"OVERLAY")
    controls.flashBuy.knob:SetColorTexture(0.9,0.95,0.93,1); controls.flashBuy.knob:SetSize(12,12)
    K.Hint(controls.flashBuy,L["闪购"],L["开启后在已有完整报价时直接购买；没有精确报价时仍需确认。"])
    controls.sellTabs=CreateFrame("Frame",nil,frame)
    controls.sellTabs:SetPoint("TOPLEFT",52,-4); controls.sellTabs:SetSize(328,28)
    controls.sellTabs.post=K.Tab(controls.sellTabs,L["上架"],0,0,104,function() UI.SelectSellTab("post") end,true,26)
    controls.sellTabs.cancel=K.Tab(controls.sellTabs,L["取消"],112,0,104,function() UI.SelectSellTab("cancel") end,false,26)
    controls.sellTabs.history=K.Tab(controls.sellTabs,L["历史"],224,0,104,function() UI.SelectSellTab("history") end,false,26)
    controls.saleSelection=CreateFrame("Frame",nil,frame); controls.saleSelection:SetAllPoints()
    controls.saleIcon=K.Icon(controls.saleSelection,12,-40,32)
    controls.saleName=K.Text(controls.saleSelection,"",54,-51,13,C.text,484)
    controls.listTools=CreateFrame("Frame",nil,frame); controls.listTools:SetAllPoints()
    controls.listPicker=K.Button(controls.listTools,L["选择清单 v"],12,-86,168,TogglePicker)
    controls.newList=K.Button(controls.listTools,"+",186,-86,28,function() ShowDialog("new") end,true)
    K.Hint(controls.newList,L["新建清单"])
    controls.deleteList=K.Button(controls.listTools,"−",220,-86,28,UI.ShowDeleteList)
    controls.deleteList.label:SetTextColor(unpack(C.danger))
    controls.deleteList:SetBackdropColor(unpack(C.dangerBg)); controls.deleteList:SetBackdropBorderColor(unpack(C.danger))
    K.Hint(controls.deleteList,L["删除清单"],L["删除当前购物清单，确认后生效。"])
    controls.rename=K.Button(controls.listTools,L["改名"],254,-86,44,function() ShowDialog("rename") end)
    controls.import=K.Button(controls.listTools,L["导入"],304,-86,60,function() ShowDialog("import") end)
    controls.export=K.Button(controls.listTools,L["导出"],370,-86,60,function() ShowDialog("export") end)
    K.Hint(controls.rename,L["重命名"])
    K.Hint(controls.import,L["导入清单"])
    K.Hint(controls.export,L["导出清单"])
    controls.refreshList=K.Button(controls.listTools,L["刷新报价"],438,-86,116,RefreshListPrices)
    controls.viewList=K.Button(frame,L["返回清单"],12,-86,116,function()
        if UI.catalogID then UI.SelectCatalog(UI.catalogID)
        else UI.view="list"; rows.offset=0; UI.Refresh() end
    end)
    controls.filter=K.Button(frame,L["过滤器"],W-274,-86,120,UI.ToggleFilterPanel)
    controls.recent=K.Button(frame,L["最近搜索"],W-150,-18,120,function()
        local recents=ns.Store.GetRecentQueries(); if #recents==0 then Say(L["暂无搜索记录"]); return end
        if recentPicker:IsShown() then recentPicker:Hide(); return end
        CloseMenus(recentPicker)
        recentPicker:ClearAllPoints(); recentPicker:SetPoint("TOPRIGHT",controls.recent,"BOTTOMRIGHT",0,-4)
        recentPicker:SetHeight(min(8,#recents)*31+16)
        for i,button in ipairs(recentPicker.buttons) do
            local entry=recents[i]; button.query=entry and entry.text; button:SetShown(entry~=nil)
            if entry then button.label:SetText(entry.text) end
        end
        recentPicker:Show()
    end)
    K.Hint(controls.recent,L["最近搜索"])
    controls.sellTitle=K.Text(frame,L["待售物品"],12,-87,12,C.muted)
    local searchHeaders={
        -- x 对齐 buying 布局的实际列位：价格列由 Render 固定在 width-330。
        {label=L["物品名"],x=36,width=282,key="label"},
        {label=L["在售数量"],x=328,width=104,key="quantity",col=true},
        {label=L["在售单价"],x=W-354,width=116,key="unitPrice"},
    }
    shortRows=K.Rows(frame,12,-130,W-24,8,28,searchHeaders)
    BindSearchRowActions(shortRows)
    UI.SetSearchRowSize(Settings().searchRowSize)
    controls.searchBackground=ContentBackground(shortRows)
    shortRows.onSort=function(key,desc)
        UI.searchSort={key=key,desc=desc and true or false}
        UI.Refresh()
    end
    rows=shortRows
    restockTable=K.RestockTable(frame,12,-120,W-24,8)
    controls.listBackground=ContentBackground(restockTable)
    restockTable:EnableMouse(true)
    UI.InitCatalog()
    restockFooter=CreateFrame("Frame",nil,frame); restockFooter:SetPoint("TOPLEFT",12,-406); restockFooter:SetSize(W-24,56)
    controls.listBackground:ClearAllPoints()
    controls.listBackground:SetPoint("TOPLEFT",restockTable,"TOPLEFT",-4,4)
    controls.listBackground:SetPoint("BOTTOMRIGHT",restockFooter,"TOPRIGHT",4,8)
    restockTable:SetPoint("BOTTOM",restockFooter,"TOP",0,8)
    InitShoppingListActions()
    controls.restockSummary=K.Text(restockFooter,"",0,0,12,C.gold,W-152)
    controls.pendingSummary=K.Text(restockFooter,"",0,-20,10,C.muted,450)
    K.Hint(restockTable,L["清单补货"],L["保持数量为目标库存；拥有只统计随身背包。已购待收取量在本次登录期间抵扣缺口。"])
    controls.restockBuy=K.Button(restockFooter,L["一键补货"],W-140,4,116,BuyRestockList,true)
    restockTable.prev:ClearAllPoints(); restockTable.prev:SetPoint("TOPLEFT",restockFooter,"TOPLEFT",W-236,-26)
    restockTable.next:ClearAllPoints(); restockTable.next:SetPoint("TOPRIGHT",restockFooter,"TOPRIGHT",0,-26)
    restockTable.page:ClearAllPoints(); restockTable.page:SetPoint("TOPLEFT",restockFooter,"TOPLEFT",W-206,-34)
    restockTable.page:SetWidth(152)
    settingsPage=ns.InfoPages.CreateSettings(frame,controls,Settings,UI)
    controls.aboutPage=ns.InfoPages.CreateAbout(frame)
    InitListPicker()
    recentPicker=K.Surface(frame,12,-140,300,264); recentPicker:SetFrameLevel(frame:GetFrameLevel()+30)
    recentPicker.buttons={}
    for i=1,8 do
        recentPicker.buttons[i]=K.Button(recentPicker,"",8,-8-(i-1)*31,284,function(self)
            recentPicker:Hide(); controls.search:SetText(self.query); Search()
        end)
    end
    RegisterMenu(recentPicker,controls.recent)
    recentPicker:Hide()
    bagScroll=CreateFrame("ScrollFrame",nil,frame); bagScroll:SetPoint("TOPLEFT",12,-112); bagScroll:SetSize(274,208)
    controls.bagBackground=ContentBackground(bagScroll,34,28)
    bagContent=CreateFrame("Frame",nil,bagScroll); bagContent:SetSize(274,208); bagScroll:SetScrollChild(bagContent)
    bagScroll:EnableMouseWheel(true); bagScroll:SetScript("OnMouseWheel",function(self,delta)
        groupOffset=max(0,min(bagContent:GetHeight()-208,groupOffset-delta*40)); self:SetVerticalScroll(groupOffset)
    end)
    controls.bagEmpty=K.Text(bagContent,L["没有可售物品"],0,-25,12,C.muted,176)
    K.Hint(bagScroll,L["待售物品"],L["估值按价格库最新报价计算；未报价物品不计入金额。"])
    controls.sellDividers=CreateFrame("Frame",nil,frame); controls.sellDividers:SetAllPoints()
    controls.sellDividers.vertical=controls.sellDividers:CreateTexture(nil,"BACKGROUND")
    controls.sellDividers.vertical:SetColorTexture(unpack(C.line))
    controls.sellDividers.vertical:SetPoint("TOPLEFT",294,-78); controls.sellDividers.vertical:SetSize(1,268)
    controls.sellDividers.horizontal=controls.sellDividers:CreateTexture(nil,"BACKGROUND")
    controls.sellDividers.horizontal:SetColorTexture(unpack(C.line))
    controls.sellDividers.horizontal:SetPoint("TOPLEFT",12,-350); controls.sellDividers.horizontal:SetSize(W-24,1)
    InitSaleControls(ContentBackground)
    controls.confirm=K.Button(trade,L["继续"],544,-18,122,UI.ConfirmPurchase,true)
    controls.stop=K.Button(trade,L["停止"],352,-58,54,function() Invoke("CancelBuy") end)
    frame.status=K.Text(frame,"",12,-458,10,C.muted,W-24)
    detail=K.ItemMarketDetail(frame,W+8,0,function()
        if priceDetailContext=="assistant" then UI.CloseAssistantPriceDetail()
        else UI.detailOpen=false; UI.Layout() end
    end,function(days)
        UI.days=days; Settings().historyDays=days; RefreshTrend()
    end)
    InitDialog(); InitClearDialog(); UI.InitScanDialog()
    frame:SetScript("OnHide",function()
        detail:Hide(); picker:Hide(); recentPicker:Hide(); dialog:Hide(); clearDialog:Hide()
        if controls.cancelPage then controls.cancelPage:Hide() end
        if controls.salesHistoryPage then controls.salesHistoryPage:Hide() end
        UI.sellTab="post"
        if ns.GearAssistantPurchase then ns.GearAssistantPurchase.Hide() end
        if controls.scanDialog then controls.scanDialog.requested=false; controls.scanDialog:Hide() end
        if ns.Market.ReleaseTransient then ns.Market.ReleaseTransient()
        else ns.Market.CancelBuy(); ns.Market.CancelClearBags() end
        clearTransientState()
    end)
    local dismiss=CreateFrame("Frame",nil,frame); dismiss:RegisterEvent("GLOBAL_MOUSE_DOWN")
    dismiss:SetScript("OnEvent",function()
        for index,menu in ipairs(menus) do
            if menu:IsShown() and not menu:IsMouseOver() and not (menu.owner and menu.owner:IsMouseOver()) then menu:Hide() end
        end
    end)
    if _G.HandleModifiedItemClick then hooksecurefunc("HandleModifiedItemClick",UI.InsertSearchLink) end
    UI.days=Settings().historyDays or 1
end

function UI.Open(tab,list)
    local auction=OpenAuction()
    if list and not auction then return false end
    UI.Init()
    if auction and ns.NativeTabs.Attach(frame) then
        UI.nativeMode=true
        OfflineEscape(false)
        frame:SetParent(auction); detail:SetParent(auction)
        frame:SetFrameStrata(auction:GetFrameStrata()); frame:SetFrameLevel(auction:GetFrameLevel()+5)
        detail:SetFrameStrata("DIALOG")
        if list then SelectList(list,true) end
        return ns.NativeTabs.Activate(tab or "buy")
    elseif not list then
        UI.nativeMode=false
        OfflineEscape(true)
        frame:SetParent(UIParent); frame:SetFrameStrata("DIALOG")
        detail:SetParent(frame); frame:Show()
        local offlinePage=HasOfflineTab(tab) or tab=="settings" or tab=="about" or tab=="price"
        UI.SelectTab(offlinePage and tab or "assistant")
        UI.Refresh(); UI.Layout()
    end
    return false
end
function UI.OpenMinimap()
    UI.Open(OpenAuction() and "assistant" or offlineTab)
end
function UI.Close()
    if frame then frame:Hide() end
end
function UI.HideDetails()
    if ns.GearAssistantPurchase then ns.GearAssistantPurchase.Hide() end
    UI.detailOpen=false
    if detail then detail:Hide() end
    if controls and controls.salesHistoryPage then controls.salesHistoryPage:CloseDetail() end
    if ns.AuctionDealsPrices then ns.AuctionDealsPrices.Close() end
end
function UI.Snapshot()
    return {shown=frame and frame:IsShown() or false,tab=UI.tab,view=UI.view,catalogID=UI.catalogID,
        sellTab=UI.tab=="sell" and UI.sellTab or nil,
        salesHistory=UI.tab=="sell" and UI.sellTab=="history" and controls and controls.salesHistoryPage
            and controls.salesHistoryPage:Snapshot() or nil,
        width=W,height=H,docked=UI.docked,
        drawerOverlay=UI.drawerOverlay,detailShown=detail and detail:IsShown() or false,
        priceDetailContext=priceDetailContext,
        assistantPriceSelected=assistantPriceEntry and assistantPriceEntry.itemKey,
        scanFooterShown=scanFooter and scanFooter:IsShown() or false,
        native=ns.NativeTabs and ns.NativeTabs.IsActive(),selected=selected and selected.itemKey,
        libraryRows=UI.tab=="assistant" and ns.ProfessionAssistant and ns.ProfessionAssistant.Snapshot().rows
            or UI.tab=="deals" and ns.AuctionDealsPrices and ns.AuctionDealsPrices.Snapshot().rows or 0,
        bagIcons=#bagIcons,categoryHeaders=#bagHeaders,priceLevels=distribution and distribution.levels and #distribution.levels or 0,
        geometry=frame and {x=frame:GetLeft(),y=frame:GetTop(),width=W,height=H,scale=frame:GetScale()}}
end

local hookFrame=CreateFrame("Frame"); hookFrame:RegisterEvent("ADDON_LOADED"); hookFrame:RegisterEvent("DISPLAY_SIZE_CHANGED")
hookFrame:SetScript("OnEvent",function()
    local auction=_G.AuctionHouseFrame
    if auction and not UI.hooked then
        UI.hooked=true
        auction:HookScript("OnSizeChanged",UI.Layout)
        auction:HookScript("OnShow",function() if frame and frame:IsShown() then UI.Layout() end end)
        if auction.SelectBrowseResult then
            hooksecurefunc(auction,"SelectBrowseResult",function(self,result)
                if ns.ready and result and result.itemKey then
                    local entry={itemKey=ns.Market.CanonicalItemKey(result.itemKey)}; entry.name=ItemName(entry)
                    UI.SelectItem(entry,true)
                end
            end)
        end
    end
    if frame and frame:IsShown() then UI.Layout() end
end)
