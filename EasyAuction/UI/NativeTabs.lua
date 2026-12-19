-- Original native AH integration; keep Blizzard's tab registry untouched.
-- luacheck: read globals CreateFrame hooksecurefunc C_Timer
-- luacheck: read globals PanelTemplates_SelectTab PanelTemplates_DeselectTab PanelTemplates_TabResize
local addonName, ns = ... -- luacheck: ignore addonName
local CreateFrame, hooksecurefunc, C_Timer = CreateFrame, hooksecurefunc, C_Timer
local PanelTemplates_SelectTab, PanelTemplates_DeselectTab = PanelTemplates_SelectTab, PanelTemplates_DeselectTab
local PanelTemplates_TabResize, ipairs, pairs = PanelTemplates_TabResize, ipairs, pairs
local L = ns.L
local Native = {}
ns.NativeTabs = Native
local host, content, activeTab
local buttons, labels = {}, {buy = L["闪购"], sell = L["标签：闪卖"], assistant = L["专业助手"],
    merchant = L["贸易局"], gear = L["装备助手"], settings = L["设置"], about = L["关于"]}
local orderedButtons = {}
-- 检查按钮实际使用的纹理
local function InspectButton(button)
    if not button then return end

    -- print("===== 按钮详细信息 =====")
    -- print("名称:", button:GetName())

    local parent = button:GetParent()
    -- print("父级对象:", parent)
    -- print("父级名称:", parent and parent:GetName() or "匿名Frame")

    for index, region in ipairs({button:GetRegions()}) do
        local objectType = region:GetObjectType()

        -- print("区域:", index, objectType)

        if objectType == "Texture" then
    local texture = region:GetTexture()

    -- print("  纹理:", texture)
    -- print("  图层:", region:GetDrawLayer())
    -- print("  显示:", region:IsShown())
    -- print("  宽度:", region:GetWidth())
    -- print("  高度:", region:GetHeight())

    if region.GetAtlas then
        -- print("  Atlas:", region:GetAtlas())
    end

    if region.GetTextureFileID then
        -- print("  FileID:", region:GetTextureFileID())
    end
        elseif objectType == "FontString" then
            -- print("  文字:", region:GetText())
        end
    end

    -- print("========================")
end
local icons = {buy="INV_Misc_Bag_10", sell="INV_Misc_Coin_01", assistant="INV_Misc_Book_09",
    merchant="INV_Crate_01", gear="INV_Helmet_03", settings="Trade_Engineering", about="INV_Misc_Note_01", deals="INV_Misc_Coin_02"}
local displayMode = {"EasyAuctionPage"}
local selectionRevision = 0

-- 中文注释：将原有按钮移动到拍卖行窗口顶部
local function LayoutTabs()

    if not host or not buttons.buy then return end

    -- 保留原有按钮皮肤
    if ns.TabSkins then
        Native.skin = ns.TabSkins.Apply(host, orderedButtons)
    end

    local previous = nil

    -- 直接移动原有按钮，不重新创建按钮
    for _, button in ipairs(orderedButtons) do

        button:ClearAllPoints()

        if not previous then

            -- 第一个按钮放在拍卖行窗口左上方
            button:SetPoint(
                "BOTTOMLEFT",
                host,
                "TOPLEFT",
                140,
                4
            )

        else

            -- 其他按钮依次排列在右边
            button:SetPoint(
                "LEFT",
                previous,
                "RIGHT",
                3,
                0
            )

        end

        button:Show()
        previous = button

    end
end

local function ClearSelection()
    activeTab = nil
    if ns.UI and ns.UI.HideDetails then ns.UI.HideDetails() end
    if content then content:Hide() end
    if ns.UI and ns.UI.RefreshScanFooter then ns.UI.RefreshScanFooter() end
    for key, button in pairs(buttons) do
        if key then
            PanelTemplates_DeselectTab(button)
            if ns.TabSkins then ns.TabSkins.Select(button, false) end
        end
    end
end

local function DefaultOnOpen()
    -- 拍卖行打开时，显示所有自定义按钮
    for _, button in ipairs(orderedButtons) do
        button:Show()
    end

    LayoutTabs()

    local revision = selectionRevision
    LayoutTabs()
    local revision = selectionRevision
    C_Timer.After(0, function()
        if host and host:IsShown() and ns.ready and ns.open and revision == selectionRevision then
            LayoutTabs()
            Native.Activate("buy")
        end
    end)
    -- Skin modules can finish their own deferred auction-house setup after ours.
    for _, delay in ipairs({0.1, 0.5, 1}) do
        C_Timer.After(delay, function()
            if host and host:IsShown() then LayoutTabs() end
        end)
    end
end

function Native.Attach(contentFrame)
    local auctionHouse = _G.AuctionHouseFrame
    if not auctionHouse or not contentFrame then return false end
    if host == auctionHouse then
        if content ~= contentFrame then return false end
        content:SetParent(host)
        LayoutTabs()
        return true
    end
    host, content = auctionHouse, contentFrame
    content:SetParent(host)
    host.EasyAuctionPage = content
    content:Hide()
    -- The inherited template registers itself in parent.Tabs during creation.
    -- Isolate that registry so Blizzard's display-mode indexes stay unchanged.
   -- 使用全屏容器，允许按钮显示在拍卖行窗口外面
local tabBar = CreateFrame("Frame", nil, UIParent)
tabBar:SetAllPoints(UIParent)
tabBar:SetFrameStrata("DIALOG")
    -- Keep all custom tabs on the native row, directly after Blizzard's tabs.
    local tabOrder = {"buy", "sell", "assistant", "merchant", "settings", "about"}
    local hasDeals = ns.AuctionDeals and ns.AuctionDeals.IsEnabled()
    local hasGear = ns.GearAssistant ~= nil
    if hasDeals then
        tabOrder[7] = "deals"
        labels.deals = L["小钱钱"]
    end
    if hasGear then table.insert(tabOrder, 4, "gear") end
    local previous
    for index, key in ipairs(tabOrder) do
        ----local button = CreateFrame("Button", "EasyAuctionNativeTab" .. index, tabBar, "PanelTabButtonTemplate")  -----------------PanelTabButtonTemplate-----EasyAuctionNativeTab------AuctionHouseFrameTabTemplate
  ----------------------------------------------------------------------------------    
local button = CreateFrame(
    "Button",
    "EasyAuctionNativeTab" .. index,
    tabBar,
    "AuctionHouseFrameTabTemplate"
)
InspectButton(button)
------------------------------------------------------------------------------------------
	  buttons[key] = button
        orderedButtons[index] = button
        button.__EACompactTab = hasGear or hasDeals or key == "assistant" or key == "merchant"
        -- Inline textures survive providers that replace the original FontString.
        button:SetText("|TInterface\\Icons\\" .. icons[key] .. ":14:14:0:0|t" .. labels[key])
		-- 中文注释：按钮文字保持原样
-- 圆角外观由按钮皮肤模块负责
button:SetClipsChildren(true)
        PanelTemplates_TabResize(button, key == "assistant" and -8 or 8, nil, 52)
        if previous then
            button:SetPoint("TOPLEFT", previous, "TOPRIGHT", 3, 0)
        end
        button:SetScript("OnClick", function() Native.Activate(key) end)
        PanelTemplates_DeselectTab(button)
        previous = button
    end
    LayoutTabs()
    hooksecurefunc(host, "SetDisplayMode", function(_, mode)
        if mode ~= displayMode then ClearSelection() end
    end)
    host:HookScript("OnShow", DefaultOnOpen)
    host:HookScript("OnSizeChanged", LayoutTabs)
    host:HookScript("OnHide", function()

    -- 拍卖行关闭时，隐藏所有自定义按钮
    for _, button in ipairs(orderedButtons) do
        button:Hide()
    end

    selectionRevision = selectionRevision + 1
    ClearSelection()
end)
    if host:IsShown() then DefaultOnOpen() end
    return true
end

function Native.Activate(key)
    local requested=key
    if key=="price" then
        key=buttons.deals and "deals" or "assistant"
    end
    if not host or not buttons[key] or not host:IsShown() then return false end
    selectionRevision = selectionRevision + 1
    host:SetDisplayMode(displayMode)
    for index, button in ipairs(host.Tabs or {}) do
        if index then PanelTemplates_DeselectTab(button) end
    end
    for tab, button in pairs(buttons) do
        if tab == key then PanelTemplates_SelectTab(button) else PanelTemplates_DeselectTab(button) end
        if ns.TabSkins then ns.TabSkins.Select(button, tab == key) end
    end
    activeTab = key
    host:SetTitle("EasyAuction · " .. labels[key])
    content:Show()
    ns.UI.SelectTab(requested)
    return true
end

function Native.IsActive()
    return ns.open == true and host ~= nil and host:IsShown() and activeTab ~= nil
        and host:GetDisplayMode() == displayMode
end

local skinEvents = CreateFrame("Frame")
skinEvents:RegisterEvent("ADDON_LOADED")
skinEvents:SetScript("OnEvent", function()
    if host and host:IsShown() then C_Timer.After(0, LayoutTabs) end
end)
