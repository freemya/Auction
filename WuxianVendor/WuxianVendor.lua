local addonName, WV = ...
WV = WV or {}

WV.boot = CreateFrame("Frame")

WV.boot:RegisterEvent("ADDON_LOADED")
WV.boot:SetScript("OnEvent", function(self, event, name)
	if event ~= "ADDON_LOADED" or name ~= addonName then
		return
	end
	WV.DB()
	WV.LoadDeals()
	WV.MigrateLocalRecords()
	WV.MigrateBoardNames()
	WV.EnsureBoardSelf()
	self:UnregisterEvent("ADDON_LOADED")
	pcall(self.RegisterEvent, self, "PLAYER_LOGIN")
	pcall(self.RegisterEvent, self, "PLAYER_ENTERING_WORLD")
	pcall(self.RegisterEvent, self, "PLAYER_LEVEL_UP")
	pcall(self.RegisterEvent, self, "AUCTION_HOUSE_SHOW")
	pcall(self.RegisterEvent, self, "AUCTION_HOUSE_CLOSED")
	pcall(self.RegisterEvent, self, "REPLICATE_ITEM_LIST_UPDATE")
	pcall(self.RegisterEvent, self, "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
	pcall(self.RegisterEvent, self, "AUCTION_HOUSE_BROWSE_RESULTS_ADDED")
	pcall(self.RegisterEvent, self, "ITEM_SEARCH_RESULTS_UPDATED")
	pcall(self.RegisterEvent, self, "COMMODITY_SEARCH_RESULTS_UPDATED")
	pcall(self.RegisterEvent, self, "ITEM_KEY_ITEM_INFO_RECEIVED")
	pcall(self.RegisterEvent, self, "GET_ITEM_INFO_RECEIVED")
	pcall(self.RegisterEvent, self, "ITEM_DATA_LOAD_RESULT")
	pcall(self.RegisterEvent, self, "COMMODITY_PURCHASE_SUCCEEDED")
	pcall(self.RegisterEvent, self, "AUCTION_HOUSE_PURCHASE_COMPLETED")
	self:SetScript("OnEvent", function(_, ev, ...)
		if ev == "PLAYER_LOGIN" or ev == "PLAYER_ENTERING_WORLD" then
			WV.EnsureBoardSelf()
			return
		end
		if ev == "PLAYER_LEVEL_UP" then
			WV.EnsureBoardSelf()
			return
		end
		if ev == "COMMODITY_PURCHASE_SUCCEEDED" then
			local itemID, quantity = ...
			itemID = tonumber(itemID)
			-- 买的不是点捡漏那件：清掉挂单，避免后面误记
			if WV.pendingBuy and itemID and tonumber(WV.pendingBuy.id) and itemID ~= tonumber(WV.pendingBuy.id) then
				WV.pendingBuy = nil
				return
			end
			WV.TryRecordPendingPurchase(itemID, quantity)
			return
		end
		if ev == "AUCTION_HOUSE_PURCHASE_COMPLETED" then
			-- 此事件没有物品编号。不能把「任意一笔购买」当成捡漏那一单。
			-- 大宗商品已由 COMMODITY_PURCHASE_SUCCEEDED 记账；这里只在能从购买界面读到编号且对得上时才记。
			if not WV.pendingBuy then
				return
			end
			local boughtId = WV.GetAhBuyFrameItemId and WV.GetAhBuyFrameItemId() or nil
			boughtId = tonumber(boughtId)
			if not boughtId then
				return
			end
			if tonumber(WV.pendingBuy.id) and boughtId ~= tonumber(WV.pendingBuy.id) then
				WV.pendingBuy = nil
				return
			end
			WV.TryRecordPendingPurchase(boughtId, WV.pendingBuy.qty)
			return
		end
		if ev == "GET_ITEM_INFO_RECEIVED" or ev == "ITEM_DATA_LOAD_RESULT" or ev == "ITEM_KEY_ITEM_INFO_RECEIVED" then
			local itemID = ...
			if type(itemID) == "table" then
				itemID = itemID.itemID
			end
			WV.OnItemReady(itemID)
			return
		end
		if ev == "AUCTION_HOUSE_SHOW" then
			WV.ShowPanel(false)
			return
		end
		if ev == "AUCTION_HOUSE_CLOSED" then
			WV.HidePanel()
			return
		end
		if ev == "REPLICATE_ITEM_LIST_UPDATE" then
			local waitingScan = WV.phase == "wait"
			local late = (not waitingScan) and WV.phase == "idle" and WV.attemptAt > 0 and (WV.Now() - WV.attemptAt) < 180
			if not waitingScan and not late then
				return
			end
			local AH = C_AuctionHouse
			local n = 0
			if AH and AH.GetNumReplicateItems then
				n = tonumber(AH.GetNumReplicateItems()) or 0
			end
			WV.DB().lastScanAt = WV.Now()
			WV.gen = WV.gen + 1
			WV.BeginRead(n)
			return
		end
		if ev == "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED" then
			if WV.phase == "browse" then
				local AH = C_AuctionHouse
				local ok, results = false, nil
				if AH and AH.GetBrowseResults then
					ok, results = pcall(AH.GetBrowseResults)
				end
				if ok and type(results) == "table" then
					-- 上一轮扫完后，结果还留在拍卖行里。新的一页最多 500 条才算这次刷新；整表旧缓存不算。
					if not WV.browseSawPage then
						if #results <= WV.BROWSE_PAGE then
							WV.browseSawPage = true
							WV.groups = {}
							WV.IngestBrowseList(results)
							WV.BrowseContinue()
						end
					elseif #results <= WV.BROWSE_PAGE then
						WV.groups = {}
						WV.IngestBrowseList(results)
						WV.BrowseContinue()
					end
				end
				return
			end
			if WV.pendingBuy and not WV.pendingBuy.selected then
				WV.TrySelectExactFromBrowse()
			end
			return
		end
		if ev == "AUCTION_HOUSE_BROWSE_RESULTS_ADDED" then
			if WV.phase == "browse" and WV.browseSawPage then
				WV.IngestBrowseList(...)
				WV.BrowseContinue()
				return
			end
			if WV.pendingBuy and not WV.pendingBuy.selected then
				WV.TrySelectExactFromBrowse()
			end
			return
		end
		if ev == "ITEM_SEARCH_RESULTS_UPDATED" then
			local itemKey = ...
			if WV.pendingBuy then
				local id = WV.AuctionItemID(itemKey)
				if not id or id == tonumber(WV.pendingBuy.id) then
					if type(itemKey) == "table" then
						WV.pendingBuy.itemKey = itemKey
					end
					WV.ApplyCheapQty()
					WV.ScheduleCheapFill(WV.pendingBuy.id)
				end
				return
			end
			-- 上架会刷此事件；收起且不在精修时不跟进，避免卡顿
			if (not WV.qtyRefinePending) and (WV.panelCollapsed or not WV.panel or not WV.panel:IsShown()) then
				return
			end
			WV.OnQtyRefineResults(itemKey)
			return
		end
		if ev == "COMMODITY_SEARCH_RESULTS_UPDATED" then
			if WV.pendingBuy then
				WV.OnSearchResultsForBuy(...)
				return
			end
			if (not WV.qtyRefinePending) and (WV.panelCollapsed or not WV.panel or not WV.panel:IsShown()) then
				return
			end
			WV.OnQtyRefineResults(...)
			return
		end
	end)
end)

SLASH_WUXIANVENDOR1 = "/卖店"
SLASH_WUXIANVENDOR2 = "/wxvendor"
SlashCmdList.WUXIANVENDOR = function()
	if not WV.AhShown() then
		if DEFAULT_CHAT_FRAME and DEFAULT_CHAT_FRAME.AddMessage then
			pcall(DEFAULT_CHAT_FRAME.AddMessage, DEFAULT_CHAT_FRAME, "|cfff7b90a[捡漏卖店]|r 先打开拍卖行。")
		end
		return
	end
	if WV.panel and WV.panel:IsShown() and not WV.panelCollapsed then
		WV.SetPanelCollapsed(true, false)
		return
	end
	WV.ShowPanel(true)
end
