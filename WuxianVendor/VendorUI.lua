local addonName, WV = ...
WV = WV or {}

function WV.ClearRows()
	if not WV.scrollChild then
		return
	end
	local kids = { WV.scrollChild:GetChildren() }
	for i = 1, #kids do
		kids[i]:Hide()
		kids[i]:SetParent(nil)
	end
	-- FontString 不是 Frame，GetChildren 清不到；空提示会压在下一轮名单上
	local regions = { WV.scrollChild:GetRegions() }
	for i = 1, #regions do
		local r = regions[i]
		if r and r.GetObjectType and r:GetObjectType() == "FontString" then
			r:SetText("")
			r:Hide()
			if r.SetParent then
				r:SetParent(nil)
			end
		end
	end
end

function WV.SyncScrollBar()
	if not WV.scrollFrame or not WV.scrollChild then
		return
	end
	if WV.panelCollapsed then
		if WV.scrollBar then
			WV.scrollBar:Hide()
		end
		return
	end
	local viewH = WV.scrollFrame:GetHeight() or 1
	local contentH = WV.scrollChild:GetHeight() or 0
	local range = math.max(0, contentH - viewH)
	local cur = WV.scrollFrame:GetVerticalScroll() or 0
	if cur > range then
		cur = range
		WV.scrollFrame:SetVerticalScroll(cur)
	end
	if WV.scrollBar then
		WV.scrollBar:SetMinMaxValues(0, range)
		WV.scrollBar:SetValue(cur)
		if range > 1 then
			WV.scrollBar:Show()
		else
			WV.scrollBar:Hide()
		end
	end
end

function WV.OnWheel(_, delta)
	if not WV.scrollFrame then
		return
	end
	local cur = WV.scrollFrame:GetVerticalScroll() or 0
	local minV, maxV = 0, 0
	if WV.scrollBar then
		minV, maxV = WV.scrollBar:GetMinMaxValues()
	end
	local nextV = cur - (delta or 0) * 36
	if nextV < minV then
		nextV = minV
	end
	if nextV > maxV then
		nextV = maxV
	end

	-- 滚动条的 OnValueChanged 统一更新 ScrollFrame，避免一次滚轮事件重复设置滚动位置。
	if WV.scrollBar then
		WV.scrollBar:SetValue(nextV)
	else
		WV.scrollFrame:SetVerticalScroll(nextV)
	end
end

WV.PaintRows = function()
	if not WV.panel or not WV.scrollChild or WV.panelCollapsed then
		return
	end
	if WV.GetActiveTab() == "board" then
		WV.PaintBoardRows()
		return
	end
	WV.ClearRows()
	local y = -2
	local rowH = 32
	local n = #WV.shown
	local drawN = n
	if drawN > WV.PAINT_CAP then
		drawN = WV.PAINT_CAP
	end
	if drawN == 0 then
		-- 做成 Frame，下次 ClearRows 能一起清掉，避免字压在名单上
		local emptyFrame = CreateFrame("Frame", nil, WV.scrollChild)
		emptyFrame:SetPoint("TOPLEFT", 8, -12)
		emptyFrame:SetSize(WV.ROW_W - 16, 40)
		local empty = emptyFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
		empty:SetAllPoints()
		empty:SetJustifyH("LEFT")
		empty:SetJustifyV("TOP")
		empty:SetWordWrap(true)
		if WV.phase == "wait" or WV.phase == "read" or WV.phase == "browse" or WV.phase == "prices" then
			empty:SetText("")
		elseif tonumber(WV.DB().lastScanAt) then
			empty:SetText("没有拍卖价低于商店的商品")
		else
			empty:SetText("点刷新，扫描全部商品")
		end
		WV.Color(empty, WV.MUTED)
		y = -40
	end
	for i = 1, drawN do
		local row = WV.shown[i]
		local f = CreateFrame("Button", nil, WV.scrollChild)
		f:SetSize(WV.ROW_W, rowH)
		f:SetPoint("TOPLEFT", 0, y)
		if f.SetClipsChildren then
			f:SetClipsChildren(true)
		end
		f:RegisterForClicks("LeftButtonUp", "RightButtonUp")
		-- 滚轮统一由父级 ScrollFrame 处理，避免每一行重复接收滚轮事件。

		local hover = f:CreateTexture(nil, "BACKGROUND")
		hover:SetAllPoints()
		hover:SetColorTexture(1, 1, 1, 0)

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

		local nameCell = ClipCell(WV.COL_NAME_X, WV.COL_NAME_W)
		local icon = row.texture
		if not icon or icon == 0 then
			icon = WV.ItemIcon(row.id)
		end
		local textLeft = 2
		if icon and icon ~= 0 then
			local iconTex = nameCell:CreateTexture(nil, "ARTWORK")
			iconTex:SetSize(16, 16)
			iconTex:SetPoint("LEFT", 0, 0)
			iconTex:SetTexture(icon)
			textLeft = 20
		end

		local nameFs = nameCell:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		nameFs:SetPoint("TOPLEFT", nameCell, "TOPLEFT", textLeft, -2)
		nameFs:SetPoint("RIGHT", nameCell, "RIGHT", -2, 0)
		nameFs:SetHeight(19)
		nameFs:SetJustifyH("LEFT")
		nameFs:SetJustifyV("MIDDLE")
		nameFs:SetWordWrap(false)
		if nameFs.SetMaxLines then
			nameFs:SetMaxLines(1)
		end
		if nameFs.SetNonSpaceWrap then
			nameFs:SetNonSpaceWrap(false)
		end
		local nameText = tostring(row.name or ("#" .. tostring(row.id or "")))
		nameText = nameText:gsub("|n", " "):gsub("[\r\n]", " ")
		nameFs:SetText(nameText)
		local idFs = nameCell:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
		idFs:SetPoint("BOTTOMLEFT", nameCell, "BOTTOMLEFT", textLeft, 1)
		idFs:SetPoint("RIGHT", nameCell, "RIGHT", -2, 0)
		idFs:SetHeight(14)
		idFs:SetJustifyH("LEFT")
		idFs:SetJustifyV("MIDDLE")
		idFs:SetWordWrap(false)
		idFs:SetText("ID: " .. tostring(tonumber(row.id) or 0))
		local qColor = WV.QualityColor(row.quality)
		WV.Color(nameFs, qColor)

		local function ColMoney(x, w, copper, col)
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
			fs:SetText(WV.MoneyText(copper))
			WV.Color(fs, col or WV.CREAM)
		end
		ColMoney(WV.COL_AH_X, WV.COL_AH_W, row.unit, WV.CREAM)
		ColMoney(WV.COL_VEND_X, WV.COL_VEND_W, row.sell, WV.CREAM)
		ColMoney(WV.COL_DIFF_X, WV.COL_DIFF_W, row.diff, WV.PROFIT)

		local qtyCell = ClipCell(WV.COL_QTY_X, WV.COL_QTY_W)
		local qtyFs = qtyCell:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		qtyFs:SetPoint("LEFT", 0, 0)
		qtyFs:SetPoint("RIGHT", qtyCell, "RIGHT", 0, 0)
		qtyFs:SetJustifyH("LEFT")
		qtyFs:SetJustifyV("MIDDLE")
		qtyFs:SetWordWrap(false)
		if qtyFs.SetMaxLines then
			qtyFs:SetMaxLines(1)
		end
		if row.needQty then
			qtyFs:SetText("…")
			WV.Color(qtyFs, WV.MUTED)
		else
			qtyFs:SetText(tostring(math.floor(tonumber(row.qty) or 0)))
			WV.Color(qtyFs, WV.CREAM)
		end

		f:SetScript("OnClick", function(_, mouseButton)
			if mouseButton == "LeftButton" then
				-- 左键完全保留 WuxianVendor 原有搜索、选中和填数量流程
				WV.SearchAndFill(row.id, row.name, row.sell, row.itemKey, row.unit, false)
			elseif mouseButton == "RightButton" then
				-- 右键启用 FastRightBuy：搜索后直接提交符合卖店价保护的一口价
				WV.SearchAndFill(row.id, row.name, row.sell, row.itemKey, row.unit, true)
			end
		end)
		f:SetScript("OnEnter", function()
			hover:SetColorTexture(1, 1, 1, 0.06)
			WV.Color(nameFs, WV.LINK_HOVER)
		end)
		f:SetScript("OnLeave", function()
			hover:SetColorTexture(1, 1, 1, 0)
			WV.Color(nameFs, qColor)
		end)

		y = y - rowH - 2
	end
	WV.scrollChild:SetWidth(WV.ROW_W)
	WV.scrollChild:SetHeight(math.max(40, -y + 8))
	WV.SyncScrollBar()
end

WV.SetStatus = function(text, color, force)
	if not force and WV.pendingBuy and (WV.Now() - (tonumber(WV.pendingBuy.at) or 0)) < 12 then
		return
	end
	text = tostring(text or "")
	if WV.headCenterFs then
		WV.headCenterFs:SetText(text)
		WV.Color(WV.headCenterFs, color or WV.GOLD)
	end
end

WV.UpdateLastRefreshLabel = function()
	if not WV.lastRefreshFs then
		return
	end
	if WV.phase == "wait" or WV.phase == "read" or WV.phase == "browse" or WV.phase == "prices" then
		return
	end
	local at = tonumber(WV.DB().lastRefreshAt)
	if not at or at <= 0 then
		WV.lastRefreshFs:SetText("尚未扫描")
		WV.Color(WV.lastRefreshFs, WV.MUTED)
		return
	end
	WV.lastRefreshFs:SetText(WV.FormatAgo(WV.Now() - at))
	WV.Color(WV.lastRefreshFs, WV.MUTED)
end

WV.SetRefreshEnabled = function(on)
	if not WV.refreshBtn then
		return
	end
	if on then
		WV.refreshBtn:Enable()
		WV.refreshBtn:EnableMouse(true)
		if WV.refreshBtnBg then
			WV.refreshBtnBg:SetColorTexture(WV.BTN[1], WV.BTN[2], WV.BTN[3], 1)
		end
		if WV.refreshBtnLabel then
			WV.Color(WV.refreshBtnLabel, WV.CREAM)
		end
	else
		WV.refreshBtn:Disable()
		WV.refreshBtn:EnableMouse(false)
		if WV.refreshBtnBg then
			WV.refreshBtnBg:SetColorTexture(WV.BTN[1], WV.BTN[2], WV.BTN[3], 1)
		end
		if WV.refreshBtnLabel then
			WV.Color(WV.refreshBtnLabel, WV.MUTED)
		end
	end
end

WV.SetListMask = function(on, text)
	if not WV.listMask then
		return
	end
	if on then
		if WV.maskFs and text and text ~= "" then
			WV.maskFs:SetText(text)
		end
		WV.listMask:Show()
	else
		WV.listMask:Hide()
	end
end

WV.LayoutBoardChrome = function()
	if not WV.colHead or not WV.scrollFrame then
		return
	end
	if WV.boardWeekBar then
		WV.boardWeekBar:Hide()
	end
	local colTop = -44
	local scrollTop = -80
	local barTop = -96
	WV.colHead:ClearAllPoints()
	WV.colHead:SetPoint("TOPLEFT", 8, colTop)
	WV.colHead:SetPoint("TOPRIGHT", -18, colTop)
	WV.scrollFrame:ClearAllPoints()
	WV.scrollFrame:SetPoint("TOPLEFT", 8, scrollTop)
	WV.scrollFrame:SetPoint("BOTTOMRIGHT", -18, 10)
	if WV.scrollBar then
		WV.scrollBar:ClearAllPoints()
		WV.scrollBar:SetPoint("TOPRIGHT", WV.panel, "TOPRIGHT", -2, barTop)
		WV.scrollBar:SetPoint("BOTTOMRIGHT", WV.panel, "BOTTOMRIGHT", -2, 26)
	end
end

function WV.EnsurePanel()
	if WV.panel then
		return WV.panel
	end
	WV.panel = CreateFrame("Frame", "WuxianVendorFrame", UIParent)
	WV.panel:SetSize(WV.PANEL_W_COLLAPSED, WV.PANEL_H_COLLAPSED)
	WV.panel:SetFrameStrata("HIGH")
	WV.panel:SetToplevel(true)
	WV.panel:EnableMouse(true)
	WV.panel:SetMovable(true)
	WV.panel:RegisterForDrag("LeftButton")
	WV.panel:SetScript("OnDragStart", WV.panel.StartMoving)
	WV.panel:SetScript("OnDragStop", WV.panel.StopMovingOrSizing)
	WV.panel:Hide()
	if type(UISpecialFrames) == "table" then
		tinsert(UISpecialFrames, "WuxianVendorFrame")
	end

	local bg = WV.Paint(WV.panel)
	bg:SetColorTexture(WV.BG[1], WV.BG[2], WV.BG[3], 0.96)
	WV.Outline(WV.panel)

	WV.collapsedTab = CreateFrame("Button", nil, WV.panel)
	WV.collapsedTab:SetAllPoints(WV.panel)
	WV.collapsedTab:SetFrameLevel((WV.panel:GetFrameLevel() or 1) + 10)
	local cInner = WV.Paint(WV.collapsedTab)
	cInner:SetColorTexture(WV.HEADER[1], WV.HEADER[2], WV.HEADER[3], 0.96)
	local cBorder = WV.collapsedTab:CreateTexture(nil, "BORDER")
	cBorder:SetPoint("TOPLEFT", 0, 0)
	cBorder:SetPoint("BOTTOMRIGHT", 0, 0)
	cBorder:SetColorTexture(WV.LINE[1], WV.LINE[2], WV.LINE[3], 1)
	local cFill = WV.collapsedTab:CreateTexture(nil, "ARTWORK")
	cFill:SetPoint("TOPLEFT", 1, -1)
	cFill:SetPoint("BOTTOMRIGHT", -1, 1)
	cFill:SetColorTexture(WV.HEADER[1], WV.HEADER[2], WV.HEADER[3], 1)
	local cLabel = WV.collapsedTab:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	cLabel:SetPoint("CENTER", 0, 0)
	cLabel:SetText("捡漏卖店 ›")
	WV.Color(cLabel, WV.GOLD)
	WV.collapsedTab:RegisterForDrag("LeftButton")
	WV.collapsedTab:SetScript("OnDragStart", function()
		WV.panel:StartMoving()
	end)
	WV.collapsedTab:SetScript("OnDragStop", function()
		WV.panel:StopMovingOrSizing()
	end)
	WV.collapsedTab:SetScript("OnClick", function()
		WV.SetPanelCollapsed(false, true)
	end)
	WV.collapsedTab:SetScript("OnEnter", function()
		WV.Color(cLabel, WV.CREAM)
		cFill:SetColorTexture(WV.BTN_HOVER[1], WV.BTN_HOVER[2], WV.BTN_HOVER[3], 1)
	end)
	WV.collapsedTab:SetScript("OnLeave", function()
		WV.Color(cLabel, WV.GOLD)
		cFill:SetColorTexture(WV.HEADER[1], WV.HEADER[2], WV.HEADER[3], 1)
	end)

	WV.headFrame = CreateFrame("Frame", nil, WV.panel)
	WV.headFrame:SetPoint("TOPLEFT")
	WV.headFrame:SetPoint("TOPRIGHT")
	WV.headFrame:SetHeight(40)
	local headBg = WV.Paint(WV.headFrame)
	headBg:SetColorTexture(WV.HEADER[1], WV.HEADER[2], WV.HEADER[3], 1)
	local rule = WV.headFrame:CreateTexture(nil, "BORDER")
	rule:SetPoint("BOTTOMLEFT")
	rule:SetPoint("BOTTOMRIGHT")
	rule:SetHeight(1)
	rule:SetColorTexture(WV.LINE[1], WV.LINE[2], WV.LINE[3], WV.LINE[4])

	-- 关闭样式：右上角白 X（功能仍是收起）
	local expandBtn = CreateFrame("Button", nil, WV.headFrame)
	expandBtn:SetSize(28, 28)
	expandBtn:SetPoint("RIGHT", -4, 0)
	local expandBtnLabel = expandBtn:CreateFontString(nil, "OVERLAY", "GameFontHighlightLarge")
	expandBtnLabel:SetPoint("CENTER", 0, 1)
	expandBtnLabel:SetText("×")
	expandBtnLabel:SetTextColor(1, 1, 1, 1)
	expandBtn:SetScript("OnEnter", function()
		expandBtnLabel:SetTextColor(WV.GOLD[1], WV.GOLD[2], WV.GOLD[3], 1)
	end)
	expandBtn:SetScript("OnLeave", function()
		expandBtnLabel:SetTextColor(1, 1, 1, 1)
	end)
	expandBtn:SetScript("OnClick", function()
		if WV.settingsFrame and WV.settingsFrame:IsShown() then
			WV.settingsFrame:Hide()
		end
		WV.SetPanelCollapsed(true, false)
	end)

	-- X 左边：设置（只有刷新间隔，无感谢/优质建议）
	WV.settingsBtn = CreateFrame("Button", nil, WV.headFrame)
	WV.settingsBtn:SetSize(40, 22)
	WV.settingsBtn:SetPoint("RIGHT", expandBtn, "LEFT", -4, 0)
	local settingsBtnBg = WV.Paint(WV.settingsBtn)
	settingsBtnBg:SetColorTexture(WV.BTN[1], WV.BTN[2], WV.BTN[3], 1)
	WV.settingsBtnLabel = WV.settingsBtn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	WV.settingsBtnLabel:SetPoint("CENTER")
	WV.settingsBtnLabel:SetText("设置")
	WV.Color(WV.settingsBtnLabel, WV.CREAM)
	WV.settingsBtn:SetScript("OnEnter", function()
		settingsBtnBg:SetColorTexture(WV.BTN_HOVER[1], WV.BTN_HOVER[2], WV.BTN_HOVER[3], 1)
		WV.Color(WV.settingsBtnLabel, WV.GOLD)
	end)
	WV.settingsBtn:SetScript("OnLeave", function()
		settingsBtnBg:SetColorTexture(WV.BTN[1], WV.BTN[2], WV.BTN[3], 1)
		WV.Color(WV.settingsBtnLabel, WV.CREAM)
	end)

	WV.settingsFrame = CreateFrame("Frame", nil, WV.panel)
	WV.settingsFrame:SetSize(300, 130)
	WV.settingsFrame:SetPoint("TOPRIGHT", WV.headFrame, "BOTTOMRIGHT", -4, -4)
	WV.settingsFrame:SetFrameStrata("DIALOG")
	WV.settingsFrame:SetFrameLevel((WV.panel:GetFrameLevel() or 1) + 20)
	WV.settingsFrame:EnableMouse(true)
	WV.settingsFrame:Hide()
	do
		local sbg = WV.Paint(WV.settingsFrame)
		sbg:SetColorTexture(WV.BG[1], WV.BG[2], WV.BG[3], 0.98)
		WV.Outline(WV.settingsFrame)
	end
	local setTitle = WV.settingsFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	setTitle:SetPoint("TOPLEFT", 12, -12)
	setTitle:SetText("设置")
	WV.Color(setTitle, WV.GOLD)
	local setClose = CreateFrame("Button", nil, WV.settingsFrame)
	setClose:SetSize(22, 22)
	setClose:SetPoint("TOPRIGHT", -4, -6)
	local setCloseFs = setClose:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	setCloseFs:SetPoint("CENTER", 0, 1)
	setCloseFs:SetText("×")
	setCloseFs:SetTextColor(1, 1, 1, 1)
	setClose:SetScript("OnClick", function()
		WV.settingsFrame:Hide()
	end)
	local intLabel = WV.settingsFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	intLabel:SetPoint("TOPLEFT", 12, -40)
	intLabel:SetText("刷新间隔")
	WV.Color(intLabel, WV.CREAM)
	local intBox = CreateFrame("EditBox", nil, WV.settingsFrame)
	-- 刷新数字格子长86
	intBox:SetSize(100, 20)
	intBox:SetPoint("LEFT", intLabel, "RIGHT", 8, 0)
	intBox:SetAutoFocus(false)
	intBox:SetNumeric(true)
	-- 限制输入框可输入的字符数量
	intBox:SetMaxLetters(10)
	intBox:SetFontObject(GameFontHighlightSmall)
	intBox:SetTextInsets(4, 4, 0, 0)
	local intBoxBg = WV.Paint(intBox)
	intBoxBg:SetColorTexture(WV.BTN[1], WV.BTN[2], WV.BTN[3], 1)
	local intUnit = WV.settingsFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	intUnit:SetPoint("LEFT", intBox, "RIGHT", 6, 0)
	intUnit:SetText("秒（后台自动刷价，5–60000）")
	WV.Color(intUnit, WV.MUTED)
	local function CommitInterval()
		local n = WV.SetBgScanSec(intBox:GetText())
		intBox:SetText(tostring(n))
		intBox:ClearFocus()
		WV.StopBackgroundNeededScan()
		WV.ScheduleBackgroundNeededScan(n)
	end
	intBox:SetScript("OnEnterPressed", CommitInterval)
	intBox:SetScript("OnEditFocusLost", CommitInterval)
	intBox:SetScript("OnEscapePressed", function(self)
		self:SetText(tostring(WV.BgScanSec()))
		self:ClearFocus()
	end)
	intBox:SetTextColor(WV.CREAM[1], WV.CREAM[2], WV.CREAM[3], 1)
	-- 与买箱子相同：感谢 + 参与测试；不要「优质建议」
	local thanks1 = WV.settingsFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	thanks1:SetPoint("TOPLEFT", 12, -78)
	thanks1:SetPoint("RIGHT", -12, 0)
	thanks1:SetJustifyH("LEFT")
	thanks1:SetText("感谢")
	WV.Color(thanks1, WV.GOLD)
	local thanks2 = WV.settingsFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	thanks2:SetPoint("TOPLEFT", thanks1, "BOTTOMLEFT", 0, -8)
	thanks2:SetPoint("RIGHT", -12, 0)
	thanks2:SetJustifyH("LEFT")
	thanks2:SetWordWrap(true)
	thanks2:SetText("参与测试：爱吃小丸子、桀少不单飞")
	WV.Color(thanks2, WV.CREAM)
	WV.settingsBtn:SetScript("OnClick", function()
		if WV.settingsFrame:IsShown() then
			WV.settingsFrame:Hide()
		else
			intBox:SetText(tostring(WV.BgScanSec()))
			WV.settingsFrame:Show()
		end
	end)

	WV.refreshBtn = CreateFrame("Button", nil, WV.headFrame)
	WV.refreshBtn:SetSize(56, 22)
	WV.refreshBtn:SetPoint("RIGHT", WV.settingsBtn, "LEFT", -6, 0)
	WV.refreshBtnBg = WV.Paint(WV.refreshBtn)
	WV.refreshBtnBg:SetColorTexture(WV.BTN[1], WV.BTN[2], WV.BTN[3], 1)
	WV.refreshBtnLabel = WV.refreshBtn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	WV.refreshBtnLabel:SetPoint("CENTER")
	WV.refreshBtnLabel:SetText("刷新")
	WV.Color(WV.refreshBtnLabel, WV.CREAM)
	WV.refreshBtn:SetScript("OnClick", function()
		if WV.GetActiveTab() == "board" then
			WV.EnsureBoardSelf()
			WV.PaintRows()
			WV.SetStatus("已刷新本机捡漏记录", WV.GOLD, true)
		else
			WV.StartScan(false)
		end
	end)

	WV.lastRefreshFs = WV.headFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	WV.lastRefreshFs:SetPoint("RIGHT", WV.refreshBtn, "LEFT", -8, 0)
	WV.lastRefreshFs:SetJustifyH("RIGHT")
	WV.lastRefreshFs:SetWidth(72)
	WV.lastRefreshFs:SetWordWrap(false)
	WV.UpdateLastRefreshLabel()

	WV.tabBar = CreateFrame("Frame", nil, WV.headFrame)
	WV.tabBar:SetPoint("LEFT", 10, 0)
	WV.tabBar:SetSize(200, 22)
	local function MakeTab(label, x, w)
		local b = CreateFrame("Button", nil, WV.tabBar)
		b:SetSize(w or 88, 20)
		b:SetPoint("LEFT", x, 0)
		b.bg = WV.Paint(b)
		b.bg:SetColorTexture(WV.BTN[1], WV.BTN[2], WV.BTN[3], 1)
		b.fs = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		b.fs:SetPoint("CENTER")
		b.fs:SetText(label)
		WV.Color(b.fs, WV.MUTED)
		return b
	end
	WV.tabDealsBtn = MakeTab("捡漏", 0, 64)
	WV.tabBoardBtn = MakeTab("捡漏记录", 68, 100)
	WV.tabDealsBtn:SetScript("OnClick", function()
		WV.SetActiveTab("deals", true)
	end)
	WV.tabBoardBtn:SetScript("OnClick", function()
		WV.SetActiveTab("board", true)
	end)

	WV.headCenterFs = WV.headFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	WV.headCenterFs:SetPoint("LEFT", WV.tabBar, "RIGHT", 8, 0)
	WV.headCenterFs:SetPoint("RIGHT", WV.lastRefreshFs, "LEFT", -6, 0)
	WV.headCenterFs:SetJustifyH("CENTER")
	WV.headCenterFs:SetWordWrap(false)
	WV.headCenterFs:SetText("")
	WV.Color(WV.headCenterFs, WV.GOLD)

	WV.headFrame:SetScript("OnUpdate", function(_, elapsed)
		WV.headFrame._agoAcc = (WV.headFrame._agoAcc or 0) + (elapsed or 0)
		if WV.headFrame._agoAcc < 1 then
			return
		end
		WV.headFrame._agoAcc = 0
		WV.UpdateLastRefreshLabel()
	end)

	WV.boardWeekBar = nil
	WV.tabThisWeekBtn = nil
	WV.tabLastWeekBtn = nil

	WV.colHead = CreateFrame("Frame", nil, WV.panel)
	WV.colHead:SetPoint("TOPLEFT", 8, -44)
	WV.colHead:SetPoint("TOPRIGHT", -18, -44)
	WV.colHead:SetHeight(28)
	if WV.colHead.SetClipsChildren then
		WV.colHead:SetClipsChildren(true)
	end
	WV.colHeadLabels = {}
	local function ColLabel(text, x, w)
		local fs = WV.colHead:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		fs:SetPoint("LEFT", x, 0)
		fs:SetWidth(w)
		fs:SetJustifyH("LEFT")
		fs:SetWordWrap(false)
		if fs.SetMaxLines then
			fs:SetMaxLines(1)
		end
		fs:SetText(text)
		WV.Color(fs, WV.MUTED)
		WV.colHeadLabels[#WV.colHeadLabels + 1] = fs
		return fs
	end
	ColLabel("名称（点击去买）", WV.COL_NAME_X, WV.COL_NAME_W)
	ColLabel("拍卖价", WV.COL_AH_X, WV.COL_AH_W)
	ColLabel("商店价", WV.COL_VEND_X, WV.COL_VEND_W)
	ColLabel("价差", WV.COL_DIFF_X, WV.COL_DIFF_W)
	ColLabel("数量", WV.COL_QTY_X, WV.COL_QTY_W)

	WV.scrollFrame = CreateFrame("ScrollFrame", "WuxianVendorScroll", WV.panel)
	WV.scrollFrame:SetPoint("TOPLEFT", 8, -80)
	WV.scrollFrame:SetPoint("BOTTOMRIGHT", -18, 10)
	if WV.scrollFrame.SetClipsChildren then
		WV.scrollFrame:SetClipsChildren(true)
	end
	WV.scrollFrame:EnableMouse(true)
	WV.scrollFrame:EnableMouseWheel(true)
	WV.scrollFrame:SetScript("OnMouseWheel", WV.OnWheel)

	WV.scrollChild = CreateFrame("Frame", nil, WV.scrollFrame)
	WV.scrollChild:SetSize(WV.ROW_W, 40)
	WV.scrollFrame:SetScrollChild(WV.scrollChild)

	WV.scrollBar = CreateFrame("Slider", nil, WV.panel, "UIPanelScrollBarTemplate")
	WV.scrollBar:SetPoint("TOPRIGHT", WV.panel, "TOPRIGHT", -2, -96)
	WV.scrollBar:SetPoint("BOTTOMRIGHT", WV.panel, "BOTTOMRIGHT", -2, 26)
	WV.scrollBar:SetWidth(16)
	WV.scrollBar:SetMinMaxValues(0, 0)
	WV.scrollBar:SetValueStep(1)
	WV.scrollBar.scrollStep = 36
	WV.scrollBar:Hide()
	WV.scrollBar:SetScript("OnValueChanged", function(_, value)
		WV.scrollFrame:SetVerticalScroll(value or 0)
	end)
	WV.scrollFrame:SetScript("OnSizeChanged", function()
		WV.SyncScrollBar()
	end)

	WV.listMask = CreateFrame("Frame", nil, WV.panel)
	WV.listMask:SetPoint("TOPLEFT", WV.scrollFrame, "TOPLEFT", 0, 0)
	WV.listMask:SetPoint("BOTTOMRIGHT", WV.scrollFrame, "BOTTOMRIGHT", 0, 0)
	WV.listMask:SetFrameLevel((WV.scrollFrame:GetFrameLevel() or 1) + 40)
	WV.listMask:EnableMouse(true)
	WV.listMask:Hide()
	local maskBg = WV.listMask:CreateTexture(nil, "ARTWORK")
	maskBg:SetAllPoints()
	maskBg:SetColorTexture(0, 0, 0, 0.65)
	WV.maskFs = WV.listMask:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
	WV.maskFs:SetPoint("CENTER", 0, 0)
	WV.maskFs:SetText("正在扫描全部商品")
	WV.Color(WV.maskFs, WV.GOLD)

	WV.SetActiveTab(WV.GetActiveTab(), false)
	WV.SetPanelCollapsed(true, false)
	return WV.panel
end

WV.SetPanelCollapsed = function(collapsed, doRefresh)
	WV.panelCollapsed = collapsed and true or false
	WV.EnsurePanel()
	if WV.panelCollapsed then
		WV.StopBackgroundNeededScan()
		WV.gen = WV.gen + 1
		if WV.phase == "wait" or WV.phase == "read" or WV.phase == "browse" or WV.phase == "prices" then
			WV.phase = "idle"
		end
		WV.bgNeededScan = false
		WV.SetListMask(false)
		WV.SetRefreshEnabled(true)
		if WV.settingsFrame then
			WV.settingsFrame:Hide()
		end
		WV.panel:SetSize(WV.PANEL_W_COLLAPSED, WV.PANEL_H_COLLAPSED)
		if WV.collapsedTab then
			WV.collapsedTab:Show()
		end
		if WV.headFrame then
			WV.headFrame:Hide()
		end
		if WV.boardWeekBar then
			WV.boardWeekBar:Hide()
		end
		if WV.colHead then
			WV.colHead:Hide()
		end
		if WV.scrollFrame then
			WV.scrollFrame:Hide()
		end
		if WV.scrollBar then
			WV.scrollBar:Hide()
		end
		if WV.scrollBar and WV.scrollBar.ScrollUpButton then
			WV.scrollBar.ScrollUpButton:Hide()
		end
		if WV.scrollBar and WV.scrollBar.ScrollDownButton then
			WV.scrollBar.ScrollDownButton:Hide()
		end
		WV.PlacePanel()
	else
		if _G.WuxianCommerce_RequestCollapse then
			pcall(_G.WuxianCommerce_RequestCollapse)
		end
		WV.panel:SetSize(WV.PANEL_W, WV.PANEL_H)
		if WV.collapsedTab then
			WV.collapsedTab:Hide()
		end
		if WV.headFrame then
			WV.headFrame:Show()
		end
		if WV.colHead then
			WV.colHead:Show()
		end
		if WV.scrollFrame then
			WV.scrollFrame:Show()
		end
		WV.PlacePanel()
		WV.SetActiveTab(WV.GetActiveTab(), false)
		WV.LayoutBoardChrome()
		WV.PaintRows()
		WV.SyncScrollBar()
		WV.UpdateLastRefreshLabel()
		if WV.GetActiveTab() == "board" then
			WV.EnsureBoardSelf()
			WV.PaintRows()
		elseif doRefresh then
			WV.StartScan(false)
		else
			WV.ScheduleBackgroundNeededScan(WV.BgScanSec())
		end
	end
end

_G.WuxianVendor_RequestCollapse = function()
	if not WV.panel or not WV.panel:IsShown() or WV.panelCollapsed then
		return
	end
	WV.SetPanelCollapsed(true, false)
end

WV.PlacePanel = function()
	local p = WV.EnsurePanel()
	p:ClearAllPoints()
	local ah = _G.AuctionHouseFrame or _G.AuctionFrame
	local underBoxes = -8
	if _G.WuxianCommerceFrame then
		underBoxes = -36
	end
	if ah and ah:IsShown() then
		if WV.panelCollapsed then
			p:SetPoint("TOPLEFT", ah, "TOPRIGHT", 2, underBoxes)
		else
			p:SetPoint("TOPLEFT", ah, "TOPRIGHT", 8, underBoxes)
		end
	else
		if WV.panelCollapsed then
			p:SetPoint("TOPRIGHT", UIParent, "TOPRIGHT", -40, -120)
		else
			p:SetPoint("RIGHT", UIParent, "RIGHT", -40, 0)
		end
	end
end

WV.ShowPanel = function(expandAndRefresh)
	WV.PlacePanel()
	WV.panel:Show()
	WV.UpdateLastRefreshLabel()
	if expandAndRefresh then
		WV.SetPanelCollapsed(false, true)
	else
		WV.SetPanelCollapsed(true, false)
	end
end

WV.HidePanel = function()
	WV.StopBackgroundNeededScan()
	WV.gen = WV.gen + 1
	if WV.phase == "wait" or WV.phase == "read" or WV.phase == "browse" or WV.phase == "prices" then
		WV.phase = "idle"
		WV.SetListMask(false)
		WV.SetRefreshEnabled(true)
	end
	WV.bgNeededScan = false
	WV.pendingBuy = nil
	WV.StopQtyRefine()
	if WV.panel then
		WV.panel:Hide()
	end
	WV.panelCollapsed = true
end
