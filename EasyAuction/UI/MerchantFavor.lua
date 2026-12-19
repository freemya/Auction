local _, ns = ...
local W, L = ns.Widgets, ns.L
local View = {}
ns.MerchantFavorView = View
local PAGE_ROWS = 9
local UNKNOWN_ZONE = {id=0, label="区域未确认", color="a5adb8"}
local CRATE_TIERS = {
    {label="学徒", color="b9c9d4"}, {label="熟练（板条箱）", color="82d7ad"},
    {label="专家", color="8cc5ff"}, {label="工匠", color="e3b6fa"},
}
local CRATE_LEVEL_COLORS = {[10]="9ac8a5", [20]="efcf88", [35]="ff9e83"}

local function colored(value, color)
    return "|cff" .. color .. tostring(value) .. "|r"
end

local function itemLabel(name, metadata)
    if metadata and metadata.qualityKnown and C_Item and C_Item.GetItemQualityColor then
        local r, g, b = C_Item.GetItemQualityColor(metadata.quality)
        if r and g and b then
            return colored(name, string.format("%02x%02x%02x", math.floor(r*255+0.5), math.floor(g*255+0.5), math.floor(b*255+0.5)))
        end
    end
    return name
end

local function singleCost(route)
    if route.buyUnavailable or not route.baseCost or not route.materialCost then return nil, nil end
    local cost = route.baseCost+route.materialCost
    return cost, cost/route.reward
end

local function money(value)
    return GetMoneyString(math.ceil(value or 0), true)
end

local function unitMoney(value)
    if value < 1 then return string.format(L["%.4f 铜"], value) end
    return (value ~= math.floor(value) and "≈ " or "") .. money(value)
end

local function integer(text, maximum)
    local value = tonumber(text)
    if value and value == math.floor(value) and value >= 0 and value <= maximum then return value end
end

function View.Create(parent)
    if View.page then return View.page end
    local runtime = ns.MerchantFavor.Runtime
    local writZoneGroups = ns.MerchantFavor.Catalog.writZoneGroups
    local hiddenCrateTiers = {}
    local page = CreateFrame("Frame", nil, parent)
    page:SetAllPoints(parent)
    page.mode, page.number, page.dirty = "favor", 1, true
    page.targets = {favor="100", tickets="100"}
    page.writZoneHidden = {}
    View.page = page
    local function button(text, x, y, width, callback, primary)
        return W.Button(page, L[text], x, y, width, callback, primary, 26)
    end
    local function text(value, x, y, width, color, size)
        return W.Text(page, value, x, y, size or 12, color or W.color.text, width)
    end
    local function position(control,x,y,width)
        control:ClearAllPoints(); control:SetPoint("TOPLEFT",page,"TOPLEFT",x,y)
        if width then control:SetWidth(width) end
    end
    local function clearPreview()
        page.result, page.cacheKey, page.dirty = nil, nil, true
        if page.summary then
            page.summary:ClearAllPoints()
            page.summary:SetPoint("TOPLEFT",page,"TOPLEFT",12,-104)
            page.summary:Show()
        end
        if page.total then page.total:SetText(L["正在更新方案…"]) end
        if page.efficiency then page.efficiency:SetText("") end
        if page.outcome then page.outcome:SetText("") end
        if page.empty then page.empty:Hide() end
        for _, row in ipairs(page.rows or {}) do row:Hide() end
    end
    local function drawerQuoting()
        local purchase = ns.MerchantFavorPurchase
        local drawer = purchase and purchase.Panel and purchase.Panel()
        return drawer and drawer:IsShown() and drawer.quoting
    end
    function page:Invalidate(background)
        if self.planPinned and background then return end
        self.planPinned = nil
        if self.footer then self.footer:SetText(L["点击方案直接采购"]) end
        -- Quote/metadata updates replace the result in place. Changing the goal,
        -- inventory or eligibility still removes a preview that no longer applies.
        local scanning = ns.Market and ns.Market.relatedScan and ns.Market.relatedScan.active
        if background and self.result and not scanning then self.dirty = true else clearPreview() end
        self.revisionToken = (self.revisionToken or 0) + 1
        local token = self.revisionToken
        if scanning then
            if self.total then self.total:SetText(L["正在计算方案…"]) end
            return
        end
        if not self:IsShown() then return end
        C_Timer.After(0.15, function()
            if self:IsShown() and self.revisionToken == token then self:Refresh(true) end
        end)
    end
    function page:SetMode(mode)
        if ns.MerchantFavorPurchase then ns.MerchantFavorPurchase.Hide() end
        self.targets[self.mode] = self.target:GetText()
        if not self.targets[mode] then
            local standing = runtime.Standing()
            local current = standing and tonumber(standing.currentStanding)
            self.targets[mode] = current and tostring(math.min(42000,current+(tonumber(self.targets.favor) or 100))) or ""
            self.repNeedsInitialGoal = current == nil
        end
        self.mode, self.number = mode, 1
        self.settingTarget = true
        self.target:SetText(self.targets[mode])
        self.settingTarget = false
        local rep = mode == "rep"
        local headerX = self.tickets and 320 or 232
        position(self.targetLabel,rep and 220 or headerX,rep and -44 or -14,rep and 104 or 108)
        position(self.target,rep and 328 or (self.tickets and 430 or 350),rep and -36 or -6,rep and 66 or 76)
        position(self.balance,rep and headerX or 12,rep and -14 or -44,rep and (520-headerX) or 320)
        position(self.calculationStatus,rep and 528 or (self.tickets and 518 or 442),-14,rep and 134 or (self.tickets and 144 or 220))
        position(self.bonusLabel,rep and 568 or 504,-44,rep and 102 or 84)
        position(self.bonus,rep and 678 or 592,-36)
        self.grade.menu:Hide()
        self.writZoneFilter.menu:Hide()
        self.writZoneFilter:SetShown(rep)
        self.crateTierFilter.menu:Hide()
        self.crateTierFilter:SetShown(mode == "favor")
        self.grade:SetShown(mode == "rep")
        self.bonus:SetShown(mode == "rep" or mode == "tickets")
        self.bonusLabel:SetShown(mode == "rep" or mode == "tickets")
        self.targetLabel:SetText(mode == "tickets" and L["计划获取奖券"] or mode == "rep" and L["目标声望"] or L["计划获取青睐"])
        W.SetButtonState(self.favor, mode == "favor")
        W.SetButtonState(self.reputation, mode == "rep")
        if self.tickets then W.SetButtonState(self.tickets, mode == "tickets") end
        self:Invalidate()
    end
    function page:SelectPurchase(item)
        if not self.result or not item or not item.route or not ns.MerchantFavorPurchase then return end
        if ns.MerchantFavorPurchase.Select(self, item) then
            self.selectedID, self.planPinned, self.dirty = item.route.id, true, false
            self.revisionToken = (self.revisionToken or 0)+1
            self.purchaseHeading:SetText(L["采购建议"])
            self.footer:SetText(L["计划已锁定；右侧显示实际缺口。"])
            self:Render()
        end
    end
    page.favor = W.Tab(page,L["商人青睐"], 52, -6, 80, function() page:SetMode("favor") end, true,26)
    page.reputation = W.Tab(page,L["商会声望"], 140, -6, 80, function() page:SetMode("rep") end,false,26)
    local hasTickets = ns.clientVersion == "1.60.1" and ns.DarkmoonView ~= nil
    if hasTickets then
        page.tickets = W.Tab(page,L["暗月奖券"],228,-6,80,function() page:SetMode("tickets") end,false,26)
    end
    page.targetLabel = text(L["计划获取青睐"],hasTickets and 320 or 232,-14,108,W.color.text)
    page.balance = text("", 12, -44, 320, W.color.muted)
    page.target = W.Edit(page, hasTickets and 430 or 350, -6, 76, "100")
    page.calculate = button("自动计算",670,-6,108,function()
        if ns.UI.ToggleMarketScan then ns.UI.ToggleMarketScan() end
    end,true)
    page.calculate:SetScript("OnUpdate",function(self,elapsed)
        self.statusElapsed=(self.statusElapsed or 0)+elapsed
        if self.statusElapsed>=0.25 then
            self.statusElapsed=0
            if ns.UI.RefreshScanFooter then ns.UI.RefreshScanFooter() end
        end
    end)
    page.calculationStatus = text(L["尚未计算"],hasTickets and 518 or 442,-14,hasTickets and 144 or 220,W.color.muted,11)
    page.target:SetNumeric(true); page.target:SetMaxLetters(5)
    W.Hint(page.target,L["目标点数"],L["青睐和奖券填写计划新增数量；声望填写最终目标总声望。"])
    page.grade = W.Dropdown(page, 402, -36, 150, {
        {value=0, text=L["手动填写声望"]}, {value=3000, text=L["到友善"]},
        {value=9000, text=L["到尊敬"]}, {value=21000, text=L["到崇敬"]},
        {value=42000, text=L["到崇拜"]},
    }, function(value)
        page.standingGoal = value > 0 and value or nil
        if value > 0 then
            page.repNeedsInitialGoal = nil
            page.settingTarget = true; page.target:SetText(tostring(value)); page.settingTarget = false
            page.targets.rep = tostring(value)
        end
        page:Invalidate()
    end, {height=26})
    page.grade:SetValue(0)
    page.bonusLabel = text(L["声望加成 %"], 504, -44, 84)
    page.bonus = W.Edit(page, 592, -36, 50, tostring(runtime.repBonus or 0))
    page.bonus:SetNumeric(true); page.bonus:SetMaxLetters(2)
    W.Hint(page.bonus, L["声望加成"], L["填写实际生效的加成（0–10%）；校正奖励按最终实得点数计算。"])
    local function refreshFilter(control, selected, total, allLabel, countLabel)
        control.label:SetText(selected == total and allLabel or string.format(countLabel, selected, total))
        page.number = 1
        GameTooltip:Hide()
        page:Render()
    end
    local tierOptions = {
        {value="all", text=L["全选"]},
        {value="none", text=L["清空选择"]},
    }
    for tier, info in ipairs(CRATE_TIERS) do
        tierOptions[#tierOptions+1] = {value=tier, text=colored(L[info.label],info.color)}
    end
    local allTiersLabel = L["熟练度 · 全部"]
    page.crateTierFilter = W.Dropdown(page, 350, -36, 168, tierOptions, function(value)
        if value == "all" or value == "none" then
            local hide = value == "none" or nil
            for tier=1,#CRATE_TIERS do hiddenCrateTiers[tier] = hide end
        else
            hiddenCrateTiers[value] = not hiddenCrateTiers[value] or nil
        end
        local selected = 0
        for tier=1,#CRATE_TIERS do
            if not hiddenCrateTiers[tier] then selected = selected+1 end
        end
        refreshFilter(page.crateTierFilter,selected,#CRATE_TIERS,allTiersLabel,L["熟练度 · %d/%d"])
    end, {height=26, rowHeight=20, menuFontSize=12, placeholder=allTiersLabel,
        isChecked=function(option) return type(option.value) == "number" and not hiddenCrateTiers[option.value] end})
    local zoneOptions = {
        {value="all", text=L["全选"]},
        {value="none", text=L["清空选择"]},
    }
    local writZones = {UNKNOWN_ZONE}
    local groupRows = 0
    for index, group in ipairs(writZoneGroups) do
        zoneOptions[#zoneOptions+1] = {value="group"..index, zones=group.zones, text=colored(L[group.label],"e1c594")}
        groupRows = math.max(groupRows,#group.zones)
    end
    for index=1,groupRows do
        for _, group in ipairs(writZoneGroups) do
            local zone = group.zones[index]
            if zone then
                writZones[#writZones+1] = zone
                zoneOptions[#zoneOptions+1] = {value=zone.id, text=colored(L[zone.label],zone.color), indent=12}
            else
                zoneOptions[#zoneOptions+1] = {value="spacer", text="", spacer=true}
            end
        end
    end
    zoneOptions[#zoneOptions+1] = {value=UNKNOWN_ZONE.id, text=colored(L[UNKNOWN_ZONE.label], UNKNOWN_ZONE.color)}
    local zoneCount = #writZones
    local allZonesLabel = L["区域 · 全部"]
    local function zoneChecked(option)
        if option.zones then
            for _, zone in ipairs(option.zones) do
                if page.writZoneHidden[zone.id] then return false end
            end
            return true
        end
        return type(option.value) == "number" and not page.writZoneHidden[option.value]
    end
    page.writZoneFilter = W.Dropdown(page, 12, -36, 168, zoneOptions, function(value,option)
        if option.zones then
            local hide = zoneChecked(option) or nil
            for _, zone in ipairs(option.zones) do page.writZoneHidden[zone.id] = hide end
        elseif value == "all" or value == "none" then
            local hide = value == "none" or nil
            for _, zone in ipairs(writZones) do page.writZoneHidden[zone.id] = hide end
        else
            page.writZoneHidden[value] = not page.writZoneHidden[value] or nil
        end
        local selected = 0
        for _, zone in ipairs(writZones) do
            if not page.writZoneHidden[zone.id] then selected = selected+1 end
        end
        refreshFilter(page.writZoneFilter,selected,zoneCount,allZonesLabel,L["区域 · %d/%d"])
    end, {height=26, rowHeight=20, menuFontSize=12, columns=2, isChecked=zoneChecked, placeholder=allZonesLabel})
    local summary = CreateFrame("Frame",nil,page)
    summary:SetSize(766,24)
    page.summary=summary
    page.total = W.Text(summary, "", 0, 0, 14, W.color.gold, 280)
    page.efficiency = W.Text(summary, "", 290, 0, 14, W.color.accent, 210)
    page.outcome = W.Text(summary, "", 512, -2, 12, W.color.text, 254)
    page.itemHeading = text(L["箱子／文书 · 单份材料"],20,-78,230,W.color.muted)
    page.purchaseHeading = text(L["采购建议"],656,-78,118,W.color.muted)
    page.costHeading = text(L["单箱费用"],266,-78,88,W.color.muted)
    page.materialHeading = text(L["填充费用"],360,-78,88,W.color.muted)
    page.rewardHeading = text(L["单箱青睐"],456,-78,88,W.color.muted)
    page.unitHeading = text(L["每青睐"],552,-78,96,W.color.gold)
    page.rows = {}
    page.empty = text("", 24, -184, 740, W.color.muted)
    local function scrollPage(_,delta)
        if not page.result or delta==0 then return end
        GameTooltip:Hide()
        page.number=page.number+(delta>0 and -1 or 1)
        page:Render()
    end
    local function wheel(control)
        control:EnableMouseWheel(true); control:SetScript("OnMouseWheel",scrollPage)
    end
    page.listArea=CreateFrame("Frame",nil,page)
    page.listBackground=W.Surface(page,8,-68,774,360,"inset")
    page.listBackground:SetFrameLevel(page:GetFrameLevel()); page.listBackground:EnableMouse(false)
    page.listArea:SetPoint("TOPLEFT",page,"TOPLEFT",12,-94)
    page.listArea:SetSize(766,334); page.listArea:EnableMouse(true); wheel(page.listArea)
    local function createRow()
        local row = W.ListRow(page, 12, -66, 766, 34, function(self, mouse)
            if mouse == "RightButton" and self.data and page.mode ~= "tickets" then page:Correct(self.data.entry)
            else page:SelectPurchase(self.data) end
        end)
        row:SetFrameLevel(page.listArea:GetFrameLevel()+1)
        wheel(row)
        row.recommendationFill=row:CreateTexture(nil,"BACKGROUND",nil,1)
        row.recommendationFill:SetAllPoints()
        row.recommendationFill:SetColorTexture(0.12,0.55,0.24,0.16)
        row.recommendationMark=row:CreateTexture(nil,"ARTWORK")
        row.recommendationMark:SetPoint("TOPLEFT",row,"TOPLEFT",0,0)
        row.recommendationMark:SetPoint("BOTTOMLEFT",row,"BOTTOMLEFT",0,0)
        row.recommendationMark:SetWidth(3)
        row.recommendationMark:SetColorTexture(0.4,0.88,0.57,1)
        row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        row.icon = W.Icon(row, 4, -2, 28, function(_, mouse)
            if mouse == "RightButton" and row.data and page.mode ~= "tickets" then page:Correct(row.data.entry)
            else page:SelectPurchase(row.data) end
        end)
        row.name = W.Text(row, "", 38, -1, 13, W.color.text, 208)
        row.materialIcon = W.Icon(row, 38, -17, 14)
        wheel(row.icon); wheel(row.materialIcon)
        row.detail = W.Text(row, "", 56, -18, 11, W.color.text, 190)
        row.tagTop = W.Text(row, "", 246, -2, 10, W.color.muted)
        row.tagTop:ClearAllPoints(); row.tagTop:SetPoint("TOPRIGHT",row,"TOPLEFT",246,-2)
        row.tagTop:SetJustifyH("RIGHT"); row.tagTop:Hide()
        row.tagBottom = W.Text(row, "", 246, -18, 10, W.color.muted)
        row.tagBottom:ClearAllPoints(); row.tagBottom:SetPoint("TOPRIGHT",row,"TOPLEFT",246,-18)
        row.tagBottom:SetJustifyH("RIGHT"); row.tagBottom:Hide()
        row.purchase = W.Text(row, "", 644, -1, 12, W.color.warning, 118)
        row.owned = W.Text(row, "", 644, -18, 11, W.color.tip, 118)
        row.cost = W.Text(row, "", 254, -9, 12, W.color.gold, 88)
        row.materialCost = W.Text(row, "", 348, -9, 12, W.color.gold, 88)
        row.reward = W.Text(row, "", 444, -9, 13, W.color.bull, 88)
        row.unit = W.Text(row, "", 540, -9, 12, W.color.gold, 96)
        local function showSummary(owner)
            local item = row.data
            if not item then return end
            if page.mode == "tickets" then return ns.DarkmoonView.Tooltip(row,owner) end
            GameTooltip:SetOwner(owner, "ANCHOR_NONE")
            GameTooltip:ClearAllPoints()
            GameTooltip:SetPoint("TOPLEFT",row,"BOTTOMLEFT",32,-2)
            GameTooltip:SetText(item.name or runtime.Name(item.entry.id),1,1,1)
            if item.zone then GameTooltip:AddLine(colored(L[item.zone.label],item.zone.color)) end
            local route = item.route
            if route then
                local count = item.quantity or 1
                local cost, unitCost = singleCost(route)
                local owned = (item.ownedBank or 0)+(item.ownedBags or 0)+(item.ownedPending or 0)
                if not item.quantity then owned = math.min(count,route.ownedCount or 0) end
                GameTooltip:AddDoubleLine(L["交付份数"],tostring(count),0.4,1,0.6,0.4,1,0.6)
                GameTooltip:AddDoubleLine(L["预计获得"],tostring(route.reward*count).." "..
                    (page.mode=="rep" and L["声望"] or L["青睐"]),0.4,1,0.6,0.4,1,0.6)
                GameTooltip:AddDoubleLine(page.mode=="rep" and L["单文书费用"] or L["单箱费用"],
                    route.buyUnavailable and "—" or money(route.baseCost),1,1,1,1,1,1)
                GameTooltip:AddDoubleLine(L["填充费用"],money(route.materialCost),1,1,1,1,1,1)
                GameTooltip:AddDoubleLine(L["单份合计"],cost and money(cost) or "—",1,0.82,0.4,1,0.82,0.4)
                GameTooltip:AddDoubleLine(page.mode=="rep" and L["每声望"] or L["每青睐"],unitCost and unitMoney(unitCost) or "—",
                    1,0.82,0.4,1,0.82,0.4)
                if owned>0 then GameTooltip:AddLine(L["库存仅抵扣采购数量"],0.7,0.7,0.7,true) end
                if route.historical then GameTooltip:AddLine(L["价格待更新"],1,0.7,0.2,true)
                elseif route.reference then GameTooltip:AddLine(L["购买前会更新价格"],0.7,0.8,1,true) end
            elseif item.reason then
                GameTooltip:AddLine(L[item.reason],1,0.7,0.2,true)
            end
            GameTooltip:AddLine(L["右键校正奖励"], 0.7, 0.7, 0.7, true)
            GameTooltip:Show()
        end
        for _,owner in ipairs({row,row.icon,row.materialIcon}) do
            owner:SetScript("OnEnter",showSummary)
            owner:SetScript("OnLeave",function() GameTooltip:Hide() end)
        end
        return row
    end
    for index=1,PAGE_ROWS do page.rows[index]=createRow() end
    page.previous = button("上一页", 12, -436, 64, function() page.number = page.number-1; page:Render() end)
    page.next = button("下一页", 136, -436, 64, function() page.number = page.number+1; page:Render() end)
    page.pagination = text("", 86, -444, 46, W.color.muted)
    page.footer = text(L["点击方案直接采购"], 214, -444, 564, W.color.tip, 12)
    function page:Correct(entry)
        if not self.correction then
            local dialog = W.Surface(self, 190, -154, 410, 144, "panel")
            dialog:SetFrameLevel(self:GetFrameLevel()+20); dialog:EnableMouse(true)
            dialog.title = W.Text(dialog, L["校正本次交付实得奖励"], 14, -14, 12, W.color.text, 382)
            W.Text(dialog, L["填 0 恢复默认；未知奖励恢复后不参与计算。"], 14, -38, 10, W.color.muted, 382)
            dialog.input = W.Edit(dialog, 14, -58, 120, "")
            dialog.input:SetNumeric(true); dialog.input:SetMaxLetters(5)
            dialog.apply = W.Button(dialog, L["应用"], 224, -102, 80, function()
                local value = integer(dialog.input:GetText(), 42000)
                if not value then return end
                runtime.rewards[dialog.entry.id] = value > 0 and value or nil
                dialog:Hide(); self:Invalidate()
            end, true)
            dialog.close = W.Button(dialog, L["取消"], 312, -102, 80, function() dialog:Hide() end)
            dialog:SetScript("OnHide", function() dialog.input:ClearFocus() end)
            dialog.input:SetScript("OnEscapePressed", function() dialog:Hide() end)
            self.correction = dialog
        end
        local dialog = self.correction
        dialog.entry = entry
        dialog.input:SetText(tostring(runtime.rewards[entry.id] or entry.reward or 0))
        dialog:Show(); dialog.input:SetFocus(); dialog.input:HighlightText()
    end
    function page:Render()
        if self.mode == "tickets" then return ns.DarkmoonView.Render(self) end
        local result = self.result
        if not result then return end
        local data, planned = {}, {}
        for _, line in ipairs(result.lines or {}) do planned[line.route.id] = line end
        for _, original in ipairs(result.rows or {}) do
            local zone = self.mode == "rep" and (original.entry.zone or UNKNOWN_ZONE) or nil
            local hidden = zone and self.writZoneHidden[zone.id] or self.mode == "favor" and hiddenCrateTiers[original.entry.tier]
            if not hidden then
                local line = planned[original.entry.id]
                local item = {entry=original.entry, name=original.name, route=original.route, reason=original.reason, zone=zone}
                if line then
                    item.route, item.quantity, item.cost = line.route, line.quantity, line.cost
                    item.ownedBags, item.ownedBank, item.ownedPending = line.ownedBags, line.ownedBank, line.ownedPending
                    item.buyQuantity, item.recommended = line.buyQuantity, true
                end
                data[#data+1] = item
            end
        end
        -- Compare complete single deliveries; inventory and plan quantities only
        -- affect the purchasing suggestion, never the market-price columns.
        table.sort(data,function(a,b)
            if a.zone then
                local aGroup, bGroup = a.zone.group or 3, b.zone.group or 3
                if aGroup ~= bGroup then return aGroup < bGroup end
            end
            if (a.route ~= nil) ~= (b.route ~= nil) then return a.route ~= nil end
            if a.route then
                local _, aUnit = singleCost(a.route)
                local _, bUnit = singleCost(b.route)
                aUnit, bUnit = aUnit or math.huge, bUnit or math.huge
                if aUnit ~= bUnit then return aUnit < bUnit end
            end
            return a.entry.id < b.entry.id
        end)
        local capacity=result.ok and PAGE_ROWS or PAGE_ROWS-1
        local pages = math.max(1, math.ceil(#data/capacity))
        self.number = math.max(1, math.min(pages, self.number))
        self.pagination:SetText(self.number .. " / " .. pages)
        W.Enabled(self.previous, self.number > 1); W.Enabled(self.next, self.number < pages)
        local summaryY=-76
        local headingY=result.ok and -76 or summaryY-34
        position(summary,12,summaryY)
        summary:SetShown(not result.ok)
        position(self.itemHeading,20,headingY)
        position(self.costHeading,266,headingY); position(self.materialHeading,360,headingY)
        position(self.rewardHeading,456,headingY); position(self.unitHeading,552,headingY)
        position(self.purchaseHeading,656,headingY)
        if self.ticketTotalHeading then self.ticketTotalHeading:Hide() end
        self.itemHeading:SetWidth(230); self.costHeading:SetWidth(88); self.materialHeading:SetWidth(88)
        self.rewardHeading:SetWidth(88); self.unitHeading:SetWidth(96); self.purchaseHeading:SetWidth(118)
        for _,heading in ipairs({self.costHeading,self.materialHeading,self.unitHeading}) do
            heading:SetJustifyH("RIGHT")
        end
        self.rewardHeading:SetJustifyH("LEFT"); self.purchaseHeading:SetJustifyH("LEFT")
        local startY=headingY-23
        self.empty:SetShown(#data==0)
        position(self.empty,24,startY-12)
        local emptyText = L["暂无可用方案，请先点击自动计算。"]
        if #(result.rows or {})>0 then
            emptyText = self.mode == "rep" and L["所选区域暂无文书"] or L["所选熟练度暂无板条箱"]
        end
        self.empty:SetText(emptyText)
        self.costHeading:SetText(self.mode == "rep" and L["单文书费用"] or L["单箱费用"])
        self.itemHeading:SetText(L["箱子／文书 · 单份材料"])
        self.materialHeading:SetText(L["填充费用"])
        self.rewardHeading:SetText(self.mode == "rep" and L["单文书声望"] or L["单箱青睐"])
        self.unitHeading:SetText(self.mode == "rep" and L["每声望"] or L["每青睐"])
        self.purchaseHeading:SetText(L["采购建议"])
        local function renderRow(row,item,y)
            if row.ticketTotal then row.ticketTotal:Hide() end
            if row.recipeStatus then row.recipeStatus:Hide() end
            local columns={cost={254,88,"RIGHT"},materialCost={348,88,"RIGHT"},reward={444,88},
                unit={540,96,"RIGHT"},purchase={644,118},owned={644,118}}
            for key,spec in pairs(columns) do
                row[key]:ClearAllPoints(); row[key]:SetPoint("TOPLEFT",row,"TOPLEFT",spec[1],key=="purchase" and -1 or key=="owned" and -18 or -9)
                row[key]:SetWidth(spec[2])
                row[key]:SetJustifyH(spec[3] or "LEFT")
            end
            row.name:SetWidth(208); row.detail:SetWidth(190)
            if row.directChoice then row.directChoice:Hide(); row.craftChoice:Hide() end
            row.name:ClearAllPoints(); row.name:SetPoint("TOPLEFT",row,"TOPLEFT",38,-1)
            row.detail:ClearAllPoints(); row.detail:SetPoint("TOPLEFT",row,"TOPLEFT",56,-18)
            position(row,12,y)
            row.data = item; row:SetShown(item ~= nil)
            local zone = item and item.zone
            local crateTier = item and self.mode == "favor" and CRATE_TIERS[item.entry.tier]
            local topTag, bottomTag
            if zone then
                local group = zone.group and writZoneGroups[zone.group]
                topTag = L[group and group.label or "大陆未确认"]
                bottomTag = colored(L[zone.label],zone.color)
            elseif crateTier then
                local level = item.entry.level
                topTag = colored(L[crateTier.label],crateTier.color)
                bottomTag = colored(string.format(L["需要 %d 级"],level),CRATE_LEVEL_COLORS[level] or crateTier.color)
            end
            row.tagTop:SetShown(topTag ~= nil); row.tagBottom:SetShown(bottomTag ~= nil)
            if topTag then
                row.tagTop:SetText(topTag); row.name:SetWidth(200-row.tagTop:GetStringWidth())
                row.tagBottom:SetText(bottomTag); row.detail:SetWidth(182-row.tagBottom:GetStringWidth())
            end
            W.StyleListRow(row,item and item.entry.id == self.selectedID)
            row.recommendationFill:SetShown(item ~= nil and item.recommended == true)
            row.recommendationMark:SetShown(item ~= nil and item.recommended == true)
            if item then
                local route, count = item.route, item.quantity or 1
                local name = item.name or runtime.Name(item.entry.id)
                local quote = result.prices and result.prices[item.entry.id]
                local metadata = row.icon:SetEntry({itemKey=quote and quote.itemKey or {itemID=item.entry.id}, name=name})
                local shortName = name:gsub("^遭劫的板条箱：%s*", ""):gsub("^遭劫的板条箱:%s*", "")
                    :gsub("^工匠文书：%s*", ""):gsub("^工匠文书:%s*", "")
                row.name:SetText(itemLabel(shortName, metadata))
                if route then
                    local material = route.material
                    local note = ""
                    row.materialIcon:SetShown(material ~= nil)
                    if material then
                        local materialName = runtime.Name(material.itemID, material.itemName)
                        local materialQuote = result.prices and result.prices[material.itemID]
                        local materialMeta = row.materialIcon:SetEntry({
                            itemKey=materialQuote and materialQuote.itemKey or {itemID=material.itemID}, name=materialName})
                        note = itemLabel(materialName, materialMeta) .. " × " .. material.quantity
                    end
                    if route.partialQuote then note = note .. " · " .. colored(L["部分缺价"], "ffbb55") end
                    if route.customReward then note = note .. " · " .. colored(L["已校正"], "62d3ff") end
                    local inventory = route.inventory or {}
                    local purchase = item.buyQuantity
                    if purchase == nil then purchase = (route.ownedCount or 0) > 0 and 0 or count end
                    if item.recommended then
                        row.purchase:SetText(colored(purchase > 0 and string.format(L["计划买 × %d"],purchase)
                            or L["推荐 · 已备齐"], "65df91"))
                    else
                        row.purchase:SetText("")
                    end
                    local stock = {}
                    local bank, bags, pending = item.ownedBank or inventory.bank or 0,
                        item.ownedBags or inventory.bags or 0, item.ownedPending or inventory.pending or 0
                    if bank > 0 then stock[#stock+1] = colored(string.format(L["银行 %d"], bank), "62d3ff") end
                    if bags > 0 then stock[#stock+1] = colored(string.format(L["背包 %d"], bags), "65df91") end
                    if pending > 0 then stock[#stock+1] = colored(string.format(L["待收 %d"], pending), "62d3ff") end
                    if route.buyUnavailable then stock[#stock+1] = colored(L["仅限已有"], "ffbb55") end
                    row.owned:SetText(table.concat(stock, " · "))
                    local _, unitCost = singleCost(route)
                    row.detail:SetText(note); row.cost:SetText(route.buyUnavailable and "—" or money(route.baseCost))
                    row.materialCost:SetText(money(route.materialCost))
                    row.reward:SetText("+" .. tostring(route.reward)); row.unit:SetText(unitCost and unitMoney(unitCost) or "—")
                else
                    row.materialIcon:Hide()
                    row.detail:SetText(colored(L[item.reason or "暂不可用"], "ffbb55"))
                    row.purchase:SetText(""); row.owned:SetText("")
                    row.cost:SetText("—"); row.materialCost:SetText("—"); row.reward:SetText("—"); row.unit:SetText("—")
                end
            end
        end
        for index,row in ipairs(self.rows) do
            renderRow(row,index<=capacity and data[(self.number-1)*capacity+index] or nil,startY-(index-1)*36)
        end
    end
    function page:Refresh(immediate)
        if not self:IsShown() then return end
        if ns.Market and ns.Market.relatedScan and ns.Market.relatedScan.active then
            self:Invalidate(); return
        end
        -- Purchasing changes inventory, not the cost of the selected plan.
        -- The drawer alone tracks fulfilled quantities until an explicit replan.
        if self.planPinned then return end
        if self.mode == "tickets" then return ns.DarkmoonView.Refresh(self,immediate) end
        local standing, currency = runtime.Standing(), runtime.Currency()
        local current = standing and tonumber(standing.currentStanding)
        if self.mode=="rep" and self.repNeedsInitialGoal and current then
            self.targets.rep=tostring(math.min(42000,current+(tonumber(self.targets.favor) or 100)))
            self.settingTarget=true; self.target:SetText(self.targets.rep); self.settingTarget=false
            self.repNeedsInitialGoal=nil
        end
        local goal = integer(self.target:GetText(), 42000)
        local target = goal
        if self.mode=="rep" then target = goal and current and math.max(0,goal-current) or nil end
        local bonus = integer(self.bonus:GetText(), 10)
        local revision = ns.Prices and ns.Prices.Revision and ns.Prices.Revision() or 0
        local inputKey = table.concat({self.mode,tostring(goal),tostring(target),tostring(bonus)}, ":")
        local key = inputKey .. ":" .. tostring(revision)
        if not self.dirty and self.cacheKey == key then return end
        -- The right drawer queries the crate and filler consecutively. Keep the
        -- current lists stable until that pair finishes; its last search/failure
        -- event supplies the normal deferred refresh, without a polling loop.
        if self.result and self.inputKey == inputKey and drawerQuoting() then
            self.dirty, self.pendingKey = true, nil
            return
        end
        if not immediate then
            if not self.dirty or self.pendingKey ~= key then
                self.pendingKey = key; self:Invalidate(self.inputKey == inputKey)
            end
            return
        end
        self.revisionToken = (self.revisionToken or 0)+1
        self.dirty, self.cacheKey, self.inputKey, self.pendingKey = false, key, inputKey, nil
        self.result = nil
        local currencyIcon = currency and tonumber(currency.iconFileID)
        local currencyTexture = currencyIcon and currencyIcon > 0
            and (" |T" .. currencyIcon .. ":15:15:0:0|t") or ""
        self.balance:SetText(self.mode == "rep" and (current and (goal and string.format(L["当前 %d / %d · 还需 %d"],current,goal,target)
            or tostring(current)) or L["无法读取当前声望，请稍后重试。"])
            or (L["当前青睐"] .. ": " .. tostring(currency and currency.quantity or "—") .. currencyTexture))
        if self.mode=="rep" and not current then
            self.total:SetText(L["无法读取当前声望，请稍后重试。"])
            return
        end
        if not target or (self.mode == "rep" and not bonus) then
            self.total:SetText(L["输入无效"])
            self.outcome:SetText(L["还需填写 0–42000；声望加成填写 0–10%"])
            return
        end
        runtime.repBonus = bonus or 0
        local result = runtime.Build(self.mode, target)
        self.result = result
        if result.ok then
            self.total:SetText(L["推荐合计"] .. "  " .. money(result.cost))
            local unit = self.mode == "rep" and L["每声望"] or L["每青睐"]
            self.efficiency:SetText(unit .. "  " .. ((result.reward or 0) > 0 and unitMoney(result.cost/result.reward) or "—"))
            local assumptions = self.mode == "rep" and string.format(L["基础声望 + 手动加成 %d%%；不计首单与概率额外奖励。"], runtime.repBonus)
                or L["不计首单与概率额外奖励。"]
            W.Hint(summary, L["成本说明"], ((result.reward or 0) > 0
                and string.format(L["每点精确成本：%.4f 铜"], result.cost/result.reward) or L["目标已满足，无需采购。"])
                .. "\n" .. L["已有箱子／文书不计购买成本；填充材料按市场价估算，不保证足量在售。"] .. "\n" .. assumptions)
            self.outcome:SetText(string.format(L["获得 %d · %d 次"], result.reward or 0, result.turnins or 0)
                .. (result.reached and "" or (" · " .. colored(L["未能达到目标"], "ffbb55"))))
        else
            self.total:SetText(L["暂无可计算方案"]); self.efficiency:SetText("")
            self.outcome:SetText("")
        end
        self:Render()
    end
    page.target:SetScript("OnTextChanged", function(_,userInput)
        if page.settingTarget or userInput==false then return end
        if page.mode=="rep" then page.repNeedsInitialGoal=nil end
        page.targets[page.mode] = page.target:GetText()
        page.standingGoal = nil; page.grade:SetValue(0); page.number = 1; page:Invalidate()
    end)
    page.bonus:SetScript("OnTextChanged", function() page:Invalidate() end)
    page:SetScript("OnShow", function() page:Refresh(true) end)
    page:SetScript("OnHide", function()
        page.revisionToken = (page.revisionToken or 0)+1
        page.target:ClearFocus(); page.bonus:ClearFocus(); page.grade.menu:Hide(); page.writZoneFilter.menu:Hide()
        page.crateTierFilter.menu:Hide()
        if page.correction then page.correction:Hide() end
        if ns.MerchantFavorPurchase then ns.MerchantFavorPurchase.Hide() end
        GameTooltip:Hide()
    end)
    page:SetMode("favor")
    page:Refresh(true)
    return page
end

function View.Refresh()
    if ns.MerchantFavorPurchase then ns.MerchantFavorPurchase.Refresh() end
    if View.page then View.page:Refresh() end
end

function View.Invalidate(event)
    if View.page and View.page.mode == "tickets" and (event == "professions:changed" or event == "PLAYER_EQUIPMENT_CHANGED") then
        if not View.page.planPinned then View.page:Invalidate(true) end
        return
    end
    if event and event ~= "QUEST_LOG_UPDATE" and event ~= "QUEST_TURNED_IN"
        and event ~= "UPDATE_FACTION" and event ~= "CURRENCY_DISPLAY_UPDATE"
        and event ~= "PLAYER_LEVEL_UP" and event ~= "GET_ITEM_INFO_RECEIVED"
        and event ~= "ITEM_DATA_LOAD_RESULT" and event ~= "market:item_data"
        and event ~= "BAG_UPDATE_DELAYED" and event ~= "BANKFRAME_OPENED" and event ~= "BANKFRAME_CLOSED"
        and event ~= "PLAYERBANKSLOTS_CHANGED" and event ~= "PLAYERREAGENTBANKSLOTS_CHANGED"
        and event ~= "market:related" and event ~= "market:related_complete"
        and event ~= "market:search" and event ~= "market:search_failed" and event ~= "market:scan_complete" then return end
    local background = event == "market:search" or event == "market:search_failed"
        or event == "GET_ITEM_INFO_RECEIVED" or event == "ITEM_DATA_LOAD_RESULT" or event == "market:item_data"
    if View.page then
        local inventory = event == "BAG_UPDATE_DELAYED" or event == "BANKFRAME_OPENED" or event == "BANKFRAME_CLOSED"
            or event == "PLAYERBANKSLOTS_CHANGED" or event == "PLAYERREAGENTBANKSLOTS_CHANGED"
        if View.page.planPinned and (background or inventory or event == "QUEST_LOG_UPDATE") then return end
        View.page:Invalidate(background)
    end
end
