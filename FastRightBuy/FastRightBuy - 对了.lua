
local addonName = ...

FastRightBuyDB = FastRightBuyDB or {}

if FastRightBuyDB.enabled == nil then
    FastRightBuyDB.enabled = false
end

local button
local waiting = false
local rightClickRegistered = false

-- 创建右键购买开关
local function CreateBuyToggle()
    local ah = AuctionHouseFrame
    local parent = ah
        and ah.ItemBuyFrame
        and ah.ItemBuyFrame.BidFrame

    if not parent then
        return false
    end

    if button then
        button:ClearAllPoints()
        button:SetPoint("LEFT", parent, "LEFT", 4, 0)
        button:Show()
        return true
    end

    button = CreateFrame(
        "CheckButton",
        "FastRightBuyToggle",
        UIParent,
        "UICheckButtonTemplate"
    )

    button:SetSize(24, 24)
    button:SetPoint("LEFT", parent, "LEFT", 4, 0)
    button:SetFrameStrata("DIALOG")

    button.Text:SetText("右键一键购买")
    button.Text:ClearAllPoints()
    button.Text:SetPoint("LEFT", button, "RIGHT", 2, 0)

    button:SetChecked(FastRightBuyDB.enabled)

    button:SetScript("OnClick", function(self)
        FastRightBuyDB.enabled = self:GetChecked() and true or false
    end)

    button:Show()
    return true
end

-- 处理普通拍卖物品列表的右键
local function OnAuctionRowClick(self, mouseButton)
    if mouseButton ~= "RightButton" then
        return
    end

    if not FastRightBuyDB.enabled then
        return
    end

    -- 按住 Shift / Ctrl / Alt 时不触发
    if IsModifierKeyDown() then
        return
    end

    local data = self.rowData
    if not data then
        return
    end

    local auctionID = data.auctionID
    local buyoutAmount = data.buyoutAmount

    -- 没有一口价的不购买
    if not auctionID or not buyoutAmount or buyoutAmount <= 0 then
        return
    end

    if not C_AuctionHouse
        or type(C_AuctionHouse.PlaceBid) ~= "function" then
        return
    end

    C_AuctionHouse.PlaceBid(auctionID, buyoutAmount)
end

-- 给拍卖行物品行安装右键事件
local function InstallRightClickHook()
    if rightClickRegistered then
        return true
    end

    local ah = AuctionHouseFrame
    local scrollBox = ah
        and ah.ItemBuyFrame
        and ah.ItemBuyFrame.ItemList
        and ah.ItemBuyFrame.ItemList.ScrollBox

    if not scrollBox
        or not ScrollUtil
        or type(ScrollUtil.RegisterAlternateRowBehavior) ~= "function" then
        return false
    end

    ScrollUtil.RegisterAlternateRowBehavior(
        scrollBox,
        function(row)
            if not row or row.FastRightBuyHooked then
                return
            end

            row:RegisterForClicks("LeftButtonup", "RightButtonUp")
            row:HookScript("OnClick", OnAuctionRowClick)

            row.FastRightBuyHooked = true
        end
    )

    rightClickRegistered = true
    return true
end

-- 拍卖行事件
local frame = CreateFrame("Frame")

frame:RegisterEvent("AUCTION_HOUSE_SHOW")
frame:RegisterEvent("AUCTION_HOUSE_CLOSED")

frame:SetScript("OnEvent", function(self, event)
    if event == "AUCTION_HOUSE_SHOW" then
        waiting = true

    elseif event == "AUCTION_HOUSE_CLOSED" then
        waiting = false

        if button then
            button:Hide()
        end
    end
end)

-- 等待拍卖行框架和物品列表初始化
frame:SetScript("OnUpdate", function(self)
    if not waiting then
        return
    end

    local toggleReady = CreateBuyToggle()
    local hookReady = InstallRightClickHook()

    if toggleReady and hookReady then
        waiting = false
    end
end)
