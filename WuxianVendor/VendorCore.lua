--[[
  拍卖低于卖店（独立插件）
  打开拍卖行后展开：整表扫描，只列出一口价低于卖给商店的物品，按价差从大到小排。
  点一行：切到购买页、搜名字、点中这一件、填上低于商店价的数量。
]]
local addonName, WV = ...
WV = WV or {}

WuxianVendorDB = WuxianVendorDB or {}

-- 扁平深色（对齐拍卖行浏览风格）
WV.BG = { 22 / 255, 22 / 255, 22 / 255 }
WV.HEADER = { 12 / 255, 12 / 255, 12 / 255 }
WV.GOLD = { 1.0, 0.82, 0.0 }
WV.CREAM = { 235 / 255, 235 / 255, 235 / 255 }
WV.MUTED = { 150 / 255, 150 / 255, 150 / 255 }
WV.LINE = { 80 / 255, 80 / 255, 80 / 255, 1 }
WV.BTN = { 32 / 255, 32 / 255, 32 / 255 }
WV.BTN_HOVER = { 48 / 255, 48 / 255, 48 / 255 }
WV.PROFIT = { 80 / 255, 200 / 255, 120 / 255 }
WV.LINK_HOVER = { 0.65, 0.90, 1.0 }
WV.QUALITY_RGB = {
	[0] = { 0.62, 0.62, 0.62 },
	[1] = { 1.0, 1.0, 1.0 },
	[2] = { 0.12, 1.0, 0.0 },
	[3] = { 0.0, 0.44, 0.87 },
	[4] = { 0.64, 0.21, 0.93 },
	[5] = { 1.0, 0.5, 0.0 },
	[6] = { 0.9, 0.8, 0.5 },
	[7] = { 0.0, 0.8, 1.0 },
}

WV.COIN_GOLD = "Interface\\MoneyFrame\\UI-GoldIcon"
WV.COIN_SILVER = "Interface\\MoneyFrame\\UI-SilverIcon"
WV.COIN_COPPER = "Interface\\MoneyFrame\\UI-CopperIcon"

WV.PANEL_W, WV.PANEL_H = 720, 520
WV.PANEL_W_COLLAPSED, WV.PANEL_H_COLLAPSED = 108, 24
WV.PAINT_CAP = 400

WV.COL_NAME_X, WV.COL_NAME_W = 4, 236
WV.COL_AH_X, WV.COL_AH_W = 246, 112
WV.COL_VEND_X, WV.COL_VEND_W = 364, 112
WV.COL_DIFF_X, WV.COL_DIFF_W = 482, 112
WV.COL_QTY_X, WV.COL_QTY_W = 600, 64
WV.COL_WHO_X, WV.COL_WHO_W = 4, 280
WV.COL_SCOOP_X, WV.COL_SCOOP_W = 290, 160
WV.COL_CLASS_X, WV.COL_CLASS_W = 456, 100
WV.COL_LEVEL_X, WV.COL_LEVEL_W = 562, 80
WV.ROW_W = 668

WV.BOARD_PREFIX = "WXV"
WV.BOARD_CHANNEL = "捡漏卖店"
WV.BOARD_KEEP = 100

-- forward panel,scrollChild,scrollFrame,scrollBar,headCenterFs,lastRefreshFs
-- forward refreshBtn,refreshBtnLabel,refreshBtnBg,colHead,headFrame,collapsedTab,listMask,maskFs
-- forward tabBar,tabDealsBtn,tabBoardBtn,colHeadLabels
WV.panelCollapsed = true
WV.activeTab = "deals" -- deals | board
WV.BG_NEEDED_SCAN_SEC_DEFAULT = 200000000000000000
WV.bgScanToken = 0
WV.bgNeededScan = true
-- forward ScheduleBackgroundNeededScan
-- forward StopBackgroundNeededScan
-- forward StartNeededBackgroundScan

WV.gen = 0
WV.phase = "idle" -- idle | wait | read | prices | done
WV.groups, WV.deals, WV.shown = {}, {}, {}
WV.browseSawPage = false
WV.readIndex, WV.readTotal = 0, 0
WV.priceIds, WV.priceIndex, WV.waitCount = {}, 1, 0
WV.waiting = {}
WV.priceTimeoutArmed = false
-- forward pendingBuy
WV.attemptAt = 0
WV.qtyRefineQueue, WV.qtyRefineIndex, WV.qtyRefineGen = {}, 0, 0
-- forward qtyRefinePending
WV.boardReplyAt = 0
WV.lastScoopKey, WV.lastScoopAt = "", 0

-- forward SetStatus
-- forward PaintRows
-- forward StartScan
-- forward SetListMask
-- forward SetRefreshEnabled
-- forward UpdateLastRefreshLabel
-- forward SetPanelCollapsed
-- forward HidePanel
-- forward ShowPanel
-- forward PlacePanel
-- forward StartQtyRefine
-- forward StopQtyRefine
-- forward AdvanceQtyRefine
-- forward OnQtyRefineResults
-- forward QtyUnderVendor
-- forward PriceSorts
-- forward AuctionItemID
-- forward Now
-- forward GetActiveTab
-- forward SetActiveTab
-- forward LayoutBoardChrome
-- forward EnsureBoardSelf
-- forward RecordScoopProfit
-- forward SortedBoardRows
-- forward TryRecordPendingPurchase
-- forward PlayerFullName
-- forward PlayerClassInfo
-- forward PlayerLevel
-- forward ClassColor
-- forward BoardTable
-- forward MigrateLocalRecords
-- forward SanitizePlayerName
-- forward MigrateBoardNames


function WV.DB()
	if type(WuxianVendorDB) ~= "table" then
		WuxianVendorDB = {}
	end
	return WuxianVendorDB
end

-- 后台自动刷新间隔（秒），设置里改；默认 20
WV.BgScanSec = function()
	local n = tonumber(WV.DB().refreshIntervalSec)
	if not n then
		n = WV.BG_NEEDED_SCAN_SEC_DEFAULT
	end
	n = math.floor(n + 1e-9)
	if n < 5 then
		n = 5
	elseif n > 60000 then
		n = 60000
	end
	return n
end

WV.SetBgScanSec = function(sec)
	local n = tonumber(sec)
	if not n then
		return WV.BgScanSec()
	end
	n = math.floor(n + 1e-9)
	if n < 5 then
		n = 5
	elseif n > 60000 then
		n = 60000
	end
	WV.DB().refreshIntervalSec = n
	return n
end

function WV.Paint(parent)
	local t = parent:CreateTexture(nil, "BACKGROUND")
	t:SetAllPoints()
	return t
end

function WV.Outline(frame)
	local function side(isHoriz, a, b)
		local t = frame:CreateTexture(nil, "BORDER")
		t:SetColorTexture(WV.LINE[1], WV.LINE[2], WV.LINE[3], WV.LINE[4] or 1)
		if isHoriz then
			t:SetHeight(1)
		else
			t:SetWidth(1)
		end
		t:SetPoint(a)
		t:SetPoint(b)
	end
	side(true, "TOPLEFT", "TOPRIGHT")
	side(true, "BOTTOMLEFT", "BOTTOMRIGHT")
	side(false, "TOPLEFT", "BOTTOMLEFT")
	side(false, "TOPRIGHT", "BOTTOMRIGHT")
end

function WV.Color(fs, c)
	if fs and c then
		fs:SetTextColor(c[1], c[2], c[3], c[4] or 1)
	end
end

WV.Now = function()
	return (time and tonumber(time())) or 0
end

function WV.Realm()
	if GetRealmName then
		return tostring(GetRealmName() or "")
	end
	return ""
end

WV.PlayerClassInfo = function()
	local localized, classFile
	if UnitClass then
		localized, classFile = UnitClass("player")
	end
	return tostring(localized or ""), tostring(classFile or "")
end

-- 姓名：接口若拆成两段，用空格拼回。不拼职业，不拼真实服务器，不用横杠。

WV.SanitizePlayerName = function(name, _className)
	return tostring(name or "")
end

function WV.RealRealmToken()
	local realm = ""
	if GetRealmName then
		realm = tostring(GetRealmName() or "")
	end
	return realm:gsub("%s+", "")
end

WV.PlayerFullName = function()
	local name, suffix
	if UnitFullName then
		name, suffix = UnitFullName("player")
	end
	name = tostring(name or "")
	suffix = tostring(suffix or "")
	if name == "" and UnitName then
		name = tostring(UnitName("player") or "")
	end
	if name == "" then
		return ""
	end
	if suffix == "" then
		return name
	end
	-- 第二段是真实服务器 → 不显示
	local realm = WV.RealRealmToken()
	local suf = suffix:gsub("%s+", "")
	if realm ~= "" and suf == realm then
		return name
	end
	-- 接口读到的就是两段字，中间用空格（没读到横杠就不写横杠）
	return name .. " " .. suffix
end

WV.PlayerLevel = function()
	if UnitLevel then
		return tonumber(UnitLevel("player")) or 0
	end
	return 0
end

WV.ClassColor = function(classFile)
	classFile = tostring(classFile or "")
	if classFile ~= "" and RAID_CLASS_COLORS and RAID_CLASS_COLORS[classFile] then
		local c = RAID_CLASS_COLORS[classFile]
		return { c.r, c.g, c.b }
	end
	return WV.CREAM
end

function WV.CopperNum(v)
	if type(v) == "number" then
		return v
	end
	if type(v) == "table" and v.GetAmount then
		local ok, n = pcall(v.GetAmount, v)
		if ok then
			return tonumber(n)
		end
	end
	return tonumber(v)
end

function WV.MoneyIconString(copper)
	copper = math.floor(tonumber(copper) or 0)
	if copper <= 0 then
		return "—"
	end
	if GetCoinTextureString then
		local ok, s = pcall(GetCoinTextureString, copper)
		if ok and type(s) == "string" and s ~= "" then
			return s
		end
	end
	if GetMoneyString then
		local ok, s = pcall(GetMoneyString, copper)
		if ok and type(s) == "string" and s ~= "" then
			return s
		end
	end
	local g = math.floor(copper / 10000)
	local s = math.floor((copper % 10000) / 100)
	local c = copper % 100
	local parts = {}
	if g > 0 then
		parts[#parts + 1] = g .. "|T" .. WV.COIN_GOLD .. ":0|t"
	end
	if s > 0 or g > 0 then
		parts[#parts + 1] = s .. "|T" .. WV.COIN_SILVER .. ":0|t"
	end
	parts[#parts + 1] = c .. "|T" .. WV.COIN_COPPER .. ":0|t"
	return table.concat(parts, " ")
end

function WV.MoneyText(copper)
	copper = tonumber(copper) or 0
	if copper > 0 and copper < 1 then
		return "＜1|T" .. WV.COIN_COPPER .. ":0|t"
	end
	return WV.MoneyIconString(copper)
end

function WV.QualityColor(q)
	q = tonumber(q)
	if q == nil then
		q = 1
	end
	if ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[q] then
		local c = ITEM_QUALITY_COLORS[q]
		return { c.r, c.g, c.b }
	end
	return WV.QUALITY_RGB[q] or WV.QUALITY_RGB[1]
end

function WV.ItemIcon(itemId)
	itemId = tonumber(itemId)
	if not itemId then
		return nil
	end
	if C_Item and C_Item.GetItemIconByID then
		local ok, icon = pcall(C_Item.GetItemIconByID, itemId)
		if ok and icon and icon ~= 0 then
			return icon
		end
	end
	if GetItemIcon then
		local ok, icon = pcall(GetItemIcon, itemId)
		if ok and icon and icon ~= 0 then
			return icon
		end
	end
	return nil
end

function WV.EnsureItemCached(itemId)
	itemId = tonumber(itemId)
	if not itemId then
		return
	end
	if GetItemInfo and GetItemInfo(itemId) then
		return
	end
	if C_Item and C_Item.RequestLoadItemDataByID then
		pcall(C_Item.RequestLoadItemDataByID, itemId)
	end
end

function WV.ItemInfoTable(itemId)
	local function grab(fn)
		if type(fn) ~= "function" then
			return nil
		end
		local ok, info = pcall(function()
			return { fn(itemId) }
		end)
		if not ok or type(info) ~= "table" then
			return nil
		end
		if type(info[1]) == "table" then
			return info[1]
		end
		if type(info[1]) ~= "string" or info[1] == "" then
			return nil
		end
		return info
	end
	local info = grab(GetItemInfo)
	if info then
		return info
	end
	if C_Item and C_Item.GetItemInfo then
		return grab(C_Item.GetItemInfo)
	end
	return nil
end

-- 说明框写明不能卖，或卖店价这一行是 0

function WV.TooltipBlocksVendor(itemId)
	if not (C_TooltipInfo and C_TooltipInfo.GetItemByID) then
		return false
	end
	local ok, data = pcall(C_TooltipInfo.GetItemByID, itemId)
	if not ok or type(data) ~= "table" or type(data.lines) ~= "table" then
		return false
	end
	local sellType = Enum and Enum.TooltipDataLineType and Enum.TooltipDataLineType.SellPrice
	for i = 1, #data.lines do
		local line = data.lines[i]
		if type(line) == "table" then
			local left = tostring(line.leftText or "")
			if left:find("无法出售", 1, true) or left:find("不能出售", 1, true) or left:find("不可出售", 1, true) then
				return true
			end
			if sellType and line.type == sellType and (tonumber(line.price) or 0) <= 0 then
				return true
			end
		end
	end
	return false
end

-- 卖店价：物品信息第 11 项，一件多少铜。不能卖店的返回 0。没载入返回 nil。

function WV.VendorSell(itemId)
	itemId = tonumber(itemId)
	if not itemId then
		return nil, false
	end
	local info = WV.ItemInfoTable(itemId)
	if not info then
		return nil, false
	end
	local sell = tonumber(info.sellPrice or info[11]) or 0
	if sell <= 0 or WV.TooltipBlocksVendor(itemId) then
		return 0, true
	end
	local classID = tonumber(info.classID or info[12])
	local questClass = (Enum and Enum.ItemClass and Enum.ItemClass.Questitem) or 12
	if classID == questClass then
		return 0, true
	end
	return sell, true
end

function WV.ItemExists(itemId)
	if C_Item and C_Item.DoesItemExistByID then
		local ok, exists = pcall(C_Item.DoesItemExistByID, itemId)
		if ok and exists == false then
			return false
		end
	end
	return true
end

function WV.FormatAgo(sec)
	sec = math.floor(tonumber(sec) or 0)
	if sec < 0 then
		sec = 0
	end
	if sec < 60 then
		return sec .. "秒前"
	end
	if sec < 3600 then
		return math.floor(sec / 60) .. "分钟前"
	end
	if sec < 86400 then
		return math.floor(sec / 3600) .. "小时前"
	end
	return math.floor(sec / 86400) .. "天前"
end

function WV.KeyToken(itemID, itemKey)
	local suffix, level, pet = 0, 0, 0
	if type(itemKey) == "table" then
		suffix = tonumber(itemKey.itemSuffix) or 0
		level = tonumber(itemKey.itemLevel) or 0
		pet = tonumber(itemKey.battlePetSpeciesID) or 0
	end
	return string.format("%d:%d:%d:%d", tonumber(itemID) or 0, suffix, level, pet)
end

function WV.SameItemKey(a, b)
	if type(a) ~= "table" or type(b) ~= "table" then
		return false
	end
	return (tonumber(a.itemID) or 0) == (tonumber(b.itemID) or 0)
		and (tonumber(a.itemSuffix) or 0) == (tonumber(b.itemSuffix) or 0)
		and (tonumber(a.itemLevel) or 0) == (tonumber(b.itemLevel) or 0)
		and (tonumber(a.battlePetSpeciesID) or 0) == (tonumber(b.battlePetSpeciesID) or 0)
end
