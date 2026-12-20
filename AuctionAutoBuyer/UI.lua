local ADDON = ...
local DB = AuctionAutoBuyerDB
local UI

-- 首次安装时默认开启；已有设置不覆盖。
if DB.showAuctionItemInfo == nil then
  DB.showAuctionItemInfo = true
end

local function Money(c)
  c = math.max(0, math.floor(tonumber(c) or 0))
  local gold = math.floor(c / 10000)
  local silver = math.floor((c % 10000) / 100)
  local copper = c % 100
  return string.format("%d金%02d银%02d铜", gold, silver, copper)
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

local function Edit(parent, label, x, width, y)
  local l = parent:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  l:SetPoint("TOPLEFT", x, y or -54)
  l:SetText(label)

  local e = CreateFrame("EditBox", nil, parent, "InputBoxTemplate")
  e:SetSize(width, 24)
  e:SetPoint("TOPLEFT", l, "BOTTOMLEFT", 0, -4)
  e:SetAutoFocus(false)
  e:SetNumeric(true)
  e:SetMaxLetters(12)
  return e
end

-- 按 BagSync 的方式，从物品链接中提取基础物品 ID。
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
  if tooltip.AABItemInfoID == itemID then return end
  tooltip.AABItemInfoID = itemID

  local getItemInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
  local _, _, _, _, _, _, _, _, _, _, sellPrice
  if getItemInfo then
    _, _, _, _, _, _, _, _, _, _, sellPrice = getItemInfo(itemID)
  end

  tooltip:AddLine("物品 ID：" .. tostring(itemID), 1, 0.82, 0)
  if sellPrice and sellPrice > 0 then
    tooltip:AddLine("商店售价：" .. Money(sellPrice), 0.2, 1, 0.2)
  else
    tooltip:AddLine("商店售价：不可出售 / 暂无数据", 0.7, 0.7, 0.7)
  end
end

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

local function Refresh(resetScroll)
  if not UI or not UI:IsShown() then return end

  local lines = {}
  for id, rule in pairs(DB.items or {}) do
    local maxCopper = tonumber(rule and rule.maxCopper) or 0
    lines[#lines + 1] = string.format(
      "%s  [ID %s]  最高 %s/件",
      ItemName(tonumber(id)),
      tostring(id),
      Money(maxCopper)
    )
  end

  table.sort(lines)
  if #lines == 0 then
    lines[1] = "尚未添加规则。请在上方输入物品ID和最高单价。"
  end

  UI.rules:SetText(table.concat(lines, "\n"))
  -- 按实际文字高度计算滚动内容高度，避免长物品名称换行后把后续规则裁掉。
  local textHeight = UI.rules:GetStringHeight()
  if not textHeight or textHeight < 1 then
    textHeight = #lines * 20
  end
  local contentHeight = math.max(24, math.ceil(textHeight) + 8)
  UI.rules:SetHeight(contentHeight)
  UI.ruleContent:SetHeight(contentHeight)
  if UI.scroll then
    UI.scroll:UpdateScrollChildRect()
    if resetScroll then
      UI.scroll:SetVerticalScroll(0)
    end
  end
  UI.status:SetText(
    "规则数量：" .. tostring((function()
      local count = 0
      for _ in pairs(DB.items or {}) do count = count + 1 end
      return count
    end)()) .. "    价格显示：金 / 银 / 铜"
  )
end

local function Toggle()
  if not UI then
    UI = CreateFrame("Frame", "AuctionAutoBuyerWindow", UIParent, "BasicFrameTemplateWithInset")
    -- 新建 Frame 默认可能处于显示状态；先隐藏，保证首次点击执行 Toggle 时会打开。
    UI:Hide()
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
    desc:SetText("独立拍卖行自动购买助手 | 最高单价按金、银、铜输入")

    UI.id = Edit(UI, "物品 ID", 18, 105, -54)
    UI.priceGold = Edit(UI, "最高单价（金）", 145, 55, -54)
    UI.priceSilver = Edit(UI, "银", 220, 48, -54)
    UI.priceCopper = Edit(UI, "铜", 285, 48, -54)

    local add = Button(UI, "添加 / 更新规则", 125, function()
      local id = tonumber(UI.id:GetText())
      local gold = tonumber(UI.priceGold:GetText()) or 0
      local silver = tonumber(UI.priceSilver:GetText()) or 0
      local copper = tonumber(UI.priceCopper:GetText()) or 0

      if not id or id < 1 or gold < 0 or silver < 0 or silver > 99
        or copper < 0 or copper > 99 then
        UI.status:SetText("请输入有效物品ID；银和铜必须在 0 到 99 之间。")
        return
      end

      local maxCopper = math.floor(gold) * 10000
        + math.floor(silver) * 100
        + math.floor(copper)

      if maxCopper < 1 then
        UI.status:SetText("最高单价不能为 0。")
        return
      end

      DB.items[id] = { maxCopper = maxCopper }
      UI.id:SetText("")
      UI.priceGold:SetText("")
      UI.priceSilver:SetText("")
      UI.priceCopper:SetText("")
      Refresh(true)
      UI.status:SetText("已保存：" .. ItemName(id) .. "（ID " .. id .. "），最高单价 " .. Money(maxCopper))
    end)
    add:SetPoint("TOPLEFT", 390, -65)

    local del = Button(UI, "删除输入ID规则", 125, function()
      local id = tonumber(UI.id:GetText())
      if id then
        DB.items[id] = nil
        DB.items[tostring(id)] = nil
      end
      Refresh(true)
    end)
    del:SetPoint("TOPLEFT", 18, -112)

    local scan = Button(UI, "开始扫描", 100, function()
      if SlashCmdList.AUCTIONAUTOBUYER then
        SlashCmdList.AUCTIONAUTOBUYER("scan")
        UI.status:SetText("扫描命令已发送。扫描结果和状态请留意聊天框。")
      else
        UI.status:SetText("扫描命令尚未加载。")
      end
    end)
    scan:SetPoint("LEFT", del, "RIGHT", 8, 0)

    local help = Button(UI, "命令帮助", 100, function()
      if SlashCmdList.AUCTIONAUTOBUYER then
        SlashCmdList.AUCTIONAUTOBUYER("help")
      end
    end)
    help:SetPoint("LEFT", scan, "RIGHT", 8, 0)

    local label = UI:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    label:SetPoint("TOPLEFT", 18, -151)
    label:SetText("已保存的价格规则")

    local itemInfoToggle = CreateFrame("CheckButton", nil, UI, "UICheckButtonTemplate")
    itemInfoToggle:SetSize(24, 24)
    -- 独立放到标题下一行，避免与“已保存的价格规则”标题挤在一起。
    itemInfoToggle:SetPoint("TOPLEFT", 18, -169)
    itemInfoToggle:SetChecked(DB.showAuctionItemInfo == true)

    local itemInfoText = UI:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    itemInfoText:SetPoint("LEFT", itemInfoToggle, "RIGHT", 2, 0)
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
    scroll:SetPoint("TOPLEFT", 18, -198)
    scroll:SetPoint("BOTTOMRIGHT", -36, -65)
    UI.scroll = scroll

    local child = CreateFrame("Frame", nil, scroll)
    child:SetSize(490, 24)
    scroll:SetScrollChild(child)
    UI.ruleContent = child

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

    UI:SetScript("OnShow", function() Refresh(true) end)
    UI:SetScript("OnUpdate", function(self, elapsed)
      self.refreshElapsed = (self.refreshElapsed or 0) + elapsed
      if self.refreshElapsed >= 1 then
        self.refreshElapsed = 0
        Refresh()
      end
    end)
  end

  if UI:IsShown() then
    UI:Hide()
  else
    UI:Show()
    Refresh()
  end
end

SLASH_AUCTIONAUTOBUYERUI1 = "/aabui"
SlashCmdList.AUCTIONAUTOBUYERUI = Toggle

local old = SlashCmdList.AUCTIONAUTOBUYER
SlashCmdList.AUCTIONAUTOBUYER = function(msg)
  local command = (msg or ""):match("^%s*(%S*)")
  if command == "" or command == "ui" then
    Toggle()
    return
  end
  if old then old(msg) end
  Refresh()
end

local function AddAuctionButton()
  if not AuctionHouseFrame or AuctionHouseFrame.AABUIEntry then return end
  local b = Button(AuctionHouseFrame, "自动购买助手", 112, Toggle)
  b:SetPoint("TOPRIGHT", AuctionHouseFrame, "TOPRIGHT", -650, -30)
  AuctionHouseFrame.AABUIEntry = b
end

local eventFrame = CreateFrame("Frame")
eventFrame:RegisterEvent("AUCTION_HOUSE_SHOW")
eventFrame:RegisterEvent("AUCTION_HOUSE_CLOSED")
eventFrame:SetScript("OnEvent", function(_, event)
  if event == "AUCTION_HOUSE_CLOSED" then
    -- 拍卖行关闭时同步关闭插件窗口。
    if UI and UI:IsShown() then
      UI:Hide()
    end
    return
  end

  if C_Timer and C_Timer.After then
    C_Timer.After(0, AddAuctionButton)
  else
    AddAuctionButton()
  end
end)

if AuctionHouseFrame then
  AddAuctionButton()
end
