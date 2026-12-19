-- Original bridges to the active auction-house skin; provider code stays with its addon.
local addonName, ns = ... -- luacheck: ignore addonName
local type, ipairs, pcall, setmetatable = type, ipairs, pcall, setmetatable
local globals = _G
local Skins = {}
ns.TabSkins = Skins
local states = setmetatable({}, {__mode = "k"})
local MIN_PADDING, DEFAULT_PADDING, MAX_PADDING = 2, 12, 22

local function SizeCompactTab(button, state)
    if state.sizing then return end
    local data = state.provider and state.provider.name == "EllesmereUI"
        and state.provider.skin.GetFFD(button)
    local label = data and data.label or (button.GetFontString and button:GetFontString()) or button.Text
    if not label then return end
    local measure = label.GetUnboundedStringWidth or label.GetStringWidth
    local width = measure and measure(label)
    if not width or width <= 0 then return end
    state.labelWidth = math.max(40, math.ceil(width))
    width = state.labelWidth + (state.compactPadding or DEFAULT_PADDING)
    if math.abs(button:GetWidth()-width)>0.01 then
        state.sizing = true
        button:SetWidth(width)
        state.sizing = nil
    end
    if state.compactLabel ~= label then
        state.compactLabel = label
        hooksecurefunc(label,"SetText",function() SizeCompactTab(button,state) end)
    end
end

function Skins.FitRow(ownTabs, available, normalGap)
    local width, sized = 0, 0
    for _, button in ipairs(ownTabs) do
        local state = states[button]
        if state and state.labelWidth then
            width = width + state.labelWidth
            sized = sized + 1
        else
            width = width + button:GetWidth()
        end
    end

    if sized == 0 then return normalGap, width + normalGap * #ownTabs <= available end
    local gap = normalGap
    local room = available - width
    -- Share the room between labels and leave an inset at the window edge when it fits.
    local padding = math.floor((room - gap * #ownTabs - 8) / sized)
    if padding < DEFAULT_PADDING then
        gap = math.min(normalGap, 1)
        padding = math.floor((room - gap * #ownTabs - 8) / sized)
    end
    if padding < MIN_PADDING then padding = math.floor((room - gap * #ownTabs) / sized) end
    local fits = padding >= MIN_PADDING
    padding = fits and math.min(padding, MAX_PADDING) or MIN_PADDING

    for _, button in ipairs(ownTabs) do
        local state = states[button]
        if state and state.labelWidth and state.compactPadding ~= padding then
            state.compactPadding = padding
            SizeCompactTab(button, state)
        end
    end
    return gap, fits
end

local function SizeCompactTabs(ownTabs)
    for _,button in ipairs(ownTabs or {}) do
        if button.__EACompactTab then
            local state = states[button] or {}
            states[button] = state
            if not state.compactHooked then
                state.compactHooked = true
                hooksecurefunc(button,"SetText",function() SizeCompactTab(button,state) end)
                hooksecurefunc(button,"SetWidth",function() SizeCompactTab(button,state) end)
            end
            SizeCompactTab(button,state)
        end
    end
end

local function Ellesmere(native)
    local eui = globals.EllesmereUI
    local module = eui and eui._ModuleNS and eui._ModuleNS.EllesmereUIBlizzardSkin
    local skin = module and module.WSkin
    if not (skin and type(skin.Tab) == "function" and type(skin.GetFFD) == "function"
        and type(skin.UpdateAllTabs) == "function" and type(skin.NormalizeTabRow) == "function"
        and type(eui.GetBlizzWindowStyle) == "function") then return end
    if eui.GetBlizzWindowStyle("auctionhouse") == "off" or not skin.GetFFD(native).bg then return end
    return {name = "EllesmereUI", skin = skin, pixels = eui.PP}
end

local function Elv(native)
    local engine = globals.ElvUI and globals.ElvUI[1]
    local settings = engine and engine.private and engine.private.skins and engine.private.skins.blizzard
    if not (settings and settings.enable and settings.auctionhouse and native.backdrop
        and type(engine.GetModule) == "function") then return end
    local ok, skin = pcall(engine.GetModule, engine, "Skins", true)
    if ok and skin and type(skin.HandleTab) == "function" then
        return {name = "ElvUI", skin = skin, gap = -5}
    end
end

local function NDui(native)
    local provider = globals.NDui
    local base, config = provider and provider[1], provider and provider[2]
    local settings = config and config.db and config.db.Skins
    if base and type(base.ReskinTab) == "function" and settings and settings.BlizzardSkins and native.bg then
        -- Native NDui tabs retain Blizzard's -15 anchor and have 8px inset backdrops.
        return {name = "NDui", skin = base, gap = -15}
    end
end
-- EasyAuction 自定义上圆角标签皮肤

local function ApplyRoundedTab(button)
    if button.__EARoundedTab then return end
    button.__EARoundedTab = true

    -- 隐藏原生背景
    for _, region in ipairs({button:GetRegions()}) do
        if region:GetObjectType() == "Texture"
            and region:GetDrawLayer() == "BACKGROUND" then
            region:SetAlpha(0)
        end
    end

    -- 创建矩形纹理
    local function Rect(layer, color, x, y, w, h, right)
        local t = button:CreateTexture(nil, layer)
        if right then
            t:SetPoint("TOPRIGHT", button, "TOPRIGHT", -x, -y)
        else
            t:SetPoint("TOPLEFT", button, "TOPLEFT", x, -y)
        end
        t:SetSize(w, h)
        t:SetColorTexture(unpack(color))
        return t
    end

    local dark = {0.16, 0.13, 0.08, 1}
    local gold = {0.78, 0.58, 0.22, 1}

    -- 圆角背景主体
    local bg = button:CreateTexture(nil, "BACKGROUND")
    bg:SetPoint("TOPLEFT", button, "TOPLEFT", 0, -5)
    bg:SetPoint("BOTTOMRIGHT", button, "BOTTOMRIGHT", 0, 0)
    bg:SetColorTexture(unpack(dark))

    Rect("BACKGROUND", dark, 5, 0, 1, 5)
    local top = button:CreateTexture(nil, "BACKGROUND")
    top:SetPoint("TOPLEFT", button, "TOPLEFT", 5, 0)
    top:SetPoint("TOPRIGHT", button, "TOPRIGHT", -5, 0)
    top:SetHeight(5)
    top:SetColorTexture(unpack(dark))

    -- 左上圆角填充
    Rect("BACKGROUND", dark, 3, 1, 2, 1)
    Rect("BACKGROUND", dark, 2, 2, 3, 1)
    Rect("BACKGROUND", dark, 1, 3, 4, 1)
    Rect("BACKGROUND", dark, 0, 4, 5, 1)

    -- 右上圆角填充
    Rect("BACKGROUND", dark, 3, 1, 2, 1, true)
    Rect("BACKGROUND", dark, 2, 2, 3, 1, true)
    Rect("BACKGROUND", dark, 1, 3, 4, 1, true)
    Rect("BACKGROUND", dark, 0, 4, 5, 1, true)

    -- 金色顶部边框
    local function GoldLine(point1, point2, x1, y1, x2, y2, vertical)
        local t = button:CreateTexture(nil, "BORDER")
        t:SetPoint(point1, button, point1, x1, y1)
        t:SetPoint(point2, button, point2, x2, y2)
        if vertical then
            t:SetWidth(1)
        else
            t:SetHeight(1)
        end
        t:SetColorTexture(unpack(gold))
        return t
    end

    GoldLine("TOPLEFT", "TOPRIGHT", 5, 0, -5, 0, false)

    -- 左上金色弧线
    Rect("BORDER", gold, 3, 0, 2, 1)
    Rect("BORDER", gold, 2, 1, 1, 1)
    Rect("BORDER", gold, 1, 2, 1, 1)
    Rect("BORDER", gold, 0, 3, 1, 2)

    -- 右上金色弧线
    Rect("BORDER", gold, 3, 0, 2, 1, true)
    Rect("BORDER", gold, 2, 1, 1, 1, true)
    Rect("BORDER", gold, 1, 2, 1, 1, true)
    Rect("BORDER", gold, 0, 3, 1, 2, true)

    -- 左右竖边和底边
    GoldLine("TOPLEFT", "BOTTOMLEFT", 0, -5, 0, 0, true)
    GoldLine("TOPRIGHT", "BOTTOMRIGHT", 0, -5, 0, 0, true)
    GoldLine("BOTTOMLEFT", "BOTTOMRIGHT", 0, 0, 0, 0, false)

    button.__EARoundedBackground = bg
end

local function UpdateSelection(button, state)
    local provider = state.provider
    if provider and provider.name == "EllesmereUI" then
        local data = provider.skin.GetFFD(button)
        data.selOverride = state.selected == true
        if data.blizLabel then data.blizLabel:SetTextColor(0, 0, 0, 0) end
        provider.skin.UpdateAllTabs()
    end
end

function Skins.Select(button, selected)
    local state = states[button] or {}
    states[button] = state
    state.selected = selected == true
    UpdateSelection(button, state)
end

-- Call after native layout and again after a deferred AH show: skin addons may load later.
-- A provider owns a tab for this UI session; theme enable/disable changes require /reload.
function Skins.Apply(host, ownTabs)
    local nativeTabs = host and host.Tabs
    local lastNative = nativeTabs and nativeTabs[#nativeTabs]
    if not lastNative or not ownTabs or #ownTabs == 0 then SizeCompactTabs(ownTabs); return "native" end
    local skinReference = host.BuyTab or nativeTabs[1]
    local existing = states[ownTabs[1]]
    local provider = existing and existing.provider or Ellesmere(skinReference) or Elv(skinReference) or NDui(skinReference)
    ----------if not provider then SizeCompactTabs(ownTabs); return "native" end
	if not provider then
    for _, button in ipairs(ownTabs) do
        ApplyRoundedTab(button)
    end
    SizeCompactTabs(ownTabs)
    return "native"
end
    for index, button in ipairs(ownTabs) do
        local state = states[button] or {}        states[button] = state
        if not state.provider then
            if provider.name == "EllesmereUI" then
                provider.skin.Tab(button)
            elseif provider.name == "ElvUI" then
                provider.skin:HandleTab(button)
            elseif not button.bg then
                provider.skin.ReskinTab(button)
            end
            state.provider = provider
        end
        UpdateSelection(button, state)
        -- Keep all positions owned by EasyAuction, never re-anchor native tabs.
        button:ClearAllPoints()
        button:SetPoint("LEFT", ownTabs[index - 1] or lastNative, "RIGHT", provider.gap or 1, 0)
    end
    if provider.name == "EllesmereUI" then
        provider.skin.NormalizeTabRow(ownTabs)
        local first = ownTabs[1]
        local pixels, scale = provider.pixels, first:GetEffectiveScale()
        local gap = pixels and pixels.mult or 1
        if pixels and pixels.perfect and scale and scale > 0.1 and scale < 10 then gap = pixels.perfect / scale end
        first:ClearAllPoints()
        first:SetPoint("LEFT", lastNative, "RIGHT", gap, 0)
        SizeCompactTabs(ownTabs)
        return provider.name, gap
    end
    SizeCompactTabs(ownTabs)
    return provider.name, provider.gap or 1
end
