local addonName, WV = ...
WV = WV or {}

function WV.SortDeals(list)
	-- 不能卖给商店的不进名单，也不占排序位置
	local w = 1
	for i = 1, #list do
		local row = list[i]
		local sell = tonumber(row and row.sell) or 0
		local id = row and tonumber(row.id)
		local keep = sell > 0 and (tonumber(row.unit) or sell) <= sell - 1
		if keep and id then
			local live, known = WV.VendorSell(id)
			if known then
				live = tonumber(live) or 0
				if live <= 0 then
					keep = false
				else
					row.sell = live
					row.diff = live - (tonumber(row.unit) or 0)
					-- 必须至少比单件卖店价低 1 铜；不足 1 铜的差价不算捡漏
					if (tonumber(row.unit) or 0) > live - 1 then
						keep = false
					end
				end
			end
		end
		if keep then
			list[w] = row
			w = w + 1
		end
	end
	for i = w, #list do
		list[i] = nil
	end
	table.sort(list, function(a, b)
		local da = tonumber(a.diff) or 0
		local db = tonumber(b.diff) or 0
		if da ~= db then
			return da > db
		end
		local qa = tonumber(a.qty) or 0
		local qb = tonumber(b.qty) or 0
		if qa ~= qb then
			return qa > qb
		end
		return tostring(a.name or "") < tostring(b.name or "")
	end)
end

function WV.SaveDeals()
	local out = {}
	for i = 1, #WV.deals do
		local d = WV.deals[i]
		out[i] = {
			id = d.id,
			name = d.name,
			texture = d.texture,
			quality = d.quality,
			unit = d.unit,
			sell = d.sell,
			diff = d.diff,
			qty = d.qty,
			itemKey = d.itemKey,
		}
	end
	local db = WV.DB()
	db.deals = out
	db.realm = WV.Realm()
	db.savedAt = WV.Now()
end

function WV.LoadDeals()
	local db = WV.DB()
	WV.shown = {}
	if db.realm and db.realm ~= "" and db.realm ~= WV.Realm() then
		return
	end
	if type(db.deals) ~= "table" then
		return
	end
	for i = 1, #db.deals do
		local d = db.deals[i]
		if type(d) == "table" and tonumber(d.id) and tonumber(d.diff) and tonumber(d.diff) > 0 then
			WV.shown[#WV.shown + 1] = d
		end
	end
	WV.SortDeals(WV.shown)
end

function WV.AddStack(itemID, name, texture, quality, count, buyout, itemKey, aggregate)
	itemID = tonumber(itemID)
	count = tonumber(count) or 0
	buyout = WV.CopperNum(buyout) or 0
	if not itemID or count <= 0 or buyout <= 0 then
		return
	end
	if not WV.ItemExists(itemID) then
		return
	end
	local token = WV.KeyToken(itemID, itemKey)
	local g = WV.groups[token]
	if not g then
		g = {
			id = itemID,
			name = tostring(name or ""),
			texture = texture,
			quality = tonumber(quality) or 1,
			stacks = {},
		}
		WV.groups[token] = g
	end
	if type(name) == "string" and name ~= "" then
		g.name = name
	end
	if texture and texture ~= 0 then
		g.texture = texture
	end
	if quality ~= nil then
		g.quality = tonumber(quality) or g.quality
	end
	if type(itemKey) == "table" and tonumber(itemKey.itemID) then
		g.itemKey = itemKey
	end
	local stacks = g.stacks
	-- [3]=aggregate：整表摘要只有最低价+总件数，不能把总件数当成「低于卖店」的件数
	stacks[#stacks + 1] = { count, buyout, aggregate and true or nil }
end

function WV.Consider(token, sell)
	local g = WV.groups[token]
	if not g or g.done then
		return
	end
	g.done = true
	local itemID = tonumber(g.id)
	sell = tonumber(sell) or 0
	if not itemID or sell <= 0 then
		return
	end
	local minUnit, qty, needQty
	local stacks = g.stacks
	for i = 1, #stacks do
		local count = stacks[i][1]
		local buyout = stacks[i][2]
		local aggregate = stacks[i][3] and true or false
		if count > 0 and buyout > 0 then
			local unit = buyout / count
			if aggregate then
				if unit > 0 and unit <= sell - 1 then
					if not minUnit or unit < minUnit then
						minUnit = unit
					end
					needQty = true
				end
			elseif buyout <= (sell - 1) * count then
				qty = (qty or 0) + count
				if not minUnit or unit < minUnit then
					minUnit = unit
				end
			end
		end
	end
	if not minUnit then
		return
	end
	if needQty and (not qty or qty <= 0) then
		qty = 0
	elseif not qty or qty <= 0 then
		return
	end
	local name = g.name
	if (name == "" or name:sub(1, 1) == "#") and g.itemKey and C_AuctionHouse and C_AuctionHouse.GetItemKeyInfo then
		local ok, info = pcall(C_AuctionHouse.GetItemKeyInfo, g.itemKey)
		if ok and type(info) == "table" and type(info.itemName) == "string" and info.itemName ~= "" then
			name = info.itemName
			g.name = name
		end
	end
	if name == "" then
		local n = GetItemInfo and GetItemInfo(itemID)
		name = n or ("#" .. itemID)
	end
	WV.deals[#WV.deals + 1] = {
		id = itemID,
		name = name,
		texture = g.texture,
		quality = g.quality,
		unit = minUnit,
		sell = sell,
		diff = sell - minUnit,
		qty = qty,
		needQty = needQty and true or nil,
		itemKey = g.itemKey,
	}
end

function WV.FinishScan(emptyNote)
	if WV.phase ~= "wait" and WV.phase ~= "read" and WV.phase ~= "prices" then
		return
	end
	WV.phase = "done"
	WV.SortDeals(WV.deals)
	WV.shown = WV.deals
	WV.SaveDeals()
	WV.DB().lastRefreshAt = WV.Now()
	WV.SetListMask(false)
	WV.SetRefreshEnabled(true)
	WV.UpdateLastRefreshLabel()
	local n = #WV.shown
	if emptyNote and emptyNote ~= "" then
		WV.SetStatus(emptyNote, WV.GOLD, true)
	elseif n <= 0 then
		WV.SetStatus("没有拍卖价低于商店的商品", WV.GOLD, true)
	elseif n > WV.PAINT_CAP then
		WV.SetStatus(string.format("共 %d 件，按价差只画出前 %d 件", n, WV.PAINT_CAP), WV.GOLD, true)
	else
		WV.SetStatus(string.format("%d 件低于商店价", n), WV.GOLD, true)
	end
	if WV.panel and WV.panel:IsShown() and not WV.panelCollapsed then
		WV.PaintRows()
	end
	WV.bgNeededScan = false
	WV.StartQtyRefine()
end

function WV.ArmPriceTimeout()
	if WV.priceTimeoutArmed then
		return
	end
	WV.priceTimeoutArmed = true
	local g = WV.gen
	if not (C_Timer and C_Timer.After) then
		WV.FinishScan()
		return
	end
	C_Timer.After(12, function()
		if g ~= WV.gen or WV.phase ~= "prices" then
			return
		end
		WV.FinishScan()
	end)
end

function WV.PriceStatus()
	local total = #WV.priceIds
	local doneN = WV.priceIndex - 1
	if doneN < 0 then
		doneN = 0
	end
	if doneN > total then
		doneN = total
	end
	if WV.bgNeededScan then
		WV.SetStatus(string.format("后台更新… 核对商店价 %d/%d", doneN, total), WV.MUTED, false)
	else
		WV.SetStatus(string.format("正在核对商店价… %d/%d", doneN, total), WV.GOLD, false)
	end
end

-- forward PumpPrices

function WV.OnItemReady(itemID)
	itemID = tonumber(itemID)
	if not itemID or WV.phase ~= "prices" then
		return
	end
	if type(WV.waiting[itemID]) ~= "table" then
		return
	end
	local bag = WV.waiting[itemID]
	if type(bag) ~= "table" then
		return
	end
	WV.waiting[itemID] = nil
	local left = 0
	for _ in pairs(bag) do
		left = left + 1
	end
	WV.waitCount = WV.waitCount - left
	if WV.waitCount < 0 then
		WV.waitCount = 0
	end
	local sell, known = WV.VendorSell(itemID)
	if known then
		for token in pairs(bag) do
			WV.Consider(token, sell)
		end
	end
	if WV.priceIndex > #WV.priceIds and WV.waitCount <= 0 then
		WV.FinishScan()
	end
end

WV.PumpPrices = function()
	local g = WV.gen
	if WV.phase ~= "prices" or g ~= WV.gen then
		return
	end
	local n = 0
	while WV.priceIndex <= #WV.priceIds and n < 80 do
		local token = WV.priceIds[WV.priceIndex]
		WV.priceIndex = WV.priceIndex + 1
		n = n + 1
		local grp = WV.groups[token]
		local id = grp and tonumber(grp.id)
		local sell, known = WV.VendorSell(id)
		if known then
			WV.Consider(token, sell)
		elseif id then
			if type(WV.waiting[id]) ~= "table" then
				WV.waiting[id] = {}
				if C_Item and C_Item.RequestLoadItemDataByID then
					pcall(C_Item.RequestLoadItemDataByID, id)
				elseif GetItemInfo then
					pcall(GetItemInfo, id)
				end
			end
			if not WV.waiting[id][token] then
				WV.waiting[id][token] = true
				WV.waitCount = WV.waitCount + 1
			end
		end
	end
	WV.PriceStatus()
	if WV.priceIndex <= #WV.priceIds then
		if C_Timer and C_Timer.After then
			C_Timer.After(0.02, function()
				if g == WV.gen then
					WV.PumpPrices()
				end
			end)
		else
			WV.PumpPrices()
		end
		return
	end
	if WV.waitCount <= 0 then
		WV.FinishScan()
	else
		WV.ArmPriceTimeout()
	end
end

function WV.StartPriceCheck()
	WV.phase = "prices"
	WV.deals = {}
	WV.priceIds = {}
	WV.priceIndex = 1
	WV.waitCount = 0
	WV.waiting = {}
	WV.priceTimeoutArmed = false
	for id in pairs(WV.groups) do
		WV.priceIds[#WV.priceIds + 1] = id
	end
	if WV.bgNeededScan then
		WV.SetListMask(false)
		WV.SetStatus("后台更新… 核对商店价", WV.MUTED, false)
	else
		WV.SetListMask(true, "正在核对商店价")
	end
	if #WV.priceIds == 0 then
		WV.FinishScan("没有扫到在售商品")
		return
	end
	WV.PumpPrices()
end

-- forward ReadBatch

WV.ReadBatch = function()
	local g = WV.gen
	if WV.phase ~= "read" or g ~= WV.gen then
		return
	end
	local AH = C_AuctionHouse
	if not AH or not AH.GetReplicateItemInfo then
		WV.phase = "idle"
		WV.SetListMask(false)
		WV.SetRefreshEnabled(true)
		WV.SetStatus("读不了拍卖列表", WV.GOLD, true)
		return
	end
	local i = WV.readIndex
	local limit = math.min(WV.readTotal, i + 800)
	while i < limit do
		local ok, info = pcall(function()
			return { AH.GetReplicateItemInfo(i) }
		end)
		if ok and type(info) == "table" then
			WV.AddStack(info[17], info[1], info[2], info[4], info[3], info[10])
		end
		i = i + 1
	end
	WV.readIndex = i
	WV.SetStatus(string.format("正在扫描全部商品… %d/%d", WV.readIndex, WV.readTotal), WV.GOLD, false)
	if WV.readIndex < WV.readTotal then
		if C_Timer and C_Timer.After then
			C_Timer.After(0.01, function()
				if g == WV.gen then
					WV.ReadBatch()
				end
			end)
		else
			WV.ReadBatch()
		end
		return
	end
	WV.StartPriceCheck()
end

function WV.BeginRead(n)
	n = tonumber(n) or 0
	WV.groups = {}
	WV.readIndex = 0
	WV.readTotal = n
	if n <= 0 then
		WV.deals = {}
		WV.FinishScan("没有扫到在售商品")
		return
	end
	WV.phase = "read"
	WV.SetListMask(true, "正在扫描全部商品")
	WV.SetRefreshEnabled(false)
	WV.ReadBatch()
end

function WV.AhShown()
	local ah = _G.AuctionHouseFrame or _G.AuctionFrame
	return ah and ah.IsShown and ah:IsShown()
end

WV.BROWSE_PAGE = 500

function WV.CountGroups()
	local n = 0
	for _ in pairs(WV.groups) do
		n = n + 1
	end
	return n
end

function WV.IngestBrowseList(results)
	if type(results) ~= "table" then
		return
	end
	local AH = C_AuctionHouse
	for i = 1, #results do
		local row = results[i]
		if type(row) == "table" then
			local key = row.itemKey
			local id = (key and tonumber(key.itemID)) or tonumber(row.itemID)
			local qty = tonumber(row.totalQuantity or row.TotalQuantity) or 0
			local unit = WV.CopperNum(row.minPrice or row.MinPrice)
			if id and qty > 0 and unit and unit > 0 then
				local name, texture, quality
				if AH and AH.GetItemKeyInfo and key then
					local ok, packed = pcall(function()
						return { AH.GetItemKeyInfo(key) }
					end)
					if ok and type(packed) == "table" then
						local info = packed[1]
						if type(info) == "table" then
							name = info.itemName
							texture = info.iconFileID or info.icon
							quality = info.quality
						elseif type(info) == "string" then
							name = info
							quality = packed[3]
							texture = packed[4]
						end
					end
				end
				WV.AddStack(id, name, texture, quality, qty, unit * qty, key, true)
			end
		end
	end
end

function WV.BrowseContinue()
	if WV.phase ~= "browse" or not WV.browseSawPage then
		return
	end
	local AH = C_AuctionHouse
	local full = true
	if AH and AH.HasFullBrowseResults then
		local ok, v = pcall(AH.HasFullBrowseResults)
		if ok then
			full = v and true or false
		end
	end
	if WV.bgNeededScan then
		WV.SetStatus(string.format("后台更新… 已收到 %d 种", WV.CountGroups()), WV.MUTED, false)
	else
		WV.SetStatus(string.format("正在扫描全部商品… 已收到 %d 种", WV.CountGroups()), WV.GOLD, false)
	end
	if not full and AH and AH.RequestMoreBrowseResults then
		pcall(AH.RequestMoreBrowseResults)
		return
	end
	WV.DB().lastScanAt = WV.Now()
	WV.StartPriceCheck()
end

WV.StartScan = function(isBackground)
	if WV.GetActiveTab() == "board" then
		return
	end
	if WV.phase == "wait" or WV.phase == "read" or WV.phase == "browse" or WV.phase == "prices" then
		return
	end
	WV.StopQtyRefine()
	if not WV.AhShown() then
		WV.SetStatus("先打开拍卖行", WV.GOLD, true)
		return
	end
	local AH = C_AuctionHouse
	if not AH or not AH.SendBrowseQuery then
		WV.SetStatus("这个拍卖行不能整表扫描", WV.GOLD, true)
		return
	end
	WV.gen = WV.gen + 1
	local g = WV.gen
	WV.groups = {}
	WV.deals = {}
	WV.shown = {}
	WV.browseSawPage = false
	WV.bgNeededScan = isBackground and true or false
	WV.phase = "browse"
	if not WV.bgNeededScan then
		WV.PaintRows()
	end
	if WV.bgNeededScan then
		WV.SetListMask(false)
		WV.SetRefreshEnabled(true)
		WV.SetStatus("后台更新…", WV.MUTED, true)
	else
		WV.SetRefreshEnabled(false)
		WV.SetListMask(true, "正在扫描全部商品")
		WV.SetStatus("正在扫描全部商品…", WV.GOLD, true)
	end
	local ok = pcall(AH.SendBrowseQuery, {
		searchString = "",
		sorts = {},
		filters = {},
		itemClassFilters = {},
	})
	if not ok then
		WV.phase = "idle"
		WV.bgNeededScan = false
		WV.SetListMask(false)
		WV.SetRefreshEnabled(true)
		WV.SetStatus("没能开始扫描", WV.GOLD, true)
		if isBackground then
			WV.ScheduleBackgroundNeededScan(WV.BgScanSec())
		end
		return
	end
	if C_Timer and C_Timer.After then
		C_Timer.After(20, function()
			if g ~= WV.gen or WV.phase ~= "browse" or WV.CountGroups() > 0 then
				return
			end
			WV.phase = "idle"
			local wasBg = WV.bgNeededScan
			WV.bgNeededScan = false
			WV.SetListMask(false)
			WV.SetRefreshEnabled(true)
			WV.SetStatus("这次没要到全表。再点一次刷新。", WV.GOLD, true)
			if wasBg then
				WV.ScheduleBackgroundNeededScan(WV.BgScanSec())
			end
		end)
	end
end

function WV.IsBuyBusy()
	if not WV.pendingBuy then
		return false
	end
	local at = tonumber(WV.pendingBuy.at) or 0
	if at > 0 and (WV.Now() - at) <= 15 then
		return true
	end
	return false
end

WV.StopBackgroundNeededScan = function()
	WV.bgScanToken = (WV.bgScanToken or 0) + 1
end

WV.ScheduleBackgroundNeededScan = function(delay)
	if WV.panelCollapsed or not WV.panel or not WV.panel:IsShown() then
		return
	end
	if not (C_Timer and C_Timer.After) then
		return
	end
	WV.bgScanToken = (WV.bgScanToken or 0) + 1
	local tok = WV.bgScanToken
	C_Timer.After(tonumber(delay) or WV.BgScanSec(), function()
		if tok ~= WV.bgScanToken then
			return
		end
		if WV.panelCollapsed or not WV.panel or not WV.panel:IsShown() then
			return
		end
		if WV.IsBuyBusy() then
			WV.ScheduleBackgroundNeededScan(3)
			return
		end
		if WV.phase == "wait" or WV.phase == "read" or WV.phase == "browse" or WV.phase == "prices" then
			WV.ScheduleBackgroundNeededScan(5)
			return
		end
		WV.StartNeededBackgroundScan()
	end)
end

-- 窗口开着时的后台：同一套一页一页扫；无遮罩；点买可打断

WV.StartNeededBackgroundScan = function()
	if WV.phase == "wait" or WV.phase == "read" or WV.phase == "browse" or WV.phase == "prices" then
		WV.ScheduleBackgroundNeededScan(5)
		return
	end
	if WV.qtyRefinePending or (WV.qtyRefineQueue and WV.qtyRefineIndex > 0 and WV.qtyRefineIndex <= #WV.qtyRefineQueue) then
		WV.ScheduleBackgroundNeededScan(5)
		return
	end
	if WV.IsBuyBusy() then
		WV.ScheduleBackgroundNeededScan(3)
		return
	end
	if WV.panelCollapsed or not WV.panel or not WV.panel:IsShown() then
		return
	end
	WV.StartScan(true)
end

-- —— 点一行：搜名字并填数量（跟买箱子同一套拍卖行操作） ——
-- 购买页从便宜到贵一档一档列。只累加单价低于卖店的件数；到了不低于卖店的档就停。

WV.QtyUnderVendor = function(itemId, sell, itemKey)
	sell = tonumber(sell) or 0
	itemId = tonumber(itemId)
	if not itemId or sell <= 0 then
		return 0, false
	end
	local AH = C_AuctionHouse
	if not AH then
		return 0, false
	end
	if AH.GetNumCommoditySearchResults and AH.GetCommoditySearchResultInfo then
		local ok, n = pcall(AH.GetNumCommoditySearchResults, itemId)
		n = ok and tonumber(n) or 0
		if n > 0 then
			local total, sawDear = 0, false
			for i = 1, n do
				local ok2, info = pcall(AH.GetCommoditySearchResultInfo, itemId, i)
				if ok2 and type(info) == "table" then
					local unit = WV.CopperNum(info.unitPrice or info.price)
					local qty = tonumber(info.quantity) or 0
					if unit and unit > 0 and qty > 0 then
						if unit > sell - 1 then
							-- 单价必须至少比卖店价低 1 铜
							sawDear = true
							break
						end
						total = total + qty
					end
				end
			end
			if not sawDear and AH.HasFullCommoditySearchResults and AH.RequestMoreCommoditySearchResults then
				local okFull, full = pcall(AH.HasFullCommoditySearchResults, itemId)
				if okFull and not full then
					pcall(AH.RequestMoreCommoditySearchResults, itemId)
				end
			end
			return math.floor(total), true
		end
	end
	if itemKey and AH.GetNumItemSearchResults and AH.GetItemSearchResultInfo then
		local ok, n = pcall(AH.GetNumItemSearchResults, itemKey)
		n = ok and tonumber(n) or 0
		if n > 0 then
			local total, sawDear = 0, false
			for i = 1, n do
				local ok2, info = pcall(AH.GetItemSearchResultInfo, itemKey, i)
				if ok2 and type(info) == "table" then
					local qty = tonumber(info.quantity) or 1
					local buyout = WV.CopperNum(info.buyoutAmount or info.buyoutPrice)
					local unit = buyout
					if buyout and qty > 1 then
						unit = buyout / qty
					end
					if unit and unit > 0 and qty > 0 then
						if buyout > (sell - 1) * qty then
							-- 按整组数量核算，确保每件至少便宜 1 铜
							sawDear = true
							break
						end
						total = total + qty
					end
				end
			end
			if not sawDear and AH.HasFullItemSearchResults and AH.RequestMoreItemSearchResults then
				local okFull, full = pcall(AH.HasFullItemSearchResults, itemKey)
				if okFull and not full then
					pcall(AH.RequestMoreItemSearchResults, itemKey)
				end
			end
			return math.floor(total), true
		end
	end
	return 0, false
end

WV.PriceSorts = function()
	local price = (Enum and Enum.AuctionHouseSortOrder and (Enum.AuctionHouseSortOrder.Buyout or Enum.AuctionHouseSortOrder.Price)) or 4
	local name = (Enum and Enum.AuctionHouseSortOrder and Enum.AuctionHouseSortOrder.Name) or 1
	return {
		{ sortOrder = price, reverseSort = false },
		{ sortOrder = name, reverseSort = false },
	}
end

WV.AuctionItemID = function(row)
	if type(row) ~= "table" then
		return nil
	end
	if row.itemKey and row.itemKey.itemID then
		return tonumber(row.itemKey.itemID)
	end
	if row.itemID then
		return tonumber(row.itemID)
	end
	return nil
end

WV.StopQtyRefine = function()
	WV.qtyRefineGen = (WV.qtyRefineGen or 0) + 1
	WV.qtyRefineQueue = {}
	WV.qtyRefineIndex = 0
	WV.qtyRefinePending = nil
end

WV.AdvanceQtyRefine = function()
	local g = WV.qtyRefineGen
	if WV.pendingBuy then
		return
	end
	if WV.phase == "browse" or WV.phase == "wait" or WV.phase == "read" or WV.phase == "prices" then
		return
	end
	if WV.qtyRefineIndex > #WV.qtyRefineQueue then
		WV.qtyRefinePending = nil
		WV.SaveDeals()
		local n = #WV.shown
		if n <= 0 then
			WV.SetStatus("没有拍卖价低于商店的商品", WV.GOLD, true)
		elseif n > WV.PAINT_CAP then
			WV.SetStatus(string.format("共 %d 件，按价差只画出前 %d 件", n, WV.PAINT_CAP), WV.GOLD, true)
		else
			WV.SetStatus(string.format("%d 件低于商店价", n), WV.GOLD, true)
		end
		if WV.panel and WV.panel:IsShown() and not WV.panelCollapsed then
			WV.PaintRows()
		end
		WV.ScheduleBackgroundNeededScan(WV.BgScanSec())
		return
	end
	local deal = WV.qtyRefineQueue[WV.qtyRefineIndex]
	WV.qtyRefineIndex = WV.qtyRefineIndex + 1
	if type(deal) ~= "table" or not deal.needQty then
		WV.AdvanceQtyRefine()
		return
	end
	local AH = C_AuctionHouse
	if not AH or not AH.MakeItemKey or not AH.SendSearchQuery then
		deal.needQty = nil
		WV.AdvanceQtyRefine()
		return
	end
	local key = deal.itemKey
	if type(key) ~= "table" or not tonumber(key.itemID) then
		local ok, k = pcall(AH.MakeItemKey, deal.id)
		if ok then
			key = k
			deal.itemKey = k
		end
	end
	if type(key) ~= "table" then
		deal.needQty = nil
		WV.AdvanceQtyRefine()
		return
	end
	WV.qtyRefinePending = deal
	local doneN = WV.qtyRefineIndex - 1
	if doneN < 0 then
		doneN = 0
	end
	if WV.bgNeededScan then
		WV.SetStatus(string.format("后台更新… 核对低于卖店的件数 %d/%d", doneN, #WV.qtyRefineQueue), WV.MUTED, false)
	else
		WV.SetStatus(string.format("正在核对低于卖店的件数… %d/%d", doneN, #WV.qtyRefineQueue), WV.GOLD, false)
	end
	pcall(AH.SendSearchQuery, key, WV.PriceSorts(), false)
	if C_Timer and C_Timer.After then
		C_Timer.After(1.2, function()
			if g ~= WV.qtyRefineGen or WV.qtyRefinePending ~= deal then
				return
			end
			local q = WV.QtyUnderVendor(deal.id, deal.sell, deal.itemKey)
			deal.qty = tonumber(q) or 0
			deal.needQty = nil
			WV.qtyRefinePending = nil
			if WV.panel and WV.panel:IsShown() and not WV.panelCollapsed then
				WV.PaintRows()
			end
			WV.AdvanceQtyRefine()
		end)
	else
		local q = WV.QtyUnderVendor(deal.id, deal.sell, deal.itemKey)
		deal.qty = tonumber(q) or 0
		deal.needQty = nil
		WV.qtyRefinePending = nil
		WV.AdvanceQtyRefine()
	end
end

WV.OnQtyRefineResults = function(itemIdOrKey)
	if not WV.qtyRefinePending or WV.pendingBuy then
		return false
	end
	local deal = WV.qtyRefinePending
	local id = tonumber(deal.id)
	local got = tonumber(itemIdOrKey)
	if not got and type(itemIdOrKey) == "table" then
		got = WV.AuctionItemID(itemIdOrKey)
	end
	if got and id and got ~= id then
		return false
	end
	local q, found = WV.QtyUnderVendor(deal.id, deal.sell, deal.itemKey)
	if not found then
		return true
	end
	deal.qty = tonumber(q) or 0
	deal.needQty = nil
	WV.qtyRefinePending = nil
	if WV.panel and WV.panel:IsShown() and not WV.panelCollapsed then
		WV.PaintRows()
	end
	local g = WV.qtyRefineGen
	if C_Timer and C_Timer.After then
		C_Timer.After(0.05, function()
			if g == WV.qtyRefineGen then
				WV.AdvanceQtyRefine()
			end
		end)
	else
		WV.AdvanceQtyRefine()
	end
	return true
end

WV.StartQtyRefine = function()
	WV.StopQtyRefine()
	WV.qtyRefineQueue = {}
	for i = 1, #WV.deals do
		local d = WV.deals[i]
		if type(d) == "table" and d.needQty then
			WV.qtyRefineQueue[#WV.qtyRefineQueue + 1] = d
		end
	end
	if #WV.qtyRefineQueue == 0 then
		WV.ScheduleBackgroundNeededScan(WV.BgScanSec())
		return
	end
	WV.qtyRefineIndex = 1
	if WV.bgNeededScan then
		WV.SetStatus(string.format("后台更新… 核对低于卖店的件数 0/%d", #WV.qtyRefineQueue), WV.MUTED, false)
	else
		WV.SetStatus(string.format("正在核对低于卖店的件数… 0/%d", #WV.qtyRefineQueue), WV.GOLD, false)
	end
	WV.AdvanceQtyRefine()
end


-- 词缀装备全名搜不到（孤狼之久战盾牌）。先搜底材名（久战盾牌），再在结果里点中全名。
