
local addonName = ...

FastRightBuyDB = FastRightBuyDB or {}

if FastRightBuyDB.enabled == nil then
    FastRightBuyDB.enabled = false
end

if FastRightBuyDB.vendorPriceEnabled == nil then
    FastRightBuyDB.vendorPriceEnabled = false
end

local button
local vendorButton
local waiting = false
local rightClickRegistered = false

-- 创建购买开关和商店价格保护开关
local function CreateBuyToggle()
    local ah = AuctionHouseFrame
    local parent = ah
        and ah.ItemBuyFrame
        and ah.ItemBuyFrame.BidFrame

    if not parent then
        return false
    end

    if not button then
        button = CreateFrame(
            "CheckButton",
            "FastRightBuyToggle",
            UIParent,
            "UICheckButtonTemplate"
        )

        button:SetSize(24, 24)
        button:SetFrameStrata("DIALOG")

        button.Text:SetText("右键一键购买")
        button.Text:ClearAllPoints()
        button.Text:SetPoint("LEFT", button, "RIGHT", 2, 0)

        button:SetChecked(FastRightBuyDB.enabled)

        button:SetScript("OnClick", function(self)
            FastRightBuyDB.enabled =
                self:GetChecked() and true or false
        end)
    end

    if not vendorButton then
        vendorButton = CreateFrame(
            "CheckButton",
            "FastRightBuyVendorToggle",
            UIParent,
            "UICheckButtonTemplate"
        )

        vendorButton:SetSize(24, 24)
        vendorButton:SetFrameStrata("DIALOG")

        vendorButton.Text:SetText("超商店价不买")
        vendorButton.Text:ClearAllPoints()
        vendorButton.Text:SetPoint(
            "LEFT",
            vendorButton,
            "RIGHT",
            2,
            0
        )

        vendorButton:SetChecked(FastRightBuyDB.vendorPriceEnabled)

        vendorButton:SetScript("OnClick", function(self)
            FastRightBuyDB.vendorPriceEnabled =
                self:GetChecked() and true or false
        end)
    end

    -- 保留已经验证成功的原按钮位置
    button:ClearAllPoints()
    button:SetPoint("LEFT", parent, "LEFT", 4, 0)
    button:Show()

    -- 新开关放在原开关文字右侧
    vendorButton:ClearAllPoints()
    vendorButton:SetPoint(
        "LEFT",
        button.Text,
        "RIGHT",
        8,
        0
    )
    vendorButton:Show()

    return true
end

-- 读取物品商店售价和最大堆叠数量
local function GetVendorInfo(itemID)
    if not itemID
        or not C_Item
        or type(C_Item.GetItemInfo) ~= "function" then
        return nil, nil
    end

    local success, maxStack, sellPrice = pcall(function()
        local _, _, _, _, _, _, _, stack, _, _, price =
            C_Item.GetItemInfo("item:" .. itemID)

        return stack, price
    end)

    if not success then
        return nil, nil
    end

    maxStack = tonumber(maxStack)
    sellPrice = tonumber(sellPrice)

    if not maxStack or maxStack <= 0
        or not sellPrice or sellPrice <= 0 then
        return nil, nil
    end

    return maxStack, sellPrice
end

-- 检查单件拍卖行物品的商店售价
local function CheckVendorPrice(data)
    if not data then
        return false
    end

    local itemID = data.itemKey
        and data.itemKey.itemID

    local quantity = tonumber(data.quantity)
    local buyoutAmount = tonumber(data.buyoutAmount)

    if not quantity or quantity <= 0
        or not buyoutAmount or buyoutAmount <= 0 then
        return false
    end

    if not itemID then
        return false
    end

    local maxStack, sellPrice = GetVendorInfo(itemID)

    if not maxStack or not sellPrice then
        print("价格保护：无法读取商店售价，跳过购买")
        return false
    end

    -- 保留已经验证成功的最大堆叠数量限制
    if quantity > maxStack then
        quantity = maxStack
    end

    local totalVendorPrice = sellPrice * quantity

    if buyoutAmount >= totalVendorPrice then
        print("价格保护：达到或超过商店售价，不购买")
        return false
    end

    return true
end

-- 检查批量购买确认框
local function CheckCommodityVendorPrice()
    local dialog = AuctionHouseFrame
        and AuctionHouseFrame.BuyDialog

    if not dialog then
        return false
    end

    local itemID = tonumber(dialog.itemID)
    local quantity = tonumber(dialog.quantity)

    local priceFrame = dialog.PriceFrame
    local totalPrice = priceFrame
        and tonumber(priceFrame.rawCopper)

    if not itemID or itemID <= 0
        or not quantity or quantity <= 0
        or not totalPrice or totalPrice <= 0 then
        print("批量价格保护：商品、数量或总价无效，取消购买")
        return false
    end

    local _, sellPrice = GetVendorInfo(itemID)

    if not sellPrice then
        print("批量价格保护：无法读取商店售价，取消购买")
        return false
    end

    local totalVendorPrice = sellPrice * quantity

    print(
        "批量价格检查：拍卖总价",
        totalPrice,
        "商店总价",
        totalVendorPrice,
        "数量",
        quantity
    )

    if totalPrice >= totalVendorPrice then
        print("批量价格保护：达到或超过商店售价，禁止购买")
        return false
    end

    return true
end

-- 包装原版批量购买确认按钮
local function InstallBuyDialogGuard()
    local dialog = AuctionHouseFrame
        and AuctionHouseFrame.BuyDialog

    local buyButton = dialog
        and dialog.BuyNowButton

    if not buyButton or buyButton.FastRightBuyGuarded then
        return
    end

    local originalOnClick = buyButton:GetScript("OnClick")

    if type(originalOnClick) ~= "function" then
        return
    end

    -- 保存原版函数，先检查，再决定是否执行原版购买
    buyButton:SetScript("OnClick", function(self, ...)
        if FastRightBuyDB.vendorPriceEnabled then
            if not CheckCommodityVendorPrice() then
                return
            end
        end

        return originalOnClick(self, ...)
    end)

    buyButton.FastRightBuyGuarded = true

    print("|cff00ff00FastRightBuy：批量价格保护已安装|r")
end

-- 右键购买
local function OnAuctionRowClick(self, mouseButton)
    if mouseButton ~= "RightButton" then
        return
    end

    if not FastRightBuyDB.enabled then
        return
    end

    if IsModifierKeyDown() then
        return
    end

    local data = self.rowData

    if not data then
        return
    end

    local auctionID = data.auctionID
    local buyoutAmount = data.buyoutAmount

    if not auctionID or not buyoutAmount or buyoutAmount <= 0 then
        return
    end

    -- 独立价格保护开关
    if FastRightBuyDB.vendorPriceEnabled then
        if not CheckVendorPrice(data) then
            return
        end
    end

    if not C_AuctionHouse
        or type(C_AuctionHouse.PlaceBid) ~= "function" then
        return
    end

    C_AuctionHouse.PlaceBid(auctionID, buyoutAmount)
end

-- 安装列表右键事件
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

            row:RegisterForClicks(
                "LeftButtonup",
                "RightButtonUp"
            )

            row:HookScript("OnClick", OnAuctionRowClick)

            row.FastRightBuyHooked = true
        end
    )

    rightClickRegistered = true

    print("|cff00ff00FastRightBuy：右键购买已注册|r")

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

        if vendorButton then
            vendorButton:Hide()
        end
    end
end)

-- 等待拍卖行初始化，同时检测批量购买确认按钮
frame:SetScript("OnUpdate", function(self)
    -- 确认框出现后安装购买前检查
    InstallBuyDialogGuard()

    if not waiting then
        return
    end

    local toggleReady = CreateBuyToggle()
    local hookReady = InstallRightClickHook()

    if toggleReady and hookReady then
        waiting = false
    end
end)
