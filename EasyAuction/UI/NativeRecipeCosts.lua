-- Display estimates on the Blizzard crafting page and its recycled recipe rows.
local addonName, ns = ...
local L, W = ns.L, ns.Widgets
local Costs, Engine = ns.NativeRecipeCosts, ns.ProfessionEngine
local UI = {}
ns.NativeRecipeCostsUI = UI

local page, form, box, summary, pending, revision, priceRevision
local rowProfit, estimates = {}, {}

local function enabled(key)
    return Engine.Setting(key, true)
end

local function money(amount, signed)
    if amount == nil then return L["缺价"] end
    local magnitude = math.floor(math.abs(amount))
    local value = GetMoneyString(magnitude, true)
    if amount < 0 then return "|cffff6868-" .. value .. "|r" end
    if signed and magnitude > 0 then return "|cff73df88+" .. value .. "|r" end
    return value
end

local function createSummary()
    summary = CreateFrame("Frame", nil, form)
    summary:SetSize(300, 48)
    summary.cost = W.Text(summary, "", 0, 0, 12, W.color.gold)
    summary.profit = W.Text(summary, "", 0, 0, 12, W.color.gold)
    local materials = CreateFrame("Button", nil, summary)
    materials:SetSize(296, 16)
    materials.label = W.Text(materials, "", 0, 0, 12, W.color.gold)
    materials:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(L["材料成本"])
        for _, material in ipairs(self.entries or {}) do
            local name = material.itemID and Engine.ItemName(material.itemID) or L["未定价材料"]
            GameTooltip:AddDoubleLine(name .. " ×" .. material.quantity, money(material.total), 1, 1, 1, 1, 1, 1)
        end
        GameTooltip:Show()
    end)
    materials:SetScript("OnLeave", function() GameTooltip:Hide() end)
    summary.materials = materials
end

local function anchorSummary(height)
    local bottom
    local function consider(frame)
        local edge = frame and frame:IsShown() and frame:GetBottom()
        if edge and (not bottom or edge < bottom) then bottom = edge end
    end
    consider(form.Reagents)
    consider(form.OptionalReagents)
    consider(form.FinishingReagents)
    consider(_G.AuctionatorCraftingInfoProfessionsFrame)
    summary:ClearAllPoints()
    local formBottom = form:GetBottom()
    local quality = form.AllocateBestQualityCheckbox
    local footer = quality and quality:IsShown() and 84 or 46
    if bottom and formBottom and bottom - formBottom >= height + footer + 6 then
        summary:SetPoint("TOPLEFT", form, "BOTTOMLEFT", 28, bottom - formBottom - 6)
    else
        summary:SetPoint("BOTTOMLEFT", form, "BOTTOMLEFT", 28, footer)
    end
end

local function hideDetail()
    if summary then
        summary.materials.entries = nil
        summary:Hide()
    end
end

local function refreshDetail()
    hideDetail()
    local info = form:GetRecipeInfo()
    if not info or not form.recipeSchematic or not form:IsShown() then return end
    local cost, materials, profit = enabled("showNativeCraftCost"), enabled("showNativeReagentCosts"), enabled("showNativeCraftProfit")
    if not (cost or materials or profit) then return end
    local quality = profit and Engine.Call(form.GetOutputOverrideQualityID, form) or nil
    local result = Costs.Calculate(info, form.recipeSchematic, form:GetTransaction(), quality, profit)
    if not result then return end
    if not summary then createSummary() end

    local height = 0
    local function line(widget, label, value, shown)
        widget:SetShown(shown)
        if not shown then return end
        widget:ClearAllPoints()
        widget:SetPoint("TOPLEFT", summary, "TOPLEFT", 0, -height)
        local font = widget.label or widget
        font:SetText(label .. "  " .. value)
        height = height + 16
    end
    line(summary.cost, L["制造成本"], money(result.cost), cost)
    line(summary.profit, L["制造利润"], money(result.profit, true), profit)
    local hasMaterials = materials and #result.materials > 0
    line(summary.materials, L["材料成本"], L["悬停查看明细"], hasMaterials)
    summary.materials.entries = hasMaterials and result.materials or nil
    if height > 0 then
        summary:SetHeight(height)
        anchorSummary(height)
        summary:Show()
    end
end

local function restoreRow(row)
    local state = rowProfit[row]
    if state then
        state.label:Hide()
        if state.width then row.Label:SetWidth(state.width); state.width = nil end
    end
end

local function renderRow(row, node)
    restoreRow(row)
    if not Engine.Setting("showNativeRecipeListProfit", false) or not node or not row.Label or not row.Count then return end
    local data = node:GetData()
    local info = data and data.recipeInfo
    if not info then return end
    info = Engine.Call(Professions and Professions.GetHighestLearnedRecipe, info) or info
    local id = info.recipeID
    if not id then return end
    local estimate = estimates[id]
    if estimate == nil then
        local result = Costs.ForList(info)
        estimate = result and result.profit or false
        estimates[id] = estimate
    end
    if estimate == false then return end
    local state = rowProfit[row]
    if not state then
        state = {label = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")}
        state.label:Hide()
        rowProfit[row] = state
    end
    local right = row.LockedIcon and row.LockedIcon:IsShown() and row.LockedIcon or nil
    local text = state.label
    text:ClearAllPoints()
    text:SetPoint("RIGHT", right or row, right and "LEFT" or "RIGHT", -6, 0)
    text:SetText(money(estimate, true))
    local indent = row.SkillUps and row.SkillUps:GetWidth() or 26
    local countWidth = row.Count:IsShown() and row.Count:GetStringWidth() or 0
    local free = row:GetWidth() - indent - (right and right:GetWidth() or 0) - countWidth - text:GetStringWidth() - 20
    if free < 24 then return end
    state.width = row.Label:GetWidth()
    row.Label:SetWidth(math.min(state.width, free))
    text:Show()
end

local function refresh()
    if not page or not page:IsVisible() then return end
    local prices = ns.Prices.Revision()
    if revision ~= Engine.revision or priceRevision ~= prices then
        estimates = {}
        revision, priceRevision = Engine.revision, prices
    end
    refreshDetail()
    if box then box:ForEachFrame(renderRow) end
end

local function schedule()
    if pending then return end
    pending = true
    C_Timer.After(0, function()
        pending = nil
        refresh()
    end)
end

function UI.OnChange(event)
    if not page or not page:IsVisible() then return end
    if event == "professions:settings" or event == "professions:import" then
        estimates = {}
        refresh()
    elseif revision ~= Engine.revision or priceRevision ~= ns.Prices.Revision() then
        schedule()
    end
end

function UI.Install(crafting)
    if page then return end
    page, form = crafting, crafting.SchematicForm
    hooksecurefunc(form, "Init", function()
        hideDetail()
        schedule()
    end)
    local events = ProfessionsRecipeSchematicFormMixin and ProfessionsRecipeSchematicFormMixin.Event
    if events then
        form:RegisterCallback(events.AllocationsModified, schedule, UI)
        form:RegisterCallback(events.UseBestQualityModified, schedule, UI)
    end
    if type(form.statsChangedHandler) == "function" then hooksecurefunc(form, "statsChangedHandler", schedule) end
    local scrollBox = crafting.RecipeList and crafting.RecipeList.ScrollBox
    local scrollEvents = ScrollBoxListMixin and ScrollBoxListMixin.Event
    if scrollBox and scrollEvents then
        box = scrollBox
        box:RegisterCallback(scrollEvents.OnInitializedFrame, function(_, row, node)
            local state = rowProfit[row]
            if state then state.width = nil end -- Blizzard just sized the label for the new recipe.
            renderRow(row, node)
        end, UI)
        box:RegisterCallback(scrollEvents.OnReleasedFrame, function(_, row) restoreRow(row) end, UI)
    end
    page:HookScript("OnShow", function()
        estimates = {}
        schedule()
    end)
    page:HookScript("OnHide", hideDetail)
    local auctionator = _G.Auctionator
    local api = auctionator and not auctionator.EasyAuctionCompat and auctionator.API and auctionator.API.v1
    if api then
        Engine.Call(api.RegisterForDBUpdate, addonName, function()
            estimates = {}
            if page:IsVisible() then schedule() end
        end)
    end
    schedule()
end
