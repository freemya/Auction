
local addonName, WV = ...
WV = WV or {}

-- 从当前拍卖行购买界面读正在买的物品编号（没有则返回 nil）
function WV.GetAhBuyFrameItemId()
	local ahf = _G.AuctionHouseFrame
	if not ahf then
		return nil
	end
	local function idFromKey(key)
		if type(key) == "table" then
			return tonumber(key.itemID)
		end
		return nil
	end
	local function idFromFrame(frame)
		if not frame then
			return nil
		end
		local shown = true
		if type(frame.IsShown) == "function" then
			shown = frame:IsShown()
		end
		if not shown then
			return nil
		end
		local id = idFromKey(frame.itemKey)
		if id then
			return id
		end
		if frame.BuyDisplay then
			id = idFromKey(frame.BuyDisplay.itemKey)
			if id then
				return id
			end
			if type(frame.BuyDisplay.GetItemID) == "function" then
				local ok, v = pcall(frame.BuyDisplay.GetItemID, frame.BuyDisplay)
				if ok then
					id = tonumber(v)
					if id then
						return id
					end
				end
			end
		end
		if type(frame.GetItemID) == "function" then
			local ok, v = pcall(frame.GetItemID, frame)
			if ok then
				id = tonumber(v)
				if id then
					return id
				end
			end
		end
		if type(frame.GetItemKey) == "function" then
			local ok, key = pcall(frame.GetItemKey, frame)
			if ok then
				id = idFromKey(key)
				if id then
					return id
				end
			end
		end
		return nil
	end
	return idFromFrame(ahf.CommoditiesBuyFrame) or idFromFrame(ahf.ItemBuyFrame)
end

function WV.TrySetQuantityBox(qty)
	qty = tonumber(qty) or 0
	if qty <= 0 then
		return false
	end
	local ahf = _G.AuctionHouseFrame
	if not ahf then
		return false
	end

	local function fireTextChanged(box)
		if not box or type(box.GetScript) ~= "function" then
			return
		end
		local script = box:GetScript("OnTextChanged")
		if script then
			pcall(script, box, true)
		end
		if type(box.ClearFocus) == "function" then
			pcall(box.ClearFocus, box)
		end
	end

	local function applyToQuantityInput(qi)
		if not qi then
			return false
		end
		if type(qi.SetNumber) == "function" then
			local okSet = pcall(qi.SetNumber, qi, qty)
			if okSet then
				local box = qi.InputBox
				if box then
					fireTextChanged(box)
				end
				return true
			end
		end
		local box = qi.InputBox or qi
		if type(box.SetNumber) == "function" then
			pcall(box.SetNumber, box, qty)
		end
		if type(box.SetText) == "function" then
			pcall(box.SetText, box, tostring(qty))
		end
		fireTextChanged(box)
		return true
	end

	local applied = false
	local buy = ahf.CommoditiesBuyFrame
	if buy then
		if buy.BuyDisplay then
			local bd = buy.BuyDisplay
			if applyToQuantityInput(bd.QuantityInput) then
				applied = true
			end
			if type(bd.SetQuantity) == "function" then
				pcall(bd.SetQuantity, bd, qty)
				applied = true
			end
			if type(bd.UpdateTotalPrice) == "function" then
				pcall(bd.UpdateTotalPrice, bd)
			end
			if type(bd.RefreshTotalPrice) == "function" then
				pcall(bd.RefreshTotalPrice, bd)
			end
		end
		if applyToQuantityInput(buy.QuantityInput) then
			applied = true
		end
		if type(buy.SetQuantity) == "function" then
			pcall(buy.SetQuantity, buy, qty)
			applied = true
		end
		if type(buy.UpdateTotalPrice) == "function" then
			pcall(buy.UpdateTotalPrice, buy)
		end
	end
	if ahf.ItemBuyFrame and applyToQuantityInput(ahf.ItemBuyFrame.QuantityInput) then
		applied = true
	end
	return applied
end

function WV.ApplyCheapQty()
	if not WV.pendingBuy then
		return false
	end
	local sell = tonumber(WV.pendingBuy.sell) or 0
	if sell <= 0 then
		local live = WV.VendorSell(WV.pendingBuy.id)
		sell = tonumber(live) or 0
		WV.pendingBuy.sell = sell
	end
	if sell <= 0 then
		return false
	end

	local qty, found = WV.QtyUnderVendor(
		WV.pendingBuy.id,
		sell,
		WV.pendingBuy.itemKey
	)
	if not found then
		return false
	end

	WV.pendingBuy.priced = true
	WV.pendingBuy.qty = qty
	WV.pendingBuy.readyAt = WV.Now()

	if WV.pendingBuy.fastRightBuy then
		if qty <= 0 then
			WV.SetStatus(
				"价格保护：没有低于卖店价 1 铜的可买数量",
				WV.GOLD,
				true
			)
			return true
		end
	end

	local name = tostring(WV.pendingBuy.name or WV.pendingBuy.id)
	if qty <= 0 then
		WV.SetStatus(
			string.format("已选中：%s，没有低于商店价的数量", name),
			WV.GOLD,
			true
		)
		return true
	end

	WV.TrySetQuantityBox(qty)

	if WV.pendingBuy.fastRightBuy then
		WV.SetStatus(
			string.format("价格已核验：%s × %d，再次右键本行购买", name, qty),
			WV.GOLD,
			true
		)
	else
		WV.SetStatus(
			string.format("已选中：%s × %d，确认购买即可", name, qty),
			WV.GOLD,
			true
		)
	end

	return true
end

function WV.ScheduleCheapFill(itemId)
	itemId = tonumber(itemId)
	if not (C_Timer and C_Timer.After) then
		WV.ApplyCheapQty()
		return
	end
	local delays = { 0.05, 0.2, 0.45, 0.9, 1.4, 2.2, 3.2 }
	for i = 1, #delays do
		local d = delays[i]
		C_Timer.After(d, function()
			if not WV.pendingBuy or tonumber(WV.pendingBuy.id) ~= itemId then
				return
			end
			WV.ApplyCheapQty()
		end)
	end
end

function WV.ScheduleFillQuantity(qty, itemId)
	qty = tonumber(qty) or 0
	itemId = tonumber(itemId)
	if qty <= 0 or not (C_Timer and C_Timer.After) then
		WV.TrySetQuantityBox(qty)
		return
	end
	local delays = { 0.05, 0.2, 0.45, 0.9, 1.4 }
	for i = 1, #delays do
		local d = delays[i]
		C_Timer.After(d, function()
			if not WV.pendingBuy then
				return
			end
			if itemId and tonumber(WV.pendingBuy.id) ~= itemId then
				return
			end
			WV.TrySetQuantityBox(WV.pendingBuy.qty or qty)
		end)
	end
end

function WV.SetAhSearchText(text)
	local ahf = _G.AuctionHouseFrame
	text = tostring(text or "")
	if ahf and type(ahf.SetSearchText) == "function" then
		local ok = pcall(ahf.SetSearchText, ahf, text)
		if ok then
			return true
		end
	end
	if ahf and ahf.SearchBar then
		local box = ahf.SearchBar.SearchBox or ahf.SearchBar.SearchInput or ahf.SearchBar.InputBox
		if box and box.SetText then
			pcall(box.SetText, box, text)
			if box.ClearFocus then
				pcall(box.ClearFocus, box)
			end
			return true
		end
	end
	if _G.BrowseName and _G.BrowseName.SetText then
		pcall(_G.BrowseName.SetText, _G.BrowseName, text)
		return true
	end
	return false
end

function WV.BaseSearchName(itemId, fullName, itemKey)
	fullName = tostring(fullName or "")
	itemId = tonumber(itemId)
	local suffix = 0
	if type(itemKey) == "table" then
		suffix = tonumber(itemKey.itemSuffix) or 0
	end
	local hasAffix = suffix ~= 0 or (fullName:find("之", 1, true) ~= nil)
	if not hasAffix then
		return fullName
	end
	if itemId then
		WV.EnsureItemCached(itemId)
		local base = GetItemInfo and select(1, GetItemInfo(itemId))
		base = tostring(base or "")
		if base ~= "" and base ~= fullName then
			return base
		end
	end
	local after = fullName:match("^.-之(.+)$")
	if after and after ~= "" then
		return after
	end
	return fullName
end

-- 点一行：切购买页 → 清筛选 → 填名字 → 搜索 → 选中结果
function WV.RunAhSearch(itemId, matName)
	itemId = tonumber(itemId)
	matName = tostring(matName or "")
	if matName == "" and itemId then
		WV.EnsureItemCached(itemId)
		local n = GetItemInfo and select(1, GetItemInfo(itemId))
		matName = tostring(n or "")
	end
	if matName == "" then
		return false
	end

	local ahf = _G.AuctionHouseFrame

	if ahf and ahf.SetDisplayMode and _G.AuctionHouseFrameDisplayMode then
		local dm = _G.AuctionHouseFrameDisplayMode
		local mode = dm.Buy or dm.AllAuctions or dm.BuyCommodities or dm.CommoditiesBuy
		if mode then
			pcall(ahf.SetDisplayMode, ahf, mode)
		end
	end

	-- 清除拍卖行分类和筛选条件
	do
		if ahf and ahf.CategoriesList and type(ahf.CategoriesList.SetSelectedCategory) == "function" then
			pcall(ahf.CategoriesList.SetSelectedCategory, ahf.CategoriesList, nil)
		end
		if ahf and ahf.SearchBar and ahf.SearchBar.FilterButton then
			local fb = ahf.SearchBar.FilterButton
			if type(fb.Reset) == "function" then
				pcall(fb.Reset, fb)
			elseif fb.ClearFiltersButton and type(fb.ClearFiltersButton.Click) == "function" then
				pcall(fb.ClearFiltersButton.Click, fb.ClearFiltersButton)
			end
			if type(ahf.SearchBar.UpdateClearFiltersButton) == "function" then
				pcall(ahf.SearchBar.UpdateClearFiltersButton, ahf.SearchBar)
			end
		end
		local bro = _G.AuctionFrameBrowse
		if type(bro) == "table" then
			bro.selectedClass = nil
			bro.selectedClassIndex = nil
			bro.selectedSubclass = nil
			bro.selectedSubclassIndex = nil
			bro.selectedInvtype = nil
			bro.selectedInvtypeIndex = nil
		end
		if _G.BrowseMinLevel and _G.BrowseMinLevel.SetText then
			pcall(_G.BrowseMinLevel.SetText, _G.BrowseMinLevel, "")
		end
		if _G.BrowseMaxLevel and _G.BrowseMaxLevel.SetText then
			pcall(_G.BrowseMaxLevel.SetText, _G.BrowseMaxLevel, "")
		end
		if _G.IsUsableCheckButton and _G.IsUsableCheckButton.SetChecked then
			pcall(_G.IsUsableCheckButton.SetChecked, _G.IsUsableCheckButton, false)
		end
		if _G.AuctionFrameFilters_Update then
			pcall(_G.AuctionFrameFilters_Update)
		end
	end

	WV.SetAhSearchText(matName)

	if _G.BrowseName and _G.BrowseName.SetText then
		pcall(_G.BrowseName.SetText, _G.BrowseName, matName)
		if _G.AuctionFrameBrowse_Search then
			pcall(_G.AuctionFrameBrowse_Search)
			return true
		elseif _G.BrowseSearchButton and _G.BrowseSearchButton.Click then
			pcall(_G.BrowseSearchButton.Click, _G.BrowseSearchButton)
			return true
		end
	end

	if ahf and ahf.SearchBar then
		if type(ahf.SearchBar.StartSearch) == "function" then
			if pcall(ahf.SearchBar.StartSearch, ahf.SearchBar) then
				return true
			end
		end
		local btn = ahf.SearchBar.SearchButton
		if btn and btn.Click then
			if pcall(btn.Click, btn) then
				return true
			end
		end
	end

	local AH = C_AuctionHouse
	if AH and AH.SendBrowseQuery then
		if pcall(AH.SendBrowseQuery, {
			searchString = matName,
			sorts = WV.PriceSorts(),
			filters = {},
			itemClassFilters = {},
			minLevel = 0,
			maxLevel = 0,
		}) then
			return true
		end
	end
	return false
end

function WV.TrySelectExactFromBrowse()
	if not WV.pendingBuy then
		return false
	end
	local wantId = tonumber(WV.pendingBuy.id)
	local wantName = tostring(WV.pendingBuy.name or "")
	local wantKey = WV.pendingBuy.itemKey
	local affixed = (type(wantKey) == "table" and (tonumber(wantKey.itemSuffix) or 0) ~= 0)
		or (wantName:find("之", 1, true) ~= nil)
	local AH = C_AuctionHouse
	local ahf = _G.AuctionHouseFrame
	if not AH or not AH.GetBrowseResults or not ahf then
		return false
	end
	local ok, results = pcall(AH.GetBrowseResults)
	if not ok or type(results) ~= "table" or #results == 0 then
		return false
	end

	local keyRow, nameRow, idRow
	for i = 1, #results do
		local row = results[i]
		local key = row and row.itemKey
		local id = key and tonumber(key.itemID)
		if wantKey and WV.SameItemKey(key, wantKey) then
			keyRow = row
			break
		end
		if not nameRow and wantName ~= "" and AH.GetItemKeyInfo and key then
			local ok2, info = pcall(AH.GetItemKeyInfo, key)
			local rowName
			if ok2 and type(info) == "table" then
				rowName = tostring(info.itemName or "")
			elseif ok2 and type(info) == "string" then
				rowName = info
			end
			if rowName == wantName then
				nameRow = row
			end
		end
		if not affixed and not idRow and wantId and id and id == wantId then
			idRow = row
		end
	end
	local row = keyRow or nameRow or idRow
	if not row then
		return false
	end

	local selected = false
	if _G.AuctionHouseBrowseResultsFrameMixin and type(_G.AuctionHouseBrowseResultsFrameMixin.OnBrowseResultSelected) == "function" then
		selected = pcall(_G.AuctionHouseBrowseResultsFrameMixin.OnBrowseResultSelected, {}, row)
	end
	if not selected and type(ahf.SelectBrowseResult) == "function" then
		selected = pcall(ahf.SelectBrowseResult, ahf, row)
	end
	if not selected then
		return false
	end

	WV.pendingBuy.selected = true
	if type(row.itemKey) == "table" then
		WV.pendingBuy.itemKey = row.itemKey
	end
	if not WV.ApplyCheapQty() then
		WV.SetStatus(
			string.format("已点中：%s，正在只数低于商店的数量…", wantName ~= "" and wantName or ("#" .. tostring(wantId))),
			WV.GOLD,
			true
		)
		WV.ScheduleCheapFill(wantId)
	else
		WV.ScheduleCheapFill(wantId)
	end
	return true
end

-- FastRightBuy：在搜索结果中找到真实拍卖行记录后直接购买
function WV.TryFastRightBuy()
	local pending = WV.pendingBuy
	if not pending or not pending.fastRightBuy or pending.fastRightBuySent then
		return false
	end

	local itemID = tonumber(pending.id)
	local sell = tonumber(pending.sell) or 0
	local AH = C_AuctionHouse

	if not itemID or sell <= 1 or not AH then
		return false
	end

	-- 商品拍卖：按实际单价和数量核算
	if type(AH.GetNumCommoditySearchResults) == "function"
		and type(AH.GetCommoditySearchResultInfo) == "function" then

		local okN, count = pcall(AH.GetNumCommoditySearchResults, itemID)
		count = okN and tonumber(count) or 0

		if count > 0 then
			for i = 1, count do
				local okInfo, info = pcall(AH.GetCommoditySearchResultInfo, itemID, i)
				if okInfo and type(info) == "table" then
					local unitPrice = WV.CopperNum(info.unitPrice or info.price)
					local available = math.floor(tonumber(info.quantity) or 0)

					if unitPrice and unitPrice > 0
						and unitPrice <= sell - 1
						and available > 0 then

						local qty = math.min(
							available,
							math.floor(tonumber(pending.qty) or available)
						)

						if qty > 0 and type(AH.PlaceCommodityOrder) == "function" then
							pending.fastRightBuySent = true

							local okBuy, err = pcall(
								AH.PlaceCommodityOrder,
								itemID,
								qty,
								unitPrice
							)

							if okBuy then
								WV.SetStatus(
									string.format("右键购买已提交：ID %d × %d", itemID, qty),
									WV.PROFIT,
									true
								)
								return true
							end

							pending.fastRightBuySent = nil
							WV.SetStatus("右键购买失败：" .. tostring(err), WV.GOLD, true)
							return false
						end
					end
				end
			end
		end
	end

	-- 普通装备拍卖：按整组实际数量核算总价
	local itemKey = pending.itemKey

	if type(itemKey) == "table"
		and type(AH.GetNumItemSearchResults) == "function"
		and type(AH.GetItemSearchResultInfo) == "function" then

		local okN, count = pcall(AH.GetNumItemSearchResults, itemKey)
		count = okN and tonumber(count) or 0

		if count > 0 then
			for i = 1, count do
				local okInfo, info = pcall(AH.GetItemSearchResultInfo, itemKey, i)

				if okInfo and type(info) == "table" then
					local auctionID = tonumber(info.auctionID)
					local buyout = WV.CopperNum(info.buyoutAmount or info.buyoutPrice)
					local qty = math.max(1, math.floor(tonumber(info.quantity) or 1))

					-- 必须至少低于整组卖店总价 1 铜
					if auctionID and buyout and buyout > 0
						and buyout <= (sell - 1) * qty then

						if type(AH.PlaceBid) ~= "function" then
							WV.SetStatus("当前拍卖行不支持直接一口价 API", WV.GOLD, true)
							return false
						end

						pending.fastRightBuySent = true

						local okBuy, err = pcall(
							AH.PlaceBid,
							auctionID,
							buyout
						)

						if okBuy then
							WV.SetStatus(
								string.format("右键购买已提交：ID %d，拍卖 %d", itemID, auctionID),
								WV.PROFIT,
								true
							)
							return true
						end

						pending.fastRightBuySent = nil
						WV.SetStatus("右键购买失败：" .. tostring(err), WV.GOLD, true)
						return false
					end
				end
			end
		end
	end

	WV.SetStatus("价格保护：没有找到符合条件的可买拍卖", WV.GOLD, true)
	return false
end

function WV.SearchAndFill(itemId, matName, sell, itemKey, unitPrice, fastRightBuy)
	itemId = tonumber(itemId)
	matName = tostring(matName or "")
	sell = tonumber(sell) or 0
	unitPrice = tonumber(unitPrice) or 0
	fastRightBuy = fastRightBuy and true or false

	if not itemId then
		WV.SetStatus("这行没有可买的物品", WV.GOLD, true)
		return
	end

	-- 同一物品第二次右键：使用已经核验好的搜索结果购买
	local old = WV.pendingBuy

	if fastRightBuy
		and old
		and old.fastRightBuy
		and tonumber(old.id) == itemId then

		if old.fastRightBuySent then
			WV.SetStatus("这笔购买已经提交，请勿重复点击", WV.GOLD, true)
			return
		end

		if old.selected
			and old.priced
			and old.readyAt
			and (WV.Now() - old.readyAt) >= 0
			and (WV.Now() - old.readyAt) <= 15 then

			WV.TryFastRightBuy()
			return
		end

		-- 第一次搜索还没准备好，不重新搜索，等待结果准备完成
		WV.SetStatus("正在核验价格，请稍后再次右键购买", WV.GOLD, true)
		return
	end

	-- 取消进行中的全表扫描，避免与拍卖行搜索冲突
	if WV.phase == "browse" or WV.phase == "wait"
		or WV.phase == "read" or WV.phase == "prices" then

		WV.gen = WV.gen + 1
		WV.phase = "idle"
		WV.browseSawPage = false
		WV.bgNeededScan = false
		WV.SetListMask(false)
		WV.SetRefreshEnabled(true)
		WV.ScheduleBackgroundNeededScan(WV.BgScanSec())
	end

	WV.StopQtyRefine()

	matName = matName:gsub("|c%x%x%x%x%x%x%x%x", "")
	matName = matName:gsub("|r", "")
	matName = matName:gsub("|n", " ")
	matName = matName:gsub("[\r\n]", " ")

	if matName == "" or matName:sub(1, 1) == "#" then
		WV.EnsureItemCached(itemId)
		matName = tostring(
			(GetItemInfo and select(1, GetItemInfo(itemId)))
			or ("#" .. itemId)
		)
	end

	local searchName = WV.BaseSearchName(itemId, matName, itemKey)

	WV.pendingBuy = {
		id = itemId,
		qty = 0,
		sell = sell,
		unit = unitPrice,
		name = matName,
		searchName = searchName,
		itemKey = itemKey,
		at = WV.Now(),
		selected = false,
		priced = false,
		readyAt = nil,
		fastRightBuy = fastRightBuy,
		fastRightBuySent = false,
	}

	if searchName ~= matName then
		WV.SetStatus(
			string.format("正在搜：%s（找 %s）…", searchName, matName),
			WV.GOLD,
			true
		)
	else
		WV.SetStatus(
			string.format("正在搜：%s…", matName),
			WV.GOLD,
			true
		)
	end

	local sent = WV.RunAhSearch(itemId, searchName)

	if not sent then
		WV.SetStatus("没法搜索（拍卖行开着吗？）", WV.GOLD, true)
		return
	end

	if searchName ~= matName then
		WV.SetStatus(
			string.format("已搜：%s，正在找 %s…", searchName, matName),
			WV.GOLD,
			true
		)
	else
		WV.SetStatus(
			string.format("已搜：%s，正在点中结果…", matName),
			WV.GOLD,
			true
		)
	end

	-- 定时器只负责选择结果和核算价格，不在定时器中购买
	if not (C_Timer and C_Timer.After) then
		WV.TrySelectExactFromBrowse()
		return
	end

	C_Timer.After(0.3, function()
		if WV.pendingBuy
			and tonumber(WV.pendingBuy.id) == itemId
			and not WV.pendingBuy.selected then
			WV.TrySelectExactFromBrowse()
		end
	end)

	C_Timer.After(0.8, function()
		if WV.pendingBuy
			and tonumber(WV.pendingBuy.id) == itemId
			and not WV.pendingBuy.selected then
			WV.TrySelectExactFromBrowse()
		end
	end)

	C_Timer.After(1.5, function()
		if WV.pendingBuy
			and tonumber(WV.pendingBuy.id) == itemId
			and not WV.pendingBuy.selected then

			if not WV.TrySelectExactFromBrowse() then
				WV.SetStatus(
					string.format("已搜：%s，请手动检查拍卖结果", searchName),
					WV.GOLD,
					true
				)
			end
		end
	end)
end

function WV.OnSearchResultsForBuy(itemID)
	if not WV.pendingBuy
		or tonumber(itemID) ~= tonumber(WV.pendingBuy.id) then
		return
	end

	WV.ApplyCheapQty()
	WV.ScheduleCheapFill(itemID)
end
