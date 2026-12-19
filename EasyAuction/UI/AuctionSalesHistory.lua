local _, ns = ...
local CreateFrame, GameTooltip = CreateFrame, GameTooltip
local date, floor, format = date, math.floor, string.format
local A, W, L = ns.ProfessionAssistant, ns.Widgets, ns.L
local C = W.color
local View = {}
ns.AuctionSalesHistory = View

local WIDTH, HEIGHT = 766, 410
local EMPTY = "—"
local NAME_X, NAME_WIDTH = 29, 192
local periods = {
    {"all", L["全部时间"]}, {"today", L["今天"]}, {"7", L["最近 7 天"]}, {"30", L["最近 30 天"]},
}
local saleViews = {{"transactions", L["销售记录"]}, {"items", L["按物品汇总"]}}
local purchaseViews = {{"transactions", L["购买记录"]}, {"items", L["按物品汇总"]}}
local saleFields = {gross = true, cut = true, deposit = true, net = true}
local purchaseSources = {["purchase-confirmation"] = L["成交确认"], ["mail-invoice"] = L["拍卖邮件"]}
local dimensions = {
    {key = "character", field = "characters", label = L["全部角色"], x = 0, width = 202},
    {key = "category", field = "categories", label = L["全部物品类型"], x = 212, width = 174},
    {key = "house", field = "houses", label = L["全部拍卖行"], x = 396, width = 186},
    {key = "quality", field = "qualities", label = L["全部品质"], x = 592, width = 174},
}

local function Quantity(value, estimated, unknown)
    if value == nil then return EMPTY end
    return (estimated and "≈" or "")..tostring(value)..((unknown or 0) > 0 and "+" or "")
end

local function Money(value, short, unknown, estimated)
    local text = A.Money(value, short)
    if value == nil then return text end
    return (estimated and "≈" or "")..text..((unknown or 0) > 0 and "+" or "")
end

local function Timestamp(row, pattern)
    if not row.at then return EMPTY end
    return (row.timeEstimated and "≈" or "")..date(pattern, row.at)
end

local function Card(parent, x, title, color)
    local card = W.Surface(parent, x, -62, 184, 42, "panel")
    card.label = W.Text(card, title, 10, -5, 10, C.muted, 164)
    card.value = W.Text(card, EMPTY, 10, -20, 13, color, 164)
    return card
end

local function Revenue(card, net, unknownNet, amount, unknownAmount, estimated, netLabel, payoutLabel)
    local payout = net == nil and amount ~= nil
    card.label:SetText(payout and payoutLabel or netLabel)
    card.value:SetTextColor(unpack(payout and C.gold or C.bull))
    card.value:SetText(payout and Money(amount, false, unknownAmount, estimated) or Money(net, false, unknownNet))
    if payout then return unknownAmount end
    return unknownNet
end

local function Spend(card, label, total, unknown)
    card.label:SetText(label)
    card.value:SetTextColor(unpack(C.gold))
    card.value:SetText(Money(total, false, unknown))
end

local function BuildDetail(page)
    local detail = W.Surface(page, WIDTH + 20, 54, 272, 456, "panel")
    detail:SetFrameStrata("DIALOG")
    detail:SetFrameLevel(page:GetFrameLevel() + 15)
    detail:EnableMouse(true)
    W.Button(detail, "×", 236, -8, 24, function() page:CloseDetail() end, false, 22)
    detail.icon = W.Icon(detail, 14, -11, 28)
    detail.title = W.Text(detail, "", 50, -12, 13, C.text, 180)
    detail.title:SetWordWrap(true)
    detail.title:SetMaxLines(2)
    detail.context = W.Text(detail, "", 50, -42, 10, C.muted, 180)
    detail.context:SetWordWrap(false)

    local function Panel(fields, firstLine, spacing)
        local panel = CreateFrame("Frame", nil, detail)
        panel:SetAllPoints()
        panel.values, panel.labels = {}, {}
        for _, field in ipairs(fields) do
            local key = field[1]
            panel.labels[key] = W.Text(panel, field[2], 14, firstLine, 10, C.muted, 104)
            local value = W.Text(panel, EMPTY, 118, firstLine, 11, field[3] or C.text, 140)
            value:SetJustifyH("RIGHT")
            panel.values[key] = value
        end
        function panel:PlaceFields(buying)
            local y = firstLine
            for _, field in ipairs(fields) do
                local key = field[1]
                local show = (not buying or not saleFields[key]) and (buying or key ~= "source")
                local label, value = self.labels[key], self.values[key]
                label:SetShown(show)
                value:SetShown(show)
                if show then
                    label:ClearAllPoints(); label:SetPoint("TOPLEFT", 14, y)
                    value:ClearAllPoints(); value:SetPoint("TOPLEFT", 118, y)
                    y = y - spacing
                end
            end
        end
        return panel
    end

    detail.group = Panel({
        {"party", L["成交笔数"]}, {"quantity", L["数量"]}, {"unitPrice", L["加权成交均价"]},
        {"gross", L["成交额"]}, {"net", L["扣费后收入"], C.bull}, {"amount", L["邮件到账"]},
    }, -61, 19)
    detail.group.heading = W.Text(detail.group, L["成交明细"], 14, -171, 11, C.text, 244)
    detail.group.note = W.Text(detail.group, "", 14, -421, 10, C.muted, 244)
    detail.group.note:SetWordWrap(true)
    detail.records = A.CreateTable(detail.group, {
        x = 14, y = -190, width = 244, height = 225, rowHeight = 20,
        empty = L["暂无符合条件的数据"],
        columns = {
            {key = "at", label = L["时间"], x = 10, width = 80, sortable = false},
            {key = "net", label = L["扣费后"], x = 96, width = 67, align = "RIGHT", color = C.bull, sortable = false},
            {key = "amount", label = L["到账"], x = 169, width = 63, align = "RIGHT", sortable = false},
        },
        update = function(widget, row)
            widget.cells.at:SetText(Timestamp(row, "%m/%d %H:%M"))
            if detail.buying then
                widget.cells.net:SetText(Quantity(row.quantity, row.quantityEstimated))
                widget.cells.amount:SetText(Money(row.total, true, row.unknownTotal))
            else
                widget.cells.net:SetText(A.Money(row.net, true))
                widget.cells.amount:SetText(Money(row.amount, true, nil, row.estimated))
            end
        end,
        onClick = function(row, button)
            if button == "LeftButton" then
                if GameTooltip then GameTooltip:Hide() end
                page:SelectRecord(row)
            end
        end,
    })

    detail.invoice = Panel({
        {"quantity", L["数量"]}, {"unitPrice", L["成交单价"]}, {"gross", L["成交额"]},
        {"cut", L["拍卖手续费"]}, {"deposit", L["退回保证金"]},
        {"net", L["扣费后收入"], C.bull}, {"amount", L["邮件到账"]},
        {"party", L["角色"]}, {"house", L["拍卖行"]}, {"time", L["时间"]},
        {"source", L["来源"]},
    }, -79, 25)
    detail.back = W.Button(detail.invoice, L["返回汇总"], 14, -53, 110, function() page:BackToGroup() end, false, 22)
    detail.invoice.note = W.Text(detail.invoice, "", 14, -333, 10, C.muted, 244)
    detail.invoice.note:SetWordWrap(true)
    detail:Hide()
    return detail
end

local function SetDetailMode(detail, buying)
    detail.buying = buying
    detail.group:PlaceFields(buying)
    detail.group.labels.party:SetText(buying and L["购买笔数"] or L["成交笔数"])
    detail.group.labels.unitPrice:SetText(buying and L["加权购入均价"] or L["加权成交均价"])
    detail.group.labels.amount:SetText(buying and L["实付总额"] or L["邮件到账"])
    detail.group.heading:SetText(buying and L["购买明细"] or L["成交明细"])
    detail.records.columns.net.label = buying and L["数量"] or L["扣费后"]
    detail.records.columns.amount.label = buying and L["实付"] or L["到账"]
    for _, widget in ipairs(detail.records.rows) do
        widget.cells.net:SetTextColor(unpack(buying and C.text or C.bull))
    end
    detail.invoice:PlaceFields(buying)
    detail.invoice.labels.unitPrice:SetText(buying and L["购入单价"] or L["成交单价"])
    detail.invoice.labels.amount:SetText(buying and L["实付总额"] or L["邮件到账"])
    detail.invoice.note:ClearAllPoints()
    detail.invoice.note:SetPoint("TOPLEFT", 14, buying and -267 or -333)
end

local function RenderDetail(detail, row, parent)
    local group = row.count ~= nil
    local buying = detail.buying
    local item = A.ItemEntry(row)
    detail.icon:SetShown(item ~= nil)
    local color = C.text
    if item then
        detail.icon:SetEntry(item)
        color = detail.icon.qualityColor or color
    end
    detail.title:SetText(A.Title(row))
    detail.title:SetTextColor(unpack(color))
    detail.context:SetText(row.categoryName or L["未分类"])
    detail.group:SetShown(group)
    detail.invoice:SetShown(not group)
    detail.back:SetShown(parent ~= nil)
    local panel = group and detail.group or detail.invoice
    local values = panel.values
    values.quantity:SetText(Quantity(row.quantity, row.quantityEstimated, row.unknownQuantity))
    values.unitPrice:SetText(Money(row.unitPrice, false, nil, row.quantityEstimated))
    if buying then
        values.amount:SetText(Money(row.total, false, row.unknownTotal))
    else
        values.gross:SetText(Money(row.gross, false, row.unknownGross))
        values.net:SetText(Money(row.net, false, row.unknownNet))
        values.amount:SetText(Money(row.amount, false, row.unknownAmount, row.estimated))
    end
    if group then
        values.party:SetText(tostring(row.count))
        detail.records:SetData(row.sales)
        local partial = (row.unknownQuantity or 0) > 0 or (row.unknownTotal or 0) > 0
            or (row.unknownNet or 0) > 0 or (row.unknownGross or 0) > 0 or (row.unknownAmount or 0) > 0
        local hint = buying and L["点击查看购买详情"] or L["点击查看销售详情"]
        panel.note:SetText(partial and L["+ 表示部分记录缺少该数据。"] or hint)
        detail:Show()
        return
    end
    values.party:SetText(row.characterName or row.character or EMPTY)
    values.house:SetText(row.houseLabel or EMPTY)
    values.time:SetText(Timestamp(row, "%Y-%m-%d %H:%M"))
    local note
    if buying then
        values.source:SetText(purchaseSources[row.source] or EMPTY)
        note = (row.timeEstimated or row.quantityEstimated) and L["≈ 表示根据邮件推算。"] or ""
    else
        values.cut:SetText(A.Money(row.cut))
        values.deposit:SetText(A.Money(row.deposit))
        note = L["扣费后收入 = 成交额 − 手续费。邮件到账含退回的保证金。"]
        if row.timeEstimated or row.quantityEstimated or row.estimated then
            note = note.."\n"..L["≈ 表示根据邮件或挂单推算。"]
        end
    end
    panel.note:SetText(note)
    detail:Show()
end

function View.Create(parent)
    local page = CreateFrame("Frame", nil, parent)
    page:SetPoint("TOPLEFT", 12, -54)
    page:SetSize(WIDTH, HEIGHT)
    page:Hide()

    local history = A.Options("auctionHistory")
    local mode = history.mode == "purchases" and "purchases" or "sales"
    local buying = mode == "purchases"
    local modes = {sales = A.Options("sales"), purchases = A.Options("purchases")}
    for _, state in pairs(modes) do
        if state.view ~= "items" then state.view = "transactions" end
    end
    local options = modes[mode]
    local sorts = {}
    local signature, model, selected, selectedGroup
    local expanded, parents = {}, {}
    local salesTab = W.Tab(page, L["销售"], 0, 0, 64, function() page:SetMode("sales") end, not buying, 24)
    local purchasesTab = W.Tab(page, L["购买"], 68, 0, 78, function() page:SetMode("purchases") end, buying, 24)
    local search = W.Edit(page, 154, 0, 190, options.search or "")
    search:SetSize(190, 24)
    search:SetScript("OnEnterPressed", function(self) self:ClearFocus(); page:Refresh(true) end)
    -- Bind a single edit box to whichever mode's saved filters are active.
    local searchState = setmetatable({}, {
        __index = function(_, key) return options[key] end,
        __newindex = function(_, key, value) options[key] = value end,
    })
    A.BindSearch(search, "auction-history-search", searchState, function() page:Refresh(true) end,
        function() return page:IsVisible() end)
    search.searchPlaceholder:SetText(L["搜索物品名称 / ID / 链接"])

    local function Dropdown(key, x, y, width, values)
        return W.Dropdown(page, x, y, width, values, function(value)
            options[key] = value
            page:Refresh(true)
        end, {height = 24, fontSize = 11, menuFontSize = 12, rowHeight = 24})
    end

    local view = Dropdown("view", 354, 0, 107, buying and purchaseViews or saleViews)
    local period = Dropdown("period", 471, 0, 166, periods)
    local filters = {}
    for _, dimension in ipairs(dimensions) do
        filters[dimension.key] = Dropdown(dimension.key, dimension.x, -30, dimension.width,
            {{"all", dimension.label}})
    end
    W.Button(page, L["重置筛选"], 647, 0, 119, function()
        options.period = nil
        for _, dimension in ipairs(dimensions) do options[dimension.key] = nil end
        search:SetText("")
        search:ClearFocus()
        page:Refresh(true)
    end, false, 24)

    local volume = Card(page, 0, L["筛选成交"], C.text)
    local net = Card(page, 194, L["筛选收入（扣费后）"], C.bull)
    local recent7 = Card(page, 388, L["7 天收入（扣费后）"], C.bull)
    local recent30 = Card(page, 582, L["30 天收入（扣费后）"], C.bull)
    local foot = W.Text(page, L["打开邮箱即可采集已完成的拍卖销售邮件。"], 3, -396, 10, C.muted, 760)
    page.detail = BuildDetail(page)

    local list = A.CreateTable(page, {
        x = 0, y = -112, width = WIDTH, height = 278, rowHeight = 20, visible = 11, itemColumn = "name",
        columns = {
            {key = "name", label = L["物品名"], x = NAME_X, width = NAME_WIDTH},
            {key = "quantity", label = L["数量"], x = 224, width = 42, align = "RIGHT", defaultDescending = true},
            {key = "unitPrice", label = L["单价"], x = 272, width = 85, align = "RIGHT", defaultDescending = true},
            {key = "net", label = L["扣费后收入"], x = 362, width = 112, align = "RIGHT", color = C.bull, defaultDescending = true},
            {key = "amount", label = L["邮件到账"], x = 480, width = 102, align = "RIGHT", defaultDescending = true,
                sort = function(row)
                    if buying then return row.total end
                    return row.amount
                end},
            {key = "party", label = L["角色"], x = 588, width = 77,
                sort = function(row) return row.count or row.characterName or row.character end},
            {key = "at", label = L["时间"], x = 668, width = 85, align = "RIGHT", defaultDescending = true},
        },
        projectRows = function(rows)
            if options.view ~= "items" or not next(expanded) then return rows end
            local visible = {}
            for _, row in ipairs(rows) do
                visible[#visible + 1] = row
                if expanded[row.key] then
                    for _, trade in ipairs(row.sales or {}) do visible[#visible + 1] = trade end
                end
            end
            return visible
        end,
        createRow = function(widget)
            local disclosure = CreateFrame("Button", nil, widget)
            disclosure:SetPoint("TOPLEFT", 1, 0)
            disclosure:SetSize(18, 18)
            disclosure.label = W.Text(disclosure, "", 0, -3, 12, C.accent, 18)
            disclosure.label:SetJustifyH("CENTER")
            disclosure:SetHighlightTexture("Interface\\Buttons\\WHITE8X8")
            disclosure:GetHighlightTexture():SetVertexColor(1, 1, 1, .1)
            widget.disclosure = disclosure
            local function HideTooltip()
                widget.tooltipKey = nil
                if GameTooltip then
                    local owner = GameTooltip:GetOwner()
                    if owner == widget or owner == disclosure then GameTooltip:Hide() end
                end
            end
            disclosure:SetScript("OnClick", function()
                HideTooltip()
                page:ToggleGroup(widget.entry)
            end)
            disclosure:SetScript("OnEnter", function(self)
                if not GameTooltip or not widget.entry then return end
                widget.tooltipKey = widget.entry.key
                GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
                GameTooltip:AddLine(expanded[widget.entry.key] and L["收起成交明细"] or L["展开成交明细"])
                GameTooltip:Show()
            end)
            disclosure:SetScript("OnLeave", HideTooltip)
            disclosure:SetScript("OnHide", HideTooltip)
            widget:SetScript("OnHide", HideTooltip)
        end,
        update = function(widget, row)
            if widget.tooltipKey and widget.tooltipKey ~= row.key then
                widget.tooltipKey = nil
                local owner = GameTooltip and GameTooltip:GetOwner()
                if owner == widget or owner == widget.disclosure then GameTooltip:Hide() end
            end
            local cells = widget.cells
            local group = row.count ~= nil
            local indent = not group and parents[row.key] and 12 or 0
            local left = NAME_X - widget.tableInset + indent
            widget.disclosure:SetShown(group and row.sales and #row.sales > 0 or false)
            widget.disclosure.label:SetText(expanded[row.key] and "−" or "+")
            widget.itemIcon:ClearAllPoints()
            widget.itemIcon:SetPoint("TOPLEFT", left + 2, -2)
            cells.name:ClearAllPoints()
            cells.name:SetPoint("TOPLEFT", left + 24, -4)
            cells.name:SetWidth((buying and 230 or NAME_WIDTH) - 24 - indent)
            cells.name:SetText(A.Title(row))
            cells.quantity:SetText(Quantity(row.quantity, row.quantityEstimated, row.unknownQuantity))
            cells.unitPrice:SetText(Money(row.unitPrice, true, nil, row.quantityEstimated))
            if buying then
                cells.amount:SetText(Money(row.total, true, row.unknownTotal))
            else
                cells.net:SetText(Money(row.net, true, row.unknownNet))
                cells.amount:SetText(Money(row.amount, true, row.unknownAmount, row.estimated))
            end
            cells.party:SetText(row.count and tostring(row.count) or row.characterName or row.character or EMPTY)
            cells.at:SetText(Timestamp(row, "%m/%d %H:%M"))
        end,
        onClick = function(row, button)
            if button == "LeftButton" then page:SelectRecord(row) end
        end,
        onEnter = function(widget, row)
            if not GameTooltip then return end
            widget.tooltipKey = row.key
            if GameTooltip:GetOwner() ~= widget then
                GameTooltip:SetOwner(widget, "ANCHOR_RIGHT")
                GameTooltip:AddLine(A.Title(row), unpack(C.text))
            end
            if not buying and not row.count then
                GameTooltip:AddDoubleLine(L["成交额"], A.Money(row.gross))
                GameTooltip:AddDoubleLine(L["拍卖手续费"], A.Money(row.cut))
                GameTooltip:AddDoubleLine(L["退回保证金"], A.Money(row.deposit))
            end
            GameTooltip:AddLine(buying and L["点击查看购买详情"] or L["点击查看销售详情"], unpack(C.muted))
            GameTooltip:Show()
        end,
        onLeave = function(widget) widget.tooltipKey = nil end,
    })
    list.sortKey, list.sortDescending = "at", true

    local function PlaceColumn(key, x, width)
        local heading = list.headers[key]
        heading:ClearAllPoints(); heading:SetPoint("TOPLEFT", x, 0)
        heading:SetWidth(width)
        heading.label:SetWidth(width)
        if key == "name" then return end
        for _, row in ipairs(list.rows) do
            local cell = row.cells[key]
            cell:ClearAllPoints(); cell:SetPoint("TOPLEFT", x - row.tableInset, -4)
            cell:SetWidth(width)
        end
    end

    local function SetModeLayout()
        W.SetButtonState(salesTab, not buying)
        W.SetButtonState(purchasesTab, buying)
        view:SetOptions(buying and purchaseViews or saleViews)
        list.headers.net:SetShown(not buying)
        for _, row in ipairs(list.rows) do row.cells.net:SetShown(not buying) end
        list.columns.amount.label = buying and L["实付总额"] or L["邮件到账"]
        PlaceColumn("name", NAME_X, buying and 230 or NAME_WIDTH)
        PlaceColumn("quantity", buying and 263 or 224, buying and 60 or 42)
        PlaceColumn("unitPrice", buying and 331 or 272, buying and 110 or 85)
        PlaceColumn("amount", buying and 449 or 480, buying and 133 or 102)
        SetDetailMode(page.detail, buying)
        volume.label:SetText(buying and L["筛选购买"] or L["筛选成交"])
    end
    SetModeLayout()

    function page:Layout()
        if ns.UI and ns.UI.LayoutExternalDrawer then ns.UI.LayoutExternalDrawer(self.detail, 1, 1) end
    end

    local function SetSelection(row)
        local group = row and (row.count and row or parents[row.key])
        if A.RowKey(group) ~= A.RowKey(selectedGroup) then page.detail.records.offset = 0 end
        selected, selectedGroup = row, group
        list.selectedKey = A.RowKey(group and not expanded[group.key] and group or row)
        if row then
            page:Layout()
            RenderDetail(page.detail, row, group ~= row and group or nil)
        else
            page.detail:Hide()
            page.detail.records:SetData({}, true)
        end
    end

    function page:SelectRecord(row)
        SetSelection(row)
        list:Render()
    end

    function page:BackToGroup()
        if selectedGroup then self:SelectRecord(selectedGroup) end
    end

    function page:ToggleGroup(row)
        if not row or not row.sales or #row.sales == 0 then return end
        local isExpanded = not expanded[row.key]
        expanded[row.key] = isExpanded or nil
        if selectedGroup == row then list.selectedKey = A.RowKey(isExpanded and selected or row) end
        list:SetData(model.rows)
        if isExpanded and list.data[list.offset + list.visible] == row then
            list.offset = list.offset + 1
            list:Render()
        end
    end

    function page:CloseDetail()
        self:SelectRecord(nil)
    end

    function page:SetMode(nextMode)
        if nextMode == mode or not modes[nextMode] then return end
        SetSelection(nil)
        sorts[mode] = {list.sortKey, list.sortDescending}
        mode, history.mode = nextMode, nextMode
        buying, options = mode == "purchases", modes[mode]
        expanded, parents = {}, {}
        local sortState = sorts[mode]
        list.sortKey = sortState and sortState[1] or "at"
        list.sortDescending = not sortState or sortState[2]
        for _, control in pairs(filters) do control.menu:Hide() end
        view.menu:Hide(); period.menu:Hide()
        SetModeLayout()
        search:SetText(options.search or "")
        search:ClearFocus()
        self:Refresh(true)
    end

    function page:SetSearch(value)
        search:SetText(value or "")
        search:SetFocus()
        return true
    end

    function page:Refresh(resetOffset)
        if not self:IsVisible() then return end
        local pricesRevision = ns.Prices and ns.Prices.Revision and ns.Prices.Revision() or 0
        local parts = {mode, ns.ProfessionEngine.revision, pricesRevision, floor(ns.Now() / 60),
            options.search or "", options.view, options.period or ""}
        for _, dimension in ipairs(dimensions) do parts[#parts + 1] = tostring(options[dimension.key] or "") end
        local nextSignature = table.concat(parts, "\031")
        local changed = signature ~= nextSignature
        if changed then
            if buying then model = ns.Professions.GetPurchaseHistory(options)
            else model = ns.Professions.GetSalesHistory(options) end
            signature = nextSignature
            view:SetValue(options.view)
            period:SetValue(options.period or "all")
            for _, dimension in ipairs(dimensions) do
                local values = {{"all", dimension.label}}
                for _, entry in ipairs(model[dimension.field]) do values[#values + 1] = entry end
                local control = filters[dimension.key]
                control:SetOptions(values)
                control:SetValue(options[dimension.key] or "all")
            end
            local byKey = {}
            parents = {}
            for _, row in ipairs(model.rows) do
                byKey[row.key] = row
                for _, trade in ipairs(row.sales or {}) do
                    byKey[trade.key], parents[trade.key] = trade, row
                end
            end
            SetSelection(byKey[A.RowKey(selected)] or byKey[A.RowKey(selectedGroup)])
            local group = options.view == "items"
            list.columns.party.label = group and L["笔数 / 角色"] or L["角色"]
            list.columns.at.label = group and (buying and L["最近购买"] or L["最近成交"]) or L["时间"]
            local summary = model.summary
            local quantity = Quantity(summary.quantity or (summary.count == 0 and 0 or nil),
                summary.quantityEstimated, summary.unknownQuantity)
            volume.value:SetText(format(L["%d 笔 · %s 件"], summary.count, quantity))
            local partial, partial7, partial30
            if buying then
                Spend(net, L["筛选支出"], summary.total, summary.unknownTotal)
                Spend(recent7, L["7 天支出"], summary.total7, summary.unknownTotal7)
                Spend(recent30, L["30 天支出"], summary.total30, summary.unknownTotal30)
                partial, partial7, partial30 = summary.unknownTotal, summary.unknownTotal7, summary.unknownTotal30
            else
                partial = Revenue(net, summary.net, summary.unknownNet, summary.amount, summary.unknownAmount,
                    summary.estimatedAmount, L["筛选收入（扣费后）"], L["筛选到账"])
                partial7 = Revenue(recent7, summary.net7, summary.unknownNet7, summary.amount7, summary.unknownAmount7,
                    summary.estimatedAmount7, L["7 天收入（扣费后）"], L["7 天到账"])
                partial30 = Revenue(recent30, summary.net30, summary.unknownNet30, summary.amount30, summary.unknownAmount30,
                    summary.estimatedAmount30, L["30 天收入（扣费后）"], L["30 天到账"])
            end
            local hasMissing = (summary.unknownQuantity or 0) > 0 or (partial or 0) > 0
                or (partial7 or 0) > 0 or (partial30 or 0) > 0
            local hint = buying and L["打开邮箱可补录已收到的拍卖购入邮件。"] or L["打开邮箱即可采集已完成的拍卖销售邮件。"]
            foot:SetText(hasMissing and L["+ 表示部分记录缺少该数据。"] or hint)
            local filtered = (options.search or "") ~= "" or (options.period and options.period ~= "all")
            for _, dimension in ipairs(dimensions) do
                local value = options[dimension.key]
                filtered = filtered or (value ~= nil and value ~= "all")
            end
            if buying then
                list.empty:SetText(filtered and L["没有符合筛选条件的购买记录"] or L["暂无购买记录。打开邮箱可补录拍卖购入邮件。"])
            else
                list.empty:SetText(filtered and L["没有符合筛选条件的销售记录"] or L["暂无销售记录。请打开邮箱采集拍卖销售邮件。"])
            end
        end
        if changed or resetOffset then list:SetData(model.rows, resetOffset) else list:Render() end
    end

    function page:Snapshot()
        return {rows = model and #model.rows or 0, displayRows = #list.data, mode = mode, view = options.view, pooledRows = #list.rows,
            selected = A.RowKey(selected), selectedGroup = A.RowKey(selectedGroup),
            detailShown = self.detail:IsShown(), summary = model and model.summary}
    end

    page:SetScript("OnHide", function(self)
        local owner = GameTooltip and GameTooltip:GetOwner()
        if owner and owner.table == list then GameTooltip:Hide() end
        for _, control in pairs(filters) do control.menu:Hide() end
        view.menu:Hide(); period.menu:Hide(); search:ClearFocus()
        SetSelection(nil)
        expanded, parents, signature, model = {}, {}, nil, nil
        list:SetData({}, true)
    end)
    return page
end
