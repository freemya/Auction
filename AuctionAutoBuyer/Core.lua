local ADDON, ns = ...
local AH = C_AuctionHouse
local PREFIX = "|cffd6b34a[AuctionAutoBuyer]|r "

AuctionAutoBuyerDB = AuctionAutoBuyerDB or {}
local DB = AuctionAutoBuyerDB
DB.items = DB.items or {}
DB.maxOrderCopper = tonumber(DB.maxOrderCopper) or 10000000
DB.maxQuantity = tonumber(DB.maxQuantity) or 200
DB.scanDelay = tonumber(DB.scanDelay) or 0.8

local state = {
  scanQueue = {},
  scanIndex = 0,
  current = nil,
  candidates = {},
  pendingCommodity = nil,
  lastMessage = "",
}

local function Print(msg)
  DEFAULT_CHAT_FRAME:AddMessage(PREFIX .. tostring(msg))
end

local function Copper(v)
  if type(v) == "number" then return math.floor(v) end
  if type(v) == "string" then
    local n = tonumber(v)
    if n then return math.floor(n) end
  end
  return nil
end

local function Money(c)
  c = math.max(0, math.floor(tonumber(c) or 0))
  local g = math.floor(c / 10000)
  local s = math.floor((c % 10000) / 100)
  local k = c % 100
  return string.format("%dg %02ds %02dc", g, s, k)
end

local function ItemName(itemID)
  local name = GetItemInfo(itemID)
  return name or ("物品ID " .. tostring(itemID))
end

local function Notify(msg)
  state.lastMessage = tostring(msg)
  Print(msg)
end

local function IsAuctionHouseOpen()
  return AuctionHouseFrame and AuctionHouseFrame:IsShown()
end

local function ClearPending()
  state.pendingCommodity = nil
end

local function AddCandidate(candidate)
  if not candidate or not candidate.itemID or not candidate.total then return end
  local rule = DB.items[candidate.itemID]
  if not rule then return end
  if candidate.quantity <= 0 or candidate.quantity > DB.maxQuantity then return end
  if candidate.total > DB.maxOrderCopper then return end
  if candidate.total > rule.maxCopper * candidate.quantity then return end
  candidate.name = candidate.name or ItemName(candidate.itemID)
  candidate.key = tostring(candidate.itemID) .. ":" .. tostring(candidate.auctionID or "commodity")
  for i = 1, #state.candidates do
    if state.candidates[i].key == candidate.key then
      if candidate.total < state.candidates[i].total then
        state.candidates[i] = candidate
      end
      return
    end
  end
  table.insert(state.candidates, candidate)
end

local function ReadCurrentSearch()
  local itemID = state.current
  if not itemID or not AH then return end
  local rule = DB.items[itemID]
  if not rule then return end

  if type(AH.GetNumCommoditySearchResults) == "function"
    and type(AH.GetCommoditySearchResultInfo) == "function" then
    local ok, count = pcall(AH.GetNumCommoditySearchResults, itemID)
    count = ok and tonumber(count) or 0
    for i = 1, count do
      local okInfo, info = pcall(AH.GetCommoditySearchResultInfo, itemID, i)
      if okInfo and type(info) == "table" then
        local unit = Copper(info.unitPrice or info.price)
        local qty = math.floor(tonumber(info.quantity) or 0)
        if unit and unit > 0 and qty > 0 then
          local take = math.min(qty, DB.maxQuantity)
          AddCandidate({
            kind = "commodity",
            itemID = itemID,
            quantity = take,
            unitPrice = unit,
            total = unit * take,
          })
        end
      end
    end
  end

  local itemKey = AH.MakeItemKey(itemID)
  if itemKey and type(AH.GetNumItemSearchResults) == "function"
    and type(AH.GetItemSearchResultInfo) == "function" then
    local okCount, count = pcall(AH.GetNumItemSearchResults, itemKey)
    count = okCount and tonumber(count) or 0
    local nameInfo
    if AH.GetItemKeyInfo then
      local okName, result = pcall(AH.GetItemKeyInfo, itemKey)
      if okName then nameInfo = result end
    end
    local name = type(nameInfo) == "table" and nameInfo.itemName or nil
    for i = 1, count do
      local okInfo, info = pcall(AH.GetItemSearchResultInfo, itemKey, i)
      if okInfo and type(info) == "table" then
        local buyout = Copper(info.buyoutAmount or info.buyoutPrice)
        local qty = math.max(1, math.floor(tonumber(info.quantity) or 1))
        if buyout and buyout > 0 and qty <= DB.maxQuantity then
          AddCandidate({
            kind = "item",
            itemID = itemID,
            auctionID = tonumber(info.auctionID),
            quantity = qty,
            total = buyout,
            name = name,
            itemKey = itemKey,
          })
        end
      end
    end
  end
end

local function NextScan()
  state.scanIndex = state.scanIndex + 1
  local itemID = state.scanQueue[state.scanIndex]
  if not itemID then
    state.current = nil
    table.sort(state.candidates, function(a, b) return a.total < b.total end)
    Notify(string.format("扫描完成：找到 %d 条符合单价上限的候选。按 /aab list 查看，按 N 购买最便宜的一条。", #state.candidates))
    return
  end
  state.current = itemID
  local itemKey = AH.MakeItemKey(itemID)
  local sorts = { { sortOrder = Enum.AuctionHouseSortOrder.Price, reverseSort = false } }
  local ok, err = pcall(AH.SendSearchQuery, itemKey, sorts, false)
  if not ok then
    Notify("搜索物品 " .. itemID .. " 失败：" .. tostring(err))
    C_Timer.After(DB.scanDelay, NextScan)
  end
end

local function StartScan()
  if not IsAuctionHouseOpen() then
    Notify("请先打开拍卖行。")
    return
  end
  if not AH or not AH.SendSearchQuery or not AH.MakeItemKey then
    Notify("当前客户端缺少所需的 C_AuctionHouse 搜索接口。")
    return
  end
  state.scanQueue = {}
  state.scanIndex = 0
  state.current = nil
  state.candidates = {}
  for id in pairs(DB.items) do
    table.insert(state.scanQueue, tonumber(id))
  end
  table.sort(state.scanQueue)
  if #state.scanQueue == 0 then
    Notify("监控列表为空。使用 /aab add 物品ID 最高单价铜币 添加物品。")
    return
  end
  Notify("开始扫描 " .. #state.scanQueue .. " 种物品……")
  NextScan()
end

local function BuyNext()
  if not IsAuctionHouseOpen() then
    Notify("请先打开拍卖行。")
    return
  end
  if state.pendingCommodity then
    local p = state.pendingCommodity
    if not p.quoted then
      Notify("材料报价仍在等待服务器返回；请稍候。")
      return
    end
    if not AH.ConfirmCommoditiesPurchase then
      Notify("当前客户端缺少 ConfirmCommoditiesPurchase 接口；已停止购买。")
      ClearPending()
      return
    end
    local ok, err = pcall(AH.ConfirmCommoditiesPurchase, p.itemID, p.quantity)
    ClearPending()
    if ok then
      Notify(string.format("材料购买确认已提交：%s ×%d，总价 %s。", p.name, p.quantity, Money(p.totalPrice)))
    else
      Notify("材料购买确认失败：" .. tostring(err))
    end
    return
  end
  local candidate = table.remove(state.candidates, 1)
  if not candidate then
    Notify("购买队列为空。先执行 /aab scan。")
    return
  end
  local rule = DB.items[candidate.itemID]
  if not rule then
    Notify("该物品的价格规则已不存在，已跳过。")
    return
  end
  if candidate.total > DB.maxOrderCopper
    or candidate.total > rule.maxCopper * candidate.quantity then
    Notify("最后一道价格保护未通过，已跳过候选。")
    return
  end

  if candidate.kind == "item" then
    if not candidate.auctionID or not AH.PlaceBid then
      Notify("普通拍卖缺少 auctionID 或 PlaceBid 接口。")
      return
    end
    local ok, err = pcall(AH.PlaceBid, candidate.auctionID, candidate.total)
    if ok then
      Notify(string.format("已提交普通拍卖购买：%s ×%d，总价 %s。", candidate.name, candidate.quantity, Money(candidate.total)))
    else
      Notify("普通拍卖提交失败：" .. tostring(err))
    end
    return
  end

  if candidate.kind == "commodity" and AH.StartCommoditiesPurchase then
    state.pendingCommodity = {
      itemID = candidate.itemID,
      quantity = candidate.quantity,
      maxTotal = math.min(DB.maxOrderCopper, rule.maxCopper * candidate.quantity),
      name = candidate.name,
    }
    local ok, err = pcall(AH.StartCommoditiesPurchase, candidate.itemID, candidate.quantity)
    if not ok then
      ClearPending()
      Notify("材料购买启动失败：" .. tostring(err))
    else
      Notify(string.format("已向服务器请求材料报价：%s ×%d；收到报价后自动核价。", candidate.name, candidate.quantity))
    end
    return
  end
  Notify("未知候选类型，已跳过。")
end

function AAB_BuyKey()
  -- This function is invoked by the game's real key-binding dispatcher.
  -- No timer or synthetic click is used to initiate a purchase.
  BuyNext()
end

local function OnEvent(_, event, ...)
  if event == "AUCTION_HOUSE_SHOW" then
    Notify("已就绪。/aab help 查看命令；N 键用于购买队列。")
  elseif event == "AUCTION_HOUSE_CLOSED" then
    state.current = nil
    state.scanQueue = {}
    state.candidates = {}
    ClearPending()
  elseif event == "ITEM_SEARCH_RESULTS_UPDATED" then
    local key = ...
    if state.current and type(key) == "table" and tonumber(key.itemID) == state.current then
      ReadCurrentSearch()
      C_Timer.After(DB.scanDelay, NextScan)
    end
  elseif event == "COMMODITY_SEARCH_RESULTS_UPDATED" then
    local itemID = ...
    if state.current and tonumber(itemID) == state.current then
      ReadCurrentSearch()
      C_Timer.After(DB.scanDelay, NextScan)
    end
  elseif event == "COMMODITY_PRICE_UPDATED" then
    local itemID, unitPrice, totalPrice = ...
    local p = state.pendingCommodity
    if not p or tonumber(itemID) ~= tonumber(p.itemID) then return end
    unitPrice = Copper(unitPrice)
    totalPrice = Copper(totalPrice)
    if not totalPrice or totalPrice <= 0 or totalPrice > p.maxTotal
      or not unitPrice or unitPrice <= 0
      or unitPrice * p.quantity ~= totalPrice then
      if AH.CancelCommoditiesPurchase then pcall(AH.CancelCommoditiesPurchase) end
      ClearPending()
      Notify(string.format("材料报价超出上限或无效，已取消。服务器总价：%s；上限：%s。", Money(totalPrice or 0), Money(p.maxTotal)))
      return
    end
    p.quoted = true
    p.unitPrice = unitPrice
    p.totalPrice = totalPrice
    Notify(string.format("材料报价已通过保护：%s ×%d，单价 %s，总价 %s。再次按 N 确认购买。", p.name, p.quantity, Money(unitPrice), Money(totalPrice)))
  elseif event == "COMMODITY_PRICE_UNAVAILABLE" then
    if state.pendingCommodity then
      ClearPending()
      Notify("服务器无法提供材料报价，购买已停止。")
    end
  elseif event == "COMMODITY_PURCHASE_FAILED" then
    ClearPending()
    Notify("服务器报告材料购买失败。")
  elseif event == "COMMODITY_PURCHASE_SUCCEEDED" then
    ClearPending()
    Notify("材料购买成功。")
  elseif event == "ITEM_PURCHASED" then
    Notify("普通拍卖购买成功。")
  end
end

local function Help()
  Print("命令：")
  Print("/aab add 物品ID 最高单价铜币 - 添加/更新价格规则")
  Print("/aab remove 物品ID - 删除规则")
  Print("/aab list - 查看规则和候选队列")
  Print("/aab scan - 扫描监控物品")
  Print("/aab clear - 清空候选队列")
  Print("/aab cap 总价铜币 - 设置单笔总价硬上限")
  Print("/aab qty 数量 - 设置单次最大数量")
  Print("价格单位为铜币；例如 1金 = 10000。")
end

SLASH_AUCTIONAUTOBUYER1 = "/aab"
SlashCmdList.AUCTIONAUTOBUYER = function(msg)
  local cmd, rest = msg:match("^(%S*)%s*(.-)$")
  cmd = string.lower(cmd or "")
  if cmd == "add" then
    local id, max = rest:match("^(%d+)%s+(%d+)$")
    id, max = tonumber(id), tonumber(max)
    if not id or not max or max <= 0 then
      Notify("格式：/aab add 物品ID 最高单价铜币")
      return
    end
    DB.items[id] = { maxCopper = max }
    Notify(string.format("已设置 %s（ID %d）最高单价 %s。", ItemName(id), id, Money(max)))
  elseif cmd == "remove" then
    local id = tonumber(rest)
    if id then DB.items[id] = nil; Notify("已删除规则：" .. id) end
  elseif cmd == "list" then
    Print("监控规则：")
    for id, rule in pairs(DB.items) do
      Print(string.format("%s [ID %s] ≤ %s/件", ItemName(tonumber(id)), id, Money(rule.maxCopper)))
    end
    Print("候选队列：" .. #state.candidates)
    for i = 1, math.min(10, #state.candidates) do
      local c = state.candidates[i]
      Print(string.format("%d. %s ×%d，总价 %s（%s）", i, c.name or ItemName(c.itemID), c.quantity, Money(c.total), c.kind))
    end
  elseif cmd == "scan" then
    StartScan()
  elseif cmd == "clear" then
    state.candidates = {}
    Notify("候选队列已清空。")
  elseif cmd == "cap" then
    local n = tonumber(rest)
    if n and n > 0 then DB.maxOrderCopper = math.floor(n); Notify("单笔总价硬上限：" .. Money(n)) end
  elseif cmd == "qty" then
    local n = tonumber(rest)
    if n and n >= 1 then DB.maxQuantity = math.floor(n); Notify("单次最大数量：" .. DB.maxQuantity) end
  else
    Help()
  end
end

local frame = CreateFrame("Frame")
frame:RegisterEvent("PLAYER_LOGIN")
frame:RegisterEvent("AUCTION_HOUSE_SHOW")
frame:RegisterEvent("AUCTION_HOUSE_CLOSED")
frame:RegisterEvent("ITEM_SEARCH_RESULTS_UPDATED")
frame:RegisterEvent("COMMODITY_SEARCH_RESULTS_UPDATED")
frame:RegisterEvent("COMMODITY_PRICE_UPDATED")
frame:RegisterEvent("COMMODITY_PRICE_UNAVAILABLE")
frame:RegisterEvent("COMMODITY_PURCHASE_FAILED")
frame:RegisterEvent("COMMODITY_PURCHASE_SUCCEEDED")
frame:RegisterEvent("ITEM_PURCHASED")
frame:SetScript("OnEvent", function(self, event, ...)
  if event == "PLAYER_LOGIN" then
    -- Install N only when the key is currently unbound; never overwrite another binding.
    if GetBindingAction("N") == "" then
      SetBinding("N", "AAB_BUY")
      SaveBindings(GetCurrentBindingSet())
    end
    Notify("加载完成。N 键触发队列购买；/aab help 查看命令。")
    return
  end
  OnEvent(self, event, ...)
end)
