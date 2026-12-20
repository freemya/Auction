local ADDON = ...
local DB = AuctionAutoBuyerDB
local UI

local function Money(c)
  c = math.max(0, math.floor(tonumber(c) or 0))
  return string.format("%dg %02ds %02dc", math.floor(c / 10000), math.floor((c % 10000) / 100), c % 100)
end

local function ItemName(id)
  local name = GetItemInfo(id)
  return name or ("物品ID " .. id)
end

local function Button(parent, label, width, callback)
  local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
  b:SetSize(width, 25)
  b:SetText(label)
  b:SetScript("OnClick", callback)
  return b
end

local function Edit(parent, label, x, width)
  local l = parent:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  l:SetPoint("TOPLEFT", x, -54)
  l:SetText(label)
  local e = CreateFrame("EditBox", nil, parent, "InputBoxTemplate")
  e:SetSize(width, 24)
  e:SetPoint("TOPLEFT", l, "BOTTOMLEFT", 0, -4)
  e:SetAutoFocus(false)
  e:SetNumeric(true)
  e:SetMaxLetters(12)
  return e
end

-- 按 BagSync:GetShortItemID 的解析方式，从物品链接中提取基础物品 ID。
-- 拍卖行提示框回调的数据不一定带 data.id，因此同时读取 tooltip:GetItem() 的链接。
local function GetTooltipItemID(tooltip, data)
  local itemID = tonumber(data and data.id)
  if itemID then return itemID end

  if tooltip and tooltip.GetItem then
    local _, itemLink = tooltip:GetItem()
    if itemLink then
      local shortID = itemLink:match("item:(%d+):")
        or itemLink:match("^(%d+):")
      itemID = tonumber(shortID)
    end
  end

  return itemID
end

local function AddAuctionItemTooltipInfo(tooltip, data)
  if not DB or DB.showAuctionItemInfo ~= true then return end
  if not AuctionHouseFrame or not AuctionHouseFrame:IsShown() then return end
  if not tooltip or not tooltip.AddLine then return end

  local itemID = GetTooltipItemID(tooltip, data)
  if not itemID then return end

  -- 同一提示框内容未清除前不重复追加。
  if tooltip.AABItemInfoID == itemID then return end
  tooltip.AABItemInfoID = itemID

  -- 与 BagSync 一样优先使用 C_Item API，并兼容旧式全局 API。
  local getItemInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
  local itemName, _, _, _, _, _, _, _, _, _, sellPrice
  if getItemInfo then
    itemName, _, _, _, _, _, _, _, _, _, sellPrice = getItemInfo(itemID)
  end

  tooltip:AddLine("物品 ID：" .. tostring(itemID), 1, 0.82, 0)
  if sellPrice and sellPrice > 0 then
    tooltip:AddLine("商店售价：" .. Money(sellPrice), 0.2, 1, 0.2)
  else
    tooltip:AddLine("商店售价：不可出售 / 暂无数据", 0.7, 0.7, 0.7)
  end
end

-- 清除去重标记，避免下一件物品沿用上一个提示框的 ID。
if GameTooltip and GameTooltip.HookScript then
  GameTooltip:HookScript("OnTooltipCleared", function(self)
    self.AABItemInfoID = nil
  end)
end

if TooltipDataProcessor and Enum and Enum.TooltipDataType
  and Enum.TooltipDataType.Item
  and TooltipDataProcessor.AddTooltipPostCall then
  TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, AddAuctionItemTooltipInfo)
end

local function Refresh()
  if not UI or not UI:IsShown() then return end
  local lines = {}
  for id, rule in pairs(DB.items or {}) do
    lines[#lines + 1] = string.format("%s  [ID %s]  最高 %s/件", ItemName(tonumber(id)), id, Money(rule.maxCopper))
  end
  table.sort(lines)
  if #lines == 0 then lines[1] = "尚未添加规则。请在上方输入物品ID和最高单价。" end
  UI.rules:SetText(table.concat(lines, "\n"))
  UI.rules:SetHeight(math.max(24, #lines * 18))
  UI.status:SetText("规则数量：" .. tostring(#lines) .. "    操作：/aab scan 扫描；N 键触发购买。")
end

local function Toggle()
  if not UI then
    UI = CreateFrame("Frame", "AuctionAutoBuyerWindow", UIParent, "BasicFrameTemplateWithInset")
    UI:SetSize(570, 470)
    UI:SetPoint("CENTER")
    UI:SetMovable(true)
    UI:EnableMouse(true)
    UI:RegisterForDrag("LeftButton")
    UI:SetScript("OnDragStart", UI.StartMoving)
    UI:SetScript("OnDragStop", UI.StopMovingOrSizing)
    UI.TitleText:SetText("Auction Auto Buyer - 自动购买助手")

    local desc = UI:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    desc:SetPoint("TOPLEFT", 18, -32)
    desc:SetText("独立拍卖行自动购买助手 | 价格单位：铜币（10000铜币 = 1金）")

    UI.id = Edit(UI, "物品 ID", 18, 110)
    UI.price = Edit(UI, "最高单价（铜币）", 150, 150)

    local add = Button(UI, "添加 / 更新规则", 125, function()
      local id, price = tonumber(UI.id:GetText()), tonumber(UI.price:GetText())
      if not id or id < 1 or not price or price < 1 then
        UI.status:SetText("请输入有效的物品ID和最高单价。")
        return
      end
      DB.items[id] = { maxCopper = math.floor(price) }
      UI.id:SetText("")
      UI.price:SetText("")
      Refresh()
    end)
    add:SetPoint("TOPLEFT", 330, -65)

    local del = Button(UI, "删除输入ID规则", 125, function()
      local id = tonumber(UI.id:GetText())
      if id then DB.items[id] = nil end
      Refresh()
    end)
    del:SetPoint("TOPLEFT", 18, -112)

    local scan = Button(UI, "开始扫描", 100, function()
      SlashCmdList.AUCTIONAUTOBUYER("scan")
      UI.status:SetText("扫描命令已发送。扫描结果和状态请留意聊天框。")
    end)
    scan:SetPoint("LEFT", del, "RIGHT", 8, 0)

    local help = Button(UI, "命令帮助", 100, function()
      SlashCmdList.AUCTIONAUTOBUYER("help")
    end)
    help:SetPoint("LEFT", scan, "RIGHT", 8, 0)

    local label = UI:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    label:SetPoint("TOPLEFT", 18, -151)
    label:SetText("已保存的价格规则")

    local itemInfoToggle = CreateFrame("CheckButton", nil, UI, "UICheckButtonTemplate")
    itemInfoToggle:SetSize(24, 24)
    itemInfoToggle:SetPoint("TOPLEFT", 205, -140)
    itemInfoToggle:SetChecked(DB.showAuctionItemInfo == true)
    local itemInfoText = UI:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    itemInfoText:SetPoint("LEFT", itemInfoToggle, "RIGHT", 0, 0)
    itemInfoText:SetText("拍卖行悬停显示 ID / 商店售价")
    itemInfoToggle:SetScript("OnClick", function(self)
      DB.showAuctionItemInfo = self:GetChecked() and true or false
      if DB.showAuctionItemInfo then
        UI.status:SetText("已开启：鼠标悬停拍卖行物品时显示 ID 和商店售价。")
      else
        UI.status:SetText("已关闭拍卖行物品悬停信息。")
      end
    end)

    local scroll = CreateFrame("ScrollFrame", nil, UI, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 18, -173)
    scroll:SetPoint("BOTTOMRIGHT", -36, -65)
    local child = CreateFrame("Frame", nil, scroll)
    child:SetSize(490, 1)
    scroll:SetScrollChild(child)
    UI.rules = child:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    UI.rules:SetPoint("TOPLEFT", 0, 0)
    UI.rules:SetWidth(470)
    UI.rules:SetJustifyH("LEFT")
    UI.rules:SetJustifyV("TOP")
    UI.rules:SetSpacing(3)

    UI.status = UI:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    UI.status:SetPoint("BOTTOMLEFT", 18, 18)
    UI.status:SetWidth(520)
    UI.status:SetJustifyH("LEFT")
    UI:SetScript("OnShow", Refresh)
    UI:SetScript("OnUpdate", function(self, elapsed)
      self.refreshElapsed = (self.refreshElapsed or 0) + elapsed
      if self.refreshElapsed >= 1 then self.refreshElapsed = 0; Refresh() end
    end)
  end
  if UI:IsShown() then UI:Hide() else UI:Show(); Refresh() end
end

SLASH_AUCTIONAUTOBUYERUI1 = "/aabui"
SlashCmdList.AUCTIONAUTOBUYERUI = Toggle

local old = SlashCmdList.AUCTIONAUTOBUYER
SlashCmdList.AUCTIONAUTOBUYER = function(msg)
  local command = (msg or ""):match("^%s*(%S*)")
  if command == "" or command == "ui" then Toggle(); return end
  if old then old(msg) end
  Refresh()
end

local function AddAuctionButton()
  if not AuctionHouseFrame or AuctionHouseFrame.AABUIEntry then return end
  local b = Button(AuctionHouseFrame, "自动购买助手", 112, Toggle)
  b:SetPoint("TOPRIGHT", AuctionHouseFrame, "TOPRIGHT", -120, -6)
  AuctionHouseFrame.AABUIEntry = b
end

local eventFrame = CreateFrame("Frame")
eventFrame:RegisterEvent("AUCTION_HOUSE_SHOW")
eventFrame:SetScript("OnEvent", function()
  if C_Timer and C_Timer.After then C_Timer.After(0, AddAuctionButton) else AddAuctionButton() end
end)
if AuctionHouseFrame then AddAuctionButton() end
