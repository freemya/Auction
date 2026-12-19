-- AuctionScout upgrades use EasyAuction's exact-auction quote and purchase flow.
local _, ns = ...
local W, L = ns.Widgets, ns.L
local Purchase = {}
ns.GearAssistantPurchase = Purchase
local panel, selected, ownedSearch, ownedBrowse, ownedBuy, selectedOffer
local serial, offers, pageIndex = 0, {}, 1
local ROWS, ROW_HEIGHT = 10, 26
local RECENT_QUOTE_SECONDS, RESOLVED_KEY_LIMIT = 30, 64
local QUERY_TIMEOUT = 15
local queryTimer
local learnedKeys, learnedOrder = {}, {}
local Refresh, search

local function pageCount()
    return math.max(1, math.ceil(#offers / ROWS))
end

local function submitted(buy)
    return buy and (ns.Market.unresolved == buy or buy.state == "awaiting_quote"
        or buy.state == "submitting" or buy.state == "submitted" or buy.state == "uncertain")
end

local function ownBuy()
    return ownedBuy and ns.Market.buy == ownedBuy and ownedBuy or nil
end

local function stopQuery()
    serial = serial + 1
    if queryTimer then queryTimer:Cancel(); queryTimer = nil end
    if ownedSearch then ns.Market.CancelSearch(ownedSearch); ownedSearch = nil end
    if ownedBrowse then ns.Market.CancelBrowse(ownedBrowse); ownedBrowse = nil end
    if panel then panel.searching, panel.cachedOffers = false, false end
end

local function stop()
    stopQuery()
    local buy = ownBuy()
    if buy and not submitted(buy) and (buy.state == "quoting" or buy.state == "ready" or buy.state == "needs-click") then
        ns.Market.CancelBuy()
    end
end

local function endIncomplete(reason)
    stopQuery()
    panel.message = #offers > 0 and L["挂单未查全，点击刷新重试"] or reason
    Refresh()
end

function Purchase.CancelQuery()
    if not panel or not panel.searching then return false end
    endIncomplete(L["查询已停止，点击刷新重试"])
    return true
end

function Purchase.Hide()
    stop()
    selected, selectedOffer, ownedBuy, offers = nil, nil, nil, {}
    if panel then
        panel.receivedSearch = nil
        for _, row in ipairs(panel.rows) do row.offer = nil end
        panel:Hide()
    end
end

function Purchase.Layout()
    if panel and panel:IsShown() and ns.UI and ns.UI.LayoutExternalDrawer then
        ns.UI.LayoutExternalDrawer(panel, 1, 1)
    end
end

local function busy()
    local market = ns.Market
    return not ns.open or (ns.GearAssistant and ns.GearAssistant.scan and not ns.GearAssistant.scan.saved)
        or (market.IsBusy and market.IsBusy())
        or (market.search and not market.search.done and market.search ~= ownedSearch)
        or (market.browseState and not market.browseState.done
            and (market.browseState.pending or market.browseState.active) and market.browseState ~= ownedBrowse)
end

local function identity(item)
    if type(item) ~= "table" or type(item.link) ~= "string" then return end
    local payload = item.link:match("item:([^|]+)")
    if not payload then return end
    local fields = {}
    for field in (payload .. ":"):gmatch("([^:]*):") do fields[#fields + 1] = field end
    local id = tonumber(fields[1])
    if not id or id <= 0 or item.id and item.id ~= id then return end
    if item.itemKey then
        local key=item.itemKey
        if key.itemID~=id or (key.battlePetSpeciesID or 0)~=0 or not ns.Store.Key(key) then return end
        return {itemID=id,itemLevel=key.itemLevel or 0,itemSuffix=key.itemSuffix or 0,battlePetSpeciesID=0}
    end
    local getLevel = C_Item and C_Item.GetDetailedItemLevelInfo
    local ok, level = false, nil
    if getLevel then ok, level = pcall(getLevel, item.link) end
    if not ok or type(level) ~= "number" or level < 0 then return end
    local key = {itemID=id, itemLevel=level, itemSuffix=tonumber(fields[7]) or 0, battlePetSpeciesID=0}
    if not ns.Store.Key(key) then return nil, L["当前不支持此装备的拍卖物品键，请在原生拍卖行搜索。"] end
    return key
end

local variantFingerprint = ns.AuctionDealsPurchase.EquipmentFingerprint

local function rememberKey(key)
    local identity = selected.keyIdentity
    if not identity then return end
    if not learnedKeys[identity] then
        learnedOrder[#learnedOrder+1] = identity
        if #learnedOrder > RESOLVED_KEY_LIMIT then learnedKeys[table.remove(learnedOrder, 1)] = nil end
    end
    learnedKeys[identity] = key
end

local function matches(row)
    if not selected or row.isCommodity ~= false or type(row.itemLink) ~= "string" or not row.itemKey
        then return false end
    local key = ns.Store.Key(row.itemKey)
    if not key or not selected.resolvedKeys[key] then return false end
    return selected.variant ~= nil and variantFingerprint(row.itemLink) == selected.variant
end

local function receive(rows, commodity, append)
    if not append then offers = {} end
    if commodity ~= true then
        for _, row in ipairs(rows or {}) do
            if matches(row) then offers[#offers + 1] = row end
        end
    end
    table.sort(offers, function(a,b) return (a.totalPrice or math.huge) < (b.totalPrice or math.huge) end)
    pageIndex = math.min(pageIndex, pageCount())
end

local function showRecentQuote(key)
    local quotes = ns.Market.quotes
    local quote = quotes and quotes[ns.Store.Key(key)]
    if not quote or type(quote.timestamp) ~= "number" then return end
    local age = (ns.Now or time)() - quote.timestamp
    if age < 0 or age > RECENT_QUOTE_SECONDS then return end
    receive(quote.rows, quote.isCommodity)
    panel.cachedOffers = #offers > 0
end

local function purchasable(row)
    if not row then return false end
    local quantity = row.purchaseQuantity or row.quantity
    return type(row.auctionID) == "number" and row.auctionID > 0
        and type(quantity) == "number" and quantity > 0 and (row.available or 0) >= quantity
        and not row.owned and type(row.totalPrice) == "number" and row.totalPrice > 0
        and (not row.bidAmount or row.bidAmount < row.totalPrice)
end

local function buyOffer(row)
    if not selected or not ns.open or not panel.liveBook then return end
    local buy = ownBuy()
    if buy and row == selectedOffer and (buy.state == "ready" or buy.state == "needs-click") then
        local ok, reason = ns.Market.Confirm()
        panel.message = not ok and (reason or buy.message or L["无法购买，请重新核价。"]) or nil
        Refresh(); return
    end
    if busy() or not purchasable(row) then return end
    local matcher = ns.AuctionDealsPurchase
    local fingerprint = matcher and matcher.Fingerprint and matcher.Fingerprint(row.itemLink)
    if not fingerprint then panel.message = L["购买数据无效，请重新搜索"]; Refresh(); return end
    local ok, reason = ns.Market.BuyOne({itemKey=row.itemKey, name=selected.item.name,
        quantity=row.purchaseQuantity or row.quantity, forceQuote=true,
        deal={commodity=false,total=row.totalPrice,auctionID=row.auctionID,fingerprint=fingerprint}})
    if ok then ownedBuy, selectedOffer = ns.Market.buy, row end
    panel.message = not ok and (reason or L["无法购买，请重新核价。"]) or nil
    Refresh()
end

search = function()
    if not selected then return end
    if not selected.key then
        local key, reason = identity(selected.item)
        selected.key = key
        if not key then
            panel.message = reason or L["装备信息尚未加载，请稍后刷新重试。"]
            if not reason and C_Item and C_Item.RequestLoadItemDataByID and selected.item.id then
                C_Item.RequestLoadItemDataByID(selected.item.id)
            end
            Refresh(); return false
        end
        selected.encodedKey = ns.Store.Key(key)
        if selected.variant then selected.keyIdentity = selected.encodedKey .. "|" .. selected.variant end
    end
    local buy = ownBuy()
    if buy and not submitted(buy) and (buy.state == "quoting" or buy.state == "ready" or buy.state == "needs-click") then
        ns.Market.CancelBuy()
    end
    if busy() then
        panel.message = not ns.open and L["请先打开拍卖行"] or L["其他拍卖操作进行中，请稍后重试"]
        Refresh(); return
    end
    stop()
    ownedBuy, selectedOffer = nil, nil
    local token = serial
    panel.searching, panel.liveBook, panel.message = true, false, nil
    offers, pageIndex = {}, 1
    selected.resolvedKeys={}
    local function fail(reason)
        if token~=serial or not selected then return end
        endIncomplete(reason or L["搜索请求失败"])
    end
    local function exact(key,done,showQuote)
        if token~=serial or not selected then return false end
        selected.resolvedKeys[ns.Store.Key(key)]=true
        if showQuote then showRecentQuote(key) end
        local ok,owner=ns.Market.Search(key,function(rows,commodity)
            if token~=serial or not selected then return end
            panel.cachedOffers = false
            receive(rows,commodity)
            if #offers > 0 then rememberKey(key) end
            done()
        end,fail,function(rows,commodity,append)
            if token~=serial or not selected then return end
            receive(rows,commodity,append and not panel.cachedOffers)
            panel.cachedOffers = false
            Refresh()
        end)
        if ok then
            if token==serial and owner==ns.Market.search then ownedSearch=owner end
            Refresh()
        else
            fail(L["当前不能搜索报价"])
        end
        return ok
    end
    local function finish()
        stopQuery()
        panel.liveBook = true
        Refresh()
    end
    local getItemInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
    local baseName = getItemInfo and getItemInfo(selected.key.itemID)
    local wanted = selected.item.link:match("%[(.-)%]") or selected.item.name
    local plain = baseName and wanted == baseName
    local function resolveBase()
        if not baseName or not ns.Market.Browse then finish(); return false end
        local ok,owner=ns.Market.Browse(baseName,{
            onError=fail,
            onComplete=function(rows)
                if token~=serial or not selected then return end
                ownedBrowse=nil
                local keys,seen={},{}
                for _,row in ipairs(rows or {}) do
                    local key=row.itemKey
                    local encoded=key and ns.Store.Key(key)
                    if encoded and not seen[encoded] and not selected.resolvedKeys[encoded] and key.itemID==selected.key.itemID
                        and (plain or key.itemLevel==selected.key.itemLevel) and (key.battlePetSpeciesID or 0)==0
                        and row.isCommodity~=true then
                        seen[encoded]=true
                        local priority = (row.name == wanted and 0 or 2) + (key.itemLevel == selected.key.itemLevel and 0 or 1)
                        keys[#keys+1]={key=key,priority=priority}
                    end
                end
                table.sort(keys,function(a,b) return a.priority<b.priority end)
                local index=0
                local function nextKey()
                    if token~=serial or not selected then return end
                    if #offers>0 then finish(); return end
                    index=index+1
                    if not keys[index] then finish(); return end
                    exact(keys[index].key,nextKey,index==1)
                end
                nextKey()
            end})
        if ok then
            if token==serial and owner==ns.Market.browseState and not owner.done then ownedBrowse=owner end
            Refresh()
        else
            fail(L["当前不能搜索报价"])
        end
        return ok
    end
    local known = learnedKeys[selected.keyIdentity]
    local key = known or selected.key
    local function tryBrowse()
        if #offers>0 then finish() else resolveBase() end
    end
    queryTimer = C_Timer.NewTimer(QUERY_TIMEOUT, function() fail(L["搜索超时，请重试"]) end)
    -- For plain gear the scan's item level is only a hint. The AH can ignore
    -- a search under that key entirely, so resolve it as the native UI does.
    if plain and not known and ns.Market.Browse then return resolveBase() end
    return exact(key,function()
        if #offers>0 then finish()
        elseif plain then resolveBase()
        elseif ns.Store.Key(key) ~= selected.encodedKey then exact(selected.key,tryBrowse)
        else resolveBase() end
    end,true)
end

local function changePage(delta)
    if not selected or not panel:IsShown() then return end
    local nextPage = math.max(1, math.min(pageCount(), pageIndex + delta))
    if nextPage == pageIndex then return end
    pageIndex = nextPage
    Refresh()
end

local function enableWheel(widget)
    widget:EnableMouseWheel(true)
    widget:SetScript("OnMouseWheel", function(_, delta)
        if delta ~= 0 then changePage(delta > 0 and -1 or 1) end
    end)
end

local function create(parent)
    panel = W.Surface(parent, 798, 0, 272, 476, "panel")
    panel:SetClampedToScreen(true)
    panel:SetFrameLevel(parent:GetFrameLevel() + 20)
    panel:EnableMouse(true)
    enableWheel(panel)
    enableWheel(W.Button(panel, "×", 236, -6, 26, Purchase.Hide))
    panel.icon = panel:CreateTexture(nil, "ARTWORK")
    panel.icon:SetPoint("TOPLEFT", 12, -8); panel.icon:SetSize(22, 22)
    panel.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    panel.item = W.Text(panel, "", 40, -12, 14, W.color.text, 186)
    panel.priceHeader=W.Text(panel,L["价格"],14,-42,11,W.color.muted,134)
    panel.quantityHeader=W.Text(panel,L["数量"],154,-42,11,W.color.muted,36)
    panel.rows = {}
    for index = 1, ROWS do
        local row = CreateFrame("Frame",nil,panel)
        row:SetPoint("TOPLEFT",8,-60-(index-1)*ROW_HEIGHT); row:SetSize(256,ROW_HEIGHT)
        row.cost = W.Text(row, "", 6, -6, 12, W.color.gold, 138)
        row.quantity=W.Text(row,"",146,-6,12,W.color.text,36)
        row.buy = W.Button(row, L["买"], 216, -2, 32, function() buyOffer(row.offer) end, false, 22)
        row:EnableMouse(true)
        enableWheel(row)
        enableWheel(row.buy)
        row:SetScript("OnEnter", function(self)
            if self.offer and GameTooltip then
                GameTooltip:SetOwner(self, "ANCHOR_RIGHT"); GameTooltip:SetHyperlink(self.offer.itemLink); GameTooltip:Show()
            end
        end)
        row:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
        panel.rows[index] = row
    end
    panel.previous = W.Button(panel, "‹", 12, -330, 24, function() changePage(-1) end,false,22)
    panel.pagination = W.Text(panel, "", 42, -336, 11, W.color.muted, 100)
    panel.next = W.Button(panel, "›", 148, -330, 24, function() changePage(1) end,false,22)
    panel.retry = W.Button(panel, L["刷新"], 208, -330, 52, search,false,22)
    enableWheel(panel.previous); enableWheel(panel.next); enableWheel(panel.retry)
    panel.status = W.Text(panel, "", 12, -360, 11, W.color.muted, 248)
    panel.status:SetWordWrap(true); panel.status:SetHeight(32)
    panel:SetScript("OnHide", stop)
    panel:Hide()
end

Refresh = function()
    if not panel or not selected or not panel:IsShown() then return end
    local market, buy = ns.Market, ownBuy()
    local pending = market.search
    if buy and buy.state == "complete" and not buy.refreshPending and pending
        and pending.purchaseRefresh == buy and pending.done and panel.receivedSearch ~= pending then
        panel.receivedSearch = pending
        receive(market.results, false)
    end
    panel.item:SetText(selected.item.link)
    local pages = pageCount()
    pageIndex = math.max(1, math.min(pageIndex, pages))
    local locked = busy()
    for index, widget in ipairs(panel.rows) do
        local row = offers[(pageIndex-1)*ROWS+index]
        widget.offer = row
        widget:SetShown(row ~= nil)
        if row then
            local confirm = buy and selectedOffer == row and (buy.state == "ready" or buy.state == "needs-click")
            local task = confirm and buy.tasks[buy.index]
            local price = task and task.totalPrice or row.totalPrice or 0
            widget.cost:SetText(GetMoneyString and GetMoneyString(price, true) or tostring(price))
            widget.quantity:SetText(tostring(task and task.quantity or row.purchaseQuantity or row.quantity or 0))
            widget.buy.label:SetText(L["买"])
            if W.SetButtonState then W.SetButtonState(widget.buy,confirm,false) end
            W.Enabled(widget.buy, ns.open and panel.liveBook and purchasable(row) and (confirm or not locked))
        end
    end
    local visible=math.min(ROWS,math.max(0,#offers-(pageIndex-1)*ROWS))
    local footer=visible>0 and 68+visible*ROW_HEIGHT or 52
    local function position(control,x,y)
        control:ClearAllPoints(); control:SetPoint("TOPLEFT",panel,"TOPLEFT",x,-y)
    end
    position(panel.previous,12,footer); position(panel.pagination,42,footer+6)
    position(panel.next,148,footer); position(panel.retry,208,footer)
    position(panel.status,12,footer+32)
    panel.priceHeader:SetShown(visible>0); panel.quantityHeader:SetShown(visible>0)
    panel.previous:SetShown(pages>1); panel.next:SetShown(pages>1)
    panel.pagination:SetText(string.format("%d / %d · %d", pageIndex, pages, #offers))
    W.Enabled(panel.previous, pageIndex > 1); W.Enabled(panel.next, pageIndex < pages)
    W.Enabled(panel.retry, ns.open and (not locked or buy and not submitted(buy)))
    local message = panel.message
    if not ns.open then message = L["请先打开拍卖行"]
    elseif panel.searching then
        if panel.cachedOffers then
            message = L["已显示上次挂单，正在刷新…"]
        elseif #offers == 0 and type(selected.item.price) == "number" and selected.item.price > 0 then
            local cached = GetMoneyString and GetMoneyString(selected.item.price, true) or tostring(selected.item.price)
            message = string.format(L["缓存一口价 %s，正在查询挂单…"], cached)
        else
            message = L["搜索中…"]
        end
    elseif buy then
        if buy.state == "complete" then message = buy.refreshPending and L["已买，刷新中…"] or L["已买，请查收邮件"]
        elseif buy.state == "quoting" then message = L["核价中…"]
        elseif buy.state == "ready" or buy.state == "needs-click" then message = L["再点「买」确认"]
        elseif submitted(buy) then message = L["等待购买回执"]
        elseif buy.state == "failed" then message = buy.message or L["挂单已变化，请重新核价。"] end
    end
    if not message then message = #offers == 0 and L["暂无相同词缀挂单"]
        or "" end
    panel.status:SetText(message)
    panel:SetHeight(footer+32+(message~="" and 40 or 8))
    Purchase.Layout()
end
Purchase.Refresh = Refresh

function Purchase.Open(item, parent)
    if type(item) ~= "table" then return false end
    if selected and selected.parent == parent and selected.item.link == item.link
        and panel:IsShown() and panel.searching then return selected.key ~= nil end
    if not panel then create(parent) end
    Purchase.Hide()
    panel:SetParent(parent)
    selected = {item=item, parent=parent, variant=variantFingerprint(item.link)}
    local icon = item.icon
    if not icon and C_Item and C_Item.GetItemInfoInstant then
        icon = select(5, C_Item.GetItemInfoInstant(item.id or item.link))
    end
    panel.icon:SetTexture(icon or "Interface\\Icons\\INV_Misc_QuestionMark")
    offers, pageIndex, ownedBuy, selectedOffer = {}, 1, nil, nil
    panel.message, panel.receivedSearch, panel.liveBook = nil, nil, false
    panel:Show()
    search()
    return selected.key ~= nil
end
