-- The cancellation page shows the character's current owned auction book.
-- luacheck: read globals CreateFrame GetMoneyString GameTooltip SecondsToTimeAbbrev StaticPopupDialogs StaticPopup_Show StaticPopup_Hide
local addonName, ns = ... -- luacheck: ignore addonName
local CreateFrame, GetMoneyString, GameTooltip = CreateFrame, GetMoneyString, GameTooltip
local SecondsToTimeAbbrev, _G = SecondsToTimeAbbrev, _G
local StaticPopupDialogs, StaticPopup_Show, StaticPopup_Hide = StaticPopupDialogs, StaticPopup_Show, StaticPopup_Hide
local format, lower, find = string.format, string.lower, string.find
local W, L = ns.Widgets, ns.L
local C = W.color
local View = {}
ns.AuctionCancelView = View

local WIDTH, HEIGHT = 766, 410
local POPUP = "EASYAUCTION_CANCEL_OWNED_AUCTION"
local checks = {undercut = L["已被压价"], clear = L["未被压价"], unknown = L["无法判定"]}
local statusLabels = {all = L["全部"], active = L["未售"], sold = L["已售"]}

local function Money(value)
    return value and GetMoneyString(value, true) or "—"
end

local function TimeLeft(auction)
    if auction.status == "sold" then return "—" end
    if auction.timeLeftSeconds and SecondsToTimeAbbrev then
        local template, value = SecondsToTimeAbbrev(auction.timeLeftSeconds)
        return format(template, value)
    end
    local util = _G.AuctionHouseUtil
    local text = util and util.GetTimeLeftBandText and util.GetTimeLeftBandText(auction.timeLeft)
    return text and text ~= "" and text or "—"
end

local function Name(item)
    return (item.link and item.link:match("|h%[(.-)%]|h")) or W.Metadata(item).name
end

local function Search(query)
    query = lower(query)
    local itemID = query:match("|hitem:(%d+)") or query:match("^item:(%d+):")
        or query:match("^item:(%d+)$") or query:match("^(%d+)$")
    local petID = query:match("|hbattlepet:(%d+)") or query:match("^battlepet:(%d+):") or query:match("^battlepet:(%d+)$")
    return query, tonumber(itemID), tonumber(petID)
end

local function Matches(item, query, itemID, petID)
    if itemID then return item.itemKey.itemID == itemID end
    if petID then return item.itemKey.battlePetSpeciesID == petID end
    return query == "" or find(lower(item.name), query, 1, true) ~= nil
end

local function Summary(parent, title, x, color)
    local card = W.Surface(parent, x, -2, 155, 46, "panel")
    W.Text(card, title, 10, -6, 10, C.muted, 135)
    local amount = W.Text(card, "—", 10, -22, 13, color, 135)
    return amount
end

local function SetupPopup(page, backend)
    StaticPopupDialogs[POPUP] = {
        text = "%s",
        button1 = L["取消拍卖"], button2 = L["关闭"],
        timeout = 0, whileDead = true, hideOnEscape = true,
        OnAccept = function(_, data)
            if not page:IsVisible() or not backend.CanCancel(data.id) then return end
            local fee = backend.GetCancelCost(data.id)
            if (fee or 0) > (data.fee or 0) then
                page.notice = L["取消费用已变化，请重新确认。"]
            else
                backend.Cancel(data.id)
            end
            page:Refresh()
        end,
    }
end

function View.Create(parent)
    local backend = ns.AuctionCancel
    local page = CreateFrame("Frame", nil, parent)
    page:SetPoint("TOPLEFT", 12, -54)
    page:SetSize(WIDTH, HEIGHT)
    page:Hide()

    local items, activeCount, source = {}, 0, nil
    local state, selected, missingNames = "all", nil, false
    local edit = W.Edit(page, 0, -11, 257)
    local placeholder = W.Text(edit, L["搜索物品名称 / ID / 链接"], 8, -7, 11, C.muted, 220)
    edit:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    local clear = W.Button(edit, "×", 231, -3, 22, function() edit:SetText(""); edit:ClearFocus() end, false, 22)
    clear:Hide()
    edit:SetTextInsets(8, 28, 0, 0)
    local activeAmount = Summary(page, L["未售"], WIDTH-318, C.gold)
    local soldAmount = Summary(page, L["已售（待收款）"], WIDTH-155, C.bull)

    local quick = W.Checkbox(page, L["快速取消"], 1, -384, 120, true, function(enabled)
        ns.Store.GetDB().settings.quickCancel = enabled
    end)
    W.Hint(quick, L["快速取消"], L["勾选时右键可直接取消未售拍卖。"])
    local feedback = W.Text(page, "", 127, -386, 11, C.muted, 315)
    local refresh = W.Button(page, L["刷新拍卖"], WIDTH-312, -377, 88, function()
        page.notice = nil
        backend.Refresh()
        page:Refresh()
    end)
    local scan = W.Button(page, L["检查压价"], WIDTH-216, -377, 108, function()
        page.notice = nil
        if backend.scan then backend.StopScan() else backend.StartScan() end
        page:Refresh()
    end)

    SetupPopup(page, backend)
    local function RequestCancel(item, immediate)
        if not item or not backend.CanCancel(item.auctionID) then return end
        page.notice = nil
        StaticPopup_Hide(POPUP)
        if immediate then
            backend.Cancel(item.auctionID)
        else
            local fee = backend.GetCancelCost(item.auctionID)
            local prompt = format(L["确定取消 %s × %d 的拍卖吗？"], item.name, item.auction.quantity)
            if fee and fee > 0 then prompt = prompt.."\n\n"..format(L["取消费用：%s"], Money(fee)) end
            StaticPopup_Show(POPUP, prompt, nil, {id = item.auctionID, fee = fee})
        end
        page:Refresh()
    end
    local cancel = W.Button(page, L["取消拍卖"], WIDTH-100, -377, 100, function() RequestCancel(selected, false) end, true)

    local list = ns.ProfessionAssistant.CreateTable(page, {
        x = 0, y = -58, width = WIDTH, height = 310, rowHeight = 28, itemColumn = "name",
        columns = {
            {key = "name", label = L["物品名"], x = 12, width = 210},
            {key = "quantity", label = L["数量"], x = 230, width = 49, align = "RIGHT", sort = function(item) return item.auction.quantity end},
            {key = "unit", label = L["报价"], x = 289, width = 95, align = "RIGHT", sort = function(item) return item.auction.unitPrice end},
            {key = "total", label = L["合计"], x = 394, width = 103, align = "RIGHT", color = C.gold, sort = function(item) return item.auction.total end},
            {key = "time", label = L["剩余时间"], x = 507, width = 65, align = "CENTER", sort = function(item) return item.auction.timeLeftSeconds end},
            {key = "status", label = L["状态"], x = 583, width = 50, sort = function(item) return item.auction.status end},
            {key = "check", label = L["压价检查"], x = 645, width = 109, sortable = false},
        },
        createRow = function(row)
            row:SetScript("OnMouseDown", function(self, button)
                if button == "RightButton" then self.cancelPressID = self.entry and self.entry.auctionID end
            end)
            row:SetScript("OnHide", function(self)
                self.cancelPressID = nil
                if GameTooltip:GetOwner() == self then GameTooltip:Hide() end
            end)
        end,
        onClick = function(item, button, row)
            if button == "RightButton" then
                local pressed = row.cancelPressID
                row.cancelPressID = nil
                -- An auction update can recycle this button before the release.
                if pressed ~= item.auctionID then return end
            end
            selected = item
            if button == "RightButton" then RequestCancel(item, quick:GetChecked()) end
            page:Refresh()
        end,
        onEnter = function(row, item)
            row.hoveredAuctionID = item.auctionID
            local ahead = backend.ahead and backend.ahead[item.auctionID]
            if item.auction.status == "active" and ahead ~= nil then
                GameTooltip:AddLine(format(L["排在前方的竞争数量：%d"], ahead), unpack(C.muted))
                GameTooltip:Show()
            end
        end,
        onLeave = function(row) row.hoveredAuctionID = nil end,
        update = function(row, item)
            local auction = item.auction
            if row.hoveredAuctionID and row.hoveredAuctionID ~= item.auctionID then
                row.hoveredAuctionID = nil
                if GameTooltip:GetOwner() == row then GameTooltip:Hide() end
            end
            row.cells.name:SetText(item.name)
            row.cells.quantity:SetText(tostring(auction.quantity))
            row.cells.unit:SetText(Money(auction.unitPrice))
            row.cells.total:SetText(Money(auction.total))
            row.cells.time:SetText(TimeLeft(auction))
            local sold = auction.status == "sold"
            local pending = backend.pending == item.auctionID
            row.cells.status:SetText(statusLabels[auction.status])
            row.cells.status:SetTextColor(unpack(sold and C.bull or C.text))
            local check = backend.checks[item.auctionID]
            row.cells.check:SetText(pending and L["取消中…"] or (sold and "—" or checks[check] or L["未检查"]))
            row.cells.check:SetTextColor(unpack(pending and C.warning or (check == "undercut" and C.danger or C.muted)))
        end,
    })
    list.key = function(item) return item.auctionID end
    list.empty:ClearAllPoints()
    list.empty:SetPoint("CENTER", 0, 0)

    local filter = W.Dropdown(page, 268, -11, 146, {
        {"all", statusLabels.all}, {"active", statusLabels.active}, {"sold", statusLabels.sold},
    }, function(value)
        state = value
        page:Refresh(true)
    end, {height = 28})
    filter:SetValue(state)

    function page:Refresh(resetOffset)
        if not self:IsVisible() then return end
        local refilter = resetOffset
        if source ~= backend.rows then
            source, items, activeCount = backend.rows, {}, 0
            local previousID = selected and selected.auctionID
            selected, missingNames, refilter = nil, false, true
            for index, auction in ipairs(source) do
                local item = {auctionID = auction.auctionID, auction = auction, itemKey = auction.itemKey, link = auction.itemLink}
                item.name = Name(item) or tostring(item.itemKey.itemID)
                missingNames = missingNames or item.name == tostring(item.itemKey.itemID)
                items[index] = item
                if auction.status == "active" then activeCount = activeCount + 1 end
                if auction.auctionID == previousID then selected = item end
            end
        elseif missingNames then
            missingNames = false
            for _, item in ipairs(items) do
                if item.name == tostring(item.itemKey.itemID) then
                    local name = Name(item)
                    if name and name ~= item.name then item.name, refilter = name, true
                    else missingNames = true end
                end
            end
        end
        if refilter then
            local query, itemID, petID = Search(edit:GetText():match("^%s*(.-)%s*$"))
            local filtered = {}
            local selectionVisible = false
            for _, item in ipairs(items) do
                if (state == "all" or state == item.auction.status) and Matches(item, query, itemID, petID) then
                    filtered[#filtered+1] = item
                    selectionVisible = selectionVisible or item == selected
                end
            end
            if not selectionVisible then selected = nil end
            list.selectedKey = selected and selected.auctionID
            list:SetData(filtered, resetOffset)
        else
            list.selectedKey = selected and selected.auctionID
            list:Render()
        end
        local loaded, loading = backend.loaded, backend.loading
        local empty = #items == 0 and L["暂无拍卖记录"] or L["没有符合筛选条件的物品"]
        if loading then empty = L["正在读取我的拍卖…"]
        elseif not loaded then empty = backend.message or "" end
        list.empty:SetText(empty)
        local paginated = #list.data > list.visible
        list.prev:SetShown(paginated)
        list.next:SetShown(paginated)
        list.page:SetShown(paginated)
        activeAmount:SetText(Money(loaded and backend.totals.active or nil))
        soldAmount:SetText(Money(loaded and backend.totals.sold or nil))
        local checking = backend.scan
        local message = self.notice or backend.message
        if checking then message = format(L["正在检查压价 %d / %d"], checking.done, checking.total)
        elseif backend.pending then message = L["取消中…"]
        elseif loading then message = L["正在读取我的拍卖…"] end
        feedback:SetText(message or (loaded and format(L["%d 笔"], #items) or ""))
        scan.label:SetText(L[checking and "停止检查" or "检查压价"])
        W.Enabled(refresh, not loading and not checking and not backend.pending)
        W.Enabled(scan, checking ~= nil or (loaded and not loading and not backend.pending and activeCount > 0))
        W.Enabled(cancel, selected ~= nil and backend.CanCancel(selected.auctionID))
    end

    edit:SetScript("OnTextChanged", function(self)
        local empty = self:GetText() == ""
        placeholder:SetShown(empty)
        clear:SetShown(not empty)
        page:Refresh(true)
    end)
    page:SetScript("OnShow", function(self)
        quick:SetChecked(ns.Store.GetDB().settings.quickCancel ~= false)
        backend.Refresh()
        self:Refresh(true)
    end)
    page:SetScript("OnHide", function(self)
        StaticPopup_Hide(POPUP)
        local owner = GameTooltip:GetOwner()
        if owner and (owner.table == list or owner == quick) then GameTooltip:Hide() end
        backend.OnHide()
        filter.menu:Hide()
        edit:ClearFocus()
        self.notice = nil
        source, items, activeCount, selected = nil, {}, 0, nil
        list.selectedKey = nil
        list:SetData({}, true)
    end)
    return page
end
