local addonName, WV = ...
WV = WV or {}

-- 旧周榜 → 本机总榜：合并本周/上周金额，之后不再切周、不再收外人
WV.MigrateLocalRecords = function()
	local db = WV.DB()
	if db.localRecordsV == 1 then
		return
	end
	local merged = {}
	local function absorb(src)
		if type(src) ~= "table" then
			return
		end
		for key, row in pairs(src) do
			if type(row) == "table" then
				local name = tostring(row.name or key or "")
				name = WV.SanitizePlayerName(name, row.class)
				if name ~= "" then
					local copper = math.floor(tonumber(row.copper) or 0)
					if copper < 0 then
						copper = 0
					end
					local cur = merged[name]
					if type(cur) ~= "table" then
						merged[name] = {
							name = name,
							copper = copper,
							class = row.class,
							classFile = row.classFile,
							level = tonumber(row.level) or 0,
							updated = row.updated,
						}
					else
						cur.copper = math.floor(tonumber(cur.copper) or 0) + copper
						if row.class and row.class ~= "" then
							cur.class = row.class
						end
						if row.classFile and row.classFile ~= "" then
							cur.classFile = row.classFile
						end
						local lv = tonumber(row.level) or 0
						if lv > (tonumber(cur.level) or 0) then
							cur.level = lv
						end
						if row.updated and (not cur.updated or row.updated > cur.updated) then
							cur.updated = row.updated
						end
					end
				end
			end
		end
	end
	absorb(db.board)
	absorb(db.boardLast)
	db.board = merged
	db.boardLast = nil
	db.boardWeekId = nil
	db.boardLastWeekId = nil
	db.boardWeekTab = nil
	db.myCopper = nil
	db.localRecordsV = 1
end

-- 兼容旧调用名：不再切周，只做本机总榜迁移
WV.RotateBoardWeek = function()
	WV.MigrateLocalRecords()
	return false
end

WV.MigrateBoardNames = function()
	-- 旧错名「愈合」「愈合-德鲁伊」合并到正确「愈合 德鲁伊」
	local full = WV.PlayerFullName()
	if full == "" then
		return
	end
	local function mergeKey(board, oldKey)
		if not oldKey or oldKey == "" or oldKey == full then
			return
		end
		local oldRow = board[oldKey]
		if type(oldRow) ~= "table" then
			return
		end
		local fullRow = board[full]
		if type(fullRow) ~= "table" then
			oldRow.name = full
			board[full] = oldRow
		else
			fullRow.copper = math.max(tonumber(fullRow.copper) or 0, tonumber(oldRow.copper) or 0)
			fullRow.name = full
			if oldRow["local"] then
				fullRow["local"] = true
			end
		end
		board[oldKey] = nil
	end
	local board = WV.BoardTable()
	local short = full:match("^(%S+)")
	mergeKey(board, short)
	mergeKey(board, (short and short ~= "" and (short .. "-" .. (full:match("%s+(%S+)$") or ""))) or "")
	local drop = {}
	for key, row in pairs(board) do
		if type(row) == "table" and key ~= full then
			local n = tostring(row.name or key or "")
			if n == short or (short and n:sub(1, #short + 1) == short .. "-") then
				drop[#drop + 1] = key
			end
		end
	end
	for i = 1, #drop do
		mergeKey(board, drop[i])
	end
end

WV.BoardTable = function()
	local db = WV.DB()
	if type(db.board) ~= "table" then
		db.board = {}
	end
	return db.board
end

WV.GetActiveTab = function()
	local t = WV.DB().activeTab
	if t == "board" or t == "deals" then
		return t
	end
	return WV.activeTab or "deals"
end

WV.EnsureBoardSelf = function()
	WV.MigrateLocalRecords()
	WV.MigrateBoardNames()
	local db = WV.DB()
	if db.myCopper ~= nil then
		db.myCopper = nil
	end
	local full = WV.PlayerFullName()
	if full == "" then
		return
	end
	local board = WV.BoardTable()
	local row = board[full]
	if type(row) ~= "table" then
		row = { name = full, copper = 0 }
		board[full] = row
	end
	local className, classFile = WV.PlayerClassInfo()
	row.name = full
	row.copper = math.floor(tonumber(row.copper) or 0)
	if row.copper < 0 then
		row.copper = 0
	end
	if className ~= "" then
		row.class = className
	end
	if classFile ~= "" then
		row.classFile = classFile
	end
	row.level = WV.PlayerLevel()
	row.updated = WV.Now()
	-- 只有本机登过的角色才进「捡漏记录」
	row["local"] = true
end

function WV.SortBoardList(board, localOnly)
	local list = {}
	if type(board) ~= "table" then
		return list
	end
	for _, row in pairs(board) do
		if type(row) == "table" and tostring(row.name or "") ~= "" then
			if (not localOnly) or row["local"] then
				list[#list + 1] = row
			end
		end
	end
	table.sort(list, function(a, b)
		local ca = tonumber(a.copper) or 0
		local cb = tonumber(b.copper) or 0
		if ca ~= cb then
			return ca > cb
		end
		return tostring(a.name or "") < tostring(b.name or "")
	end)
	return list
end

WV.SortedBoardRows = function()
	WV.EnsureBoardSelf()
	return WV.SortBoardList(WV.BoardTable(), true)
end

-- 空实现：旧 UI/调用可能还摸到，已无外传
WV.EnsureBoardChannel = function() end
WV.BroadcastBoard = function() end
WV.RequestBoardSync = function()
	WV.EnsureBoardSelf()
end
WV.LogScoopReport = function() end
WV.ApplyScoopBoardRemote = function()
	return 0
end
WV.OnBoardAddonMessage = function() end
WV.OnBoardChannelChat = function() end
WV.GetBoardWeekTab = function()
	return "this"
end
WV.SetBoardWeekTab = function() end
WV.TrimBoardTop100 = function() end
WV.BoardLastTable = function()
	return {}
end
WV.SortedLastWeekRows = function()
	return {}
end
WV.CurrentWeekId = function()
	return 0
end

WV.RecordScoopProfit = function(copper)
	copper = math.floor(tonumber(copper) or 0)
	if copper <= 0 then
		return
	end
	WV.MigrateLocalRecords()
	local full = WV.PlayerFullName()
	if full == "" then
		return
	end
	local board = WV.BoardTable()
	local row = board[full]
	if type(row) ~= "table" then
		row = { name = full, copper = 0 }
		board[full] = row
	end
	row.name = full
	row.copper = math.floor(tonumber(row.copper) or 0) + copper
	row["local"] = true
	WV.EnsureBoardSelf()
	if WV.GetActiveTab() == "board" and WV.panel and WV.panel:IsShown() and not WV.panelCollapsed then
		WV.PaintRows()
	end
end

WV.TryRecordPendingPurchase = function(itemId, qty)
	if not WV.pendingBuy then
		return
	end
	-- 必须带上真实买到的物品编号；禁止用 pendingBuy.id 冒充「买了别的」
	itemId = tonumber(itemId)
	local wantId = tonumber(WV.pendingBuy.id)
	if not itemId or not wantId or itemId ~= wantId then
		return
	end
	qty = math.floor(tonumber(qty) or 0)
	local scoopQty = math.floor(tonumber(WV.pendingBuy.qty) or 0)
	if qty <= 0 then
		qty = scoopQty
	end
	if qty <= 0 then
		return
	end
	-- 只按低于商店价的那截数量计捡漏，买多了的不算
	if scoopQty > 0 and qty > scoopQty then
		qty = scoopQty
	end
	local sell = tonumber(WV.pendingBuy.sell) or 0
	local unit = tonumber(WV.pendingBuy.unit) or 0
	if sell <= 0 or unit <= 0 or sell <= unit then
		return
	end
	local profit = math.floor((sell - unit) * qty)
	if profit <= 0 then
		return
	end
	local key = tostring(wantId) .. ":" .. tostring(qty) .. ":" .. tostring(profit)
	local t = WV.Now()
	if key == WV.lastScoopKey and (t - (WV.lastScoopAt or 0)) < 3 then
		return
	end
	WV.lastScoopKey = key
	WV.lastScoopAt = t
	WV.pendingBuy = nil
	WV.RecordScoopProfit(profit)
end

function WV.PaintBoardRows()
	WV.ClearRows()
	local y = -2
	local rowH = 32
	local list = WV.SortedBoardRows()
	local emptyText = "暂无捡漏记录（本机登过的角色才会出现）"
	local drawN = #list
	if drawN == 0 then
		local emptyFrame = CreateFrame("Frame", nil, WV.scrollChild)
		emptyFrame:SetPoint("TOPLEFT", 8, -12)
		emptyFrame:SetSize(WV.ROW_W - 16, 40)
		local empty = emptyFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
		empty:SetAllPoints()
		empty:SetJustifyH("LEFT")
		empty:SetJustifyV("TOP")
		empty:SetWordWrap(true)
		empty:SetText(emptyText)
		WV.Color(empty, WV.MUTED)
		y = -40
	end
	for i = 1, drawN do
		local row = list[i]
		local f = CreateFrame("Frame", nil, WV.scrollChild)
		f:SetSize(WV.ROW_W, rowH)
		f:SetPoint("TOPLEFT", 0, y)
		if f.SetClipsChildren then
			f:SetClipsChildren(true)
		end
		-- 滚轮统一由父级 ScrollFrame 处理，记录列表不单独接收滚轮事件。

		local function ClipCell(x, w)
			local cell = CreateFrame("Frame", nil, f)
			cell:SetPoint("LEFT", x, 0)
			cell:SetSize(w, rowH)
			cell:EnableMouse(false)
			if cell.SetClipsChildren then
				cell:SetClipsChildren(true)
			end
			return cell
		end

		local function ColText(x, w, text, col)
			local cell = ClipCell(x, w)
			local fs = cell:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
			fs:SetPoint("LEFT", 0, 0)
			fs:SetPoint("RIGHT", cell, "RIGHT", -2, 0)
			fs:SetJustifyH("LEFT")
			fs:SetJustifyV("MIDDLE")
			fs:SetWordWrap(false)
			if fs.SetMaxLines then
				fs:SetMaxLines(1)
			end
			fs:SetText(tostring(text or ""))
			WV.Color(fs, col or WV.CREAM)
			return fs
		end

		local whoColor = WV.ClassColor(row.classFile)
		ColText(WV.COL_WHO_X, WV.COL_WHO_W, string.format("%d. %s", i, tostring(row.name or "")), whoColor)
		local moneyCell = ClipCell(WV.COL_SCOOP_X, WV.COL_SCOOP_W)
		local moneyFs = moneyCell:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		moneyFs:SetPoint("LEFT", 0, 0)
		moneyFs:SetPoint("RIGHT", moneyCell, "RIGHT", -2, 0)
		moneyFs:SetJustifyH("LEFT")
		moneyFs:SetJustifyV("MIDDLE")
		moneyFs:SetWordWrap(false)
		if moneyFs.SetMaxLines then
			moneyFs:SetMaxLines(1)
		end
		moneyFs:SetText(WV.MoneyText(row.copper))
		WV.Color(moneyFs, WV.PROFIT)
		ColText(WV.COL_CLASS_X, WV.COL_CLASS_W, row.class or "—", whoColor)
		local lv = tonumber(row.level) or 0
		ColText(WV.COL_LEVEL_X, WV.COL_LEVEL_W, lv > 0 and tostring(lv) or "—", WV.CREAM)

		y = y - rowH - 2
	end
	WV.scrollChild:SetWidth(WV.ROW_W)
	WV.scrollChild:SetHeight(math.max(40, -y + 8))
	WV.SyncScrollBar()
end

WV.SetActiveTab = function(tab, doPaint)
	if tab ~= "board" then
		tab = "deals"
	end
	WV.activeTab = tab
	WV.DB().activeTab = tab
	local function paintTab(btn, on)
		if not btn then
			return
		end
		btn.bg:SetColorTexture(WV.BTN[1], WV.BTN[2], WV.BTN[3], 1)
		WV.Color(btn.fs, on and WV.GOLD or WV.MUTED)
	end
	paintTab(WV.tabDealsBtn, tab == "deals")
	paintTab(WV.tabBoardBtn, tab == "board")
	if WV.colHeadLabels and #WV.colHeadLabels >= 5 then
		if tab == "board" then
			WV.colHeadLabels[1]:SetText("角色")
			WV.colHeadLabels[1]:SetWidth(WV.COL_WHO_W)
			WV.colHeadLabels[1]:ClearAllPoints()
			WV.colHeadLabels[1]:SetPoint("LEFT", WV.COL_WHO_X, 0)
			WV.colHeadLabels[2]:SetText("总捡漏金额")
			WV.colHeadLabels[2]:SetWidth(WV.COL_SCOOP_W)
			WV.colHeadLabels[2]:ClearAllPoints()
			WV.colHeadLabels[2]:SetPoint("LEFT", WV.COL_SCOOP_X, 0)
			WV.colHeadLabels[3]:SetText("职业")
			WV.colHeadLabels[3]:SetWidth(WV.COL_CLASS_W)
			WV.colHeadLabels[3]:ClearAllPoints()
			WV.colHeadLabels[3]:SetPoint("LEFT", WV.COL_CLASS_X, 0)
			WV.colHeadLabels[4]:SetText("级别")
			WV.colHeadLabels[4]:SetWidth(WV.COL_LEVEL_W)
			WV.colHeadLabels[4]:ClearAllPoints()
			WV.colHeadLabels[4]:SetPoint("LEFT", WV.COL_LEVEL_X, 0)
			WV.colHeadLabels[5]:SetText("")
			WV.colHeadLabels[5]:Hide()
		else
			WV.colHeadLabels[1]:SetText("名称（点击去买）")
			WV.colHeadLabels[1]:SetWidth(WV.COL_NAME_W)
			WV.colHeadLabels[1]:ClearAllPoints()
			WV.colHeadLabels[1]:SetPoint("LEFT", WV.COL_NAME_X, 0)
			WV.colHeadLabels[2]:SetText("拍卖价")
			WV.colHeadLabels[2]:SetWidth(WV.COL_AH_W)
			WV.colHeadLabels[2]:ClearAllPoints()
			WV.colHeadLabels[2]:SetPoint("LEFT", WV.COL_AH_X, 0)
			WV.colHeadLabels[3]:SetText("商店价")
			WV.colHeadLabels[3]:SetWidth(WV.COL_VEND_W)
			WV.colHeadLabels[3]:ClearAllPoints()
			WV.colHeadLabels[3]:SetPoint("LEFT", WV.COL_VEND_X, 0)
			WV.colHeadLabels[4]:SetText("价差")
			WV.colHeadLabels[4]:SetWidth(WV.COL_DIFF_W)
			WV.colHeadLabels[4]:ClearAllPoints()
			WV.colHeadLabels[4]:SetPoint("LEFT", WV.COL_DIFF_X, 0)
			WV.colHeadLabels[5]:SetText("数量")
			WV.colHeadLabels[5]:SetWidth(WV.COL_QTY_W)
			WV.colHeadLabels[5]:ClearAllPoints()
			WV.colHeadLabels[5]:SetPoint("LEFT", WV.COL_QTY_X, 0)
			WV.colHeadLabels[5]:Show()
		end
	end
	WV.LayoutBoardChrome()
	if tab == "board" then
		WV.SetListMask(false)
		WV.EnsureBoardSelf()
	end
	if doPaint then
		WV.PaintRows()
	end
end
